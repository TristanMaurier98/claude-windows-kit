"""Résumé compact (JSON de quelques Ko) des sessions Claude Code récentes, pour une rétro.

Usage : py resume_transcripts.py [--jours 14] [--racine ~/.claude/projects] [--sortie fichier.json]

Lit les transcripts ~/.claude/projects/**/*.jsonl modifiés dans la période et compte :
outils utilisés, skills et agents lancés, erreurs d'outil, refus de permission (avec la commande
tronquée, pour proposer une règle allow), interruptions, messages qui ressemblent à des
corrections, demandes répétées, jetons consommés et plus gros résultats d'outil.
Les extraits sont tronqués ; rien n'est modifié.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

CORRECTION = re.compile(
    r"^(non\b|pas (ça|comme ça)|je (t'ai|vous ai) dit|j'avais dit|arr[êe]te|refais|recommence|"
    r"c'est faux|faux\b|tu t'es tromp|erreur|plut[ôo]t|n'oublie pas|toujours |jamais |encore une fois|"
    r"no\b|wrong|stop\b|don't|again)", re.I)
STOP = set("""alors aussi avec avoir bien cela cette comme dans donc elle encore est être fait faire
leur mais même mes nous notre par pas peut plus pour quand que quel qui sans ses son sont sur tes ton
tous tout très une vos votre vous ceci chez merci bonjour peux-tu pourrais stp svp moi les des the and
for with this that you your please can""".split())


def court(t: str, n: int = 120) -> str:
    t = re.sub(r"[\w.+-]+@[\w-]+(\.[\w-]+)+", "<email>", t or "")
    t = re.sub(r"\s+", " ", t).strip()
    return t if len(t) <= n else t[: n - 3] + "..."


def texte_humain(msg) -> str | None:
    c = msg.get("content")
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        if any(isinstance(b, dict) and b.get("type") == "tool_result" for b in c):
            return None
        return " ".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text")
    return None


def mots(t: str) -> list[str]:
    return [w for w in re.findall(r"[a-zà-ÿ][a-zà-ÿ'\-]{3,}", t.lower()) if w not in STOP]


def resumer(racine: Path, jours: int) -> dict:
    limite = time.time() - jours * 86400
    fichiers = [p for p in racine.rglob("*.jsonl") if p.stat().st_mtime >= limite]
    outils, skills, agents, erreurs, refus = Counter(), Counter(), Counter(), Counter(), Counter()
    commandes, ouvertures, projets = Counter(), Counter(), Counter()
    refus_ex: dict[str, list[str]] = defaultdict(list)
    jetons: dict[str, Counter] = defaultdict(Counter)
    corrections, gros_resultats, sessions = [], Counter(), []
    interruptions = humains = 0
    for f in fichiers:
        sess = {"fichier": f.stem[:8], "projet": f.parent.name[-40:], "jetons": 0, "premiere": None, "humains": 0}
        noms_outils: dict[str, str] = {}
        try:
            lignes = f.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for ligne in lignes:
            try:
                e = json.loads(ligne)
            except ValueError:
                continue
            msg = e.get("message") or {}
            if e.get("type") == "assistant":
                u = msg.get("usage") or {}
                modele = msg.get("model", "?")
                for k in ("input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"):
                    jetons[modele][k] += int(u.get(k) or 0)
                sess["jetons"] += int(u.get("input_tokens") or 0) + int(u.get("cache_creation_input_tokens") or 0) \
                    + int(u.get("cache_read_input_tokens") or 0) + int(u.get("output_tokens") or 0)
                for b in msg.get("content") or []:
                    if isinstance(b, dict) and b.get("type") == "tool_use":
                        nom = b.get("name", "?")
                        noms_outils[b.get("id", "")] = nom
                        outils[nom] += 1
                        inp = b.get("input") or {}
                        if nom == "Skill":
                            skills[str(inp.get("skill") or inp.get("command") or "?")] += 1
                        if nom in ("Agent", "Task"):
                            agents[str(inp.get("subagent_type") or "general-purpose")] += 1
            elif e.get("type") == "user":
                c = msg.get("content")
                if isinstance(c, list):
                    for b in c:
                        if not (isinstance(b, dict) and b.get("type") == "tool_result"):
                            continue
                        nom = noms_outils.get(b.get("tool_use_id", ""), "?")
                        contenu = b.get("content")
                        taille = len(json.dumps(contenu, ensure_ascii=False)) if not isinstance(contenu, str) else len(contenu)
                        if taille > 20000:
                            gros_resultats[nom] += 1
                        txt = contenu if isinstance(contenu, str) else json.dumps(contenu, ensure_ascii=False)
                        if "doesn't want to proceed" in txt or "permission" in txt.lower() and "denied" in txt.lower():
                            refus[nom] += 1
                            if len(refus_ex[nom]) < 3:
                                refus_ex[nom].append(court(txt, 100))
                        elif b.get("is_error"):
                            erreurs[nom] += 1
                if e.get("isMeta"):
                    continue
                t = texte_humain(msg)
                if not t or not t.strip():
                    continue
                m = re.search(r"<command-name>/?([^<]+)</command-name>", t)
                if m:
                    commandes[m.group(1).strip()] += 1
                    continue
                if t.startswith("<") or t.startswith("Caveat:"):
                    continue
                if "[Request interrupted by user" in t:
                    interruptions += 1
                    continue
                humains += 1
                sess["humains"] += 1
                if sess["premiere"] is None:
                    sess["premiere"] = court(t, 100)
                    w = mots(t)[:3]
                    if len(w) >= 2:
                        ouvertures[" ".join(w)] += 1
                elif CORRECTION.search(t.strip()) and len(corrections) < 40:
                    corrections.append(court(t, 120))
        projets[sess["projet"]] += 1
        sessions.append(sess)
    sessions.sort(key=lambda s: s["jetons"], reverse=True)
    return {
        "periode_jours": jours,
        "sessions": len(fichiers),
        "messages_humains": humains,
        "projets": projets.most_common(8),
        "outils": outils.most_common(15),
        "skills": skills.most_common(15),
        "commandes": commandes.most_common(15),
        "agents": agents.most_common(10),
        "erreurs_outil": erreurs.most_common(10),
        "refus_permission": {k: {"n": v, "exemples": refus_ex[k]} for k, v in refus.most_common(8)},
        "interruptions": interruptions,
        "corrections": corrections[:20],
        "demandes_repetees": [x for x in ouvertures.most_common(12) if x[1] >= 2],
        "jetons_par_modele": {m: dict(c) for m, c in jetons.items()},
        "plus_grosses_sessions": [{k: s[k] for k in ("jetons", "humains", "premiere", "projet")} for s in sessions[:5]],
        "gros_resultats_outil_20k": gros_resultats.most_common(8),
    }


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--jours", type=int, default=14)
    ap.add_argument("--racine", default=str(Path.home() / ".claude" / "projects"))
    ap.add_argument("--sortie")
    a = ap.parse_args(argv)
    r = resumer(Path(a.racine), a.jours)
    txt = json.dumps(r, ensure_ascii=False, separators=(",", ":"))
    if a.sortie:
        Path(a.sortie).write_text(txt, encoding="utf-8")
        print(f"{a.sortie} ({len(txt) // 1024} Ko)")
    else:
        print(txt)
    return 0


if __name__ == "__main__":
    # Sous Windows, un pipe est en cp1252 : « ≥ » ou « → » feraient planter print().
    for _flux in (sys.stdout, sys.stderr):
        try:
            _flux.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    sys.exit(main())

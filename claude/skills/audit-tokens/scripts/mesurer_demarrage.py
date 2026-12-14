"""Estime ce qui se charge au démarrage d'une session Claude Code (≈ 4 caractères par jeton).

Usage : py mesurer_demarrage.py [--projet <dossier de travail>]

Compte : CLAUDE.md (utilisateur, projet, sous-dossier .claude), descriptions des skills (sauf
`disable-model-invocation: true`), descriptions des agents, serveurs MCP déclarés
(~/.claude.json, .mcp.json), plugins activés (settings.json). Les outils intégrés et le prompt
système ne sont pas comptés : `/context` donne la mesure exacte.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

HOME = Path.home()
CLAUDE = HOME / ".claude"


def jetons(texte: str) -> int:
    return round(len(texte) / 4)


def frontmatter(chemin: Path) -> dict:
    try:
        t = chemin.read_text(encoding="utf-8-sig", errors="replace")
    except OSError:
        return {}
    m = re.match(r"^---\r?\n(.*?)\r?\n---", t, re.S)
    if not m:
        return {}
    out = {}
    for ligne in m.group(1).splitlines():
        if ":" in ligne and not ligne.startswith((" ", "\t")):
            k, v = ligne.split(":", 1)
            out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def lire_json(p: Path) -> dict:
    try:
        return json.loads(p.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return {}


def mesurer(projet: Path) -> dict:
    lignes = []
    for p in (CLAUDE / "CLAUDE.md", projet / "CLAUDE.md", projet / ".claude" / "CLAUDE.md", projet / "CLAUDE.local.md"):
        if p.is_file():
            t = p.read_text(encoding="utf-8-sig", errors="replace")
            lignes.append(("CLAUDE.md", str(p), jetons(t), f"{t.count(chr(10)) + 1} lignes"))
    for base in (CLAUDE / "skills", projet / ".claude" / "skills"):
        for sk in sorted(base.glob("*/SKILL.md")):
            fm = frontmatter(sk)
            if str(fm.get("disable-model-invocation", "")).lower() in ("true", "yes", "on", "1"):
                lignes.append(("skill (manuel)", sk.parent.name, 0, "description non chargée"))
                continue
            d = fm.get("description", "") + fm.get("when_to_use", "")
            lignes.append(("skill", sk.parent.name, jetons(sk.parent.name + d) + 5, f"{len(d)} car."))
    for base in (CLAUDE / "agents", projet / ".claude" / "agents"):
        for ag in sorted(base.glob("*.md")):
            fm = frontmatter(ag)
            lignes.append(("agent", ag.stem, jetons(fm.get("name", "") + fm.get("description", "")) + 5,
                           f"modèle {fm.get('model', '?')}, effort {fm.get('effort', '?')}"))
    mcp = {}
    cj = lire_json(HOME / ".claude.json")
    mcp.update({k: "utilisateur" for k in (cj.get("mcpServers") or {})})
    for pr, conf in (cj.get("projects") or {}).items():
        try:
            if Path(pr).resolve() == projet.resolve():
                mcp.update({k: "local" for k in (conf.get("mcpServers") or {})})
        except OSError:
            pass
    mcp.update({k: "projet" for k in (lire_json(projet / ".mcp.json").get("mcpServers") or {})})
    for nom, portee in mcp.items():
        lignes.append(("MCP", nom, None, f"portée {portee} : mesure exacte avec /context"))
    reglages = lire_json(CLAUDE / "settings.json")
    for nom, actif in (reglages.get("enabledPlugins") or {}).items():
        if actif:
            lignes.append(("plugin", nom, None, f"mesure : claude plugin details {nom.split('@')[0]}"))
    total = sum(x[2] or 0 for x in lignes)
    return {"total_estime_hors_outils": total, "lignes": lignes}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--projet", default=".")
    a = ap.parse_args(argv)
    r = mesurer(Path(a.projet))
    print(f"{'type':<15} {'nom':<40} {'jetons':>7}  note")
    for typ, nom, j, note in sorted(r["lignes"], key=lambda x: -(x[2] or 0)):
        print(f"{typ:<15} {nom[-40:]:<40} {'?' if j is None else j:>7}  {note}")
    print(f"Total estimé (hors outils intégrés, MCP et plugins) : {r['total_estime_hors_outils']} jetons")
    return 0


if __name__ == "__main__":
    # Sous Windows, un pipe est en cp1252 : « ≥ » ou « → » feraient planter print().
    for _flux in (sys.stdout, sys.stderr):
        try:
            _flux.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    sys.exit(main())

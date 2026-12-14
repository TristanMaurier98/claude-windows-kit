"""Contrôle un .pptx : titres-messages, densité, débordements probables, espaces vides, polices.

Usage : py verifier_pptx.py deck.pptx
Rend une liste courte de constats (une ligne chacun) et un code 1 s'il y a des alertes.
"""
from __future__ import annotations

import sys
from collections import Counter

from pptx import Presentation
from pptx.enum.shapes import PP_PLACEHOLDER
from pptx.util import Pt

MOTS_MAX_TITRE = 20
PUCES_MAX = 6
MOTS_MAX_SLIDE = 90


def verifier(chemin: str) -> list[str]:
    prs = Presentation(chemin)
    constats: list[str] = []
    polices: Counter = Counter()
    for n, slide in enumerate(prs.slides, start=1):
        titre = ""
        mots, puces = 0, 0
        for sh in slide.shapes:
            if sh.is_placeholder and sh.placeholder_format.type in (PP_PLACEHOLDER.TITLE, PP_PLACEHOLDER.CENTER_TITLE):
                titre = sh.text_frame.text.strip()
                continue
            if sh.has_text_frame:
                txt = sh.text_frame.text.strip()
                if sh.is_placeholder and not txt:
                    constats.append(f"slide {n} : espace réservé vide ({sh.name})")
                mots += len(txt.split())
                puces += sum(1 for p in sh.text_frame.paragraphs if p.text.strip())
                # Débordement probable : ~ caractères par ligne x lignes disponibles.
                taille = None
                for p in sh.text_frame.paragraphs:
                    for r in p.runs:
                        if r.font.name:
                            polices[r.font.name] += 1
                        taille = taille or r.font.size
                taille = taille or Pt(18)
                if sh.width and sh.height and txt:
                    car_ligne = max(1, int(sh.width / (taille * 0.5)))
                    lignes_dispo = max(1, int(sh.height / (taille * 1.2)))
                    lignes = sum(max(1, -(-len(p.text) // car_ligne)) for p in sh.text_frame.paragraphs)
                    if lignes > lignes_dispo:
                        constats.append(f"slide {n} : texte probablement trop long pour sa zone ({sh.name})")
            if sh.has_table:
                for row in sh.table.rows:
                    for c in row.cells:
                        mots += len(c.text.split())
        if not titre and n > 1:
            constats.append(f"slide {n} : pas de titre")
        elif titre:
            nb = len(titre.split())
            if n > 1 and nb < 4:
                constats.append(f"slide {n} : titre-sujet « {titre[:50]} » : écris le message (phrase complète)")
            if nb > MOTS_MAX_TITRE:
                constats.append(f"slide {n} : titre de {nb} mots (max {MOTS_MAX_TITRE})")
        if puces > PUCES_MAX:
            constats.append(f"slide {n} : {puces} puces (max {PUCES_MAX}) : découpe ou synthétise")
        if mots > MOTS_MAX_SLIDE:
            constats.append(f"slide {n} : {mots} mots (max {MOTS_MAX_SLIDE})")
    if len(polices) > 2:
        constats.append("polices forcées multiples : " + ", ".join(p for p, _ in polices.most_common(5)))
    return constats


def main(argv=None) -> int:
    argv = argv if argv is not None else sys.argv[1:]
    if not argv:
        print(__doc__)
        return 2
    c = verifier(argv[0])
    print("\n".join(c) if c else "Aucune alerte.")
    return 1 if c else 0


if __name__ == "__main__":
    # Sous Windows, un pipe est en cp1252 : « ≥ » ou « → » feraient planter print().
    for _flux in (sys.stdout, sys.stderr):
        try:
            _flux.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    sys.exit(main())

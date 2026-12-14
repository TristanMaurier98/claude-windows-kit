"""Génère un .pptx à partir d'une storyline JSON, dans la charte de l'utilisateur si elle est fournie.

Usage :
    py generer_pptx.py storyline.json sortie.pptx [--charte modele.potx|modele.pptx]
    py generer_pptx.py --dispositions modele.potx     # liste les dispositions de la charte

Storyline JSON :
{
  "titre": "Diagnostic Lean - Usine Nord", "sous_titre": "Comité de pilotage, 12 mars",
  "slides": [
    {"type": "section", "titre": "1. Où part le temps"},
    {"type": "message", "titre": "Trois causes font 78 % des arrêts", "puces": ["...", ["sous-puce"]], "notes": "..."},
    {"type": "image", "titre": "La ligne 3 est hors contrôle depuis mai", "image": "analyses/carte.png", "source": "MES, janv.-juin"},
    {"type": "tableau", "titre": "Le plan vise 4 points de TRS d'ici septembre", "tableau": [["Action", "Pilote", "Date"], ["SMED presse 2", "J.", "S12"]]},
    {"type": "deux_colonnes", "titre": "...", "gauche": ["..."], "droite": ["..."]}
  ]
}
Le champ "disposition" d'une slide force une disposition de la charte par son nom.
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

from pptx import Presentation
from pptx.enum.shapes import PP_PLACEHOLDER
from pptx.util import Emu, Pt

TEMPLATE_CT = "application/vnd.openxmlformats-officedocument.presentationml.template.main+xml"
PRES_CT = "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"

# Noms de dispositions usuels (français puis anglais), par rôle.
NOMS = {
    "titre": ["diapositive de titre", "titre", "title slide", "title"],
    "section": ["en-tête de section", "titre de section", "section header", "section"],
    "message": ["titre et contenu", "title and content", "contenu", "content"],
    "deux_colonnes": ["deux contenus", "two content", "comparaison", "comparison"],
    "titre_seul": ["titre seul", "title only"],
}
ROLE_TYPE = {"message": "message", "section": "section", "titre": "titre", "deux_colonnes": "deux_colonnes",
             "image": "titre_seul", "tableau": "titre_seul"}
INDEX_DEFAUT = {"titre": 0, "message": 1, "section": 2, "deux_colonnes": 3, "titre_seul": 5}


def ouvrir_charte(chemin: str | None) -> Presentation:
    """Ouvre un .pptx ou un .potx (le type de contenu du modèle est converti) et vide ses slides."""
    if not chemin:
        return Presentation()
    src = Path(chemin)
    if src.suffix.lower() in (".potx", ".potm"):
        tmp = Path(tempfile.mkdtemp()) / (src.stem + ".pptx")
        with zipfile.ZipFile(src) as zin, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
            for item in zin.infolist():
                data = zin.read(item.filename)
                if item.filename == "[Content_Types].xml":
                    data = data.replace(TEMPLATE_CT.encode(), PRES_CT.encode())
                    data = data.replace(TEMPLATE_CT.replace("main+xml", "macroEnabled.main+xml").encode(), PRES_CT.encode())
                zout.writestr(item, data)
        prs = Presentation(str(tmp))
        shutil.rmtree(tmp.parent, ignore_errors=True)
    else:
        prs = Presentation(str(src))
    # Retire les slides d'exemple de la charte.
    ids = prs.slides._sldIdLst  # noqa: SLF001 (pas d'API publique pour supprimer une slide)
    for sld in list(ids):
        prs.part.drop_rel(sld.rId)
        ids.remove(sld)
    return prs


def disposition(prs: Presentation, role: str, nom_force: str | None = None):
    layouts = list(prs.slide_layouts)
    if nom_force:
        for lay in layouts:
            if lay.name.lower() == nom_force.lower():
                return lay
    for nom in NOMS.get(role, []):
        for lay in layouts:
            if lay.name.lower() == nom:
                return lay
    for nom in NOMS.get(role, []):
        for lay in layouts:
            if nom in lay.name.lower():
                return lay
    idx = INDEX_DEFAUT.get(role, 1)
    return layouts[idx] if idx < len(layouts) else layouts[-1]


def _placeholder(slide, types):
    for ph in slide.placeholders:
        if ph.placeholder_format.type in types:
            return ph
    return None


def _corps(slide):
    return [ph for ph in slide.placeholders
            if ph.placeholder_format.type in (PP_PLACEHOLDER.BODY, PP_PLACEHOLDER.OBJECT)
            and ph.placeholder_format.idx != 0]


def _puces(cadre, puces):
    """Une chaîne = puce de niveau 0 ; une liste = sous-puces de niveau 1."""
    lignes = []
    for p in puces:
        if isinstance(p, list):
            lignes.extend((str(x), 1) for x in p)
        else:
            lignes.append((str(p), 0))
    tf = cadre.text_frame
    tf.clear()
    for i, (texte, niveau) in enumerate(lignes):
        para = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        para.text, para.level = texte, niveau


def _zone_contenu(prs, slide):
    """Rectangle sous le titre, pour placer une image ou un tableau."""
    titre = _placeholder(slide, (PP_PLACEHOLDER.TITLE, PP_PLACEHOLDER.CENTER_TITLE))
    marge = Emu(int(prs.slide_width * 0.05))
    haut = (titre.top + titre.height + Emu(int(prs.slide_height * 0.02))) if titre is not None else marge
    return marge, haut, prs.slide_width - 2 * marge, prs.slide_height - haut - marge


def _nettoyer(slide):
    """Retire les espaces réservés restés vides (sinon « Cliquez pour ajouter du texte » s'affiche)."""
    for ph in list(slide.placeholders):
        if ph.has_text_frame and not ph.text_frame.text.strip():
            ph._element.getparent().remove(ph._element)  # noqa: SLF001


def ajouter(prs, s: dict, base: Path):
    typ = s.get("type", "message")
    lay = disposition(prs, ROLE_TYPE.get(typ, "message"), s.get("disposition"))
    slide = prs.slides.add_slide(lay)
    titre = _placeholder(slide, (PP_PLACEHOLDER.TITLE, PP_PLACEHOLDER.CENTER_TITLE))
    if titre is not None:
        titre.text = s.get("titre", "")
    corps = _corps(slide)
    if typ == "titre" and corps:
        corps[0].text = s.get("sous_titre", "")
    elif typ == "message" and corps:
        _puces(corps[0], s.get("puces", []))
    elif typ == "deux_colonnes":
        if len(corps) >= 2:
            _puces(corps[0], s.get("gauche", []))
            _puces(corps[1], s.get("droite", []))
        elif corps:
            _puces(corps[0], s.get("gauche", []) + s.get("droite", []))
    elif typ == "image":
        x, y, w, h = _zone_contenu(prs, slide)
        img = Path(s["image"])
        if not img.is_absolute():
            img = base / img
        pic = slide.shapes.add_picture(str(img), x, y)
        ratio = min(w / pic.width, h / pic.height, 1.0)
        pic.width, pic.height = int(pic.width * ratio), int(pic.height * ratio)
        pic.left = int(x + (w - pic.width) / 2)
    elif typ == "tableau":
        lignes = s["tableau"]
        x, y, w, h = _zone_contenu(prs, slide)
        h_tab = min(h, Emu(int(Pt(28) * len(lignes))))
        tab = slide.shapes.add_table(len(lignes), max(len(r) for r in lignes), x, y, w, h_tab).table
        for i, ligne in enumerate(lignes):
            for j, val in enumerate(ligne):
                tab.cell(i, j).text = str(val)
                for para in tab.cell(i, j).text_frame.paragraphs:
                    for run in para.runs:
                        run.font.size = Pt(12)
    if s.get("source"):
        x, y, w, h = _zone_contenu(prs, slide)
        tb = slide.shapes.add_textbox(x, prs.slide_height - Emu(int(prs.slide_height * 0.06)), w, Pt(16))
        tb.text_frame.text = "Source : " + s["source"]
        tb.text_frame.paragraphs[0].runs[0].font.size = Pt(9)
    if s.get("notes"):
        slide.notes_slide.notes_text_frame.text = s["notes"]
    _nettoyer(slide)
    return slide


def generer(storyline: dict, sortie: str, charte: str | None = None, base: Path | None = None) -> str:
    prs = ouvrir_charte(charte)
    base = base or Path.cwd()
    if storyline.get("titre"):
        ajouter(prs, {"type": "titre", "titre": storyline["titre"], "sous_titre": storyline.get("sous_titre", "")}, base)
    for s in storyline.get("slides", []):
        ajouter(prs, s, base)
    Path(sortie).parent.mkdir(parents=True, exist_ok=True)
    prs.save(sortie)
    return sortie


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("storyline", nargs="?")
    ap.add_argument("sortie", nargs="?")
    ap.add_argument("--charte")
    ap.add_argument("--dispositions", metavar="CHARTE", help="liste les dispositions d'une charte")
    a = ap.parse_args(argv)
    if a.dispositions:
        prs = ouvrir_charte(a.dispositions)
        for i, lay in enumerate(prs.slide_layouts):
            phs = ", ".join(f"{ph.placeholder_format.type}".split(" ")[0] for ph in lay.placeholders)
            print(f"{i}: {lay.name} [{phs}]")
        return 0
    if not (a.storyline and a.sortie):
        ap.error("storyline et sortie requis")
    sl_path = Path(a.storyline)
    data = json.loads(sl_path.read_text(encoding="utf-8-sig"))
    print(generer(data, a.sortie, a.charte, sl_path.parent))
    return 0


if __name__ == "__main__":
    # Sous Windows, un pipe est en cp1252 : « ≥ » ou « → » feraient planter print().
    for _flux in (sys.stdout, sys.stderr):
        try:
            _flux.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    sys.exit(main())

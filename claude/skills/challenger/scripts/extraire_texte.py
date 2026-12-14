"""Extrait le texte d'un livrable (pptx, docx, xlsx, csv, md, txt) en Markdown, pour une relecture.

Usage : py extraire_texte.py livrable.pptx [sortie.md]
Sans sortie : écrit <livrable.ext>.relecture.md à côté du fichier. Ne modifie pas le fichier.
Pour un xlsx, seules les 15 premières lignes de chaque onglet sont reprises.
"""
from __future__ import annotations

import sys
from pathlib import Path


def pptx_md(chemin: Path) -> str:
    from pptx import Presentation

    prs = Presentation(str(chemin))
    out = []
    for n, slide in enumerate(prs.slides, start=1):
        titre = slide.shapes.title.text_frame.text.strip() if slide.shapes.title is not None else "(sans titre)"
        out.append(f"## Slide {n} : {titre}")
        for sh in slide.shapes:
            if slide.shapes.title is not None and sh.shape_id == slide.shapes.title.shape_id:
                continue
            if sh.has_text_frame:
                for p in sh.text_frame.paragraphs:
                    if p.text.strip():
                        out.append("  " * p.level + "- " + p.text.strip())
            if getattr(sh, "has_table", False) and sh.has_table:
                for row in sh.table.rows:
                    out.append("| " + " | ".join(c.text.strip() for c in row.cells) + " |")
            if getattr(sh, "has_chart", False) and sh.has_chart:
                ch = sh.chart
                t = ch.chart_title.text_frame.text if ch.has_title else ""
                out.append(f"[graphique {ch.chart_type} {t}]")
                for s in ch.plots[0].series if ch.plots else []:
                    vals = list(s.values)[:12]
                    out.append(f"  série {s.name} : {vals}")
            if sh.shape_type == 13:  # image
                out.append("[image]")
        if slide.has_notes_slide and slide.notes_slide.notes_text_frame.text.strip():
            out.append("Notes : " + slide.notes_slide.notes_text_frame.text.strip())
        out.append("")
    return "\n".join(out)


def docx_md(chemin: Path) -> str:
    import docx

    d = docx.Document(str(chemin))
    out = []
    for p in d.paragraphs:
        if not p.text.strip():
            continue
        st = (p.style.name or "").lower()
        if st.startswith("heading") or st.startswith("titre"):
            out.append("#" * (int(st[-1]) + 1 if st[-1].isdigit() else 2) + " " + p.text.strip())
        else:
            out.append(p.text.strip())
    for t in d.tables:
        for row in t.rows:
            out.append("| " + " | ".join(c.text.strip() for c in row.cells) + " |")
        out.append("")
    return "\n".join(out)


def xlsx_md(chemin: Path, lignes: int = 15) -> str:
    import openpyxl

    wb = openpyxl.load_workbook(str(chemin), read_only=True, data_only=True)
    out = []
    for ws in wb.worksheets:
        out.append(f"## Onglet {ws.title} ({ws.max_row} lignes x {ws.max_column} colonnes)")
        for i, row in enumerate(ws.iter_rows(values_only=True)):
            if i >= lignes:
                out.append("...")
                break
            out.append("| " + " | ".join("" if v is None else str(v) for v in row) + " |")
        out.append("")
    return "\n".join(out)


def extraire(chemin: str, sortie: str | None = None) -> str:
    src = Path(chemin)
    ext = src.suffix.lower()
    if ext in (".pptx", ".pptm"):
        md = pptx_md(src)
    elif ext == ".docx":
        md = docx_md(src)
    elif ext in (".xlsx", ".xlsm"):
        md = xlsx_md(src)
    else:
        md = src.read_text(encoding="utf-8-sig", errors="replace")
    dst = Path(sortie) if sortie else src.with_name(src.name + ".relecture.md")
    dst.write_text(f"# {src.name}\n\n{md}\n", encoding="utf-8")
    return str(dst)


if __name__ == "__main__":
    # Sous Windows, un pipe est en cp1252 : « ≥ » ou « → » feraient planter print().
    for _flux in (sys.stdout, sys.stderr):
        try:
            _flux.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    print(extraire(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None))

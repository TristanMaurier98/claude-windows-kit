"""Outils d'analyse pour l'amélioration continue : chargement, profil, Pareto, SPC, capabilité, TRS.

Usage :
    import sys; sys.path.insert(0, r"<dossier du skill>/scripts")
    from outils_ac import charger, profil, pareto, carte_imr, carte_xbar_r, capabilite, trs

Dépendances : pandas, numpy, matplotlib (openpyxl pour les .xlsx).
"""
from __future__ import annotations

import csv
import math
import os
from pathlib import Path

import numpy as np
import pandas as pd

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

# Constantes SPC par taille de sous-groupe n.
A2 = {2: 1.880, 3: 1.023, 4: 0.729, 5: 0.577, 6: 0.483, 7: 0.419, 8: 0.373, 9: 0.337, 10: 0.308}
D3 = {2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0.076, 8: 0.136, 9: 0.184, 10: 0.223}
D4 = {2: 3.267, 3: 2.574, 4: 2.282, 5: 2.114, 6: 2.004, 7: 1.924, 8: 1.864, 9: 1.816, 10: 1.777}
D2 = {2: 1.128, 3: 1.693, 4: 2.059, 5: 2.326, 6: 2.534, 7: 2.704, 8: 2.847, 9: 2.970, 10: 3.078}


def _sortie(fichier: str | None) -> None:
    if fichier:
        Path(fichier).parent.mkdir(parents=True, exist_ok=True)
        plt.tight_layout()
        plt.savefig(fichier, dpi=150)
    plt.close()


def charger(chemin: str, feuille=0, **kwargs) -> pd.DataFrame:
    """Charge un xlsx/xlsm/xls ou un csv (séparateur, décimale et encodage détectés)."""
    ext = os.path.splitext(chemin)[1].lower()
    if ext in (".xlsx", ".xlsm", ".xls"):
        return pd.read_excel(chemin, sheet_name=feuille, **kwargs)
    brut = Path(chemin).read_bytes()[:20000]
    encodage = "utf-8-sig"
    try:
        brut.decode("utf-8")
    except UnicodeDecodeError:
        encodage = "cp1252"
    texte = brut.decode(encodage, errors="replace")
    try:
        sep = csv.Sniffer().sniff(texte, delimiters=";,\t|").delimiter
    except csv.Error:
        sep = ";" if texte.count(";") > texte.count(",") else ","
    decimal = "," if sep == ";" else "."
    return pd.read_csv(chemin, sep=sep, decimal=decimal, encoding=encodage, **kwargs)


def profil(df: pd.DataFrame, max_col: int = 30) -> str:
    """Résumé texte court de la qualité des données."""
    lignes = [f"{len(df)} lignes x {df.shape[1]} colonnes ; doublons exacts : {int(df.duplicated().sum())}"]
    for col in list(df.columns)[:max_col]:
        s = df[col]
        manq = int(s.isna().sum())
        info = f"- {col} [{s.dtype}] manquants {manq}"
        if pd.api.types.is_numeric_dtype(s) and s.notna().any():
            q1, q3 = s.quantile(0.25), s.quantile(0.75)
            iqr = q3 - q1
            aberr = int(((s < q1 - 3 * iqr) | (s > q3 + 3 * iqr)).sum())
            info += f" min {s.min():.4g} med {s.median():.4g} max {s.max():.4g} aberrants(3IQR) {aberr}"
        else:
            info += f" distinctes {s.nunique()}"
        lignes.append(info)
    if df.shape[1] > max_col:
        lignes.append(f"... {df.shape[1] - max_col} colonnes non listées")
    return "\n".join(lignes)


def pareto(df: pd.DataFrame, categorie: str, valeur: str | None = None,
           fichier: str | None = None, titre: str | None = None, seuil: float = 0.8) -> pd.DataFrame:
    """Pareto par nombre (valeur=None) ou par somme d'une colonne (durée, coût)."""
    if valeur:
        tab = df.groupby(categorie)[valeur].sum()
    else:
        tab = df[categorie].value_counts()
    tab = tab.sort_values(ascending=False).to_frame("total")
    tab["part"] = tab["total"] / tab["total"].sum()
    tab["cumul"] = tab["part"].cumsum()
    tab["vital"] = tab["cumul"].shift(fill_value=0) < seuil
    if fichier:
        fig, ax = plt.subplots(figsize=(10, 5))
        ax.bar(tab.index.astype(str), tab["total"], color=["#1f4e79" if v else "#9dc3e6" for v in tab["vital"]])
        ax.set_ylabel(valeur or "nombre")
        ax.tick_params(axis="x", rotation=45)
        ax2 = ax.twinx()
        ax2.plot(tab.index.astype(str), tab["cumul"] * 100, color="#c00000", marker="o")
        ax2.axhline(seuil * 100, color="grey", linestyle="--", linewidth=1)
        ax2.set_ylim(0, 105)
        ax2.set_ylabel("cumul %")
        n = int(tab["vital"].sum())
        ax.set_title(titre or f"{n} catégories font {tab['cumul'].iloc[n - 1] * 100:.0f} % du total")
        _sortie(fichier)
    return tab


def _signaux(x: np.ndarray, centre: float, sigma: float, lic: float, lsc: float) -> list[str]:
    """Règles de Western Electric 1, 2, 3 et 4 (8 points du même côté)."""
    out = []
    for i, v in enumerate(x):
        if v > lsc or v < lic:
            out.append(f"point {i + 1} hors limites")
    cote = np.sign(x - centre)
    for i in range(len(x) - 7):
        if abs(cote[i:i + 8].sum()) == 8:
            out.append(f"8 points du même côté à partir du point {i + 1}")
            break
    for i in range(len(x) - 2):
        f = x[i:i + 3]
        if (f > centre + 2 * sigma).sum() >= 2 or (f < centre - 2 * sigma).sum() >= 2:
            out.append(f"2 sur 3 au-delà de 2 sigma à partir du point {i + 1}")
            break
    for i in range(len(x) - 4):
        f = x[i:i + 5]
        if (f > centre + sigma).sum() >= 4 or (f < centre - sigma).sum() >= 4:
            out.append(f"4 sur 5 au-delà de 1 sigma à partir du point {i + 1}")
            break
    return out


def carte_imr(valeurs, fichier: str | None = None, titre: str | None = None, unite: str = "") -> dict:
    """Carte valeurs individuelles / étendues mobiles. Rend limites, sigma intra et signaux."""
    x = np.asarray(pd.Series(valeurs).dropna(), dtype=float)
    mr = np.abs(np.diff(x))
    mr_bar = mr.mean()
    centre = x.mean()
    sigma = mr_bar / D2[2]
    lsc, lic = centre + 2.66 * mr_bar, centre - 2.66 * mr_bar
    sig = _signaux(x, centre, sigma, lic, lsc)
    if fichier:
        fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 6), sharex=True)
        a1.plot(range(1, len(x) + 1), x, marker="o", color="#1f4e79")
        for y, s in ((centre, "-"), (lsc, "--"), (lic, "--")):
            a1.axhline(y, color="#c00000" if s == "--" else "green", linestyle=s)
        a1.set_ylabel(f"valeur {unite}".strip())
        a1.set_title(titre or ("Processus stable" if not sig else f"{len(sig)} signal(s) de cause spéciale"))
        a2.plot(range(2, len(x) + 1), mr, marker="o", color="#1f4e79")
        a2.axhline(mr_bar, color="green")
        a2.axhline(3.267 * mr_bar, color="#c00000", linestyle="--")
        a2.set_ylabel("étendue mobile")
        _sortie(fichier)
    return {"n": len(x), "moyenne": centre, "lsc": lsc, "lic": lic, "mr_moyen": mr_bar,
            "sigma_intra": sigma, "signaux": sig, "stable": not sig}


def carte_xbar_r(df: pd.DataFrame, mesure: str, sous_groupe: str, fichier: str | None = None,
                 titre: str | None = None) -> dict:
    """Carte X-barre / R sur des sous-groupes de taille constante (2 à 10)."""
    g = df.groupby(sous_groupe)[mesure]
    n = int(g.size().mode().iloc[0])
    if n not in A2:
        raise ValueError(f"taille de sous-groupe {n} hors 2..10")
    xb, r = g.mean().to_numpy(), (g.max() - g.min()).to_numpy()
    xbb, rb = xb.mean(), r.mean()
    lsc, lic = xbb + A2[n] * rb, xbb - A2[n] * rb
    sigma = rb / D2[n]
    sig = _signaux(xb, xbb, sigma / math.sqrt(n), lic, lsc)
    if fichier:
        fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 6), sharex=True)
        a1.plot(xb, marker="o", color="#1f4e79")
        for y, s in ((xbb, "-"), (lsc, "--"), (lic, "--")):
            a1.axhline(y, color="#c00000" if s == "--" else "green", linestyle=s)
        a1.set_title(titre or ("Processus stable" if not sig else f"{len(sig)} signal(s) de cause spéciale"))
        a2.plot(r, marker="o", color="#1f4e79")
        a2.axhline(rb, color="green")
        a2.axhline(D4[n] * rb, color="#c00000", linestyle="--")
        _sortie(fichier)
    return {"n_sous_groupe": n, "k": len(xb), "xbb": xbb, "lsc": lsc, "lic": lic, "r_moyen": rb,
            "lsc_r": D4[n] * rb, "lic_r": D3[n] * rb, "sigma_intra": sigma, "signaux": sig, "stable": not sig}


def capabilite(valeurs, lsi: float | None = None, lss: float | None = None,
               sigma_intra: float | None = None, fichier: str | None = None, titre: str | None = None) -> dict:
    """Cp, Cpk (sigma intra = MR/1,128 par défaut), Pp, Ppk (sigma global), % hors tolérance observé."""
    x = np.asarray(pd.Series(valeurs).dropna(), dtype=float)
    mu, s_glob = x.mean(), x.std(ddof=1)
    s_int = sigma_intra or (np.abs(np.diff(x)).mean() / D2[2])
    res = {"n": len(x), "moyenne": mu, "sigma_intra": s_int, "sigma_global": s_glob}

    def _ind(s):
        cp = (lss - lsi) / (6 * s) if lsi is not None and lss is not None else None
        bornes = []
        if lss is not None:
            bornes.append((lss - mu) / (3 * s))
        if lsi is not None:
            bornes.append((mu - lsi) / (3 * s))
        return cp, min(bornes) if bornes else None

    res["cp"], res["cpk"] = _ind(s_int)
    res["pp"], res["ppk"] = _ind(s_glob)
    hors = 0
    if lss is not None:
        hors += int((x > lss).sum())
    if lsi is not None:
        hors += int((x < lsi).sum())
    res["hors_tolerance_pct"] = 100 * hors / len(x)
    res["avertissements"] = []
    if len(x) < 30:
        res["avertissements"].append("moins de 30 valeurs : indices peu fiables")
    if not carte_imr(x)["stable"]:
        res["avertissements"].append("processus instable : la capabilité n'a pas de sens prédictif")
    if fichier:
        fig, ax = plt.subplots(figsize=(9, 4.5))
        ax.hist(x, bins="auto", color="#9dc3e6", edgecolor="white")
        for b in (lsi, lss):
            if b is not None:
                ax.axvline(b, color="#c00000", linestyle="--")
        ax.axvline(mu, color="#1f4e79")
        cpk = res["cpk"]
        ax.set_title(titre or (f"Cpk = {cpk:.2f}" if cpk is not None else "Distribution"))
        _sortie(fichier)
    return res


def trs(temps_requis: float, arrets: float, pieces: float, temps_cycle_theorique: float,
        pieces_bonnes: float) -> dict:
    """TRS = disponibilité x performance x qualité (temps dans la même unité)."""
    fonct = temps_requis - arrets
    d = fonct / temps_requis if temps_requis else float("nan")
    p = pieces * temps_cycle_theorique / fonct if fonct else float("nan")
    q = pieces_bonnes / pieces if pieces else float("nan")
    return {"disponibilite": d, "performance": p, "qualite": q, "trs": d * p * q,
            "controle": pieces_bonnes * temps_cycle_theorique / temps_requis if temps_requis else float("nan")}

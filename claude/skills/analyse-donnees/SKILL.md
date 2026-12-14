---
name: analyse-donnees
description: Démarche d'analyse de données d'amélioration continue sur Excel/CSV - qualité des données, Pareto, cartes de contrôle SPC, capabilité, TRS/OEE, VSM, causes racines - avec scripts Python prêts.
---

# Analyse de données (amélioration continue)

Outils prêts : `${CLAUDE_SKILL_DIR}/scripts/outils_ac.py` (fonctions `charger`, `profil`,
`pareto`, `carte_imr`, `carte_xbar_r`, `capabilite`, `trs`). Formules et règles de lecture :
`${CLAUDE_SKILL_DIR}/reference.md` (à lire seulement si besoin).

## Règles

- Fichier lourd ou nombreux fichiers : délègue à l'agent `analyste`, qui rend une synthèse courte.
- Ne lis jamais un gros fichier avec `Read` : profile-le en Python.
- Ne modifie jamais le fichier source. Scripts, graphiques et tableaux vont dans `analyses/` à
  côté des données.
- Chaque graphique a un **titre-message** (« 3 causes font 78 % des arrêts »), pas un sujet.

## Démarche

1. **Cadrer** : quelle décision l'analyse doit éclairer ? Quel indicateur, quelle période, quel
   périmètre ? Si c'est flou, pose la question (AskUserQuestion) avant de calculer.
2. **Qualité des données** (`profil`) : lignes, colonnes, types, manquants, doublons, aberrants,
   unités, dates (jj/mm/aaaa), séparateur `;`, décimale `,`. Dis ce qui limite la confiance.
3. **Voir avant de calculer** : histogramme, série temporelle, boîte par catégorie.
4. **Choisir l'outil** :

| Question | Outil |
|---|---|
| Où se concentrent les problèmes ? | Pareto (`pareto`), en coût ou en temps, pas seulement en nombre |
| Le processus est-il stable ? | Carte I-MR (valeurs individuelles) ou X̄-R (sous-groupes) |
| Est-il capable de tenir la tolérance ? | `capabilite` : seulement sur un processus stable |
| Où part le temps machine ? | `trs` : disponibilité × performance × qualité, et les 6 grandes pertes |
| Où est le goulot, quel délai ? | VSM chiffrée : temps de cycle, takt, stocks, lead time (reference.md) |
| Pourquoi ? | Ishikawa 6M, 5 pourquoi, tests sur les données (comparaison de groupes, corrélation) |

5. **Contrôler** : recalcule un total par une autre voie ; vérifie unités et périodes.
6. **Rendre** : 3 à 5 constats chiffrés, du plus fort au plus faible, avec le graphique qui
   prouve chacun ; limites des données ; prochaines analyses. Pour une restitution, enchaîne
   avec le skill `restitution-pptx`.

## Exemple

```python
import sys; sys.path.insert(0, r"${CLAUDE_SKILL_DIR}/scripts")
from outils_ac import charger, profil, pareto, carte_imr, capabilite
df = charger("arrets.xlsx")            # xlsx/xlsm/csv, séparateur et encodage détectés
print(profil(df))
tab = pareto(df, "cause", valeur="duree_min", fichier="analyses/pareto.png")
```

Lance avec `py` (ou `python`). Si un paquet manque : `py -m pip install --user <paquet>`.

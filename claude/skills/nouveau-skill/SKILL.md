---
name: nouveau-skill
description: Transforme une tâche qu'on vient de faire en skill ou en agent réutilisable, selon la grille du kit (modèle, effort, outils minimaux).
argument-hint: "[nom ou description de la tâche]"
disable-model-invocation: true
---

# Créer un skill ou un agent à partir d'une tâche

Tâche : $ARGUMENTS (si vide : la dernière tâche faite dans cette conversation).

1. Lis la grille : `%USERPROFILE%\.claude-kit\analyse\agent-guide.md`.
2. Résume la tâche telle qu'elle s'est vraiment déroulée : entrées, étapes, outils utilisés,
   corrections que l'utilisateur a dû faire, format de sortie qui lui a convenu.
3. Choisis **skill** ou **agent** (tableau « Agent ou skill ? » du guide), puis le modèle, l'effort
   et la liste blanche d'outils. Propose le tout avec AskUserQuestion : nom, type, rôle en une
   phrase, `model`, `effort`, `tools` ; l'utilisateur valide ou corrige.
4. Écris le fichier :
   - skill : `~/.claude/skills/<nom>/SKILL.md` (+ scripts dans `scripts/` si une étape est
     mécanique : un script testé vaut mieux qu'une consigne) ;
   - agent : `~/.claude/agents/<nom>.md`.
   Le nom ne doit pas reprendre celui d'un skill du kit (`analyse-donnees`, `restitution-pptx`,
   `preparer-coaching`, `challenger`, `ameliorer`, `nouveau-skill`, `audit-tokens`) : ceux-là
   sont écrasés à chaque mise à jour.
5. Intègre les corrections de l'utilisateur comme règles explicites. Aucune donnée client dans
   le fichier (ni nom, ni chiffre réel) : des exemples génériques.
6. Teste sur un petit cas : lance l'agent (ou `/<nom>`), montre le résultat, ajuste une fois.
7. Annonce en une ligne comment l'utiliser.

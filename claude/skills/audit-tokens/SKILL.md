---
name: audit-tokens
description: Mesure ce qui se charge au démarrage d'une session (CLAUDE.md, skills, agents, MCP, plugins) et propose des coupes pour garder un démarrage léger.
disable-model-invocation: true
---

# Audit des jetons au démarrage

1. **Mesure exacte** : demande à l'utilisateur de taper `/context` (une commande que lui seul
   peut lancer) ; son résultat s'affiche dans la conversation. Note le total et les plus gros
   postes (outils système, outils MCP, mémoire, skills, agents).
2. **Détail par fichier** : `py "${CLAUDE_SKILL_DIR}/scripts/mesurer_demarrage.py" --projet .`
   (estimation à 4 caractères par jeton). Pour un plugin : `claude plugin details <nom>` donne
   sa ligne « Always-on ».
3. **Coupes à proposer** (AskUserQuestion, `multiSelect`, une option par coupe chiffrée) :
   - `~/.claude/CLAUDE.md` > 80 lignes : condenser, déplacer une méthode dans un skill ;
   - description de skill > 250 caractères : la raccourcir (le corps reste chargé à la demande) ;
   - skill lancé seulement à la main : `disable-model-invocation: true` (sa description sort du
     contexte) ;
   - skill ou agent jamais utilisé (voir `/ameliorer`) : le supprimer s'il a été créé par
     l'utilisateur ; pour un skill du kit, le masquer avec `/skills` ;
   - serveur MCP chargé partout mais utile pour une seule mission : le déplacer en portée projet
     (`claude mcp add --scope project …` dans le dossier de la mission) ;
   - plugin peu utilisé : `claude plugin disable <nom>`.
4. Applique les coupes choisies (sauvegarde `settings.json` en `settings.json.bak-<date>` avant
   de le modifier), puis redemande `/context` et annonce le gain : avant → après.

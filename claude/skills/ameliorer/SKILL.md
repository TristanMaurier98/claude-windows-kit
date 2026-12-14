---
name: ameliorer
description: Rétro d'auto-amélioration - analyse les sessions récentes (corrections répétées, frictions, tâches sans skill, jetons gaspillés) et propose des changements de CLAUDE.md, skills, agents et permissions.
argument-hint: "[nombre de jours, 14 par défaut]"
disable-model-invocation: true
---

# Rétro : améliorer le kit à partir de l'usage réel

Période : $ARGUMENTS (14 jours si vide, ou depuis la date de `%USERPROFILE%\.claude-kit\state\last-retro.txt`).

## 1. Mesurer, sans remplir le contexte

`py "${CLAUDE_SKILL_DIR}/scripts/resume_transcripts.py" --jours <N> --sortie "%USERPROFILE%\.claude-kit\state\retro.json"`
puis lis ce JSON (quelques Ko). Ne lis jamais les transcripts `.jsonl` eux-mêmes : ils sont
énormes. Lis aussi `~/.claude/CLAUDE.md`, la liste des skills (`~/.claude/skills/*/SKILL.md`,
frontmatter seulement) et des agents (`~/.claude/agents/*.md`, frontmatter seulement).

## 2. Diagnostiquer (au plus 8 propositions)

| Signal dans le résumé | Changement possible |
|---|---|
| `corrections` qui se répètent (même consigne redite) | une ligne dans `~/.claude/CLAUDE.md` |
| `demandes_repetees` sans skill correspondant | un nouveau skill ou agent (skill `nouveau-skill`) |
| skill jamais utilisé (`skills` et `commandes`) | raccourcir sa description ou le passer en `disable-model-invocation: true` |
| `refus_permission` répétés sur une commande sûre | une règle `allow` précise dans `~/.claude/settings.json` (jamais un joker large) |
| `erreurs_outil` répétées | corriger le skill ou le script en cause |
| `gros_resultats_outil_20k`, grosses sessions | déléguer à l'agent `analyste`, lire en Python au lieu de `Read` |
| beaucoup d'`interruptions` | consigne trop vague : préciser le skill concerné |

Chaque proposition dit : le constat chiffré, le changement exact (texte ajouté ou retiré), le
gain attendu (moins de corrections, moins de jetons au démarrage, moins de clics).

## 3. Faire choisir

AskUserQuestion, `multiSelect` : une option par proposition (libellé court, description = gain
attendu). L'utilisateur peut tout refuser.

## 4. Appliquer ce qui est choisi

- `~/.claude/CLAUDE.md` reste sous 80 lignes : on remplace, on n'empile pas.
- Skills et agents : suis `%USERPROFILE%\.claude-kit\analyse\agent-guide.md`. Les skills
  fournis par le kit sont écrasés à chaque mise à jour : pour les modifier durablement, crée
  une variante sous un autre nom ou mets la consigne dans `CLAUDE.md`.
- Permissions : montre la règle exacte avant de l'écrire ; sauvegarde `settings.json` en
  `settings.json.bak-<date>` avant toute modification.

## 5. Clore

Écris la date du jour (format `AAAA-MM-JJ`) dans `%USERPROFILE%\.claude-kit\state\last-retro.txt`
(crée le dossier s'il manque), supprime `retro.json`, puis résume en 3 lignes ce qui a
changé.

# Guide : créer un agent ou un skill sur mesure

Claude lit ce guide quand il crée un agent (`~/.claude/agents/<nom>.md`) ou un skill
(`~/.claude/skills/<nom>/SKILL.md`). Les noms de champs viennent de la doc officielle :

- agents : https://code.claude.com/docs/en/sub-agents (section « Frontmatter fields ») ;
- skills : https://code.claude.com/docs/en/skills (section « Frontmatter reference ») ;
- modèles et effort : https://code.claude.com/docs/en/model-config (« Adjust effort level ») ;
- noms des outils : https://code.claude.com/docs/en/tools-reference.

Un champ inconnu est ignoré sans erreur : une faute de frappe désactive le réglage en silence.
N'écris que les champs listés ici.

## Agent ou skill ?

| Besoin | Choix |
|---|---|
| Une méthode, une check-list, un gabarit à suivre dans la conversation | **skill** |
| Un travail long qui lit beaucoup (gros fichiers, export, dossiers) et rend un résumé court | **agent** : son contexte est jeté, seul le résumé revient |
| Un regard indépendant (contradicteur, relecteur) | **agent** : il ne voit pas le raisonnement de la conversation |
| Une tâche répétée lancée à la main (`/nom`) | **skill** avec `disable-model-invocation: true` |

Un agent ne peut pas poser de question à l'utilisateur (`AskUserQuestion` lui est retiré) : la
conversation principale pose les questions avant de le lancer, puis lui passe les réponses.

## Champs d'un agent

| Champ | Valeurs | Règle du kit |
|---|---|---|
| `name` | minuscules et tirets | obligatoire, = nom du fichier |
| `description` | une phrase « quand l'utiliser » | obligatoire, < 300 caractères : chargée à chaque session |
| `tools` | liste séparée par des virgules | **toujours** fixée, liste blanche minimale |
| `disallowedTools` | même format | pour retirer un outil hérité, si `tools` est omis |
| `model` | `haiku`, `sonnet`, `opus`, `fable`, ID complet, `inherit` | toujours fixé (grille ci-dessous) |
| `effort` | `low`, `medium`, `high`, `xhigh`, `max` | toujours fixé (grille ci-dessous) |
| `maxTurns` | entier | utile pour un agent qui boucle (recherche) |
| `skills` | liste de skills préchargés en entier | seulement si l'agent en a besoin à chaque fois |
| `mcpServers` | noms de serveurs déjà configurés | **jamais** sans besoin prouvé |
| `memory` | `user`, `project`, `local` | non par défaut |
| `color` | `red`, `blue`, `green`, `yellow`, `purple`, `orange`, `pink`, `cyan` | facultatif |

Le corps du fichier (après le frontmatter) devient le prompt système de l'agent. Il reçoit aussi
les `CLAUDE.md`, sauf avec `omitClaudeMd: true`.

## Grille : modèle et effort

| Type de tâche | `model` | `effort` | Exemples |
|---|---|---|---|
| Tri, extraction, reformatage, comptage simple | `haiku` | `low` | renommer des colonnes, extraire une liste de dates |
| Rédaction cadrée, résumé, mise en forme, recherche documentaire | `sonnet` | `medium` | compte rendu de réunion, mail de relance, veille |
| Analyse de données, calculs, statistiques, diagnostic | `opus` | `high` | Pareto, capabilité, cartes de contrôle, TRS |
| Raisonnement critique, contradiction, choix structurant | `opus` | `xhigh` | challenger un livrable, revoir une storyline |
| Décision lourde, à fort enjeu, rare | `opus` | `max` | recommandation finale d'une mission (à réserver : coûteux) |

Abonnement Max : préférer `opus` dès que la qualité compte ; `haiku`/`sonnet` pour le volume et la
vitesse. Les niveaux disponibles dépendent du modèle : un niveau non supporté retombe au niveau
inférieur le plus proche (doc model-config).

## Grille : outils (liste blanche)

Noms exacts : `Read`, `Glob`, `Grep`, `Write`, `Edit`, `Bash`, `PowerShell`, `WebSearch`,
`WebFetch`, `Agent`, `Skill`.

| L'agent doit… | Outils | Jamais |
|---|---|---|
| lire et critiquer un document | `Read, Glob, Grep` | `Write`, `Edit`, `Bash`, `WebSearch` |
| lire des Excel/CSV et calculer | `Read, Glob, Grep, Bash, PowerShell, Write` | `Edit`, `WebSearch`, `WebFetch` |
| produire un fichier (pptx, docx, graphique) | ajoute `Write` et un shell (`Bash`, `PowerShell`) | `WebSearch` sauf besoin |
| retoucher un fichier texte existant | ajoute `Edit` | |
| chercher sur le web | `WebSearch, WebFetch, Read` | `Write`, `Edit`, `Bash` |
| relancer d'autres agents | ajoute `Agent` | à éviter : un agent qui lance des agents coûte vite cher |

Pourquoi deux shells : sous Windows, `Bash` passe par Git Bash et `PowerShell` est l'outil natif ;
selon la configuration l'un ou l'autre est actif. Pour lancer Python, l'agent essaie `py`, puis
`python`. Donner `Write` permet d'écrire le script et les sorties ; ne donne `Edit` que si l'agent
doit modifier un fichier existant de l'utilisateur.

## Gabarit d'agent

```markdown
---
name: <nom-en-tirets>
description: <Quand l'utiliser, en une phrase. Ex. « Prépare le compte rendu d'un atelier Kaizen à partir de mes notes brutes. »>
tools: Read, Glob, Grep
model: sonnet
effort: medium
---

Tu es <rôle précis>, au service d'un consultant en amélioration continue. Tu parles français et
tu tutoies.

## Entrée
<Ce que tu reçois : chemin de fichier, consigne, contexte de la mission.>

## Méthode
1. <étape>
2. <étape>

## Sortie
<Format exact et court : un tableau, 10 lignes, des constats classés. Rien d'autre.>

## Limites
- Ne recopie jamais de données client en entier : chiffres agrégés, extraits courts.
- <ce que l'agent ne doit pas faire>
```

## Gabarit de skill

```markdown
---
name: <nom-en-tirets>
description: <Ce que fait le skill et quand l'utiliser, une phrase, < 250 caractères.>
---

# <Titre>

<Démarche en étapes courtes. Les détails longs vont dans des fichiers annexes du dossier
(`reference.md`, `scripts/…`), lus seulement quand il faut.>
```

Champs utiles d'un skill : `description` (chargée à chaque session : courte et précise),
`disable-model-invocation: true` (lancé seulement par `/nom`), `allowed-tools` (outils
autorisés sans demander pendant le skill), `model` et `effort` (pour le tour où le skill
tourne), `context: fork` avec `agent: <nom>` (le skill tourne dans un sous-agent),
`argument-hint` (aide affichée après `/nom`). Les variables `$ARGUMENTS`, `$0`, `$1` reprennent
ce qui suit `/nom`.

## Exemples pour tes tâches

| Agent | Tâche | `model` | `effort` | `tools` |
|---|---|---|---|---|
| `analyste` (fourni) | lire/calculer sur Excel/CSV, rendre une synthèse courte | `opus` | `high` | `Read, Glob, Grep, Bash, PowerShell, Write` |
| `challenger` (fourni) | démolir un livrable, constats classés | `opus` | `xhigh` | `Read, Glob, Grep` |
| `compte-rendu` | notes brutes d'atelier → compte rendu structuré | `sonnet` | `medium` | `Read, Write` |
| `diagnostic-flux` | données de temps de cycle → VSM chiffrée, goulot, takt | `opus` | `high` | `Read, Glob, Bash, PowerShell, Write` |
| `veille` | recherche de benchmarks ou de références | `sonnet` | `medium` | `WebSearch, WebFetch, Read` |
| `nettoyeur-donnees` | normaliser un export ERP (colonnes, dates, doublons) | `haiku` | `low` | `Read, Bash, PowerShell, Write` |
| `relecteur-coaching` | relire une fiche de séance (posture, questions ouvertes) | `sonnet` | `high` | `Read` |

## Check-list avant d'enregistrer

- [ ] Le nom ne contient ni espace ni `:` ; le fichier s'appelle `<nom>.md`.
- [ ] `description` dit **quand** l'utiliser, en une phrase.
- [ ] `tools` est une liste blanche ; aucun outil web pour un agent qui lit des fichiers.
- [ ] `model` et `effort` suivent la grille.
- [ ] La sortie attendue est courte et de format fixe.
- [ ] Rien de confidentiel dans le fichier (pas de nom de client, pas de chiffre réel).

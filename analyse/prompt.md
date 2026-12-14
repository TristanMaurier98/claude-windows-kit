# Premier lancement : analyse et personnalisation

Tu suis ce document pas à pas, dans cette session. Tu parles **français** et tu **tutoies**.
L'utilisateur est consultant en amélioration continue (Lean, Six Sigma), ingénieur, pas
développeur : phrases courtes, pas de jargon informatique, chaque commande expliquée en une ligne.
Il quitte Claude Desktop, qui chargeait ~80 000 jetons d'outils dès la première question :
le but est un démarrage léger, le reste chargé à la demande.

**Règles de la session**

- Toute question passe par l'outil **AskUserQuestion** (2 à 4 choix, réponses pré-remplies à
  partir de ce que tu as trouvé). Jamais de question en prose.
- `KIT` = `$HOME/.claude-kit` et `STATE` = `KIT/state` (crée-le s'il manque). Dans une commande,
  écris-les ainsi, entre guillemets doubles et en slashs avant : `"$HOME/.claude-kit/..."`
  s'expand en Git Bash comme en PowerShell (jamais `%USERPROFILE%`, que ni l'un ni l'autre
  n'expand). Pour Read et Write, résous le vrai chemin une fois.
- Tu ne lis jamais le contenu des documents de travail ni les valeurs `env` de la config Desktop.
  Aucune donnée client (nom, chiffre) dans les fichiers que tu écris.
- Avant d'écraser un fichier de `~/.claude`, copie-le en `<nom>.bak-<AAAAMMJJ>`.
- Si une étape échoue, dis-le en une ligne, propose de la sauter, continue.

## Étape 1 : accueil (un seul message, 6 lignes au plus)

Explique : ce qui va se passer (10 à 15 minutes), ce qui est lu (l'export claude.ai s'il le
fournit, la liste des serveurs de Claude Desktop, les **noms** de fichiers de ses dossiers, jamais
leur contenu), ce qui sera créé (son profil `CLAUDE.md`, des agents à sa mesure), et que rien ne
quitte son PC.

Puis AskUserQuestion « Ton historique claude.ai » :

- **J'ai déjà le ZIP** : demande le chemin (ou « je ne sais pas » : le scan cherche seul le plus
  récent ZIP d'export dans Téléchargements, avec `-Export auto`).
- **Je le demande maintenant** : explique : sur claude.ai, clic sur ses initiales en bas à
  gauche, puis **Paramètres**, **Confidentialité**, **Exporter les données** ; un email arrive
  (quelques minutes à quelques heures) avec un lien de téléchargement ; le ZIP atterrit dans
  Téléchargements. On continue sans (`-Export none`) ; il pourra relancer plus tard avec
  `Lis KIT/analyse/prompt.md et refais seulement les étapes 3, 4, 7 et 8 avec mon export.`
- **Continuer sans** : on continue (`-Export none`).

Enfin, dis-lui exactement : « Tape `/context` puis Entrée (toi seul peux lancer cette commande) :
c'est la mesure avant. Quand le tableau s'affiche, envoie-moi le mot **continue** pour passer à
la suite. » Arrête ton tour ici : l'étape 2 commence à la réception de « continue ».

## Étape 2 : mesure avant

Dans la sortie de `/context`, note le total utilisé et les trois plus gros postes. Lance aussi
l'estimation par fichier et garde son total :
`py "$HOME/.claude/skills/audit-tokens/scripts/mesurer_demarrage.py" --projet .`

## Étape 3 : scan

PowerShell (ou Bash, même commande). Le scan peut durer plusieurs minutes (gros export, dossiers
OneDrive) : lance l'outil avec son délai maximal (paramètre `timeout` à 600000, soit 10 minutes),
ou en arrière-plan (`run_in_background`) et attends sa fin avant de lire le résultat.
`-Export` vaut le chemin du ZIP (ou du dossier dézippé), `auto` (cherche seul dans
Téléchargements) ou `none` (sans export) ; jamais une chaîne vide, que Windows PowerShell 5.1
supprime de la ligne de commande.

```
powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME/.claude-kit/analyse/scan.ps1" -Export "<chemin du ZIP, auto ou none>" -Out "$HOME/.claude-kit/state/scan.json"
```

`scan.json` est réécrit après chaque section : si la commande est coupée, lis-le quand même
(`scan.complete` vaut `false`, les sections finies sont là) et dis en une ligne ce qui manque.
Un très gros export est échantillonné (`export.sampled`, une note l'explique).

Puis lis `STATE/scan.json` (quelques Ko) : `export` (conversations, période, thèmes, mots-clés,
premières demandes tronquées, projets et leurs instructions), `desktop` (serveurs MCP,
extensions), `folders` (extensions, dossiers actifs sur 6 mois, modèles PowerPoint), `software`
(Office, Python, Power BI, Minitab…), `notes` (ce qui n'a pas pu être lu).

## Étape 4 : analyse approfondie par une équipe d'agents (si l'export existe)

Le résumé suffit pour la plupart des réglages. Si l'export compte plus de 30 conversations,
lance **en parallèle** deux sous-agents (outil Agent, `subagent_type: general-purpose`,
`model: opus`) pour garder ta conversation légère. Chacun rend 40 lignes au plus, sans nom de
client, sans chiffre de client, sans citation de plus de 15 mots.

1. **Tâches et préférences**, brief : « Extrais `conversations.json` de `<ZIP>` dans un dossier
   temporaire et analyse-le en Python (jamais avec Read : le fichier est énorme). Rends : les 5 à
   10 types de tâches récurrentes (fréquence, exemple de demande reformulé, livrable attendu) ;
   les consignes de forme qu'il répète à Claude (longueur, ton, structure, format) ; les
   corrections qu'il fait souvent ; son vocabulaire métier (20 termes). Supprime le dossier
   temporaire à la fin. »
2. **Projets**, brief : « Lis `projects.json` de `<ZIP>` : pour chaque projet, le rôle de ses
   instructions en une ligne, et ce qui mérite de devenir une règle générale, un skill ou un
   agent. »

## Étape 5 : plugins en attente

Si `STATE/pending-plugins.txt` existe (lignes `marketplace <owner/repo>` et
`plugin <nom@marketplace>` laissées par l'installation) : exécute dans l'ordre
`claude plugin marketplace add <owner/repo>` puis `claude plugin install <nom@marketplace> --yes`,
retire chaque ligne réussie, supprime le fichier s'il est vide, et dis-lui de taper
`/reload-plugins` à la fin de la session.

## Étape 6 : entretien court (deux appels AskUserQuestion au plus)

Pré-remplis les choix avec le scan et l'étape 4 ; « Autre » laisse toujours une réponse libre.

- Appel 1 : **missions types** (choix multiples, tirés des thèmes) ; **livrables principaux**
  (restitution PowerPoint, analyses Excel, comptes rendus, fiches de coaching…) ; **charte
  PowerPoint** (les 2 ou 3 modèles de `folders.templates`, ou « pas de charte ») ; **ce qui
  l'agace dans Claude Desktop** (choix multiples).
- Appel 2 : **outils** qu'il utilise (d'après `software`) ; **forme des réponses** (courtes et
  directes, détaillées, selon la tâche) ; **secteurs** de ses clients ; **dossier** où il range
  ses missions et ses notes de coaching.

Si une charte est choisie, lance un sous-agent (`model: sonnet`) qui rend en 10 lignes ses
dispositions (`py "$HOME/.claude/skills/restitution-pptx/scripts/generer_pptx.py" --dispositions "<charte>"`)
et ses polices et couleurs de thème (python-pptx).

## Étape 7 : profil `~/.claude/CLAUDE.md`

Le fichier vient du gabarit du kit. Garde tel quel tout ce qui précède le marqueur
`<!-- ANALYSE` ; remplace ce qui le suit (ou ce qui est entre les deux marqueurs `ANALYSE` s'il
y en a deux) par des sections courtes, **fichier entier sous 80 lignes** :

- `## Profil` : métier, secteurs, type de missions (3 lignes) ;
- `## Livrables` : formats attendus, longueur, ton ; la ligne exacte
  `Charte PowerPoint : <chemin complet>` (le skill `restitution-pptx` la lit) ;
- `## Vocabulaire` : 10 à 20 termes métier qu'il emploie, avec leur sens s'il est particulier ;
- `## Préférences` : les consignes répétées (étape 4 et entretien), à l'impératif ;
- `## Outils` : logiciels utiles présents (Python via `py`, Power BI, Minitab…), dossier des
  missions, où ranger les fichiers produits.

Montre le changement en 10 lignes, puis écris. Les skills du kit sont écrasés à chaque mise à
jour : toute personnalisation durable (charte, vocabulaire, consignes) va dans ce `CLAUDE.md`
ou dans un skill à **nom différent**.

## Étape 8 : agents sur mesure

Lis `KIT/analyse/agent-guide.md`. À partir des tâches récurrentes (étapes 4 et 6), choisis 2 à 5
agents **qui n'existent pas déjà** (`analyste` et `challenger` sont fournis). Pour chacun : nom,
rôle en une phrase, `model`, `effort`, `tools` (liste blanche minimale, pas de MCP). Propose-les
par AskUserQuestion (choix multiples : un choix par agent, la description donne modèle, effort
et outils). Écris ceux retenus dans `~/.claude/agents/<nom>.md` avec le gabarit du guide, puis
présente-les :

| Agent | Pour quoi | Modèle | Effort | Outils | Comment le lancer |

(« Comment le lancer » : une phrase type, par exemple « Utilise l'agent compte-rendu sur
notes.docx ».) Pour une simple méthode, un skill vaut mieux qu'un agent : crée alors
`~/.claude/skills/<nom>/SKILL.md`, toujours selon le guide.

## Étape 9 : serveurs MCP de Claude Desktop

Classe chaque serveur de `desktop.mcp_servers` :

- **inutile ici** : accès aux fichiers, lecture Excel ou PDF, recherche web, mémoire : Claude
  Code le fait déjà sans rien charger ;
- **utile pour une mission** : un outil métier (CRM, base de connaissances, gestion de projet…).

Pour les seuls « utiles », propose (AskUserQuestion, choix multiples, « aucun » possible) de les
ajouter **en portée projet** dans le dossier de la mission concernée, jamais en portée
utilisateur : `claude mcp add --scope project <nom> -- <commande> <arguments>`. Un secret ne
passe jamais par toi : écris `${NOM_VARIABLE}` dans `.mcp.json` et explique-lui comment définir
la variable lui-même (`setx NOM_VARIABLE "valeur"` dans un terminal, puis rouvrir le terminal).

## Étape 10 : mesure après

Relance `mesurer_demarrage.py` (étape 2) et annonce en une ligne : démarrage estimé avant,
après (l'écart vient du profil et des agents), comparé aux ~80 000 jetons de Claude Desktop.
Précise que `/context` dans une nouvelle session donnera le chiffre exact (le nouveau
`CLAUDE.md` ne se charge qu'au prochain démarrage).

## Étape 11 : clore

1. Écris la date du jour (`AAAA-MM-JJ`) dans `STATE/last-retro.txt`.
2. Termine par ce mini-guide (5 lignes, exemples adaptés à ses missions) :

```
Démarre dans un dossier de mission : Claude lit, calcule et produit tes fichiers sur place.
Analyse : « analyse ventes.xlsx, Pareto des retards » (l'agent analyste fait le gros calcul).
Restitution : « fais la restitution PowerPoint de cette analyse » (storyline validée d'abord).
Coaching : « prépare ma séance avec A.B. » ; relecture critique : /challenger <fichier>.
Chaque semaine : /ameliorer (Claude apprend de tes corrections) ; /audit-tokens si ça ralentit.
```

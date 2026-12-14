# Kit Claude Code pour Windows

Claude Code dans un terminal confortable, prêt pour l'analyse de données, les restitutions PowerPoint
et le coaching. Démarrage léger : les outils se chargent à la demande, pas dès la première question.

## Installer

Ouvre **PowerShell** (menu Démarrer, tape « PowerShell ») et colle cette ligne :

```powershell
irm https://raw.githubusercontent.com/TristanMaurier98/claude-windows-kit/main/install.ps1 | iex
```

Pas besoin d'être administrateur. Si Windows demande une confirmation pour un outil, accepte.
La commande est relançable : si une étape échoue, relance-la, ce qui est déjà fait est sauté.

À la fin, WezTerm s'ouvre dans ton dossier `Claude` et lance Claude. Connecte-toi avec ton compte
Claude (abonnement Max) dans le navigateur : Claude démarre alors l'analyse de ton usage et
t'explique la suite.

## Ce qui est installé

| Élément | Où | Rôle |
|---|---|---|
| Claude Code | `%USERPROFILE%\.local\bin\claude.exe` | L'assistant, installeur officiel, mises à jour automatiques |
| Git for Windows | winget | Nécessaire à certains outils de Claude |
| WezTerm | winget | Le terminal (onglets, volets, sessions qui survivent) |
| Python 3 | winget | Analyse Excel/CSV, génération PowerPoint |
| Le kit | `%USERPROFILE%\.claude-kit` | Scripts, réglages, skills, agents |
| Réglages | `%USERPROFILE%\.claude\settings.json` | Fusionnés avec les tiens (sauvegarde `settings.json.bak-<date>`) |
| Skills et agents | `%USERPROFILE%\.claude\skills`, `agents` | `/analyse-donnees`, `/restitution-pptx`, `/preparer-coaching`, `/challenger`, `/ameliorer`… |
| Dossier de travail | `%USERPROFILE%\Claude` | Chaque session démarre ici ; un sous-dossier par mission |
| Raccourci | Bureau, « Claude » | Ouvre WezTerm |

## WezTerm : les raccourcis

| Touches | Effet |
|---|---|
| `Ctrl+Maj+T` | Nouvel onglet avec Claude |
| `Ctrl+Maj+M` | Menu : Claude, reprendre la dernière session, PowerShell, mettre à jour le kit, améliorer mon setup |
| `Ctrl+Maj+D` | Couper l'écran : nouveau volet à droite |
| `Ctrl+Maj+S` | Couper l'écran : nouveau volet en dessous |
| `Ctrl+Maj+flèches` | Passer d'un volet à l'autre |
| `Ctrl+Maj+Z` | Agrandir le volet courant, puis revenir |
| `Ctrl+Maj+W` | Fermer le volet courant |
| `Ctrl+Tab` | Onglet suivant |
| `Ctrl+C` | Copie s'il y a une sélection, sinon interrompt Claude |
| `Ctrl+V` ou clic droit | Coller |

**Fermer la fenêtre n'arrête pas Claude.** Les onglets tournent en arrière-plan : rouvre WezTerm (le
raccourci « Claude ») et tu les retrouves. Ils s'arrêtent au redémarrage du PC ; « Claude : reprendre
la dernière session » dans le menu reprend alors la conversation.

**Quand Claude attend ta réponse**, l'onglet se marque d'un point rouge et une notification Windows
s'affiche si tu es dans une autre fenêtre.

Si les sessions en arrière-plan posent problème, crée un fichier vide nommé `wezterm-sans-mux` dans
`%USERPROFILE%\.claude-kit\state\` puis rouvre WezTerm : fermer la fenêtre arrêtera alors Claude.
Tes réglages WezTerm personnels vont dans `%USERPROFILE%\.claude-kit\state\wezterm-perso.lua` (gardé par
les mises à jour).

## Status line

La ligne du bas de Claude Code résume la session :

```text
Opus 5.5 · moyen │ Mission-Equipe │ ctx ▰▰▰▱▱▱▱▱ 38% 76k │ cache ▰▰▰▰▰▱ 41 min │ 5h 24% ↻20:07 · 7j 41% ↻ven 06:03 │ ≈1,23 $
```

| Segment | Ce qu'il dit |
|---|---|
| `Opus 5.5 · moyen` | Le modèle et son niveau d'effort (bas, moyen, haut, très haut, max). |
| `Mission-Equipe` | Le dossier où tourne la session. |
| `ctx ▰▰▰▱ 38% 76k` | Le remplissage du contexte, rapporté au seuil de compactage automatique : à 100 %, Claude résume la conversation. Vert, puis jaune dès 60 %, rouge dès 85 % : c'est le moment de faire `/compact` avec une consigne, ou `/clear` si la mission est finie. |
| `cache ▰▰▰▰▱ 41 min` | Le temps qui reste avant que le cache de la conversation expire (1 h sur l'abonnement). Tant qu'il tient, chaque message relit l'historique à prix réduit. |
| `cache expiré · relecture 76k` | Le cache est froid : le prochain message relira tout le contexte (76k tokens ici) au plein tarif. Après une longue pause, mieux vaut `/clear` qu'une reprise d'une très longue conversation. |
| `5h 24% ↻20:07` | La part utilisée de la limite sur 5 heures, et l'heure locale où elle repart à zéro. |
| `7j 41% ↻ven 06:03` | Pareil pour la limite hebdomadaire. |
| `≈1,23 $` | Le coût de la session au prix public. Sur l'abonnement Max, c'est un repère, pas une facture. |

Quand la fenêtre est étroite, la ligne retire dans l'ordre le coût, le dossier, les heures de
réinitialisation, les limites, puis le cache.

Si les barres s'affichent mal (carrés vides, points d'interrogation), la police ne contient pas ces
caractères : ajoute `CLAUDE_KIT_ASCII=1` dans le bloc `env` de `%USERPROFILE%\.claude\settings.json`,
la ligne passe en `#`, `-` et `|`.

Le script est `%USERPROFILE%\.claude-kit\statusline\statusline.ps1`. Pour le tester à la main :

```powershell
'{"model":{"display_name":"Opus"},"context_window":{"used_percentage":42,"total_input_tokens":84000}}' |
  powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude-kit\statusline\statusline.ps1"
```

## Récupérer ton historique claude.ai

L'analyse s'appuie sur tes conversations passées. Pour les exporter :

1. Sur [claude.ai](https://claude.ai), clique sur tes initiales en bas à gauche, puis **Paramètres**.
2. Onglet **Confidentialité**, bouton **Exporter les données**.
3. Tu reçois un e-mail avec un lien de téléchargement (de quelques minutes à quelques heures).
4. Télécharge le ZIP et dépose-le dans ton dossier `Claude`, puis dis-le à Claude.

## Mettre à jour

Dans WezTerm : `Ctrl+Maj+M`, puis « Mettre à jour le kit ». Ou dans PowerShell :

```powershell
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude-kit\update.ps1"
```

Ajoute `-Outils` à la fin pour mettre aussi à jour Git, WezTerm, Python et Claude Code. Tes propres
skills, ton `CLAUDE.md` et ton dossier `Claude` ne sont jamais touchés.

## Désinstaller

```powershell
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude-kit\uninstall.ps1"
```

Retire le kit, sa configuration WezTerm, ses skills et agents, et ce qu'il a ajouté dans
`settings.json` en y rétablissant tes valeurs d'avant le kit (modèle, status line…) ; tes propres
permissions et hooks restent (ou restaure ta sauvegarde d'avant le kit, au choix). Ton dossier `Claude`, ton `CLAUDE.md` et tes
propres skills restent. Les outils restent aussi ; le script affiche les commandes pour les retirer.

## Le cycle d'amélioration : `/ameliorer`

Le kit s'adapte à ta façon de travailler. Une fois par semaine environ (Claude te le rappelle en début
de session au-delà de 7 jours), tape `/ameliorer` dans Claude, ou choisis « Améliorer mon setup » dans
le menu `Ctrl+Maj+M`. Claude relit tes dernières sessions, repère ce qui t'a fait perdre du temps ou
ce que tu refais souvent, et te propose des changements : un nouveau skill, un agent, une consigne
dans `CLAUDE.md`. Rien n'est modifié sans ton accord.

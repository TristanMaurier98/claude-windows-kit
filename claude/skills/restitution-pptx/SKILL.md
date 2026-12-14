---
name: restitution-pptx
description: À utiliser pour toute création de présentation PowerPoint (restitution, deck, support de comité), de préférence au skill pptx générique, réservé à lire ou retoucher un fichier existant. Storyline pyramide/SCQA, un message par slide, titres-messages, générée en python-pptx dans la charte de l'utilisateur, puis vérifiée par rendu en images.
argument-hint: "[sujet ou dossier d'analyse]"
---

# Restitution PowerPoint

Charte (`<CHARTE>`) : le chemin donné par la ligne « Charte PowerPoint » de `~/.claude/CLAUDE.md`.
S'il n'y en a pas, demande le modèle à utiliser (AskUserQuestion) et propose d'ajouter cette ligne.
Scripts : `${CLAUDE_SKILL_DIR}/scripts/` (`generer_pptx.py`, `verifier_pptx.py`, `rendre_images.ps1`).

## 1. Storyline d'abord (pas de slide avant validation)

- Public, décision attendue, durée. Si inconnus : AskUserQuestion.
- **SCQA** pour l'introduction : Situation (ce que le public sait), Complication (ce qui change
  ou coince), Question (qui en découle), Answer (la réponse, dès le début).
- **Pyramide** : la réponse en haut, 3 à 5 arguments MECE dessous, chacun prouvé par des faits.
- Écris les **titres-messages** seuls, à la suite : lus d'affilée, ils doivent raconter toute
  l'histoire. Un titre = une phrase complète, chiffrée si possible, ≤ 15 mots
  (« Trois causes font 78 % des arrêts », pas « Analyse des arrêts »).
- Présente cette liste de titres et fais-la valider avant de produire.

## 2. Une slide = un message

- Le corps prouve le titre et rien d'autre : un graphique ou un tableau, ou 3 à 5 puces.
- Graphiques : générés en PNG (matplotlib, skill `analyse-donnees`), source en bas de slide.
- Recommandations : action, pilote, échéance, gain attendu.
- Détails, données, méthode : en annexe.

## 3. Générer

1. Écris `storyline.json` dans le dossier de la mission (format en tête de `generer_pptx.py` :
   types `section`, `message`, `image`, `tableau`, `deux_colonnes`, champ `notes` pour l'oral).
2. Si la charte est connue, liste ses dispositions une fois :
   `py "${CLAUDE_SKILL_DIR}/scripts/generer_pptx.py" --dispositions "<CHARTE>"`
   et force une disposition par son nom (`"disposition": "Titre et contenu"`) si besoin.
3. Génère :
   `py "${CLAUDE_SKILL_DIR}/scripts/generer_pptx.py" storyline.json restitution.pptx --charte "<CHARTE>"`
   Sans charte : omets `--charte` (thème blanc) et dis-le.
4. Ne retouche jamais le fichier d'origine d'une charte ; ne réutilise pas un ancien deck client
   comme modèle sans accord (risque de données d'un autre client).

## 4. Vérifier

1. `py "${CLAUDE_SKILL_DIR}/scripts/verifier_pptx.py" restitution.pptx` : titres-sujets,
   densité, débordements, espaces vides. Corrige puis relance.
2. Rendu visuel : `powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_SKILL_DIR}/scripts/rendre_images.ps1" -Pptx restitution.pptx`
   (PowerPoint en arrière-plan, sinon PDF par LibreOffice). Regarde chaque PNG avec `Read` :
   texte coupé, chevauchements, graphique illisible, logo masqué.
3. Pour un livrable important, propose `/challenger restitution.pptx` avant l'envoi.

Si le skill `pptx` d'Anthropic est installé (plugin `document-skills`), il peut servir pour
lire ou modifier finement un deck existant ; ce skill-ci garde la storyline et la charte.

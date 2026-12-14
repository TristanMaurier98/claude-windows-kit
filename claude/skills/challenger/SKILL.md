---
name: challenger
description: Fait démolir un livrable (pptx, docx, xlsx, analyse, recommandation) par l'agent contradicteur indépendant, puis trie ses constats en à corriger, à arbitrer, à ignorer.
argument-hint: "[fichier du livrable] [public ou contexte]"
disable-model-invocation: true
---

# Challenger un livrable

Livrable et contexte : $ARGUMENTS

1. **Cadrer** : s'il manque le fichier, le public ou la décision attendue, demande-les
   (AskUserQuestion) : un contradicteur sans contexte critique dans le vide.
2. **Rendre lisible** : un pptx/docx/xlsx n'est pas lisible tel quel par l'agent. Lance
   `py "${CLAUDE_SKILL_DIR}/scripts/extraire_texte.py" "<fichier>"` : il écrit
   `<fichier>.relecture.md` à côté. Pour un pptx, s'il y a des graphiques importants, rends
   aussi les slides en images (skill `restitution-pptx`, étape « Vérifier ») et passe le
   dossier des PNG à l'agent.
3. **Lancer l'agent `challenger`** avec : le chemin du `.relecture.md` (et des PNG), le
   public, la décision attendue, et ce que l'utilisateur veut prouver. Ne lui donne pas ton
   avis sur le livrable : il doit juger sur pièces.
4. **Trier** ses constats avec l'utilisateur, sans les adoucir :
   - **À corriger** : bloquants et majeurs indiscutables ;
   - **À arbitrer** : ceux qui dépendent d'un choix (AskUserQuestion, plusieurs choix possibles) ;
   - **À ignorer** : hors sujet ou déjà traités, avec la raison en une ligne.
5. Propose de corriger les points retenus. Une fois corrigé, un second passage n'est utile que
   si un bloquant a été traité.
6. Supprime le fichier `.relecture.md` à la fin, sauf si l'utilisateur veut le garder.

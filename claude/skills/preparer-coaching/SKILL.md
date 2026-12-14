---
name: preparer-coaching
description: Prépare ou débriefe une séance de coaching individuel - modèle GROW, questions puissantes, suivi des engagements, fiche de séance.
argument-hint: "[personne ou dossier de coaching] [préparer|débriefer]"
---

# Préparer une séance de coaching

Fiche type : `${CLAUDE_SKILL_DIR}/fiche-seance.md`. Banque de questions : `${CLAUDE_SKILL_DIR}/questions.md`
(à lire seulement si besoin).

## Confidentialité

Une fiche de coaching est personnelle. Elle reste dans le dossier du coaché
(`Coaching\<initiales>\`), désigné par ses **initiales**, jamais dans un livrable client. Ne
recopie pas de propos mot pour mot sauf demande.

## Préparer

1. Lis la fiche de la séance précédente si elle existe (dossier du coaché, la plus récente).
2. Fais le point des **engagements** pris : tenus, partiellement, non tenus ; ce qu'on en apprend.
3. Propose un fil **GROW** pour la séance, adapté au contexte :
   - **Goal** : l'objectif de la séance (et son lien avec l'objectif du coaching) ;
   - **Reality** : faits, ressentis, ce qui a été essayé, ce qui bloque ;
   - **Options** : élargir avant de choisir, sans donner la solution ;
   - **Will** : quoi, quand, comment saura-t-on que c'est fait, quel soutien.
4. Choisis 6 à 10 **questions puissantes** : ouvertes, courtes, sans solution cachée, une idée
   à la fois. Évite « pourquoi » qui met sur la défensive (préférer « qu'est-ce qui… »).
5. Note les points de vigilance : posture (coach ≠ consultant expert : ne pas prescrire),
   sujets sensibles, hypothèses à vérifier plutôt qu'à affirmer.
6. Écris la fiche de préparation à partir de `fiche-seance.md` (parties « Avant »).

## Débriefer

1. À partir des notes brutes de l'utilisateur, complète les parties « Pendant » et « Après »
   de la fiche : faits marquants, prises de conscience du coaché, engagements (SMART).
2. Auto-évaluation du coach : écoute, part de parole, questions fermées, conseils donnés.
3. Propose un message de suivi court au coaché (engagements et date de la prochaine séance),
   à valider avant tout envoi.

# Plan de tests — version 0.7.1

Release GitHub `v0.7.1` (*pre-release*, 6 fichiers). Ticket #19 (« Lus récemment ») et sites par
API (clé ou jeton). Mise à jour depuis l'application si « Recevoir aussi les versions de test »
est activé.

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.7.1/`.

## L. Lus récemment (#19)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| L1 | Bibliothèque → bouton horloge, juste après la mise à jour | Écran « Lus récemment », vide avec un message clair | |
| L2 | Lire un chapitre téléchargé, revenir, rouvrir « Lus récemment » | Le titre en tête, avec le chapitre et « à l'instant » | |
| L3 | Ouvrir un chapitre sur le site (fiche → ouvrir sur le site) | Le titre apparaît en tête | |
| L4 | Lire dans le navigateur intégré | Le titre apparaît, avec le chapitre lu | |
| L5 | Lire deux chapitres du même titre | Une seule ligne pour ce titre, avec le dernier chapitre ouvert | |
| L6 | Toucher une ligne | La fiche du titre s'ouvre | |
| L7 | Bouton lecture d'une ligne (chapitre téléchargé) | Le lecteur rouvre ce chapitre | |
| L8 | Menu → « Effacer l'historique » | Confirmation, puis liste vide | |
| L9 | Android, 700 titres | L'écran s'ouvre vite | |

## A. Sites par API

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| A1 | Ajout d'un site → « Ajouter un site par API (clé ou jeton) » | Champs « Nom de l'en-tête » et « Valeur », valeur masquée avec un bouton œil | |
| A2 | Nom d'en-tête « User-Agent » ou valeur vide | Message d'erreur clair, rien n'est ajouté | |
| A3 | Ajouter un site avec une clé valide (si vous en avez une) | Le site est ajouté et fonctionne | |
| A4 | Onglet Sources : ligne du site | « Identifiants d'API : nom = abc…xyz » (jamais la clé entière) | |
| A5 | Bouton clé → modifier, valeur laissée vide | L'ancienne valeur est gardée | |
| A6 | Bouton clé → « Effacer les identifiants » | Confirmation, puis plus d'identifiants | |
| A7 | Journal de l'application après utilisation du site | La clé n'apparaît nulle part | |

## E. Export et import

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| E1 | Paramètres → Export | Case « Inclure les identifiants d'API » décochée | |
| E2 | Cocher la case | Avertissement rouge « … en clair : ne le partagez pas » | |
| E3 | Exporter avec la case cochée | Rappel de l'avertissement à la fin | |
| E4 | Importer ce fichier sur un autre appareil | Les identifiants sont restaurés (mentionnés dans le résumé) | |
| E5 | Importer un ancien fichier d'export | Import normal, sans erreur | |

## Questions pour vous

- Toucher une ligne de « Lus récemment » ouvre la fiche, et seul le bouton lecture reprend un
  chapitre téléchargé. Cela vous va-t-il ?
- Un chapitre non téléchargé ouvert dans le lecteur n'entre dans l'historique que lorsqu'il est
  lu (sur le site, dans le navigateur ou après téléchargement). D'accord ?
- À l'import, les identifiants déjà présents sur l'appareil ne sont jamais remplacés. D'accord ?
- L'historique « Lus récemment » doit-il être inclus dans l'export ?

## Remarques libres


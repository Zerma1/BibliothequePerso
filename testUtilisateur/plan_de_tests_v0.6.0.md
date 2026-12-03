# Plan de tests — version 0.6.0

Release GitHub `v0.6.0` (*pre-release*, 6 fichiers). Tickets #9 (ajout par l'adresse d'un
chapitre) et #10 (site ajouté automatiquement). Mise à jour possible depuis l'application si
« Recevoir aussi les versions de test » est activé.

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.6.0/`.

## M. Mise à jour

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| M1 | Windows et Android en 0.5.6 (ou 0.5.5), réglage activé | Bandeau « Version de test 0.6.0 disponible » ; la mise à jour s'installe, données gardées | |
| M2 | Après la mise à jour | « Voir les nouveautés » montre les notes de la 0.6.0 | |

## C. Ajout par l'adresse d'un chapitre (ticket #9)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| C1 | Ajouter un titre : sous le champ d'adresse | Phrase d'aide « La page du titre ou celle d'un de ses chapitres… » (2 à 3 lignes sur téléphone) | |
| C2 | Coller l'adresse d'un chapitre MangaDex | Le titre est ajouté ; fenêtre « Ajout terminé » avec l'adresse du titre retrouvée | |
| C3 | Même chose sur un site déjà configuré (Madara ou MangaThemesia) | Idem C2 | |
| C4 | Coller l'adresse d'un chapitre d'un titre déjà dans la bibliothèque | Message « déjà présent », aucun doublon | |
| C5 | Coller l'adresse de la page du titre (comme avant) | Ajout normal, pas de fenêtre « Ajout terminé » | |
| C6 | Coller une adresse où le titre ne peut pas être retrouvé sûrement | Message demandant de coller l'adresse de la page du titre ; rien n'est ajouté | |

## S. Site ajouté automatiquement (ticket #10)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| S1 | Coller l'adresse d'un titre d'un site absent de « Sources » | Le titre est ajouté ; « Ajout terminé » : « Le site … a été ajouté automatiquement (type …) » | |
| S2 | Ouvrir « Sources » | Le nouveau site y figure, avec son type | |
| S3 | Même chose avec l'adresse d'un **chapitre** d'un site absent | Titre retrouvé et site ajouté, les deux précisions dans la fenêtre | |
| S4 | Site qui ne peut pas être lu (protection anti-robot, site en panne) | Message d'erreur ; proposition d'ajout comme simple lien ; aucun site ajouté dans « Sources » | |
| S5 | Fermer la fenêtre « Ajout terminé » | Elle reste ouverte jusqu'au clic sur « Fermer » | |

## Remarques libres


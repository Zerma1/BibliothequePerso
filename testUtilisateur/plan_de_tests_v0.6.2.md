# Plan de tests — version 0.6.2

Release GitHub `v0.6.2` (*pre-release*, 6 fichiers). Tickets #20 (« Terminés »), #21 (grandes
bibliothèques), #22 (dossier des chapitres sous Android, limite de taille) et vos décisions du
2026-12-06. Les tests de la 0.6.1 (lecture plein écran) restent à faire s'ils ne sont pas faits.

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.6.2/`.

## T. Liste « Terminés » (#20)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| T1 | Ranger dans « Terminés » un titre qui a des chapitres téléchargés | Message « Titre terminé : ses chapitres téléchargés seront supprimés dans … » avec **votre** délai réglé | ok|
| T2 | Après le délai | Les chapitres de ce titre ne sont plus téléchargés (sauf « Garder ») | ok|
| T3 | Titre Favori ou Suivi **et** Terminés | Aucun nouveau chapitre téléchargé ; les nouveaux chapitres sont encore annoncés | ok|
| T4 | Retirer le titre de « Terminés » | Les règles normales reprennent, sans rafale de téléchargements | ok|
| T5 | Avec « Archive complète » activée | Pas de message, rien n'est supprimé | ok|

## R. Recherche des nouveaux chapitres

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| R1 | Paramètres, section des recherches | Phrase « La recherche automatique ne concerne que les titres Favoris et Suivis… » | ok|
| R2 | Titre sans liste (ni Favori ni Suivi) : rechercher les mises à jour | Ce titre n'est pas vérifié ; le bouton d'actualisation de sa fiche marche | ok|

## G. Grandes bibliothèques (#21, Android avec vos 700 titres)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| G1 | Ouvrir l'application, faire défiler vite la bibliothèque | Pas de blocage ni de plantage ; les couvertures arrivent à l'arrêt du défilement | ok|
| G2 | Onglet Téléchargements | S'ouvre vite ; en cours / en attente / en échec en haut, terminés en bas ; noms affichés par lots (« Chargement… » un instant) | ok|
| G3 | Onglet Mises à jour | S'ouvre vite | ok|
| G4 | Fiche d'un titre pendant un téléchargement | Pas de ralentissement | ok|
| G5 | Combien de lignes « Terminé » compte votre onglet Téléchargements ? | (à noter) | |

## D. Dossier des chapitres et limite de taille (#22)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| D1 | Android : Paramètres → dossier des chapitres | Liste « Emplacements possibles » (mémoire de l'application, stockage du téléphone, carte SD si présente) avec l'avertissement « effacés à la désinstallation » | ok|
| D2 | Choisir un autre emplacement de la liste | Confirmation, déplacement des chapitres, plus d'erreur de droits | |
| D3 | « Parcourir… » vers Documents ou Téléchargements | Message clair expliquant pourquoi c'est refusé et quoi choisir | |
| D4 | Windows : « Parcourir… » | Le dossier choisi remplit le champ ; « Changer » le déplace | ok|
| D5 | Paramètres → Téléchargements : activer « Limiter la taille… », saisir une taille, « Appliquer » | Jauge « X Go sur Y Go » | ok|
| D6 | Limite atteinte, nouveau chapitre d'un Favori | Les plus anciens chapitres des titres seulement Suivis sont supprimés ; celui du Favori se télécharge | ok|
| D7 | Limite atteinte, nouveau chapitre d'un titre seulement Suivi | Non téléchargé, message « sera téléchargé quand de la place se libérera » | ok|
| D8 | Désactiver la limite | Tout redevient comme avant | ok|

## Questions pour vous

- Retirer automatiquement de la liste les téléchargements terminés (le chapitre reste
  téléchargé) ?
- Ajouter l'autorisation Android « Accès à tous les fichiers » pour pouvoir choisir n'importe
  quel dossier (Documents, carte SD entière) ?
- Limite de taille : un titre seulement Suivi attend la place sans rien supprimer ; les
  chapitres enregistrés depuis le navigateur ne comptent pas dans la limite. Cela vous va-t-il ?

## Remarques libres


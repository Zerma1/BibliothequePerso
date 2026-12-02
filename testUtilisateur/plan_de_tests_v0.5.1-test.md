# Plan de tests — version 0.5.1-test (Windows, Android, Linux)

Fichiers sur la page des releases GitHub (étiquette `v0.5.1-test`, *pre-release*) :
- Windows : `bibliotheque_perso-0.5.1-test-installation.exe` (choix « Mettre à jour » par-dessus
  la 0.4.1). La base passe en version 16 : ne revenez pas ensuite à la 0.4.1.
- Android : `bibliotheque_perso-0.5.1-test-android.apk` (première installation sur le téléphone).
- Linux : `bibliotheque_perso-0.5.1-test-linux.tar.gz` (décompresser, lancer
  `bibliotheque_perso-0.5.1-test/bibliotheque_perso`).

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures ou journaux exportés dans `testUtilisateur/retour/v0.5.1-test/`.

## P. Progression de lecture à l'export et à l'import (ticket #2) — Windows

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| P1 | Paramètres → Sauvegarde et export | Case « Inclure la progression de lecture » cochée, avec une phrase d'aide | ok|
| P2 | Exporter avec la case cochée, ouvrir le fichier `.md` exporté | Chaque titre lu indique son dernier chapitre lu | ok|
| P3 | Décocher la case, exporter à nouveau, ouvrir le `.md` | Plus aucune ligne « dernier chapitre lu » | ok|
| P4 | « Importer un export » | Case « Reprendre la progression de lecture » cochée dans la fenêtre d'import | ok|
| P5 | Sur un titre, marquer non lus quelques chapitres déjà lus, puis importer l'export de P2 | Les chapitres redeviennent lus jusqu'au dernier lu du fichier ; le bilan l'indique | ok|
| P6 | Sur un titre, lire un chapitre plus loin que dans l'export, puis importer l'export de P2 | Rien ne recule : vos chapitres lus restent lus, aucun n'est marqué non lu | ok|
| P7 | Importer l'export de P2 avec la case « Reprendre » décochée | Aucun chapitre n'est marqué lu | ok|

## A. Android (première installation)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| A1 | Installer l'APK (autoriser l'installation depuis cette source si Android le demande) | L'application s'installe et s'ouvre sur une bibliothèque vide | ok|
| A2 | Copier sur le téléphone l'export JSON de P2, puis « Importer un export » → « Parcourir… » | Sites et titres importés ; le bilan dit que la progression sera appliquée à l'arrivée des chapitres | ok|
| A3 | Ouvrir un titre importé, laisser les chapitres se charger (ou « Rechercher les nouveaux chapitres ») | Les chapitres sont marqués lus jusqu'au dernier chapitre lu sur le PC | ok|
| A4 | Lire un chapitre (téléchargé ou en ligne) | La lecture fonctionne, l'écran s'adapte au téléphone | ok|
| A5 | Paramètres → À propos → « Notes de mise à jour » | Les versions s'affichent, la 0.5.1 en haut avec la pastille « Installée » | ok|
| A6 | Faire tourner le téléphone, naviguer entre les onglets | Pas de plantage ni de texte coupé | ok|

## L. Linux

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| L1 | Décompresser et lancer l'application | La fenêtre s'ouvre sur une bibliothèque vide | |
| L2 | Ajouter un site, puis un titre | Le titre et ses chapitres apparaissent | |
| L3 | Télécharger et lire un chapitre | Le chapitre se télécharge et s'affiche | |
| L4 | Importer l'export de P2 | Comme A2 et A3 | |
| L5 | Ouvrir un chapitre « en ligne » | Le lien s'ouvre dans le navigateur du système (pas de navigateur intégré sous Linux) | |

## T. Tickets classés automatiquement

Les modèles de ticket ne sont lus par GitHub que sur la branche `main` : ces tests ne pourront
être faits qu'**après la publication de la 0.5.1 sur `main`**. Gardez-les pour ce moment.

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| T1 | Nouveau ticket de type Suggestion → « Continuer sur GitHub » | La page GitHub s'ouvre pré-remplie, avec l'étiquette `enhancement` (et le type Feature si GitHub le propose) | ok|
| T2 | Même chose avec un Bug | Étiquette `bug` (et type Bug) | ok|
| T3 | Publier le ticket, revenir dans « Mes tickets », « Actualiser » | Le ticket est retrouvé (« Ouvert », avec son numéro) : la ligne « Repère : BP-… » est bien restée dans le texte | ok|
| T4 | (si possible) Même essai depuis un autre compte GitHub, sans droits sur le dépôt | L'étiquette est quand même appliquée | |

## N. Notes de mise à jour et nouveautés — Windows

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| N1 | Paramètres → À propos → « Notes de mise à jour » | Écran des versions, 0.5.1 en haut avec la pastille « Installée » | ok|
| N2 | Accueil après la mise à jour 0.4.1 → 0.5.1-test | **Pas de bandeau « Nouveautés »** : la 0.4.1 ne mémorisait pas la version vue, la 0.5.1 se comporte comme une première installation. Le bandeau apparaîtra à la prochaine mise à jour | ok|
| N3 | Ouvrir un écran depuis l'accueil (un titre, les paramètres…) puis revenir | Aucun message d'erreur, les onglets gardent leur état (recherche, défilement) | ok|

## Questions pour vous

- Le bandeau « Nouveautés » discret (plutôt qu'une fenêtre) vous convient-il ? Vous le verrez à
  la prochaine mise à jour.
- Démarrage avec Windows dans les icônes masquées : la version peut être marquée « vue » sans que
  vous ayez vu le bandeau (la fenêtre est cachée). Faut-il attendre que la fenêtre soit ouverte ?

## Remarques libres


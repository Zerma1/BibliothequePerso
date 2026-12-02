# Plan de tests — version 0.5.2-test (Windows, Android, Linux)

Fichiers sur la page des releases GitHub (étiquette `v0.5.2-test`, *pre-release*) :
- Windows : `bibliotheque_perso-0.5.2-test-installation.exe` (choix « Mettre à jour »).
- Android : `bibliotheque_perso-0.5.2-test-android.apk` (installer **par-dessus** la version
  actuelle, sans désinstaller : vos titres sont gardés).
- Linux : `bibliotheque_perso-0.5.2-test-linux.tar.gz`.

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.5.2-test/`.

## I. Icône Android (ticket #11)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| I1 | Installer l'APK, regarder l'icône sur l'écran d'accueil et dans la liste des applications | Le logo de l'application (livre ouvert, bulle, marque-page orange sur fond indigo), pas l'icône Flutter. Si l'ancienne icône reste, redémarrer le téléphone (cache du lanceur) | |
| I2 | Changer la forme des icônes du lanceur si le téléphone le permet (rond, carré…) | Le logo reste entier et centré | |
| I3 | (Android 13+) Activer les icônes à thème (Fond d'écran et style → Icônes à thème) | Le logo apparaît en version unie, lisible | |

## K. Tickets créés depuis Android (tickets #12 et #13)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| K1 | Android : Paramètres → Aide et retours → nouveau ticket Bug, remplir, « Continuer sur GitHub » | Une fenêtre « Texte du ticket copié » explique quoi faire, avec « Annuler » et « Continuer sur GitHub » | |
| K2 | « Annuler » dans cette fenêtre | GitHub ne s'ouvre pas ; le ticket reste « en attente » dans Mes tickets | |
| K3 | Refaire K1 puis « Continuer sur GitHub » ; si la description est le modèle vide, la remplacer par le texte copié (appui long → Coller) et publier | Le ticket publié contient votre description, la version, le système et la ligne « Repère : BP-… » ; étiquette `bug` | |
| K4 | Revenir dans « Mes tickets », « Actualiser » | Le ticket de K3 est retrouvé (« Ouvert », avec son numéro) | |
| K5 | Windows : créer un ticket Suggestion | GitHub s'ouvre directement, pré-rempli ; le message dit que le texte est aussi copié | |

## U. Mise à jour automatique (Windows)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| U1 | (si pas encore fait) Sur la 0.4.1 réinstallée : Paramètres → rechercher une mise à jour | Bandeau « Mettre à jour » vers la **0.5.1** (les versions de test ne sont jamais proposées) ; installation et redémarrage | |
| U2 | Au redémarrage après U1 | **Pas** de bandeau « Voir les nouveautés » : la 0.4.1 ne mémorisait pas la version vue (comme N2 de la 0.5.1-test). Le bandeau apparaîtra à la mise à jour 0.5.1 → version suivante | |

## Questions pour vous

- La fenêtre Android avant GitHub vous convient-elle (texte, bouton « Annuler ») ?
- Sur Windows, la copie automatique du texte du ticket remplace le contenu du presse-papiers :
  est-ce gênant ?

## Remarques libres


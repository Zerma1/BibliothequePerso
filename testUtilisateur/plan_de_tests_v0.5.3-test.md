# Plan de tests — version 0.5.3-test (Android surtout)

Fichiers sur la page des releases GitHub (étiquette `v0.5.3-test`, *pre-release*). Correction
principale : l'APK Android est signé avec une clé fixe (E23), pour que les mises à jour
s'installent par-dessus la version précédente.

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.5.3-test/`.

## S. Passage à la clé fixe (Android) — une seule fois

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| S1 | Dans l'application actuelle : Paramètres → Sauvegarde et export → exporter, case « Inclure la progression de lecture » cochée ; garder le fichier sur le téléphone | Fichier d'export créé | |
| S2 | Désinstaller l'application, installer `bibliotheque_perso-0.5.3-test-android.apk` | Installation sans message de conflit ; bibliothèque vide | |
| S3 | « Importer un export » → « Parcourir… » → fichier de S1 | Titres, sites, listes revenus ; progression appliquée à l'arrivée des chapitres | |
| S4 | Paramètres → À propos → Notes de mise à jour | 0.5.3 en haut avec la pastille « Installée » | |

## R. Mise à jour par-dessus (à faire à la prochaine version)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| R1 | À la prochaine version (0.5.4-test ou 0.6.0-test), installer le nouvel APK sans désinstaller | Android propose « Mettre à jour » ; pas de conflit ; données gardées | |

## I et K. Reprise du plan 0.5.2 (si pas encore fait)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| I1 | Icône sur l'écran d'accueil du téléphone | Logo de l'application (livre, bulle, marque-page orange) | |
| K1 | Créer un ticket depuis Android → « Continuer sur GitHub » | Fenêtre « Texte du ticket copié » ; le ticket publié garde la ligne « Repère : BP-… » après collage | |

## Windows

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| W1 | Installer la 0.5.3-test par « Mettre à jour » | L'application démarre, données intactes | |

## Remarques libres


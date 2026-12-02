# Plan de tests — version 0.5.5 (Windows et Android)

Fichiers sur la page des releases GitHub (étiquette `v0.5.5`, *pre-release*, **6 fichiers**
dont `bibliotheque_perso-0.5.5-android.apk.sha256`).

Cette version doit encore s'installer **à la main** (vos applications n'ont pas encore le
réglage) : Windows par l'installateur (« Mettre à jour »), Android en installant l'APK
**par-dessus** la 0.5.4, sans désinstaller (test R1 de la 0.5.4 : la clé fixe).

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.5.5/`.

## R. Mise à jour Android par-dessus (clé fixe)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| R1 | Installer l'APK 0.5.5 sur la 0.5.4 (sans désinstaller) | Android propose « Mettre à jour », aucun conflit ; titres et progression gardés | |

## V. Réglage « Recevoir aussi les versions de test »

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| V1 | Paramètres → section mise à jour | Interrupteur « Recevoir aussi les versions de test », désactivé, avec une phrase d'aide | |
| V2 | L'activer | Une recherche de mise à jour se lance ; rien n'est proposé (aucune version plus récente que la 0.5.5) ; le résumé de la section indique « versions de test » | |
| V3 | Le désactiver puis le réactiver, fermer et rouvrir l'application | Le choix est gardé | |
| V4 | (à la prochaine version de test, 0.5.6) Réglage activé | Bandeau « Version de test 0.5.6 disponible » | |
| V5 | (à la prochaine version de test) Réglage désactivé | Pas de bandeau pour la version de test | |

## A. Mise à jour depuis l'application sous Android (à la version suivante, 0.5.6)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| A1 | Bandeau → « Mettre à jour », première fois | Fenêtre « Autorisation nécessaire » → « Ouvrir le réglage » → autoriser l'application → retour : la mise à jour reprend seule | |
| A2 | Téléchargement | Barre de progression dans le bandeau | |
| A3 | Fin du téléchargement | L'installateur d'Android s'ouvre ; « Mettre à jour » ; l'application redémarre en 0.5.6, données gardées | |
| A4 | Annuler dans l'installateur d'Android, puis « Mettre à jour » à nouveau | L'installateur se rouvre sans tout retélécharger | |

## W. Windows

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| W1 | Installer la 0.5.5 par l'installateur | Démarre, données intactes, notes 0.5.5 en haut | |
| W2 | (à la prochaine version de test) Réglage activé | Bandeau « Version de test … » ; « Mettre à jour » installe et relance comme d'habitude | |

## Remarques libres


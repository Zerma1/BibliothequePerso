# Plan de tests — version 0.8.1

Release GitHub `v0.8.1` (*pre-release*, 6 fichiers). Vos retours du 2026-12-13 sur la 0.8.0 :
réglage « Télécharger automatiquement en arrière-plan » (activé par défaut) à la place de la
fenêtre de proposition des notifications, et filtre « Téléchargés » en case à cocher.

Les tests de la 0.8.0 encore à faire (sections N, C et F de
`plan_de_tests_v0.8.0.md`) restent valables, sauf N1 et N7 (la fenêtre n'existe plus).

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.8.1/`.

## A. Télécharger automatiquement en arrière-plan (Android)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| A1 | Mise à jour depuis la 0.8.0, Paramètres → Téléchargements | Interrupteur « Télécharger automatiquement en arrière-plan » **activé**, avec son explication, juste après « connexion limitée » | |
| A2 | Lancer un téléchargement à la main | Aucune fenêtre ne s'ouvre ; la notification de progression apparaît si les notifications sont autorisées | |
| A3 | Quitter l'application (bouton accueil) pendant les téléchargements | Les téléchargements continuent, la notification avance | |
| A4 | Désactiver l'interrupteur | Message « Téléchargement en arrière-plan désactivé. », aucune question | |
| A5 | Désactivé, lancer des téléchargements puis quitter l'application | Pas de notification ; les téléchargements reprennent au retour dans l'application | |
| A6 | Désactivé, attendre une recherche automatique de nouveaux chapitres (application fermée) | Les nouveaux chapitres apparaissent, mais ne sont téléchargés qu'à l'ouverture de l'application | |
| A7 | Réactiver l'interrupteur | Android demande l'autorisation des notifications si elle n'est pas encore donnée ; message « … activé. » | |
| A8 | Réactiver en refusant l'autorisation d'Android | Interrupteur activé quand même, message qui renvoie vers les réglages Android | |
| A9 | Activé, avec « Ne pas télécharger sur une connexion limitée », en données mobiles | Les téléchargements attendent le Wi-Fi, comme avant | |
| A10 | Windows ou Linux : Paramètres → Téléchargements | Pas d'interrupteur « arrière-plan » | |

## F. Filtre « Téléchargés »

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| F1 | Bibliothèque, ligne des filtres | Case « Téléchargés » au bout de la ligne (après « Toutes les catégories », l'entonnoir et « Contenu ») | |
| F2 | Cocher la case (ou toucher le mot) | Seulement les titres avec des chapitres lisibles sans connexion | |
| F3 | Décocher | Tous les titres reviennent | |

## Essai de l'orchestrateur (2026-12-13, Windows)

Copie d'essai de la release `v0.8.1` (fichier `windows.zip`), lancée avec une base vide séparée :
l'application installée et ses données n'ont pas été touchées.

- F1 : OK, la case « Téléchargés » est au bout de la ligne des filtres.
- F2/F3 (bibliothèque vide) : OK, case cochée → « Aucun titre téléchargé. » ; décochée → retour
  à la bibliothèque.
- Avec un vrai titre (One Punch-Man, MangaDex, ajouté sans liste) : téléchargement manuel du
  chapitre 164.2 (83 pages, 85 s) sans aucune fenêtre ; case cochée pendant le téléchargement →
  « Aucun titre téléchargé. », puis le titre apparaît **tout seul** à la fin (F4 de la 0.8.0 :
  OK) ; avec la recherche « zzz » → aucun résultat, « punch » → le titre (F3 de la 0.8.0 : OK).
- Remarque : pendant l'essai, le serveur de statistiques de MangaDex (`api.mangadex.network/report`)
  répondait HTTP 522 (panne chez MangaDex) ; le téléchargement a quand même abouti.
- A10 : OK, pas d'interrupteur « arrière-plan » sous Windows ; C1 : OK, « Ne pas télécharger sur
  une connexion limitée » présent avec l'explication pour ordinateur.
- Connexion limitée (C2/C3 de la 0.8.0), avec l'accord du client : Wi-Fi du PC marqué « limité »
  (`netsh wlan set profileparameter … cost=Fixed`), réglage activé, chapitre 96 de Chainsaw Man
  demandé → bandeau « En attente d'une connexion non limitée », chapitre « En attente » (C2 : OK).
  Wi-Fi remis « sans restriction » (`cost=Default`) → le téléchargement reprend seul en moins de
  40 s et se termine (C3 : OK). Ajouter un titre reste possible sur la connexion limitée (seuls
  les téléchargements attendent).
- Non testé sous Windows : un vrai partage de connexion de téléphone (C4).

## Essai de l'orchestrateur (2026-12-13, émulateur Android 15)

Émulateur Pixel 6, Android 15 (API 35), APK de la release `v0.8.1` (empreinte SHA-256 vérifiée),
installation neuve.

| # | Résultat |
|---|----------|
| A1 | OK : interrupteur **activé** par défaut, juste après « connexion limitée » ; « Notification de progression : Refusée » (Android ne demande jamais rien tant qu'on ne touche ni l'interrupteur ni « Autoriser ») |
| A2 | OK : téléchargements lancés à la main sans aucune fenêtre |
| A3 | OK : bouton accueil pendant 4 téléchargements → service de premier plan actif, notification « Téléchargements en cours » / « 1 chapitre en attente » avec barre de progression ; les chapitres se terminent |
| A4 | OK : « Téléchargement en arrière-plan désactivé. », aucune question |
| A5 | OK : réglage désactivé, bouton accueil pendant 2 téléchargements → ni notification ni service |
| A6 | Non testé (passage de la tâche périodique Android) |
| A7 | OK : la réactivation affiche la demande d'Android « Autoriser … à envoyer des notifications ? » |
| A8 | OK : refus → interrupteur toujours activé, message vers les réglages Android ; ensuite le bouton « Autoriser » redemande, et après acceptation la ligne affiche « Autorisée » |
| 0.8.0 N4 | OK : toucher la notification rouvre l'application |
| 0.8.0 N5 | OK : à la fin de la file, notification et service disparaissent (moins de 60 s) |
| 0.8.0 N6 | OK : tâche retirée des applications récentes (`cmd activity stack remove`, le balayage simulé par adb ne fermait pas la carte) → notification et service arrêtés ; à la réouverture, les 2 chapitres interrompus reprennent seuls |

Remarques pour le client :
- Sur un téléphone, la case « Téléchargés » est **coupée au bord droit** de l'écran : la ligne des
  filtres défile horizontalement, il faut la faire glisser pour voir la case.
- Avec le réglage activé par défaut, Android ne demande pas l'autorisation des notifications sur
  une installation neuve : les téléchargements continuent bien en arrière-plan, mais la
  progression n'est visible qu'après avoir touché « Autoriser » (ou désactivé puis réactivé).

## Remarques libres


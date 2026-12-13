# Plan de tests — version 0.8.0

Release GitHub `v0.8.0` (*pre-release*, 6 fichiers). Vos suggestions du 2026-12-13 :
téléchargements en arrière-plan avec notification (Android), connexion limitée sur PC, filtre
« Téléchargés ».

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.8.0/`.

## N. Notification de téléchargement (Android)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| N1 | Lancer à la main le téléchargement d'un chapitre (première fois) | Boîte « Afficher la progression des téléchargements dans une notification ? » | |
| N2 | « Autoriser » puis accepter la demande d'Android | Notification « Téléchargements en cours » avec la progression | |
| N3 | Quitter l'application (bouton accueil) pendant les téléchargements | Les téléchargements continuent, la notification avance | |
| N4 | Toucher la notification | L'application s'ouvre | |
| N5 | Fin des téléchargements | La notification disparaît | |
| N6 | Fermer l'application depuis les applications récentes | Téléchargements et notification s'arrêtent | |
| N7 | Redémarrer l'application, relancer un téléchargement | La boîte ne revient pas | |
| N8 | Refuser la permission (sur un autre appareil, ou après l'avoir retirée dans les réglages Android) | Les téléchargements marchent quand même ; Paramètres → « Notification de progression : refusée » avec « Autoriser » | |

## C. Connexion limitée (Windows, Linux, Android)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| C1 | Paramètres → Téléchargements (Windows) | Interrupteur « Ne pas télécharger sur une connexion limitée » avec l'explication pour ordinateur | |
| C2 | Windows, réglage actif, PC connecté au partage de connexion d'un téléphone Android | Téléchargements en attente, bandeau « En attente d'une connexion non limitée » | |
| C3 | Revenir sur la box (Wi-Fi ou câble) | Les téléchargements reprennent seuls | |
| C4 | Partage de connexion d'un iPhone, ou téléphone non reconnu | Si les téléchargements démarrent : Paramètres Windows → Réseau → ce réseau → « Connexion limitée » activée, puis réessayer | |
| C5 | Android : même réglage qu'en 0.7.0 | Fonctionne comme avant | |

## F. Filtre « Téléchargés »

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| F1 | Bibliothèque → puce « Téléchargés » | Seulement les titres avec des chapitres téléchargés ou enregistrés depuis le navigateur | |
| F2 | Mode avion, puis puce « Téléchargés » | La liste s'affiche, les chapitres se lisent | |
| F3 | Avec la recherche | Le filtre et la recherche se combinent | |
| F4 | Un chapitre finit de se télécharger, filtre actif | Son titre apparaît dans la liste | |
| F5 | Aucun chapitre téléchargé | « Aucun titre téléchargé. » | |

## Questions pour vous

- Place de la puce « Téléchargés » : en fin de la ligne des catégories. La préférez-vous en tête
  de la ligne des listes (plus visible) ?
  **Réponse du client (2026-12-13) : une case à cocher sur la même ligne que les filtres** (fait
  sur `dev`, pour la prochaine version de test).
- La boîte de notification apparaît après votre premier téléchargement lancé à la main (pas à
  l'ouverture de l'application). Cela vous va-t-il ?

## Remarques libres


# Plan de tests — version 0.7.0

Release GitHub `v0.7.0`, **publiée directement** (décision du client du 2026-12-08, fonction
urgente) : ces tests sont une vérification après publication. Ticket #15 (téléchargement en
Wi-Fi seulement). La 0.7.0 contient aussi les 0.6.0 à 0.6.2 : leurs plans restent à faire
(`plan_de_tests_v0.6.0.md`, `v0.6.1`, `v0.6.2`).

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.7.0/`.

## W. Téléchargement en Wi-Fi seulement (#15, Android)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| W1 | Paramètres → Téléchargements (Android) | Interrupteur « Télécharger seulement en Wi-Fi », désactivé au départ | |
| W2 | Windows : même section | Pas d'interrupteur | |
| W3 | Activer le réglage, couper le Wi-Fi (données mobiles), lancer des téléchargements | Rien ne démarre ; bandeau « En attente du Wi-Fi » dans l'onglet Téléchargements ; aucun chapitre en échec | |
| W4 | Un chapitre est en cours quand le Wi-Fi se coupe | Il se termine, les suivants attendent | |
| W5 | Rallumer le Wi-Fi (application ouverte) | Les téléchargements reprennent seuls (30 s au plus) ou tout de suite avec « Réessayer » | |
| W6 | Revenir dans l'application après l'avoir quittée, en Wi-Fi | Les téléchargements reprennent | |
| W7 | Désactiver le réglage sur données mobiles | Les téléchargements démarrent tout de suite | |
| W8 | Réglage actif, application fermée, données mobiles | Pas de vérification ni de téléchargement en arrière-plan avant le retour du Wi-Fi | |
| W9 | Point d'accès d'un autre téléphone (réseau Wi-Fi « facturé ») | Considéré comme données mobiles : attente | |

## B. Boutons des prochaines versions

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| B1 | Bouton « Lus récemment » | Message « Bientôt disponible » | |
| B2 | Ajout d'un site → « Ajouter un site par API (clé ou jeton) » | Message « Bientôt disponible » | |

## Remarques libres


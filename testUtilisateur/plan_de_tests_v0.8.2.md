# Plan de tests — version 0.8.2

Release GitHub `v0.8.2` (*pre-release*, 6 fichiers). Corrections des deux points trouvés en
essayant la 0.8.1 : case « Téléchargés » coupée sur téléphone, et autorisation des notifications
jamais demandée sur une installation neuve d'Android.

Le reste de la 0.8.1 est inchangé (voir `plan_de_tests_v0.8.1.md`).

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.8.2/`.

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| T1 | Téléphone : Bibliothèque | La case « Téléchargés » est entièrement visible (au besoin sur une deuxième ligne, sous « Toutes les catégories ») | |
| T2 | PC (fenêtre large) : Bibliothèque | Tout est sur une ligne, comme en 0.8.1 | |
| T3 | Android, installation neuve, premier lancement | Android demande « Autoriser Bibliothèque perso à envoyer des notifications ? » | |
| T4 | Relancer l'application | La demande ne revient pas | |
| T5 | Mise à jour depuis la 0.8.1, notifications pas encore autorisées | Une seule demande d'Android au lancement | |
| T6 | Refuser la demande | L'application fonctionne normalement ; Paramètres → Téléchargements → « Notification de progression : Refusée » avec « Autoriser » | |
| T7 | Réglage « Télécharger automatiquement en arrière-plan » désactivé avant la mise à jour | Aucune demande au lancement | |

## Remarques libres


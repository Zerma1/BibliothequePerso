# Plan de tests — version 0.6.1

Release GitHub `v0.6.1` (*pre-release*, 6 fichiers). Tickets #14, #16 (lecture web) et #18
(barres masquées pendant la lecture). Mise à jour depuis l'application si « Recevoir aussi les
versions de test » est activé. Les tests de la 0.6.0 (`plan_de_tests_v0.6.0.md`) restent à
faire si ce n'est pas déjà fait.

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.6.1/`.

## L. Lecteur hors-ligne (#18)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| L1 | Android : ouvrir un chapitre téléchargé | Page en plein écran : ni barres de l'application, ni heure, ni boutons du téléphone | |
| L2 | Appui au centre de la page | Les barres apparaissent (et celles du téléphone) ; nouvel appui : elles disparaissent | |
| L3 | Faire défiler, zoomer à deux doigts | Pas d'apparition des barres | |
| L4 | Quitter le lecteur (retour) | **Important** : l'accueil et la fiche du titre s'affichent normalement, rien n'est caché sous les boutons du téléphone ni sous l'heure | |
| L5 | Roman (texte) : appui sur le texte, sélection d'un mot | Barres affichées/masquées ; la sélection fonctionne toujours | |
| L6 | Windows : ouvrir un chapitre, cliquer au centre, puis touche Échap | Barres affichées/masquées dans les deux cas ; la fenêtre garde sa taille | |
| L7 | Chapitre non téléchargé ou en erreur | Les barres restent affichées (retour toujours possible) | |

## W. Lecture web (#14, #16)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| W1 | « Lire en ligne » sur un chapitre | La page occupe tout l'écran ; une bulle ronde en bas à droite | |
| W2 | Faire glisser la bulle | Elle se déplace et reste dans l'écran | |
| W3 | Appui sur la bulle | Panneau : « Retour au titre », adresse, page précédente/suivante, recharger, navigateur externe, « Enregistrer ce chapitre » ; « Masquer les commandes » le referme | |
| W4 | « Enregistrer ce chapitre », puis refermer le panneau | Anneau de progression autour de la bulle et petit bandeau en haut avec « Annuler » | |
| W5 | Pendant un enregistrement : « Retour au titre » | Demande de confirmation avant d'annuler l'enregistrement | |
| W6 | Retour du téléphone (bouton ou geste) | Page précédente du site, puis sortie du navigateur | |
| W7 | Quitter la lecture web | L'application s'affiche normalement (comme L4) | |

## Questions pour vous

- La bulle repart en bas à droite à chaque ouverture : faut-il retenir sa position ?
- Faut-il une indication la première fois (« Appuyez au centre pour afficher les commandes ») ou
  un réglage « Garder les barres affichées » ?
- Sous Windows, les boutons de zoom sont masqués avec les barres : faut-il les laisser visibles
  sur ordinateur ?
- Depuis « Lire en ligne » ouvert dans le lecteur, « Retour au titre » ramène au lecteur : le
  libellé vous convient-il ?

## Remarques libres


# Plan de tests — version 0.5.6 (Android surtout)

Release GitHub `v0.5.6` (*pre-release*, 6 fichiers). Correction du ticket #17 (export sur
Android). C'est aussi le **premier essai de mise à jour depuis l'application** grâce au
réglage « Recevoir aussi les versions de test » de la 0.5.5.

Notez **OK**, **KO** (avec ce qui s'est passé) ou **non testé** dans la colonne Résultat, et
mettez vos captures dans `testUtilisateur/retour/v0.5.6/`.

## U. Mise à jour depuis l'application (réglage activé en 0.5.5)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| U1 | Android 0.5.5, réglage activé : Paramètres → rechercher une mise à jour (ou attendre le bandeau) | Bandeau « Version de test 0.5.6 disponible » | |
| U2 | « Mettre à jour », première fois | Fenêtre « Autorisation nécessaire » → « Ouvrir le réglage » → autoriser → retour : la mise à jour reprend seule | |
| U3 | Téléchargement | Barre de progression, puis l'installateur d'Android s'ouvre ; « Mettre à jour » ; l'application redémarre en 0.5.6, données gardées | |
| U4 | Windows 0.5.5, réglage activé | Bandeau « Version de test 0.5.6 disponible » ; « Mettre à jour » installe et relance | |
| U5 | Réglage désactivé sur un autre appareil en 0.5.5 | Aucun bandeau pour la 0.5.6 | |
| U6 | Après la mise à jour | Bandeau « Voir les nouveautés » (notes de la 0.5.6) | |

## E. Export sur Android (ticket #17)

| # | Test | Attendu | Résultat |
|---|------|---------|----------|
| E1 | Paramètres → Sauvegarde et export → Exporter | Boîte « Export prêt » avec deux blocs (JSON, Markdown), chacun avec « Enregistrer sous… » | |
| E2 | « Enregistrer sous… » du JSON → choisir Téléchargements | Fenêtre système d'Android ; « Copie enregistrée. » ; le fichier est visible dans Mes fichiers / Téléchargements | |
| E3 | Même chose vers Google Drive | Le fichier arrive dans Drive avec son nom `.json` | |
| E4 | « Enregistrer sous… » puis annuler | « Annulé : rien n'a été enregistré. » | |
| E5 | Sur un autre appareil : importer le JSON enregistré | Import normal | |
| E6 | Windows : exporter | Comme avant (chemins + « Ouvrir le dossier ») | |

## Questions pour vous

- Préférez-vous un bouton par fichier (actuel) ou l'ouverture directe de « Enregistrer sous »
  pour le JSON (le seul réimportable) dès la fin de l'export ?
- Les rapports d'erreur et le journal exporté ont le même problème sous Android : faut-il
  leur appliquer le même « Enregistrer sous » ?

## Remarques libres


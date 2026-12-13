# Journal des versions

> **Note sur la numérotation (2026-11-17)** : la 0.1.0 a été publiée sur `main` le 2026-11-16.
> Les versions de test suivantes, appelées par erreur « 0.1.0-test.2 » à « 0.1.0-test.4 »,
> apportaient de nouvelles fonctionnalités et préparaient donc la **0.2.0**. Leurs étiquettes
> restent telles quelles ; la prochaine version de test est la **0.2.0-test** (règle du client :
> chaque version de test a son propre numéro `X.Y.Z-test`, Z+1 à chaque nouvelle itération).

## 0.8.2 — version de test (pré-version), Windows, Android et Linux (2026-12-13)

Corrections trouvées par l'essai de la 0.8.1 sur émulateur Android 15. Plan de tests :
`testUtilisateur/plan_de_tests_v0.8.2.md`.
- `_LignePuces(passeALaLigne: true)` (Wrap) pour la ligne des catégories : case « Téléchargés »
  visible sur un téléphone.
- `EtatParametres.demanderNotificationsAuPremierDemarrage` : demande d'Android
  (POST_NOTIFICATIONS) une seule fois au premier démarrage Android si le réglage arrière-plan est
  activé ; mémoire dans `notifications.proposees`.
## 0.8.1 — version de test (pré-version), Windows, Android et Linux (2026-12-13)

Retours du client sur la 0.8.0. Plan de tests : `testUtilisateur/plan_de_tests_v0.8.1.md`.
- Réglage `telechargement.arriere_plan` (vrai par défaut, décision du client) : service de
  premier plan Android et téléchargements de la tâche de fond seulement s'il est vrai ;
  `appliquerReglageArrierePlan` l'applique à la file en cours. La boîte
  `proposition_notifications.dart` est supprimée (`notifications.proposees` n'est plus lue).
- Filtre « Téléchargés » : case à cocher au lieu d'une puce.
- E45 (recopie `/MIR` d'un paquet de test qui efface un bouchon).
## 0.8.0 — version de test (pré-version), Windows, Android et Linux (2026-12-13)

Suggestions du client du 2026-12-13. Plan de tests : `testUtilisateur/plan_de_tests_v0.8.0.md`.
- Android : service de premier plan `dataSync` (`NotificationTelechargement.kt`, canal
  `bibliotheque_perso/notification_telechargement`), permissions `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_DATA_SYNC`, `POST_NOTIFICATIONS` (accord du client) ; notification mise
  à jour au plus une fois par seconde ; proposée une seule fois (`notifications.proposees`).
- Réseau facturé : canal `bibliotheque_perso/reseau` implémenté sous Windows (C++/WinRT,
  `etat_reseau.cpp`) ; Linux par `nmcli` (`CanalReseauLinux`) ; réglage visible sur les trois
  plateformes.
- Filtre « Téléchargés » : `chargerIdsTitresAvecChapitresTelecharges` (une requête :
  `est_telecharge` UNION fichiers importés).
- CI : étape « Remplacer unzip absent (tar.exe de Windows) » (E44).
## 0.7.1 — version de test (pré-version), Windows, Android et Linux (2026-12-08)

Fonctions prévues pour la 0.7.0, livrées en 0.7.1 (dérogation unique du client à la règle Y+1,
2026-12-08). Plan de tests : `testUtilisateur/plan_de_tests_v0.7.1.md`.
- Migration 17 : `chapitres.date_ouverture` (+ index partiel), `sources.api_nom_en_tete` et
  `sources.api_valeur`.
- #19 : `enregistrerOuvertureChapitre` (lecteur, fiche, navigateur intégré), `chargerLusRecemment`
  (une requête, une entrée par titre), écran « Lus récemment ».
- Identifiants d'API : `IdentifiantsApi`, `PorteeIdentifiants` (domaine du site seulement, https,
  redirections contrôlées, MangaDex : api.mangadex.org seulement), `ClientHttpPoli.avecIdentifiants`,
  valeur jamais journalisée ; ajout de site par API, gestion dans Sources ; export optionnel
  (`inclureIdentifiantsApi`) et restauration à l'import (sans écraser des identifiants existants).
- // LIMITE : stockage en clair dans la base privée de l'application (aucun paquet de chiffrement) ;
  pas d'OAuth MangaDex ; historique d'ouverture non exporté.
## 0.7.0 — publiée directement sur main, Windows, Android et Linux (2026-12-08)

Décision du client (2026-12-08) : fonction urgente, **pas de pré-version d'essai** . Plan de vérification :
`testUtilisateur/plan_de_tests_v0.7.0.md`.
- #15 : canal natif `bibliotheque_perso/reseau` (`EtatReseau.kt`, `NET_CAPABILITY_NOT_METERED`,
  permission `ACCESS_NETWORK_STATE`), `CanalReseau`, réglage
  `telechargement.wifi_seulement`, file en attente du Wi-Fi (`enAttenteWifi`,
  `reprendreSiReseauPermis`, revérification 30 s au premier plan), tâche de fond
  `NetworkType.unmetered` quand le réglage est actif.
- Boutons préparatoires « Bientôt disponible » : « Lus récemment » (#19), ajout de site par API.
- `docs/CGU.md` : brouillon des conditions d'utilisation (à compléter par le client).
## 0.6.2 — version de test (pré-version), Windows, Android et Linux (2026-12-06)

Tickets #20, #21, #22 et décisions du client du 2026-12-06. Plan de tests :
`testUtilisateur/plan_de_tests_v0.6.2.md`.
- #20 : liste « Terminés » = arrêt des téléchargements (`PolitiqueTelechargement.calculer(estTermine:)`),
  archives supprimées après `chargerDelaiSuppression()` ; Archive complète prioritaire.
- Recherche automatique des mises à jour limitée aux Favoris et Suivis (`listesVerifiees`).
- #21 : file lue par lots et relectures limitées (`LimiteurRelectures`), couvertures différées
  pendant un défilement rapide, lectures groupées (`compterParStatut`, `chargerFileTitre`,
  `chargerChapitresAvecTitre`, `chargerDerniersChapitresParus`, `compterSitesLisibles`) ;
  onglet Mises à jour en nombre de requêtes constant. Aucune migration.
- #22 : emplacements Android (`chargerEmplacementsPossibles`, carte SD), bouton « Parcourir… »
  (`SelecteurDossier`), limite de taille du dossier (`limite_taille_chapitres.dart`) avec
  favoris prioritaires et suppression immédiate des plus anciens chapitres de titres seulement
  suivis.
## 0.6.1 — version de test (pré-version), Windows, Android et Linux (2026-12-04)

Tickets #14, #16, #18 (correction, décision du client). Plan de tests :
`testUtilisateur/plan_de_tests_v0.6.1.md`.
- Widget `ModePleinEcran` (`lib/widgets/mode_plein_ecran.dart`) : sous Android,
  `SystemUiMode.immersiveSticky` pendant la lecture ; mode de départ du moteur rendu en
  quittant (`manual` avec les deux barres, pas `edgeToEdge` : relecture, Android 13).
- Lecteur hors-ligne : barres masquées par défaut, appui dans la zone centrale (60 %) ou Échap.
- Lecture web : plus de barres permanentes ; bulle flottante déplaçable ouvrant un panneau
  (retour au titre, enregistrer, navigation) ; anneau et bandeau de progression pendant un
  enregistrement ; confirmation avant de quitter pendant un enregistrement.
## 0.6.0 — version de test (pré-version), Windows, Android et Linux (2026-12-03)

Tickets #9 et #10. Plan de tests : `testUtilisateur/plan_de_tests_v0.6.0.md`.
- #9 : `TitreDepuisChapitre.recupererUrlTitre` retrouve la page du titre depuis l'adresse d'un
  chapitre (forme de l'adresse, lien de la page, fil d'Ariane, `<title>`, API MangaDex
  `GET /chapter/{id}`, remontée générique) ; jamais d'adresse devinée : catalogue (`/manga/`)
  et accueil d'un site non configuré refusés (relecture).
- #10 : ajout d'un titre d'un site non configuré : détection du type, essai Madara →
  MangaThemesia → générique (au plus 3 types, arrêt sur anti-robot, 429, 5xx, site injoignable) ;
  le site n'est enregistré qu'après une lecture réussie, retiré si l'écriture échoue.
- Interface : précision sous le champ d'adresse, fenêtre « Ajout terminé » (adresse retrouvée,
  site ajouté et son type).
## 0.5.6 — publiée sur `main` (2026-12-03), d'abord version de test (pré-version), Windows, Android et Linux (2026-12-02)

Ticket #17 seul (décision du client : correction en 0.5.x, avant la 0.6.0). Sous Android,
l'export était écrit dans le dossier privé de l'application (`getApplicationDocumentsDirectory`)
et « Ouvrir le dossier » échouait (adresse `file://` refusée depuis Android 7) ; la fin de
l'export ouvre maintenant une boîte « Export prêt » avec « Enregistrer sous… » par fichier
(`FilePicker.saveFile(bytes:)`, fenêtre système ACTION_CREATE_DOCUMENT). Windows et Linux
inchangés. Plan de tests : `testUtilisateur/plan_de_tests_v0.5.6.md`.

## 0.5.5 — version de test (pré-version), Windows, Android et Linux (2026-12-02)

Ticket #3 et mise à jour Android. Plan de tests : `testUtilisateur/plan_de_tests_v0.5.5.md`.
- Réglage « Recevoir aussi les versions de test » (désactivé par défaut) : la vérification lit
  la liste des releases (`recupererReleases`, pré-versions comprises) et propose la plus récente
  utilisable sur la plateforme ; sinon `/releases/latest` comme avant.
- Android : téléchargement de l'APK dans le cache (`mises_a_jour/`), vérification SHA-256 contre
  `…-android.apk.sha256`, ouverture de l'installateur par un canal natif
  (`bibliotheque_perso/installation_apk`, FileProvider, permission REQUEST_INSTALL_PACKAGES) ;
  fenêtre menant au réglage « sources inconnues » si l'autorisation manque.
- Compilation : empreinte de l'APK publiée, 6 fichiers par release à partir de la 0.5.5.

## 0.5.4 — publiée sur `main` (2026-12-02), d'abord version de test (pré-version)

Première version de test sans suffixe « -test » (règle du client, 2026-12-02) : étiquette
`v0.5.4` sur `test`, release en pré-version. Même application que la 0.5.4-test ; seule la
compilation GitHub change (pré-version décidée par la branche, promotion automatique sur
`main`). Plan de tests : `testUtilisateur/plan_de_tests_v0.5.4.md`.

## 0.5.4-test — version de test, Windows, Android et Linux (2026-12-02)

Même contenu que la 0.5.3-test, dont la release n'a pas été créée : le contrôle de l'empreinte
du certificat ne reconnaissait pas la forme « V2 Signer: … » de l'apksigner de GitHub (E24 ;
l'APK était pourtant bien signé avec la clé fixe). Première version signée avec la clé fixe.
Plan de tests : `testUtilisateur/plan_de_tests_v0.5.4-test.md`.

## 0.5.3-test — version de test (2026-12-02) — release non publiée

Correction E23 : APK Android signé avec une clé de publication fixe (secrets GitHub
`ANDROID_KEYSTORE_BASE64` et `ANDROID_KEYSTORE_PASSWORD`, empreinte du certificat vérifiée par
la compilation) ; jusque-là, chaque APK de GitHub avait une clé différente et Android refusait
la mise à jour. Passage à cette version : dernière désinstallation (export puis import). Plan
de tests : `testUtilisateur/plan_de_tests_v0.5.3-test.md`.

## 0.5.2 — publiée sur `main` (2026-12-02)

Même code que la 0.5.2-test, publiée directement à la demande du client (mise à jour depuis
l'application Android), sans attendre ses retours de test.

## 0.5.2-test — version de test, Windows, Android et Linux (2026-12-02)

Corrections de la 0.5.1 (tickets GitHub du client). Plan de tests :
`testUtilisateur/plan_de_tests_v0.5.2-test.md`.
- Ticket #11 : icônes de lanceur Android tirées du logo (classiques, adaptatives avec fond en
  dégradé, monochromes Android 13+), générées par `outils/generer_icones_android.ps1`.
- Tickets #12 et #13 : sur Android, GitHub remplace la description envoyée par le modèle
  d'issue ; le texte du ticket (repère BP- compris) est copié dans le presse-papiers avant
  l'ouverture, avec une fenêtre d'explication sur téléphone (texte affiché si la copie échoue) ;
  sur ordinateur, copie discrète mentionnée dans le message.

## 0.5.1 — publiée sur `main` (2026-12-02)

Version de test 0.5.1-test validée par le client (2026-12-02), publiée sans modification du
code. Première version publiée pour Windows, Android et Linux.

## 0.5.1-test — version de test, Windows, Android et Linux (2026-12-02)

Même contenu que la 0.5.0-test, dont la release GitHub n'a pas pu être créée (zip Windows
décompressé en route, E21). Correction de la compilation automatique uniquement. Plan de tests :
`testUtilisateur/plan_de_tests_v0.5.1-test.md`.

## 0.5.0-test — version de test, Windows, Android et Linux (2026-12-02) — release non publiée

Contient la 0.4.1 (publiée sur `main` le 2026-12-02), plus :
- **Progression de lecture à l'export et à l'import** (ticket GitHub #2) : case « Inclure la
  progression de lecture » à l'export, « Reprendre la progression de lecture » à l'import
  (chapitres marqués lus jusqu'au dernier lu du fichier, seulement si l'appareil est en retard ;
  en attente pour un titre sans chapitres). Migration 16 (`progressions_importees`). Fichier
  d'export toujours au format 5, lisible par la 0.4.1.
- **Tickets** : modèles d'issue `.github/ISSUE_TEMPLATE/` (étiquettes `bug`, `enhancement`,
  `question`, types Bug/Feature) choisis par `template=` dans le lien de création.
- **Notes de mise à jour** : Paramètres → À propos → « Notes de mise à jour »
  (`assets/notes_de_version.md`) ; bandeau « Voir les nouveautés » une fois après une mise à jour.
- **Compilation GitHub réparée** : Windows (STL1011, E14) et Android (`file_picker`, E15) ;
  première version livrée aussi pour **Android et Linux** (feu vert du client).
- Corrigé : erreur « multiple heroes » en mode débogage à l'ouverture d'un écran depuis l'accueil.
- Pas encore visible : lecture des livres CBZ, PDF, EPUB importés.

## 0.4.1-test — version de test, Windows (2026-11-28)

Première version de test de la 0.4 (demandée par le client avec ce qui est prêt). Contient la
0.3.3, plus :
- **Tickets** : Paramètres → Aide et retours → « Mes tickets » : créer un ticket (bug,
  suggestion, question) sur la page GitHub pré-remplie, puis suivre son état et ses
  commentaires dans l'application.
- **Mise à jour automatique** : vérification une fois par jour de la dernière version publiée ;
  bandeau « Mettre à jour » (téléchargement vérifié, installation, relance). Réglage dans
  Paramètres.
- Compilation automatique GitHub corrigée (les releases n'étaient jamais créées).
- Pas encore visible : import et lecture des livres CBZ, PDF, EPUB (prévu dans une prochaine
  version de test).

## 0.3.3-test — version de test, Windows (2026-11-27)

Contient la 0.3.2-test, plus (retours du client) :
- **Un seul .exe** (`…-installation.exe`) : Installer / Mettre à jour / Désinstaller / Tout
  supprimer. Plus de désinstalleur séparé.
- **Désinstaller** : cases « Chapitres téléchargés » (cochée), « Sources », « Titres » (non
  cochées ; cocher Sources coche aussi Titres, qui en dépendent). Mêmes choix depuis
  « Applications installées » de Windows.
- **Emplacements enregistrés** : à l'installation, choix du dossier des chapitres et du dossier
  de la base ; ils sont retrouvés après une désinstallation qui garde les données.
- **Base déplacée** dans `%APPDATA%\bibliotheque_perso` (au lieu de
  `%APPDATA%\io.github.zerma1\bibliotheque_perso`) : déplacement automatique et vérifié au
  premier démarrage.
- **Import** : bouton « Parcourir… » pour choisir le fichier d'export (paquet `file_picker`).
- Démarrage avec Windows : « Off » devient « Désactivé ».

## 0.3.2-test — version de test, Windows (2026-11-25)

Contient la 0.3.1-test, plus :
- **Désinstalleur complet** (`…-desinstallation.exe`, livré à côté de l'installateur) : supprime
  tout ce que l'application a créé (programme, base, chapitres, journaux, rapports, exports,
  données du navigateur intégré, démarrage avec Windows). Dans les dossiers choisis par vous,
  seuls les dossiers de l'application sont supprimés ; vos autres fichiers sont gardés.
  Confirmation Oui/Non (Non par défaut).
- **Désinstallation normale** : supprime aussi les chapitres d'un dossier choisi dans
  l'application (Paramètres → Dossier des chapitres), qui n'était pas connu jusqu'ici
  (l'application l'écrit maintenant dans `emplacements.json`, à côté de la base).
- Corrigé (retour Z6) : après « Quitter » depuis l'icône, l'application restait dans le
  gestionnaire des tâches.

## 0.3.1-test — version de test, Windows (2026-11-25)

Contient la 0.3.0-test, plus :
- **Fermer la fenêtre la réduit dans les icônes masquées** (près de l'horloge) : surveillance et téléchargements continuent. Menu de l'icône : Ouvrir, Rechercher les nouveaux chapitres, Quitter. Une seule instance à la fois.
- **Démarrer avec Windows** (Paramètres → Démarrage) : Off / Pleine fenêtre / Icône masquée.
- **Téléchargements** : bouton « Supprimer tous les chapitres à supprimer ».
- **Désinstallation** : propose de supprimer aussi les chapitres téléchargés (Oui par défaut ; vos autres fichiers et la base sont gardés) ; arrête l'application même cachée ; retire le démarrage avec Windows.
- Corrigé : la compilation automatique sur GitHub échouait à cause d'un test réservé en fait à Windows.

## 0.3.0-test — version de test, Windows (2026-11-25)

La 0.2.5 est publiée sur `main` (validée par le client) : les nouveautés repartent en 0.3.

Contient la 0.2.5-test, plus :
- **Installateur** (`…-installation.exe`) : choix du dossier d'installation et du dossier de
  la bibliothèque (chapitres ; NAS possible). À la mise à jour, rien n'est redemandé et la
  bibliothèque n'est pas touchée. La désinstallation ne supprime jamais la base ni les chapitres.
  Si des chapitres existent déjà ailleurs, un bandeau propose « Déplacer mes chapitres » ou
  « Ignorer » au lieu de changer de dossier tout seul.
- **Nouveau logo** (application et installateur).
- **Apparence** : thème Système / Clair / Sombre (Paramètres → Apparence), appliqué dès le
  lancement.
- **Jauges** pour tous les réglages chiffrés (crans + boutons − / +).
- **Durée de conservation avant suppression** réglable de 1 h à 30 jours (24 h par défaut) ;
  comptes à rebours en jours au-delà de 48 h.

## 0.2.5-test — correctif urgent, Windows (2026-11-25)

- **Corrigé : l'application ne s'ouvrait plus** (« table titres_sources already exists »). La
  base avait été ouverte par une ancienne version (0.1.0), qui l'avait marquée comme ancienne
  sans rien supprimer. Au démarrage, l'application lit maintenant la structure réelle de la base,
  se recale dessus et ne recrée que ce qui manque ; vos données sont gardées.
- Une version plus ancienne de l'application refuse désormais d'ouvrir une base plus récente
  (message clair) au lieu de la marquer comme ancienne. Ne relancez plus la 0.1.0 ni les
  anciennes versions de test.
- Corrigé : la fermeture de la fenêtre est bien notée dans le journal (« Fermeture demandée »)
  et les dernières lignes sont enregistrées.

## 0.2.4-test — version de test, Windows seulement (2026-11-19)

Contient tout ce qu'apportent les 0.2.2-test et 0.2.3-test, plus :
- **Navigateur intégré** (Windows, moteur WebView2) : « Lire dans l'application » sur un site en
  simple lien, « Lire sur … » d'un chapitre externe, « Lire en ligne » d'un chapitre non
  téléchargé. Barre : retour, avant, recharger, adresse, navigateur externe.
- **Chapitre reconnu** d'après l'adresse affichée (« Chapitre N de <titre> (lu / non lu) ») ;
  passer au chapitre suivant marque le chapitre quitté comme lu. Sur un site en simple lien
  (ex. comix.to), les chapitres lus s'ajoutent à la fiche.
- **« Enregistrer ce chapitre »** : range les images affichées dans une archive (lecture hors
  ligne). Images dessinées dans un canvas, déchiffrées par le site (MANGA Plus) ou refusées par le
  site : la tentative échoue avec un message, rien n'est enregistré.
- **Téléchargements simultanés** : jauge de 1 à 32 (3 par défaut) dans Paramètres →
  Téléchargements ; un même site reçoit toujours au plus une requête par seconde.
- Corrigé : les images des sites autres que MangaDex étaient signalées à tort à MangaDex@Home ;
  un téléchargement demandé à la fin de la file pouvait attendre.
- Les versions de test ne livrent plus que Windows (décision du client).

## 0.2.3-test — version de test (2026-11-18)

Contient tout ce qu'apporte la 0.2.2-test, plus :
- **Journal de l'application** : un fichier par jour dans
  `Documents\bibliotheque_perso\journaux\` (14 jours gardés, jamais sur le NAS) : requêtes vers
  les sites, ajouts, vérifications, téléchargements, import/export, réglages, plantages, tâche de
  fond Android. Mots de passe, jetons, cookies et contenu des pages jamais écrits.
- **Paramètres → Journal** : dossier, fichiers, « Exporter le journal du jour / des 7 derniers
  jours », interrupteur « Journal détaillé » (diagnostic).
- Les **rapports d'erreur** contiennent les 200 dernières lignes du journal (sans nom
  d'utilisateur, adresse IP ni courriel).

## 0.2.2-test — version de test (2026-11-18)

Suite aux retours sur la 0.2.1-test :
- **Listes personnelles** : « + » et « Gérer les listes » au bout des puces de listes ; appui long
  ou clic droit sur une liste pour la renommer ou la supprimer ; glisser-déposer pour réordonner.
  Nouvelle liste système **« Terminés »** (vérifiée sans notification, pas de téléchargement
  automatique sauf archive complète).
- **Sites** : dans l'onglet Sources, toucher un site pour le modifier (nom, langues, **type**,
  réglages) ou le supprimer.
- **Titres** : la fiche reste celle du site (décision du client) ; bloc **« Ma description »**
  pour ajouter vos notes, jamais remplacées par le site (exportées et réimportées). Ajout d'un
  titre par **recherche sur MangaDex**.
- **Chapitres lus en lot** : appui long sur un chapitre puis glisser pour sélectionner ; « Marquer
  lus / non lus » ; « Marquer lus jusqu'ici » (menu ⋮ d'un chapitre ou barre de sélection).
- **Archive complète** (Paramètres → Téléchargements) : tous les chapitres de tous les titres,
  jamais supprimés automatiquement (conseillé avec un NAS).
- Case **Favoris décochée** par défaut à l'ajout d'un titre.
- Corrigé : images **WEBP** sans type (échec de Ruri Dragon ch. 47) ; plus jamais d'octets
  illisibles dans un message ; une page **Wikipédia** n'est plus acceptée comme site lisible.

Nouveau :
- **Catégories regroupées** (Paramètres → « Catégories regroupées ») : « Survival » et
  « Survie » ne font plus qu'une catégorie dans les filtres et sur la fiche ; suggestions
  automatiques (dictionnaire anglais → français) à valider une par une. Exportées et importées.
- **Dossier des chapitres au choix** (Paramètres → « Dossier des chapitres ») : disque local,
  lecteur réseau ou NAS (`\\nas\partage\…`). Déplacement des chapitres déjà téléchargés avec
  barre de progression ; aucun fichier existant n'est jamais écrasé (conflits signalés et
  chapitres retéléchargés sous un autre nom). Pris en compte au redémarrage. Si le NAS ne
  répond pas : bandeau en haut, téléchargements en attente, aucun chapitre perdu. Rapports
  d'erreur et exports restent sur l'appareil.
- **Réglages avancés (sélecteurs CSS)** modifiables et effaçables dans « Modifier le site »,
  vérifiés avant l'enregistrement.
- Document `docs/CRITERES_LECTURE_SITES.md` : quand un site est lisible, et pourquoi pas.

Changé :
- Badge « Nouveau » pendant **30 jours** (décision du client).
- Import d'un export **tout ou rien** (rien n'est écrit s'il échoue) ; les chapitres d'un titre
  importé ne sont plus annoncés comme nouveaux.
- Langues : variantes régionales acceptées (`pt-br`…), la langue exacte passe avant la variante.
- Messages d'erreur affichés 10 s, avec une croix pour les fermer.

Corrigé :
- Une section pliable des Paramètres en erreur pouvait faire planter l'écran.

## 0.2.1-test — version de test (2026-11-17)

Suite aux retours sur la 0.2.0-test.

Nouveau :
- **Importer un export** (Paramètres → Sauvegarde et export) : relit un fichier JSON exporté et
  ajoute à la bibliothèque les sites, titres, listes et catégories manquants, sans doublon et
  sans rien supprimer. Les chapitres arrivent à la vérification suivante ; l'avancement de
  lecture n'est pas repris. L'export passe au format 2 (sélecteurs CSS des sites, résumés) ;
  les exports de la 0.2.0 restent importables.
- **Paramètres en sections pliables** ; la section « Sites » d'un titre est pliable.

Corrigé :
- Badge « Nouveau » : seulement pour un chapitre non lu sorti depuis moins de 7 jours (avant :
  tout dernier chapitre non lu, même de 2023). Les chapitres sans date reçus à l'ajout d'un
  titre ou d'un site ne sont plus des nouveautés.
- Lecteur : plus de sauts vers le bas en remontant dans un chapitre.
- Le numéro de version est en bas de la colonne de navigation.

## 0.2.0-test — version de test (2026-11-17)

Reprend tout ce qu'apportaient les versions 0.1.0-test.2 à 0.1.0-test.4, plus :

Nouveau :
- **Site en « simple lien »** : quand un site ne peut pas être lu, « Ajouter quand même comme
  simple lien » l'ajoute au titre pour l'ouvrir dans le navigateur (aucun chapitre lu ni
  téléchargé, jamais vérifié). Sur un site lu : « Garder comme simple lien » ; sur un simple
  lien : « Essayer de le lire » (il redevient simple lien si le site reste illisible).
- **« Pourquoi ce site n'est pas lisible ? »** : diagnostic d'un site à la demande (une seule
  requête), avec les raisons.
- **Critères de lecture** (aide repliable sous l'adresse d'un site) et **réglages avancés
  (sélecteurs CSS)** pour les sites génériques.
- **Sites génériques à liens explicites** : un site dont les pages listent simplement les
  chapitres par des liens peut être lu sans réglage.
- Version affichée : **v0.2.0**.

Changé :
- L'application s'annonce honnêtement (« BibliothequePerso/0.1 (usage personnel) ») auprès de
  tous les sites. Un site qui bloque les programmes automatiques (protection anti-robot) est
  reconnu et signalé clairement ; l'application ne contourne jamais ces protections.
- Windows : les liens « Lire sur … » s'ouvrent toujours dans le navigateur par défaut.
- Après **chaque** vérification des nouveaux chapitres (même sans nouveauté), les
  téléchargements prévus par vos règles sont relancés et les chapitres en échec retentés
  (un site qui bloquait peut de nouveau répondre), toujours dans les limites réglées.
- Compilation automatique : les étiquettes `vX.Y.Z-test` sont publiées en pre-release.

## 0.1.0-test.4 — version de test (2026-11-17)

Nouveau :
- **WEBTOON** (webtoons.com) : suivi des séries et de tous leurs épisodes (dates, nouveaux
  épisodes) avec « Lire sur WEBTOON ». Les images du site sont protégées : les épisodes ne sont
  pas téléchargés et les couvertures ne sont pas récupérées (choisissez une image de l'appareil
  si vous le souhaitez). Les épisodes réservés à l'application mobile WEBTOON n'apparaissent pas.
- **Sites WordPress « Madara » et « MangaThemesia »** (thèmes utilisés par beaucoup de sites de
  scans) : recherche, fiche, chapitres et **téléchargement** des chapitres en clair ; les
  chapitres réservés ou protégés renvoient vers le site.
- **Compilation automatique** Android, Windows et Linux sur GitHub à chaque version de test
  (première exécution avec cette version : à surveiller dans l'onglet « Actions » du dépôt).

Corrigé :
- Une adresse mobile (m.webtoons.com) ne crée plus un deuxième site.
- Dates de chapitres impossibles ou démesurées ignorées au lieu de bloquer un titre.

## 0.1.0-test.3 — version de test (2026-11-17)

Nouveau :
- **Plusieurs sites pour un même titre** : section « Sites » sur la fiche, bouton « Ajouter un
  autre site » (adresse du même titre sur l'autre site), « Retirer » (les chapitres non lus de
  ce site sont retirés, les chapitres téléchargés passent au rouge 24 h), « Définir comme site
  principal ». Nom du site sous chaque chapitre et filtre par site. Une seule version par
  numéro : votre langue préférée, puis une version téléchargeable, puis le site principal.
- **Scan-Manga** : suivi des titres (fiche, catégories, couverture, tous les chapitres) ; les
  chapitres se lisent sur le site (« Lire sur Scan-Manga »), le site cachant volontairement ses
  images. Pas de recherche dans l'application : collez l'adresse du titre.
- **Sources par défaut** : MangaDex et Scan-Manga présents dès le premier lancement (une source
  que vous supprimez n'est pas recréée).
- Ajout d'un titre déjà présent (même par un autre site) : sa fiche s'ouvre au lieu d'un doublon.

Corrigé :
- Changer de site principal ne change plus vos langues et ne programme aucune suppression.
- Le menu du type de site ne déborde plus sur un écran de téléphone.

Mise à jour d'une base existante : automatique (migration 7), aucune donnée perdue.

## 0.1.0-test.2 — version de test (2026-11-16)

Corrections de vos retours sur la 0.1.0-test.1 et étape 6.

Corrigé :
- **Couvertures** : elles s'affichent enfin (MangaDex renvoyait une page anti-robot) ; les fausses
  couvertures enregistrées par la test.1 sont remplacées automatiquement. Vignettes légères
  (512 px) dans la bibliothèque, image d'origine sur la fiche.
- **Téléchargement automatique** : dès l'ajout d'un titre et après chaque actualisation.
- **Langues** : plus aucun chapitre dans une langue non choisie.
- Les titres seulement « Favoris » sont bien vérifiés à chaque recherche de mises à jour.
- Titre de la fenêtre Windows (« Bibliothèque perso »).

Nouveau :
- Listes système **Planifié** (vérifié mais jamais annoncé) et **En attente** (automatique :
  titres sans chapitre dans vos langues, vérifiés toutes les heures, réglable).
- Onglet **Mises à jour** : vos titres triés par dernière parution dans vos langues.
- **Filtre des catégories** : entonnoir, chaque catégorie incluse ou exclue ; filtre de
  **niveau de contenu** (par défaut tout sauf pornographique).
- **Chapitres hébergés chez l'éditeur** (ex. Ruri Dragon sur MANGA Plus) : listés avec
  « Lire sur MANGA Plus », jamais téléchargés.
- **Couverture au choix** (couvertures du site, ou image de l'appareil par son chemin).
- **Export** de vos titres et sites (JSON complet + Markdown lisible) dans Paramètres.
- **Rapport d'erreur** exportable quand l'ajout d'un site ou d'un titre échoue.
- Suppressions prévues visibles dans l'onglet Téléchargements, repère « Gardé ».
- Mes langues, langues par titre, vérifications 1 à 24 fois par jour (00:00 / 12:00 UTC par défaut).

Mise à jour d'une base existante : automatique au premier lancement (listes, titres, lectures et
téléchargements conservés). Une liste à vous nommée « En attente » devient « En attente (perso) ».

Limites connues : seul MangaDex est lisible ; export et rapports dans un dossier privé sur
Android ; APK signé avec la clé de développement ; version Linux à construire sous Linux.

## 0.1.0-test.1 — version de test (2026-11-16)

Première version utilisable, à essayer avant publication.

- Ajout d'un manga MangaDex par son adresse (le site MangaDex est ajouté automatiquement) ;
  fiche complète : titres alternatifs, catégories, auteur, couverture, résumé.
- Bibliothèque : listes Favoris et Suivis, filtre par catégorie, recherche y compris dans les
  titres alternatifs.
- Téléchargement hors-ligne (une archive `.zip` par chapitre) avec vos règles :
  - Favoris : tous les chapitres non lus, et les 10 derniers lus gardés ;
  - Suivis : 10 chapitres au départ, puis une « vague » de 5 chapitres jusqu'au dernier lu et
    5 après ;
  - suppression automatique différée de 24 h (chapitre en rouge, boutons Garder / Supprimer
    maintenant) ; doublons en orange, à trier vous-même.
- Langues : vos langues par ordre de préférence (français puis anglais par défaut), langues
  propres à un titre ; une seule version par chapitre, l'anglais remplacé par le français à sa
  sortie.
- Lecteur intégré : défilement continu, zoom, chapitre suivant ; fin de chapitre = chapitre lu.
- Recherche des nouveaux chapitres à heures fixes : 00:00 et 12:00 UTC par défaut, réglable de
  1 à 24 fois par jour ; tâche de fond sur Android.
- Paramètres : limites de téléchargement, langues, sites, numéro de version.

Limites connues : seul MangaDex est lisible ; pas de notification Android ; APK signé avec la
clé de développement ; version Linux à construire sous Linux.

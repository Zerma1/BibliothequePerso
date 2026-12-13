# Journal des erreurs

Erreurs et échecs de commandes rencontrés pendant le développement, avec leur cause racine et
la façon de les éviter. Tenu par l'agent `analyste-erreurs` ; à lire avant de déboguer une
erreur qui semble déjà vue.

**Règle du client (2026-12-02)** : **chaque** erreur (commande locale, CI GitHub, Copilot,
agent) est notée ici, même si elle est corrigée tout de suite, pour ne jamais tourner en
boucle sur la même erreur. Avant de relancer une commande qui a échoué, chercher son message
dans ce fichier. Une erreur déjà notée qui revient : ajouter la date dans **Date(s)** et
compléter l'entrée au lieu d'en créer une nouvelle.

Modèle d'entrée :

```
### En — titre court
- **Date(s)** : AAAA-MM-JJ
- **Commande** : la commande exacte (ou l'étape de CI) qui a échoué
- **Erreur** : le message d'erreur (lignes utiles, mot pour mot)
- **Raison** : la cause racine
- **Solution** : ce qui a été fait (fichier, changement)
- **Prévention** : comment ne pas la reproduire
- **Statut** : résolu / contourné / ouvert
```

Les entrées E1 à E16, plus anciennes, utilisent « Symptôme » pour l'erreur et « Cause
racine » pour la raison.

### E1 — Apostrophes perdues dans les scripts Python d'édition
- **Date(s)** : 2026-11-15 (4 occurrences)
- **Symptôme** : `dart format` / `flutter analyze` : « Expected to find ',' » sur
  `test('… l'application', …)` ; ou `AssertionError` d'un script Python qui ne trouve pas un
  texte contenant `n\'a`.
- **Cause racine** : double échappement. Dans une commande `python - <<'EOF'`, `\\'` devient
  `\'` au décodage JSON du paramètre de l'outil, puis `'` dans la chaîne Python. La chaîne Dart
  `'l\'anglais'` est écrite `'l'anglais'`.
- **Solution appliquée** : remplacement par des chaînes Dart entre guillemets doubles.
- **Prévention** : écrire les textes français avec apostrophe entre guillemets doubles en Dart
  (`"l'anglais"`) ; préférer les outils d'édition directe aux scripts ; si un script est
  nécessaire, l'écrire dans un fichier et utiliser des chaînes brutes Python `r"""…"""`.
- **Statut** : résolu.

### E2 — `flutter` introuvable dans les terminaux des agents
- **Date(s)** : 2026-11-15
- **Symptôme** : `flutter : Le terme «flutter» n'est pas reconnu…` dans PowerShell.
- **Cause racine** : les sessions PowerShell des agents ne rechargent pas toujours le PATH
  utilisateur qui contient `D:\dev\flutter\bin`.
- **Solution appliquée** : préfixer la commande par
  `$env:Path = "D:\dev\flutter\bin;" + $env:Path;`.
- **Prévention** : consigne présente dans `CLAUDE.md` (« Pièges connus ») et dans chaque
  demande aux agents.
- **Statut** : contourné.

### E3 — Build Android : cache Kotlin incrémental entre deux disques
- **Date(s)** : 2026-11-15
- **Symptôme** : `:workmanager_android:compileDebugKotlin` échoue avec « this and base files
  have different roots: C:\…\Pub\Cache\… and D:\Projet\Bibliotheque perso\android ».
- **Cause racine** : le cache pub est sur C: (`C:\Users\bapti\AppData\Local\Pub\Cache`, et non
  `D:\dev\pub-cache` comme l'indique le README) alors que le projet est sur D: ; le compilateur
  Kotlin incrémental ne gère pas des chemins relatifs entre deux disques.
- **Solution appliquée** : `kotlin.incremental=false` dans `android/gradle.properties`.
- **Prévention** : ne pas retirer ce réglage ; alternative propre : déplacer le cache pub sur D:
  (variable `PUB_CACHE`), réglage global à décider par le client.
- **Statut** : contourné.

### E4 — `flutter build windows` : liens symboliques refusés
- **Date(s)** : 2026-11-15
- **Symptôme** : « Building with plugins requires symlink support. Please enable Developer
  Mode ».
- **Cause racine** : les plugins Flutter sont liés par liens symboliques, que Windows n'autorise
  qu'en mode développeur.
- **Solution appliquée** : mode développeur activé par le client.
- **Prévention** : noté dans `CLAUDE.md` (« Pièges connus »).
- **Statut** : résolu.

### E5 — Analyse ou tests lancés pendant qu'un agent écrit
- **Date(s)** : 2026-11-15
- **Symptôme** : « 1 issue found » ou test qui ne compile pas, puis tout redevient vert sans
  modification.
- **Cause racine** : vérification faite pendant qu'un autre agent était en train d'écrire ses
  fichiers (état intermédiaire).
- **Solution appliquée** : relancer la vérification une fois l'agent terminé.
- **Prévention** : vérifier l'ensemble seulement quand aucun agent n'écrit ; ne jamais faire
  `git commit -a` pendant qu'un agent travaille (ajouter les fichiers un par un).
- **Statut** : résolu.

### E6 — Agent interrompu par la limite d'utilisation
- **Date(s)** : 2026-11-15
- **Symptôme** : « Agent terminated early due to an API error: You've hit your 5-hour limit ».
- **Cause racine** : quota d'utilisation du compte atteint pendant une longue tâche d'agent.
- **Solution appliquée** : nouvel agent relancé avec la consigne complète (l'ancien ne pouvait
  pas être repris ; il n'avait écrit aucun fichier).
- **Prévention** : demander aux agents d'écrire leurs fichiers au fur et à mesure ; découper les
  grosses tâches ; garder la consigne complète pour pouvoir relancer.
- **Statut** : contourné.

### E7 — Titre de la fenêtre Windows mal encodé (« BibliothÃ¨que »)
- **Date(s)** : 2026-11-16 (2 occurrences : la première « correction » n'a rien changé)
- **Symptôme** : la barre de titre affiche « BibliothÃ¨que perso », même après avoir
  « remplacé » le « è » de `windows/runner/main.cpp` par un échappement Unicode et recompilé.
- **Cause racine** (prouvée) : deux causes combinées.
  1. MSVC compile `windows/runner/main.cpp` sans `/utf-8` (`windows/CMakeLists.txt`,
     `APPLY_STANDARD_SETTINGS` : `/W4 /WX /wd4100 /EHsc` seulement) : il lit le fichier UTF-8
     en Windows-1252, et les octets `C3 A8` de « è » deviennent « Ã¨ ». Preuve : l'exécutable
     Debug contient le texte UTF-16 « BibliothÃ¨que » ; un `t.cpp` minimal compilé avec
     `cl` 14.44 donne « Ã¨ » sans `/utf-8` et « è » avec.
  2. L'échappement n'a jamais été écrit : dans les paramètres des outils (Edit/Write, décodés
     comme du JSON), la séquence antislash-u-00e8 est convertie en « è » avant l'écriture.
     Le fichier contient toujours les octets `C3 A8` (vérifié en hexadécimal, ainsi que dans
     `HEAD`). Les outils conservent en revanche `\x`. Même famille que E1.
  - Fausse piste écartée : `MaterialApp(title: …)` → `SystemChrome.setApplicationSwitcherDescription`
    n'est pas traité par le moteur Windows (`flutter_windows.dll` ne contient ni ce nom ni
    `SetWindowTextW`) ; le titre vient seulement de `window.Create(…)` du runner.
- **Solution appliquée** : à faire par `integrateur-plateformes` : ajouter `/utf-8` dans
  `windows/CMakeLists.txt` (`target_compile_options(${TARGET} PRIVATE /W4 /WX /wd4100 /utf-8)`),
  puis `flutter clean` et recompiler. En complément possible : écrire le littéral
  `L"Biblioth\x00E8que perso"` (le `\x` survit aux outils).
- **Prévention** : compiler le C++ Windows avec `/utf-8` ; ne pas écrire d'échappement
  antislash-u dans un paramètre d'outil (utiliser `\x`) ; après toute édition d'un caractère
  spécial, vérifier les octets du fichier (`[IO.File]::ReadAllBytes`) et non l'affichage ;
  vérifier la correction dans l'exécutable ou par capture, pas seulement la compilation.
- **Statut** : résolu le 2026-11-16 (option `/utf-8` ajoutée dans `windows/CMakeLists.txt`, vérifié dans l'exécutable : « Bibliothèque perso »).

### E8 — L'application lancée depuis la session Claude ne voit pas les données du client
- **Date(s)** : 2026-11-16
- **Symptôme** : bibliothèque vide alors que le client avait ajouté des titres.
- **Cause racine** : les processus lancés depuis l'application Claude (paquet Windows) voient un
  dossier `AppData\Roaming` virtualisé (`AppData\Local\Packages\Claude_…\LocalCache\Roaming`) :
  la base `io.github.zerma1\bibliotheque_perso\bibliotheque_perso.db` y est une copie à part. Le
  dossier `Documents` (archives) n'est pas virtualisé.
- **Solution appliquée** : aucune nécessaire (pas de perte de données).
- **Prévention** : pour tester avec les données réelles du client, le client lance lui-même
  l'application ; les essais de l'orchestrateur se font sur une base de test séparée.
- **Statut** : connu, sans conséquence.

### E9 — Build Android de publication : plantage de lint
- **Date(s)** : 2026-11-16
- **Symptôme** : `flutter build apk --release` échoue dans `AndroidLintWorkAction` :
  « Unexpected failure during lint analysis of UrlLauncher.java », `NoSuchMethodError` dans
  `JavaDocParser.parseDataItem`.
- **Cause racine** : bug interne de l'outil lint d'Android (incompatibilité de version de son
  analyseur de Javadoc) en analysant le code Java du plugin `url_launcher` ; la vérification lint
  des builds de publication (`lintVitalRelease`) est bloquante par défaut. Le build debug n'est
  pas concerné.
- **Solution appliquée** : `lint { checkReleaseBuilds = false }` dans
  `android/app/build.gradle.kts` (notre code Dart est vérifié par `flutter analyze`).
- **Prévention** : réessayer de réactiver lint après une mise à jour de Flutter / de l'Android
  Gradle Plugin ; ne pas retirer le réglage sans vérifier un build de publication.
- **Statut** : contourné.

### E10 — Couvertures jamais affichées (icône d'image cassée)
- **Date(s)** : 2026-11-16 (version 0.1.0-test.1 ; défaut identique sur `dev`)
- **Symptôme** : fiche d'un titre et grille de la bibliothèque : seulement l'icône
  `broken_image`, alors que `curl -A "BibliothequePerso/0.1 (usage personnel)" <couverture>`
  renvoie 200 et 1,1 Mo.
- **Cause racine** (prouvée) : `ServiceBibliotheque.recupererCouverture` n'envoie le User-Agent
  honnête que si `SourceMangaDex.estHoteMangaDex(uri.host)` est vrai ; or cette fonction ne
  reconnaît que `mangadex.org` et `www.mangadex.org`, pas `uploads.mangadex.org`. Les
  couvertures partent donc avec le User-Agent « Chrome » usurpé, que MangaDex redirige
  (302) vers `https://mangadex.org/edge/challenge?...` ; `package:http` suit la redirection et
  reçoit une page HTML de 2 022 octets en **200**, que `ClientHttpPoli` accepte comme
  « octets d'image ». `Image.memory` échoue au décodage → `errorBuilder` → icône cassée.
  Preuves : curl avec le User-Agent Chrome → 302 puis 200 `text/html` 2 022 octets ; essai
  réel `ClientHttpPoli.recupererOctets(..., userAgent: null)` → 2 022 octets commençant par
  `<!doctype html>` ; `estHoteMangaDex('uploads.mangadex.org') == false` ; test de widget
  (CarteTitre → EtatCouvertures → vrai ServiceBibliotheque → MockClient servant un vrai
  JPEG) : requête partie avec `User-Agent: Mozilla/5.0…` ; avec de vrais octets JPEG l'image
  se décode (1800x2560) : widget, cache et FutureBuilder ne sont pas en cause. L'essai
  précédent « les octets reviennent » n'avait pas vérifié qu'il s'agissait d'une image.
- **Solution à appliquer** (`developpeur-services`) : dans `recupererCouverture`, utiliser la
  même règle que `ServiceTelechargement._estAdresseMangaDex` (hôte MangaDex, `*.mangadex.org`,
  `*.mangadex.network`) — idéalement une fonction publique unique, par exemple
  `SourceMangaDex.estAdresseMangaDex` (alors `developpeur-sources`), utilisée par les deux
  services. Test à ajouter : la requête de couverture vers `uploads.mangadex.org` porte
  `userAgentApplication`. En complément conseillé : refuser une couverture dont le
  `Content-Type` n'est pas `image/*` (lever une `ErreurService`), pour qu'une page de défi
  anti-robot ne passe plus pour une image.
- **Prévention** : tout appel vers un serveur MangaDex (sous-domaines compris) envoie
  `userAgentApplication` ; un essai réel d'image vérifie le type (octets `FF D8` / `89 50`,
  ou `Content-Type`), pas seulement que « des octets reviennent ».
- **Statut** : résolu le 2026-11-16 (User-Agent de l'application pour *.mangadex.org / *.mangadex.network, option exigerImage, anciennes couvertures HTML remplacées) — livré dans 0.1.0-test.2.

### E11 — Aucun téléchargement automatique après l'ajout d'un titre
- **Date(s)** : 2026-11-16 (version 0.1.0-test.1 ; défaut identique sur `dev`)
- **Symptôme** : un titre ajouté en Favoris / Suivis (dialogue d'ajout) n'a aucun chapitre en
  file ; rien ne se télécharge avant un redémarrage de l'application.
- **Cause racine** (prouvée) : `EtatBibliotheque.ajouterTitre` appelle
  `ServiceBibliotheque.ajouterTitreDepuisUrl` puis `charger()`, mais jamais
  `ServiceTelechargement.appliquerRegles(idTitre)` (ni le dialogue, ni l'écran). Les règles ne
  sont appliquées qu'au démarrage (`ServiceTelechargement.demarrer`), après une recherche de
  mises à jour **qui trouve de nouveaux chapitres** (`EtatMisesAJour`, condition
  `nombreNouveauxChapitres > 0`), après un changement de réglage, ou depuis la fiche
  (changement de liste, lecture). Preuve : test avec les vrais services (base en mémoire,
  MangaDex simulé) : `etat.ajouterTitre(url, {Favoris})` → 100 chapitres, **file vide** ;
  un appel à `appliquerReglesATous()` met ensuite 31 chapitres en file. Même manque dans
  `EtatTitre.actualiser` (bouton Actualiser de la fiche : nouveaux chapitres non mis en file).
  `lancerTraitement`, le verrou et `demarrer()` dans `main.dart` fonctionnent
  (`appliquerRegles` lance bien la file).
  - Conséquence : comme `EtatMisesAJour` n'applique les règles que s'il y a de nouveaux
    chapitres, un titre ajouté n'est rattrapé qu'au lancement suivant de l'application.
- **Solution à appliquer** (`developpeur-interface`) : dans `EtatBibliotheque.ajouterTitre`,
  après une réussite, appeler `_serviceTelechargement?.appliquerRegles(titre.id!)` (erreur
  journalisée, sans faire échouer l'ajout) ; de même dans `EtatTitre.actualiser` quand
  `nombreNouveauxChapitres > 0` (`_appliquerRegles()`). Tests : avec
  `FauxServiceTelechargement`, `reglesAppliquees` contient l'id du titre ajouté / actualisé.
- **Prévention** : toute action qui place un titre en Favoris / Suivis ou ajoute des chapitres
  à un titre de ces listes applique les règles ; à tester côté état (`reglesAppliquees`).
- **Statut** : résolu le 2026-11-16 (règles appliquées après l'ajout d'un titre et après une actualisation) — livré dans 0.1.0-test.2.

### E12 — `dart format` lancé sur des dossiers entiers par les agents
- **Date(s)** : 2026-11-16, 2026-11-17 (3 occurrences : interface, services)
- **Symptôme** : après le travail d'un agent, des fichiers hors de son périmètre apparaissent
  modifiés (espaces, retours à la ligne, virgules finales), sans changement de code.
- **Cause racine** : `dart format lib test` (ou `lib/services test/services`) reformate tous les
  fichiers du dossier, y compris ceux écrits par d'autres agents avec une mise en forme différente.
- **Solution appliquée** : vérification que seule la mise en forme change (comparaison sans
  espaces ni virgules), puis commit séparé « Mise en forme dart format ». Pas d'annulation
  destructive (`git checkout --`).
- **Prévention** : `dart format` uniquement sur les fichiers que l'agent a modifiés
  (`dart format <fichier1> <fichier2>`), jamais sur un dossier entier.
- **Statut** : contourné.

### E13 — CI : « Analyse et tests » échoue sur chaque étiquette (native assets de cnativeapi)

**Symptôme** : depuis v0.3.0-test, chaque exécution du workflow Compilation déclenchée par
une étiquette `v*` échoue à l'étape « Tests » (ubuntu) : `pkg-config --cflags gtk+-3.0 x11 xi
failed`, hook de `cnativeapi` terminé avec le code 255. Windows, Linux, Android et la release
sont ignorés : aucune release GitHub créée. Les exécutions de la branche `test` sont vertes.

**Cause** : `tray_manager` → `nativeapi` → `cnativeapi` a un hook de build (native assets) qui,
sous Linux, appelle `pkg-config` sur gtk+-3.0, x11 et xi puis compile du C++. `flutter test`
compile ces native assets pour l'hôte ; le job d'analyse n'installait aucun paquet système.
Les exécutions de branche paraissaient réussir parce que le job « Préparation » met
`construire=false` quand le commit porte déjà une étiquette `v*` (cas de `--follow-tags`) :
rien n'y était compilé.

**Solution** : installer `clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev`
dans les jobs « Analyse et tests » et « Linux » (listes identiques), et vérifier tôt avec
`pkg-config --exists --print-errors gtk+-3.0 x11 xi`. Liste à revoir si `cnativeapi` change
(`hook/build.dart`, `_linuxPackages`).

**Leçon** : une exécution verte dont les jobs sont « skipped » ne prouve rien ; vérifier
l'exécution de l'étiquette (ou lancer le workflow à la main) après tout ajout de dépendance
à code natif. Diagnostic obtenu avec Copilot CLI (lecture des exécutions GitHub Actions).

### E14 — CI Windows : `error C2338` / STL1011 dans `<experimental/coroutine>`
- **Date(s)** : 2026-12-02 (toutes les compilations d'étiquettes depuis v0.3.3-test)
- **Symptôme** : job Windows (GitHub Actions, `windows-latest`) : `error C2338` avec le message
  STL1011 dans `<experimental/coroutine>`, en compilant le plugin
  `flutter_inappwebview_windows`. Le même `flutter build windows` passe sur le PC. Aucune
  release GitHub n'existait.
- **Cause racine** : `flutter_inappwebview_windows` 0.7.0-beta.3 est compilé en C++17 et inclut
  C++/WinRT ; `winrt/base.h` (SDK 10.0.26100), faute de `__cpp_lib_coroutine`, inclut
  `<experimental/coroutine>`. Depuis MSVC 14.51 (microsoft/STL, PR n° 5804), cet en-tête émet
  STL1011 sauf si `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` est défini.
  `windows-latest` est passé à l'image windows-2025-vs2026 (MSVC 14.52) ; le PC utilisait
  VS 2022 Build Tools (MSVC 14.44), où l'en-tête est encore accepté.
- **Solution appliquée** : dans `windows/CMakeLists.txt`, après `generated_plugins.cmake` :
  `target_compile_definitions(flutter_inappwebview_windows_plugin PRIVATE
  _SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)` (dans un `if(TARGET …)`). Secours si
  cela ne suffit plus : `runs-on: windows-2022` dans le workflow.
- **Prévention** : ne pas retirer ce bloc ; une compilation locale réussie ne prouve rien pour
  la CI si les versions de MSVC diffèrent (comparer avec l'image du runner). LIMITE : Microsoft
  annonce le retrait de ces en-têtes : il faudra un plugin compilé en C++20 (ou forcer
  `CXX_STANDARD 20` sur sa cible, à tester).
- **Statut** : contourné.

### E15 — Android : `cannot find symbol … FilePickerPlugin`
- **Date(s)** : 2026-12-02 (CI et build local)
- **Symptôme** : compilation Android : `GeneratedPluginRegistrant.java` : « cannot find symbol
  com.mr.flutter.plugin.filepicker.FilePickerPlugin ».
- **Cause racine** : `file_picker` 11.0.3 (`android/build.gradle`) n'applique le plugin Kotlin
  que si AGP < 9 (`if (!isAgp9OrAbove)`), en supposant le Kotlin intégré d'AGP 9, sans lire
  `android.builtInKotlin`. Or le modèle Flutter 3.50 (AGP 9.3.1) met
  `android.builtInKotlin=false` dans `android/gradle.properties` : `FilePickerPlugin.kt` n'est
  jamais compilé. Les autres plugins (workmanager_android, desktop_drop…) lisent la propriété.
- **Solution appliquée** : bloc `subprojects` dans `android/build.gradle.kts` qui applique
  `org.jetbrains.kotlin.android` au seul projet `file_picker` (s'il ne l'a pas déjà).
- **Prévention** : à retirer après mise à jour de `file_picker` (corrigé en amont dans les
  13.x) ; après toute mise à jour de plugin Android ou d'AGP, vérifier un build Android complet.
- **Statut** : contourné.

### E16 — Visual Studio Build Tools disparu du PC
- **Date(s)** : 2026-12-02
- **Symptôme** : `flutter doctor` : « Visual Studio not installed » ; dossier
  `C:\Program Files (x86)\Microsoft Visual Studio` absent. `flutter test` échoue avant tout
  test (hook natif de `cnativeapi`, via `tray_manager` : « No compiler configured on host
  'windows_x64' ») ; `flutter build windows` impossible.
- **Cause racine** : hypothèse : suppression lors d'un nettoyage du disque (WinDirStat installé
  le 2026-11-30). Non prouvé ; le journal d'installation de Windows ou l'historique de
  désinstallation permettrait de trancher.
- **Solution appliquée** : réinstallation par le client (droits administrateur) :
  `winget install Microsoft.VisualStudio.2022.BuildTools --override "--wait --passive --add
  Microsoft.VisualStudio.Workload.VCTools --includeRecommended"`. Contournement pour tester une
  seule couche en attendant : paquet temporaire réduit sans `tray_manager`.
- **Prévention** : ne jamais supprimer `Microsoft Visual Studio`, `Windows Kits` ni les dossiers
  de `D:\dev` lors d'un nettoyage ; si `flutter test` échoue sur un hook natif, lancer d'abord
  `flutter doctor`. Depuis `tray_manager`, `flutter test` lui-même exige le compilateur C++.
- **Statut** : ouvert (réinstallation à faire par le client).
### E17 — Paquet de test réduit : d'autres hooks natifs exigent Visual Studio
- **Date(s)** : 2026-12-02
- **Commande** : `flutter test` dans un paquet temporaire réduit (contournement de E16), après
  avoir retiré seulement `tray_manager` et `launch_at_startup`.
- **Erreur** : « Building assets for package:pdfium_dart failed … No compiler configured on host
  'windows_x64' » ; puis, avec `lib/main.dart` exclu : « Method not found:
  'BibliothequePersoApp' » dans `test/etat/outils_tests_etat.dart`.
- **Raison** : `pdfrx` → `pdfium_dart` a aussi un hook natif qui compile du C ; et l'outil de
  test des états importe `package:bibliotheque_perso/main.dart` (donc `tray_manager`).
- **Solution** : garder `main.dart`, `tray_manager` et `launch_at_startup` ; retirer `pdfrx` du
  pubspec temporaire (aucun fichier de `lib/` ne l'importe encore) ; remplacer `cnativeapi` par
  une copie locale de `D:\dev\pub-cache\hosted\pub.dev\cnativeapi-0.6.2` **sans son dossier
  `hook/`**, déclarée dans `dependency_overrides`
  (`cnativeapi: path: paquets/cnativeapi_sans_hook`) ; copier aussi `test/sources` et
  `test/donnees`. 566 tests d'interface passent ainsi.
- **Prévention** : recette valable tant que E16 est ouvert ; dès que `pdfrx` est importé dans
  `lib/`, ce contournement ne suffit plus (il faudra Visual Studio).
- **Variante (2026-12-02)** : `flutter test test/ecrans/ecran_tickets_test.dart` dans le paquet
  temporaire → « Method not found: 'native_window_taskbar_remove_listener' » puis « The Dart
  compiler exited unexpectedly ». Raison : sans `pubspec.lock`, `pub get` a pris `nativeapi`
  0.6.3, incompatible avec la copie locale de `cnativeapi` 0.6.2. Solution : **copier aussi
  `pubspec.lock`** du projet dans le paquet temporaire avant `flutter pub get`.
- **Variante 2 (2026-12-02, developpeur-services)** : « depends on flutter_inappwebview_linux
  from path which doesn't exist (… "paquets\flutter_inappwebview_linux_vide"), version solving
  failed ». Raison : le dossier `paquets/` du paquet temporaire avait disparu. Solution :
  recréer `paquets/`, y copier `paquets/flutter_inappwebview_linux_vide` du projet et
  `D:\dev\pub-cache\hosted\pub.dev\cnativeapi-0.6.2` sous le nom `cnativeapi_sans_hook`
  (sans son dossier `hook/`), recopier `pubspec.lock`, puis `flutter pub get`. Toujours vérifier
  que `paquets/` existe avant de lancer les tests. Revu le 2026-12-04 (orchestrateur,
  `paquet_test_complet`) : `paquets/` absent alors qu'un agent l'avait gardé, cause inconnue
  (probablement une recopie d'un agent) ; même solution.
- **Variante 3 (2026-12-02, developpeur-sources)** : `flutter test test/sources` dans un
  nouveau paquet temporaire → « No file or variants found for asset: assets/logo/logo.ico.
  Error: Failed to build asset bundle ». Raison : la recette ne copiait pas `assets/`, que
  `pubspec.yaml` déclare. Solution : copier aussi `assets/` dans le paquet temporaire.
- **Statut** : contourné.

### E18 — Copilot CLI : actions refusées (dossier hors projet, écriture GitHub)
- **Date(s)** : 2026-12-02
- **Commande** : `copilot -p "… git worktree add ../bp-publication-main main …"
  --allow-tool='shell(git:*)' --deny-tool='write'` ; puis `copilot -p "Publie un commentaire
  sur l'issue #2 …"`.
- **Erreur** : « git worktree add ..\bp-publication-main main a échoué (Permission denied) » ;
  « les outils GitHub disponibles ici ne permettent que la lecture ». Aussi, une fois :
  `git diff --name-only --diff-filter=U` « Permission denied » dans un worktree du scratchpad.
- **Raison** : Copilot n'écrit que dans le dossier courant et les dossiers passés par
  `--add-dir` ; son serveur GitHub intégré n'expose par défaut que des outils de lecture.
  Le refus du `git diff` semble aléatoire (commande pourtant couverte par `shell(git:*)`).
- **Solution** : worktree dans le scratchpad avec `--add-dir <scratchpad>` ; pour un
  commentaire : `--add-github-mcp-tool add_issue_comment
  --allow-tool='github-mcp-server(add_issue_comment)'` (texte dans un fichier) ; les
  vérifications en lecture seule (`git status`, `git diff`) sont faites par l'orchestrateur
  lui-même, Copilot ne recevant que les commandes qui écrivent.
- **Prévention** : toujours passer `--add-dir` pour un dossier hors projet ; ne pas demander
  à Copilot de vérifications intermédiaires dans la même consigne que des écritures.
- **Statut** : contourné.

### E19 — winget : « Un package existant a déjà été installé… Mise à niveau introuvable »
- **Date(s)** : 2026-12-02
- **Commande** : `winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --override
  "--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"`
- **Erreur** : « Un package existant a déjà été installé. Tentative de mise à niveau… Aucune
  version de package plus récente n'est disponible » ; code de sortie 43.
- **Raison** : les fichiers de Visual Studio ont été supprimés (E16) mais son inscription dans
  « Applications installées » est restée : winget le croit encore présent.
- **Solution** : ajouter `--force` à la même commande pour réinstaller.
- **Prévention** : après une suppression manuelle d'un logiciel, réinstaller avec `--force`.
- **Suite (même jour)** : avec `--force`, « Échec du programme d'installation avec le code de
  sortie : 1602 » (winget : code 6). 1602 = installation annulée par l'utilisateur : la demande
  d'autorisation administrateur (UAC) n'a pas été acceptée, l'installateur étant lancé depuis la
  session de Claude. Solution : le client lance la commande lui-même et accepte l'UAC.
- **Statut** : ouvert (réinstallation à faire par le client).

### E20 — « There are multiple heroes that share the same tag within a subtree »
- **Date(s)** : 2026-12-02
- **Commande** : `flutter test test/etat test/ecrans test/widgets` (test « ouvre les notes de
  version » depuis l'accueil).
- **Erreur** : « There are multiple heroes that share the same tag within a subtree …
  <default FloatingActionButton tag> » (vérification de Flutter en mode débogage).
- **Raison** : l'accueil garde tous ses onglets en vie dans un `IndexedStack` ; les boutons
  flottants de la Bibliothèque et des Sources ont la même étiquette Hero par défaut. Toute
  ouverture d'écran par le `Navigator` de l'accueil déclenchait l'erreur en mode débogage.
- **Solution** : `lib/ecrans/ecran_accueil.dart` : chaque onglet enveloppé dans
  `HeroMode(enabled: i == _indexOnglet)` (structure de l'arbre inchangée, état des onglets
  conservé).
- **Prévention** : dans un `IndexedStack`, désactiver les Hero des enfants cachés, ou donner un
  `heroTag` unique à chaque `FloatingActionButton`.
- **Statut** : résolu.

### E21 — CI : « Fichier manquant : livrables/…-windows.zip » dans le job Release GitHub
- **Date(s)** : 2026-12-02
- **Commande** : workflow Compilation sur l'étiquette `v0.5.0-test` (exécution 46860425840), job
  « Release GitHub », étape « Créer ou compléter la release ».
- **Erreur** : `##[error]Fichier manquant : livrables/bibliotheque_perso-0.5.0-test-windows.zip`,
  alors que les 5 artefacts existaient sur l'exécution (compilations Windows, Linux et Android
  toutes réussies).
- **Raison** : le `.zip` Windows était envoyé par `actions/upload-artifact` v7 avec
  `archive: false` (type `application/zip`) ; `actions/download-artifact` v8 décompresse tout
  artefact reconnu comme zip (sauf `skip-decompress`) : avec `merge-multiple`, `livrables/`
  recevait le contenu du dossier Release au lieu du fichier. L'APK (zip aussi) part en
  `application/octet-stream` et n'est pas touché.
- **Solution** : `.github/workflows/compilation.yml` : zip Windows envoyé emballé (sans
  `archive: false`, avec `name:` = nom du fichier et `compression-level: 0`) ; le job release
  vérifie ce qu'il reçoit (5 éléments, signatures zip, `unzip -t`, `gzip -t`, `sha256sum -c`).
  Version republiée en 0.5.1-test (une étiquette publiée n'est jamais réutilisée, et relancer un
  job sur `v0.5.0-test` reprendrait l'ancien workflow de cette étiquette).
- **Prévention** : ne jamais envoyer un `.zip` avec `archive: false` s'il est retéléchargé par
  download-artifact ; après chaque étiquette, vérifier que la release existe avec ses 5 fichiers.
- **Statut** : résolu (exécution 46864568642 de `v0.5.1-test` : 6 jobs verts, release créée avec ses 5 fichiers).

### E22 — Publication sur main : conflit dans .gitignore lors de la fusion de dev
- **Date(s)** : 2026-12-02
- **Commande** : (Copilot, worktree de `main`) `git merge --no-ff origin/dev -m "Version 0.5.1 (validée par le client)"`.
- **Erreur** : `CONFLICT (content): Merge conflict in .gitignore` ; la fusion a été annulée au
  premier essai. Au deuxième essai, Copilot a résolu le fichier puis a reçu « Permission denied »
  sur les commandes git suivantes (E18), laissant la fusion en cours dans le worktree.
- **Raison** : `main` ajoute à la fin de `.gitignore` un bloc qui lui est propre (`/.idea/`,
  `/build/`) et `dev` y avait ajouté `bibliotheque_perso.exe.WebView2/` au même endroit.
- **Solution** : garder les deux blocs (celui de `main` puis celui de `dev`). Vérifié par
  l'orchestrateur (aucun marqueur restant, seul fichier en conflit), puis Copilot relancé
  seulement pour `git add .gitignore`, `git commit --no-edit`, l'étiquette et le push.
- **Prévention** : à chaque publication sur `main`, s'attendre à ce conflit si `.gitignore` a
  changé sur `dev` : donner la résolution dans la consigne de Copilot (avec l'outil
  d'écriture limité à `.gitignore`). Si Copilot s'arrête en cours, inspecter le worktree
  (`git status`, conflits restants) et le relancer seulement pour les étapes restantes.
- **Statut** : résolu (`main` = 799aa97, étiquette `v0.5.1`).

### E23 — Android : la mise à jour par l'APK de GitHub est refusée (conflit avec le paquet présent)
- **Date(s)** : 2026-12-02
- **Commande** : (client, téléphone Android) installer `bibliotheque_perso-0.5.2-android.apk`
  de la release `v0.5.2` par-dessus la 0.5.1 installée depuis la release `v0.5.1`.
- **Erreur** : Android arrête l'installation : conflit avec un paquet déjà présent.
- **Raison** : l'APK est signé avec la clé de développement (`signingConfig "debug"` dans
  `android/app/build.gradle.kts`) ; les machines GitHub sont neuves à chaque exécution, donc
  chaque compilation a une clé différente. Android refuse une mise à jour signée par une autre
  clé. Risque déjà décrit dans `docs/DEPLOIEMENT.md` (« Signature de l'APK »), jamais réglé.
- **Solution** : à faire — une clé de publication fixe (keystore), gardée en secret GitHub et
  sauvegardée par le client ; `build.gradle.kts` et `compilation.yml` signent avec elle. Le
  passage à cette clé impose une dernière désinstallation (exporter puis réimporter la
  bibliothèque, progression comprise).
- **Prévention** : ne jamais publier d'APK signé par une clé qui change ; perdre la clé de
  publication empêcherait toute mise à jour future (la sauvegarder hors du PC).
- **Statut** : résolu côté compilation (0.5.4-test signée avec la clé fixe, empreinte vérifiée) ; à confirmer sur téléphone par une mise à jour sans désinstaller à la version suivante.

### E24 — CI : « Certificat de l'APK inattendu (… trouvé : aucun) » à l'étape « Vérifier la signature »
- **Date(s)** : 2026-12-02
- **Commande** : workflow Compilation sur l'étiquette `v0.5.3-test` (exécution 46933332159), job
  Android, étape « Vérifier la signature » (`apksigner verify --print-certs` puis `sed`).
- **Erreur** : `Error: Certificat de l'APK inattendu (attendu 2d39…8b52, trouvé : aucun).`
  Les secrets et la compilation avaient réussi (étapes précédentes vertes).
- **Raison** : (à confirmer avec le journal de l'étape) le `sed` n'attend que la forme
  `Signer #N certificate SHA-256 digest:` (celle d'apksigner 36.0.0 du PC) ; l'apksigner du
  runner écrit la ligne autrement. Le test local avait été fait sur la sortie du PC seulement.
- **Solution** : à faire — reconnaître toute ligne contenant `certificate SHA-256 digest:`,
  dédoublonner, exiger une seule empreinte égale à l'attendue. Nouvelle version 0.5.4-test
  (l'étiquette v0.5.3-test, déjà publiée, n'est pas réutilisée).
- **Prévention** : un contrôle sur la sortie d'un outil doit accepter ses variantes de format
  connues et afficher la sortie brute pour le diagnostic.
- **Statut** : résolu (exécution 46935042527 de `v0.5.4-test` : 6 jobs verts, empreinte reconnue sous la forme « V2 Signer: … »).

### E25 — PowerShell : « ambiguous argument 'YwBvAG0AbQBpAHQA' » avec une révision git `^{commit}`
- **Date(s)** : 2026-12-02 (orchestrateur, puis integrateur-plateformes)
- **Commande** : `git rev-parse v0.5.1^{commit}` (et `v0.5.4-test^{commit}`) sous PowerShell.
- **Erreur** : `fatal: ambiguous argument 'YwBvAG0AbQBpAHQA': unknown revision` ; un argument
  `-encodedCommand` apparaît dans la sortie.
- **Raison** : sans guillemets, PowerShell lit `{commit}` comme un bloc de script et le passe
  à git encodé en base64 avec `-encodedCommand`.
- **Solution** : mettre la révision entre guillemets simples : `git rev-parse 'v0.5.1^{commit}'`.
- **Prévention** : sous PowerShell, toujours entourer de guillemets simples les révisions git
  contenant `^{…}` ou `@{…}`.
- **Statut** : résolu.

### E26 — `bash` lancé depuis PowerShell : « Classe non enregistrée … REGDB_E_CLASSNOTREG »
- **Date(s)** : 2026-12-02 (integrateur-plateformes)
- **Commande** : `bash -c '…'` depuis PowerShell, pour rejouer une étape du workflow.
- **Erreur** : « Classe non enregistrée … Bash/CallMsi/Install/REGDB_E_CLASSNOTREG ».
- **Raison** : `bash.exe` du PATH est le lanceur WSL, et WSL n'est pas installé.
- **Solution** : appeler `C:\Program Files\Git\bin\bash.exe` (Git Bash).
- **Prévention** : pour rejouer du bash de workflow sous Windows, toujours Git Bash par son chemin.
- **Statut** : résolu.

### E27 — Git Bash : `sha256sum` écrit « <hex> *nom » (mode binaire), contrôle de format en échec
- **Date(s)** : 2026-12-02 (integrateur-plateformes)
- **Commande** : `sha256sum "$NOM" > "$NOM.sha256"` puis `grep -Eq "^[0-9a-f]{64}  ${NOM//./\\.}\$"`.
- **Erreur** : le contrôle échoue sans message ; la ligne produite est `<hex> *bibliotheque_perso-…apk`.
- **Raison** : le `sha256sum` de Git Bash travaille en mode binaire (`*` au lieu du second
  espace) ; et `` entre guillemets doubles ne produit pas d'antislash.
- **Solution** : écrire la ligne avec `printf '%s  %s\n'` à partir du seul hash, valider le hash
  par `[[ =~ ^[0-9a-f]{64}$ ]]`, puis `sha256sum -c`.
- **Prévention** : ne pas dépendre du format exact de sortie de `sha256sum` (varie selon la
  plateforme) ; construire la ligne soi-même.
- **Statut** : résolu.

### E28 — Dart : `Uri.parse` efface `..`, `%2e%2e` et le port `:443` (contrôle d'adresse contournable)
- **Date(s)** : 2026-12-02 (developpeur-sources, relecture 0.5.5)
- **Commande** : contrôle des adresses de fichiers de release (`lib/sources/client_mise_a_jour_github.dart`)
  par `Uri.parse` puis `pathSegments` / `hasPort`.
- **Erreur** : une adresse `https://github.com:443/Zerma1/x/../BibliothequePerso/…` ou avec
  `%2e%2e` devient, après analyse, identique à une adresse valide : le contrôle l'accepte.
- **Raison** : `Uri.parse` normalise le chemin (supprime `.` et `..`, y compris encodés) et
  retire le port par défaut du schéma.
- **Solution** : contrôler aussi le texte brut : préfixe exact `https://github.com/`, chaque
  segment décodé par `Uri.decodeComponent` sans `.`, `..`, `/` ni `\` ; segments
  attendus comparés un à un ; refus de `hasPort`, `userInfo`, requête et fragment.
- **Prévention** : pour un contrôle de sécurité sur une adresse, ne jamais se fier seulement à
  l'`Uri` normalisée.
- **Statut** : résolu.

### E29 — `flutter analyze` : `unintended_html_in_doc_comment` et import inutilisé (developpeur-sources, #9)
- **Date(s)** : 2026-12-02
- **Commande** : `flutter analyze`.
- **Erreur** : 1 `unused_import` (`rapport_erreur_source.dart`) et 6 `unintended_html_in_doc_comment`.
- **Raison** : `masquerDonneesSensibles` vient de `modeles/journal.dart`, déjà importé ; des
  chevrons `<…>` hors backticks dans des commentaires `///` sont lus comme du HTML.
- **Solution** : import retiré ; chevrons mis entre backticks ou reformulés.
- **Prévention** : dans un `///`, écrire `<nom>` toujours entre backticks.
- **Statut** : résolu.

### E30 — `non_abstract_class_inherits_abstract_member` dans un faux service des tests d'interface
- **Date(s)** : 2026-12-02 (developpeur-services, #10)
- **Commande** : `flutter analyze`.
- **Erreur** : « Missing concrete implementation of 'ServiceAjoutSite.detecterTypesPlausibles' …
  test\etat\outils_tests_etat.dart:994:7 ».
- **Raison** : le faux service des tests d'interface implémente (`implements`) toute la classe
  `ServiceAjoutSite` : toute nouvelle méthode d'instance publique le casse.
- **Solution** : méthode rendue statique (détecteur en paramètre).
- **Prévention** : avant d'ajouter une méthode publique à un service, chercher ses faux
  (`implements <Service>`) dans `test/` ; préférer une méthode statique ou prévenir
  `developpeur-interface`/`testeur-qualite` de compléter le faux.
- **Statut** : résolu.
- **Récidive (2026-12-06, developpeur-services, #21)** : `flutter analyze` → `non_abstract_class_inherits_abstract_member` (`test/etat/outils_tests_etat.dart:82` et `:1146`) et `invalid_override` (`:1279`) après ajout de méthodes à `ServiceBibliotheque`/`ServiceTelechargement` et nouvelle signature de `chargerFile`. Méthodes d'instance gardées (une extension appelée sur un faux lirait les dépôts privés). Solution : faux complétés dans le paquet E17 par l'agent, reportés par l'orchestrateur.

### E31 — Interface 0.6.0 : erreurs de l'agent developpeur-interface (#9, #10)
- **Date(s)** : 2026-12-02 (developpeur-interface)
- **Commande** : `flutter analyze`, puis `flutter test test/ecrans test/etat` (paquet E17).
- **Erreurs** : (1) `const_with_non_const` sur un widget `const` construit avec un texte
  calculé ; (2) un test d'écran obsolète attendait l'ancien retour de `ajouterSite` ; (3)
  « Expected: exactly one matching candidate, Found 2 » : le même texte figurait dans la
  précision et dans la fenêtre « Ajout terminé » ; (4) le faux service des tests ne remplissait
  pas `urlTitreRetrouvee`, la fenêtre n'apparaissait pas.
- **Raison** : changement de signature (`ajouterSite` renvoie `ResultatAjoutTitre`) et textes
  partagés entre deux widgets visibles en même temps.
- **Solution** : `const` retiré ; test mis à jour au nouveau retour ; recherche du texte
  rendue non ambiguë ; faux service complété (`urlTitreRetrouvee`, `siteAjoute`).
- **Prévention** : après un changement de type de retour d'un état, chercher ses usages dans
  `test/` ; pour un texte affiché deux fois, chercher dans le widget parent précis.
- **Statut** : résolu.

### E32 — Copilot CLI : écriture Git refusée « sans approbation interactive »
- **Date(s)** : 2026-12-03 (orchestrateur, publication 0.6.0)
- **Commande** : `copilot -p "<consigne longue : commit, push, worktree, fusion, étiquette>"
  -s --no-ask-user --allow-tool='shell(git:*)' --deny-tool='write' --add-dir <scratchpad>` ;
  puis la même consigne réduite au commit et au push.
- **Erreur** : « L'écriture Git a été refusée par l'environnement sans possibilité
  d'approbation interactive » (rien fait) ; au second essai, commit fait mais « git push origin
  dev a été bloqué par une permission nécessitant une approbation interactive ».
- **Raison** : probable — Copilot enchaîne parfois plusieurs commandes dans une seule ligne
  (`git add … && git commit …`, `cd … ; git …`) : la ligne ne correspond plus à
  `shell(git:*)` et, avec `--no-ask-user`, elle est refusée.
- **Solution** : consignes courtes qui demandent explicitement « chaque commande seule, une par
  une » (push seul, puis publication en 5 commandes `git -C <worktree> …` numérotées) : tout
  a réussi.
- **Prévention** : toujours écrire la consigne Copilot comme une liste numérotée de commandes
  git à lancer séparément, avec `git -C <dossier>` au lieu de `cd`.
- **Statut** : contourné.

### E33 — Test « sous Windows » : `Theme.of(context).platform` reste `android`
- **Date(s)** : 2026-12-04 (developpeur-interface, 0.6.1)
- **Commande** : `flutter test test/ecrans test/widgets` (paquet E17).
- **Erreur** : « Expected: exactly one matching candidate, Found 0 widgets with type "AppBar" »
  (`test/ecrans/ecran_lecteur_test.dart:178`) ; le test passait seul, échouait dans le fichier.
- **Raison** : le code testait `Theme.of(context).platform`, figé à la création du thème de
  l'application (réutilisé d'un test à l'autre) malgré `debugDefaultTargetPlatformOverride`.
- **Solution** : tester `defaultTargetPlatform` (`package:flutter/foundation.dart`).
- **Prévention** : pour un comportement propre à une plateforme, lire `defaultTargetPlatform`
  (ou `Platform.isX` hors tests), pas la plateforme du thème ; remettre l'override à `null`
  par `addTearDown` juste après l'affectation.
- **Statut** : résolu.

### E34 — `undefined_identifier` : `defaultTargetPlatform` absent de `material_ui`
- **Date(s)** : 2026-12-04 (developpeur-interface, 0.6.1)
- **Commande** : `flutter analyze`, puis `flutter test`.
- **Erreur** : « Undefined name 'defaultTargetPlatform' » ; à `flutter test`, « The Dart
  compiler exited unexpectedly » sur plusieurs fichiers.
- **Raison** : `package:material_ui/material_ui.dart` n'exporte pas `defaultTargetPlatform` ;
  l'erreur de compilation faisait tomber tous les fichiers de test qui importent l'écran.
- **Solution** : importer `package:flutter/foundation.dart`.
- **Prévention** : devant une série de « Dart compiler exited unexpectedly », lancer d'abord
  `flutter analyze` : c'est souvent une simple erreur de compilation.
- **Statut** : résolu.

### E35 — Copilot CLI : erreur 504 du serveur GitHub en posant une étiquette
- **Date(s)** : 2026-12-06 (orchestrateur, étiquetage des tickets)
- **Commande** : `copilot -p <consigne_tickets.md> -s --no-ask-user --add-github-mcp-toolset issues
  --add-github-mcp-toolset labels --allow-tool='github-mcp-server' --deny-tool='write'
  --deny-tool='shell'`.
- **Erreur** : première tentative d'étiquetage du ticket #17 en erreur 504 (passerelle GitHub).
- **Raison** : indisponibilité passagère de l'API GitHub.
- **Solution** : Copilot a réessayé seul, avec succès ; résultat vérifié par l'API publique
  (`/issues?state=all`).
- **Prévention** : toujours vérifier les étiquettes par l'API publique après un passage de
  Copilot sur les tickets.
- **Statut** : résolu.

### E36 — 0.6.2 : erreurs des agents services et interface (#20, #21, #22)
- **Date(s)** : 2026-12-06 (developpeur-services, developpeur-interface)
- **Commandes et erreurs** :
  1. `flutter analyze` → « The element type 'dynamic' can't be assigned to the list type
     'String' » (`lib/services/dossier_chapitres.dart:147`) : `dossiers ?? const []` donnait une
     liste `dynamic` → `if (dossiers != null) for (...)`.
  2. `flutter test test/ecrans/ecran_bibliotheque_grande_test.dart` → « dependOnInheritedWidget
     OfExactType<_ViewScope>() … was called before _EtatImageCouverture.initState() completed » :
     `Scrollable.recommendDeferredLoadingForContext` lit `View.of` → décision déplacée dans
     `didChangeDependencies` (une seule fois, drapeau).
  3. `flutter test` → « The field '_BibliothequeLente.retenue' has type 'Completer<void>', which
     does not match … 'Completer<void>?' » : nom déjà pris par `FauxServiceBibliotheque.retenue`
     → renommé `retenueDetails`.
  4. Test bloqué : un `Completer` créé dans `setUp` n'était jamais vu par `tester.pump` (hors de
     la zone au temps simulé) → le créer dans le corps du `testWidgets`.
  5. `flutter analyze` → `prefer_initializing_formals` sur `LimiteurRelectures` → paramètres
     nommés privés (`required this._relire`).
  6. Tests des emplacements Android : « does not contain 'Carte SD…' », « Bad state: No
     element » : un seul dossier externe = stockage de l'appareil → tests avec deux dossiers.
- **Prévention** : ne pas lire un `InheritedWidget` dans `initState` ; créer les `Completer`
  des tests de widgets dans le corps du test ; typer explicitement les listes par défaut.
- **Statut** : résolu.

### E37 — Remplacement global par script : une aide qui s'appelle elle-même
- **Date(s)** : 2026-12-06 (developpeur-services, corrections de la relecture 0.6.2)
- **Commande** : remplacement par expression régulière (PowerShell) de `_occupationEnCache = null;`
  par `_oublierOccupation();` dans `lib/services/service_telechargement.dart`.
- **Erreur** : la ligne à l'intérieur de `_oublierOccupation` a aussi été remplacée : récursion
  infinie (repérée à la relecture du `git diff`, avant tout test).
- **Raison** : le motif touchait toutes les occurrences, y compris le corps de l'aide.
- **Solution** : corps de l'aide rétabli à la main, vérifié par `git diff`.
- **Prévention** : pour remplacer des appels par une nouvelle aide, exclure sa définition (ou
  utiliser l'outil Edit occurrence par occurrence) et relire le diff.
- **Statut** : résolu.

### E38 — PowerShell : `ParserError` sur une apostrophe dans une chaîne
- **Date(s)** : 2026-12-08
- **Symptôme** : commande PowerShell interrompue avant exécution par `ParserError` ; la chaîne
  entre apostrophes simples contenait `l'index`. Le texte complet de la commande et du message
  n'a pas été fourni.
- **Cause racine** : en PowerShell, une apostrophe simple termine une chaîne délimitée par des
  apostrophes simples ; l'apostrophe de `l'index` ferme donc la chaîne prématurément et rend la
  suite de la commande syntaxiquement invalide.
- **Solution appliquée** : doubler l'apostrophe littérale (`'l''index'`) ou employer une chaîne
  à guillemets doubles si l'interpolation convient.
- **Prévention** : dans une chaîne PowerShell à apostrophes simples, doubler chaque apostrophe
  interne ; relire la commande complète pour vérifier les délimiteurs avant exécution.
- **Statut** : résolu.

### E39 — `git rm --cached` : fichier absent de la branche
- **Date(s)** : 2026-12-08
- **Symptôme** : `git rm --cached -- .idea/workspace.xml` dans un worktree de `main` :
  `fatal: pathspec ... did not match any files`.
- **Cause racine** : `.idea/workspace.xml` n'est pas suivi sur `main`, donc le chemin ne correspond
  à aucun fichier indexé dans cette branche.
- **Solution appliquée** : vérifier si le fichier est suivi sur la branche concernée avant de le
  retirer de l'index.
- **Prévention** : vérifier l'état du fichier branche par branche avant tout `git rm --cached`.
- **Statut** : résolu.

### E40 — PowerShell : référence de variable ambiguë avant `:`
- **Date(s)** : 2026-12-08
- **Symptôme** : commande de vérification finale interrompue en analyse : « La référence de
  variable n'est pas valide » sur `$branche:.gitignore`.
- **Cause racine** : le `:` immédiatement après le nom de variable est interprété comme faisant
  partie d'une référence de variable qualifiée.
- **Solution appliquée** : concaténer (`'origin/' + $branche + ':.gitignore'`) ou délimiter la
  variable (`${branche}:.gitignore`).
- **Prévention** : délimiter les variables PowerShell interpolées suivies d'un deux-points.
- **Statut** : résolu (aucun effet de bord).


### E41 — Publication refusée par le contrôle automatique des permissions
- **Date(s)** : 2026-12-08
- **Commande** : consigne Copilot `git worktree add … test`, `merge`, `tag -a v0.7.0`, `push origin test --follow-tags` (lancée par l'orchestrateur).
- **Erreur** : « Permission for this action was denied by the Claude Code auto mode classifier » (action jugée destructrice ou non voulue).
- **Raison** : publier (étiquette + push sur `test`, puis `main`) sort du cadre de `dev` ; sans accord explicite du client dans le message en cours, le contrôle bloque.
- **Solution** : demander l'accord du client pour ces actions précises ; relancée à l'identique après son accord, la publication a réussi.
- **Prévention** : avant toute publication, rappeler au client les actions exactes (étiquette, branches) et obtenir son accord dans la conversation.
- **Statut** : résolu.

### E42 — Agents interrompus par la limite d'utilisation (5 h)
- **Date(s)** : 2026-12-08
- **Commande** : trois agents (données, sources, services) relancés par SendMessage pour les correctifs de sécurité de la 0.7.1.
- **Erreur** : « Agent terminated early due to an API error: You've hit your 5-hour limit » (HTTP 429).
- **Raison** : limite d'utilisation du compte atteinte pendant que trois agents travaillaient en parallèle.
- **Solution** : après la remise à zéro, chaque agent a été relancé par SendMessage (« reprends où tu t'es arrêté ») ; travail conservé, aucun fichier perdu.
- **Prévention** : surveiller la consommation (règle client : seul jusqu'à 50 %, puis demander) ; éviter de lancer trois agents lourds en fin de fenêtre.
- **Statut** : résolu.

### E43 — `flutter build windows` impossible en local (récidive d'E16)
- **Date(s)** : 2026-12-13
- **Commande** : `flutter build windows` (integrateur-plateformes, validation de `windows/runner/etat_reseau.cpp`, 0.8.0).
- **Erreur** : « Unable to find suitable Visual Studio toolchain ».
- **Raison** : Visual Studio Build Tools toujours absent du PC (E16/E19 ouverts).
- **Solution** : compilation Windows validée par la CI GitHub (exécution manuelle du workflow « Compilation » sur `dev`, lancée par Copilot avec la boîte à outils `actions`).
- **Prévention** : pour tout code natif Windows, prévoir la vérification par la CI tant que le client n'a pas réinstallé les Build Tools (commande winget dans E16).
- **Statut** : contourné.

### E44 — CI Windows : `setup.sh: line 54: unzip: command not found` (étape « Installer Flutter »)
- **Date(s)** : 2026-12-13 (lancement manuel 49101016796 sur `dev`) ; la compilation de l'étiquette v0.7.1 (2026-12-09) passait.
- **Commande** : workflow `.github/workflows/compilation.yml`, job « Windows », étape « Installer Flutter » (`subosito/flutter-action@1a449444…`, v2.23.0).
- **Erreur** : `setup.sh: line 54: unzip: command not found`, code 127.
- **Cause racine** : sans Flutter en cache, l'action télécharge le .zip de Flutter et l'ouvre avec `unzip`. Depuis l'image 20261207.335 (windows-2025-vs2026 et windows-2022), Git for Windows 2.56.1.windows.2 ne fournit plus `C:\Program Files\Git\usr\bin\unzip.exe` (actions/runner-images#15504, subosito/flutter-action#408). La v0.7.1 avait sans doute trouvé Flutter en cache ; un lancement sur `dev` ne voit pas le cache de l'étiquette (cache propre à chaque ref) et télécharge.
- **Solution appliquée** : étape « Remplacer unzip absent (tar.exe de Windows) » avant « Installer Flutter » : si `unzip` manque, un petit script `unzip` (accepte seulement `[-q] [-o] ARCHIVE -d DOSSIER`) confie l'extraction au `tar.exe` de Windows (bsdtar), comme le correctif proposé en amont (flutter-action#409). Rien n'est téléchargé. Écartés : ajouter `Git\usr\bin` au PATH (unzip n'y est plus), épingler `windows-2022`/`windows-2025` (images touchées aussi), `choco install unzip` (paquet tiers non épinglé).
- **Prévention** : retirer l'étape quand l'action épinglée sait se passer d'unzip (#409 fusionné, SHA mis à jour). Une compilation verte peut venir d'un cache : un changement d'image du runner ne se voit qu'au premier téléchargement sans cache.
- **Statut** : contourné, confirmé le 2026-12-13 (exécution 49103574173 sur `dev` : Windows, Linux et Android compilés).

### E45 — Tests locaux : Error when reading 'lib/stub_natif.dart' après une recopie
- **Date(s)** : 2026-12-13 (0.8.1).
- **Commande** : `robocopy <projet>\lib <scratchpad>\paquet_test_interface\lib /MIR /XF main.dart` puis `flutter test`.
- **Erreur** : tous les fichiers de test échouent au chargement : `lib/main.dart:18:8: Error: Error when reading 'lib/stub_natif.dart'`.
- **Cause racine** : dans le paquet de test, la copie de `main.dart` importe un bouchon `lib/stub_natif.dart` (à la place de tray_manager et launch_at_startup, contournement d'E16). `/MIR` supprime dans la cible tout fichier absent de la source : le bouchon, qui n'existe pas dans le projet, a été effacé. `/XF` protégeait `main.dart` mais pas le bouchon.
- **Solution appliquée** : bouchon recopié depuis `scratchpad\stub_natif.dart` et recopie avec `/XF main.dart stub_natif.dart` ; 2795 tests réussis.
- **Prévention** : dans un paquet de test qui a des fichiers propres (bouchons), toujours les lister dans `/XF` de la recopie `/MIR`.
- **Statut** : résolu.

### E46 — Copilot CLI : « Permission denied because no interactive user response was available »
- **Date(s)** : 2026-12-13 (publication de la v0.8.1).
- **Commande** : `copilot -p … -s --no-ask-user --allow-tool='shell(git:*)' --deny-tool='write' --add-dir <scratchpad>`, étape `git rev-parse v0.8.1^{commit}^2` puis, dans deux nouveaux appels, `git log -1 --format=%P v0.8.1`, `git worktree remove …`, `git show -s --pretty=parents v0.8.1`.
- **Erreur** : Copilot refuse d'exécuter la commande (« Permission denied because no interactive user response was available ») ; les étapes 1 à 6 du même appel (fetch, worktree add, fusions, étiquette, push) avaient réussi.
- **Cause racine** : non établie. Piste : Copilot ne reconnaît pas comme `git` une commande contenant `^{…}`, `%` ou `;` (enchaînement de plusieurs commandes dans une seule ligne) et demande alors une approbation, impossible avec `--no-ask-user`.
- **Solution appliquée** : vérification en lecture seule (`git rev-parse`, `git worktree list`) et `git worktree remove` du dossier temporaire faits directement par l'orchestrateur (aucune écriture dans le dépôt). Étiquette vérifiée : v0.8.1^2 = b8a2915.
- **Prévention** : dans les consignes à Copilot, une seule commande par étape, sans `^{}`, `%` ni `;` ; pour vérifier le 2e parent, `git rev-parse v0.8.1^2` suffit (étiquette annotée déréférencée par `^2`).
- **Statut** : contourné.

### E47 — Test instable : « une mise à jour retardée part une fois l'intervalle écoulé »
- **Date(s)** : 2026-12-13 (suite complète de la 0.8.2, 6 min 18 s).
- **Commande** : `flutter test` dans `scratchpad\paquet_test_interface` (suite complète).
- **Erreur** : `test/services/notification_telechargement_test.dart` : échec du test cité ; le même fichier passe seul trois fois de suite.
- **Cause racine** : le test vérifiait qu'aucune mise à jour de la notification n'était partie moins de 150 ms après la fin du chapitre 1 (minuteur réel). Machine chargée par la suite complète : plus de 150 ms s'écoulaient avant la vérification.
- **Solution appliquée** : intervalle porté à 1 s dans ce test (la vérification a une large marge).
- **Prévention** : dans les tests à minuteur réel, garder une marge d'au moins un ordre de grandeur entre le délai attendu et le temps d'exécution normal (quelques millisecondes).
- **Statut** : résolu.

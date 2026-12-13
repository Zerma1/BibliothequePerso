# CLAUDE.md

Application Flutter personnelle (Windows, Linux, Android) qui regroupe les mangas et livres
suivis sur plusieurs sites de lecture. Tout le projet est en **français** : réponses, code
métier, commentaires, noms de tests.

## Documents de référence (font autorité)

- [PLAYBOOK.md](PLAYBOOK.md) : architecture, modèle de données, règles réseau, feuille de
  route. **À lire avant d'écrire du code.** En cas de conflit, le playbook gagne ; le
  modifier demande la validation du client.
- [CONVENTIONS_NOMMAGE.md](CONVENTIONS_NOMMAGE.md) : nommage français sans accents,
  préfixes (`Ecran`, `Etat`, `Service`, `Depot`, `Source`, `Erreur`), verbes
  (`recuperer` = réseau, `charger` = base/disque, `enregistrer` = écriture en base).
- [README.md](README.md) : installation et commandes.

Ne pas recopier ces documents ici : les lire au besoin.

## Rôle de la session principale : orchestrateur

L'utilisateur est le **client** (il valide les livrables et arbitre les choix produit).
La session principale découpe le travail et délègue aux agents de `.claude/agents/`, chacun
limité à son scope :

| Agent | Scope en écriture |
|-------|-------------------|
| `integrateur-plateformes` | `pubspec.yaml`, `analysis_options.yaml`, `lib/main.dart`, `android/`, `windows/`, `linux/`, `assets/`, `.github/` (compilation automatique) |
| `developpeur-donnees` | `lib/modeles/`, `lib/donnees/` (+ tests) |
| `developpeur-sources` | `lib/sources/` (+ tests, HTML enregistrés) |
| `developpeur-services` | `lib/services/` (+ tests) |
| `developpeur-interface` | `lib/ecrans/`, `lib/widgets/`, `lib/etat/` (+ tests) |
| `testeur-qualite` | `test/` uniquement |
| `relecteur-code` | lecture seule |
| `analyste-erreurs` | `docs/JOURNAL_ERREURS.md` (diagnostic d'erreurs, lecture du reste) |

- `lib/services/` et `test/services/` : écrits par `developpeur-services` (créé le 2026-11-15
  à la demande du client, pour que l'orchestrateur reste disponible). L'orchestrateur garde
  l'assemblage et les décisions, et délègue le travail lourd.
- Cycle : agent spécialiste → `testeur-qualite` → `relecteur-code` → présentation au client.
- Un nouvel agent ou un nouveau paquet pub.dev : proposer au client avant de l'ajouter.
- Économie de tokens : pour une petite modification évidente, l'orchestrateur peut la faire
  lui-même plutôt que lancer toute la chaîne d'agents ; le dire au client.

## Règles qui reviennent souvent

- Dépendances : `ecrans/widgets → etat → services → donnees, sources → modeles`, jamais
  dans l'autre sens.
- Seul `ClientHttpPoli` importe `package:http` (1 s entre requêtes par domaine).
- Aucun appel réseau réel dans les tests ; SQL toujours paramétré ; migrations jamais
  modifiées après livraison.
- Ne jamais inventer d'API : en cas de doute, commentaire `// LIMITE :`.
- `flutter analyze` doit donner 0 problème avant toute livraison.

## Branches et versions (détail : PLAYBOOK.md section 12)

- **On code uniquement sur `dev`**, et on y teste en local. `test` reçoit les versions de
  test (`X.Y.Z`, release en pré-version) à essayer par le client ; `main` sert seulement à publier les versions
  validées par le client. Ne jamais commiter sur `test` ni sur `main` : procédure dans
  `docs/DEPLOIEMENT.md`.
- Sauvegarde de `dev` (règle du client, 2026-12-02) : l'orchestrateur fait commiter et pousser
  `dev` par Copilot **après chaque lot terminé** (agent fini, `flutter analyze` à 0) ; en filet
  de sécurité, la tâche planifiée Windows « BibliothequePerso - push dev » lance
  `outils/sauvegarde_dev.ps1` chaque heure (commit « Sauvegarde automatique : … » si dev a
  changé ; journal dans `%LOCALAPPDATA%\bibliotheque_perso_sauvegarde_dev.log`).
- Versions de test (règle du client, 2026-12-02) : **plus jamais de suffixe « -test »**. Une
  version de test est `X.Y.Z` avec l'étiquette `vX.Y.Z` posée sur `test` (release en
  pré-version) ; Z+1 à chaque correction, une étiquette n'est jamais réutilisée ; toujours
  accompagnée de `testUtilisateur/plan_de_tests_vX.Y.Z.md` ; le client est prévenu quand elle
  est prête. Validation : `dev` fusionné dans `main` **sans nouvelle étiquette**, la release
  du même numéro est promue en version publiée par la compilation GitHub. Étiquettes `-test`
  historiques jusqu'à `v0.5.4-test`.
- Versions au format `X.Y.Z` : X = rupture, Y = nouvelle fonctionnalité, Z = correction ou
  version de test. Dans `pubspec.yaml` : `version: X.Y.Z+N`.

## Environnement

- Windows 11, PowerShell, IntelliJ (plugins Dart + Flutter). Flutter SDK dans `D:\dev\flutter`,
  Android SDK dans `D:\dev\android-sdk` ; caches pub et Gradle sur `D:\dev\`.
- La version Linux ne se compile que sous Linux ou WSL2.
- Commandes : `flutter pub get`, `flutter analyze`, `flutter test`, `flutter run -d windows`,
  `flutter build windows`, `flutter build apk --release`.

## État actuel (2026-12-02)

- `main` : **0.7.1** publiée le 2026-12-13 (validée par le client, fusion de `6020fed`, commit `2ed0fe7` ; #19 « Lus récemment », sites par API). Avant : **0.7.0** publiée directement le 2026-12-08 (décision du client : #15 urgent, sans pré-version d'essai). Avant : **0.6.2** validée et fusionnée le 2026-12-08 (`4472eb0`) ; **0.5.6** publiée le 2026-12-03 (validée par le client ; fusion de `0613ec1`, 2e parent
  de l'étiquette v0.5.6, commit `7f84bf9`, sans étiquette). Précédente : 0.5.4.
- `test` : **0.8.2** (2026-12-13 ; case « Téléchargés » visible sur téléphone, demande des notifications au premier démarrage Android ; commit dev `92dd4d0`) ; avant : **0.8.1** (2026-12-13 ; réglage « Télécharger automatiquement en arrière-plan » activé par défaut, case « Téléchargés » ; commit dev `b8a2915`) ; avant : **0.8.0** (2026-12-13 ; notification Android, connexion limitée sur PC, filtre « Téléchargés ») ; avant : **0.7.1** (2026-12-09) ; avant : **0.6.2** (2026-12-06 ; #20, #21, #22) ; avant : **0.6.1** (2026-12-04 ; tickets #14, #16, #18, lecture plein écran ; plan
  `testUtilisateur/plan_de_tests_v0.6.1.md`) ; avant : 0.6.0 (#9, #10), 0.5.6 (ticket #17, export Android), 0.5.5 (réglage « versions de test » et installation directe de l'APK sous Android), 0.5.4, première version sans « -test » ; la 0.5.3-test n'a pas eu de release, E24 ; APK signé avec la clé de publication fixe, E23 ; clé
  dans `D:\dev\cles_android`, secrets GitHub `ANDROID_KEYSTORE_BASE64` et
  `ANDROID_KEYSTORE_PASSWORD`).
  Plus tard : #14/#16 (lecteur web), #15 (téléchargement en Wi-Fi seulement).
- Publication sur `main` : `main` n'est pas un ancêtre de `test` (commits `livraisons/`) ;
  on fusionne `dev` dans `main` avec `--no-ff` (comme 0.3.3 et 0.4.1).
- Plateformes : Windows d'abord ; Android puis Linux seulement après validation.
- Suivi des tâches dans `docs/TACHES_EN_COURS.md`.

## Pièges connus

Avant de déboguer une erreur, lire `docs/JOURNAL_ERREURS.md` (erreurs déjà rencontrées,
cause et solution). **Chaque** erreur (commande locale, CI, Copilot, agent) y est notée avec
commande, erreur, raison et solution (règle du client, 2026-12-02), par `analyste-erreurs` ou,
pour une erreur simple, directement par l'orchestrateur.


- Flutter 3.50 : les widgets Material s'importent avec `package:material_ui/material_ui.dart`
  (et non `package:flutter/material.dart`).
- `flutter build windows` exige le **mode développeur** de Windows (liens symboliques des
  plugins).
- Les sous-agents ne voient pas toujours `D:\dev\flutter\bin` dans leur PATH : l'ajouter en
  tête de commande si `flutter` est introuvable.
- Les chaînes Dart contenant une apostrophe s'écrivent entre guillemets doubles
  (`"l'anglais"`) : voir E1 du journal des erreurs.
- Dans les paramètres des outils Edit/Write (décodés comme du JSON), un échappement
  Unicode antislash-u est transformé en caractère avant l'écriture : pour garder un
  échappement dans un fichier, utiliser `\x..` et vérifier les octets (voir E7).
- Le C++ Windows est compilé avec `/utf-8` (`windows/CMakeLists.txt`) : ne pas retirer
  cette option, sinon les accents des textes natifs sont abîmés.
- Toute requête vers un serveur MangaDex (`mangadex.org`, `*.mangadex.org`,
  `*.mangadex.network`) envoie le User-Agent de l'application : avec un User-Agent de
  navigateur, MangaDex renvoie une page anti-robot HTML (code 200) au lieu de l'image (E10).
  Un essai réel d'image vérifie le type des octets, pas seulement leur présence.
- `dart format` seulement sur les fichiers qu'on a modifiés, jamais sur un dossier entier
  (sinon des fichiers d'autres agents sont reformatés : E12).
- Le cache pub utilisé est `D:\dev\pub-cache` (vérifié dans `.dart_tool/package_config.json`
  le 2026-11-19). Le cache Kotlin incrémental plantait entre deux disques : d'où
  `kotlin.incremental=false` dans `android/gradle.properties` (à garder).
- `flutter build windows` exige `nuget.exe` dans le PATH depuis le navigateur intégré
  (installé par winget : `C:\Users\bapti\AppData\Local\Microsoft\WinGet\Links`).
- Navigateur intégré (`flutter_inappwebview`, bêta épinglée) : jamais de vue web sous Linux
  (paquet local vide `paquets/flutter_inappwebview_linux_vide` via `dependency_overrides`) ;
  tester `Platform.isAndroid || Platform.isWindows` avant de créer `InAppWebView`.

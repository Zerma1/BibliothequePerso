// Tests de ServiceMiseAJourApplication : base en mémoire, faux client GitHub,
// dossier temporaire et faux lanceur ; aucun appel réseau, aucun processus
// lancé.

import 'dart:async';
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/services/service_mise_a_jour_application.dart';
import 'package:bibliotheque_perso/sources/client_mise_a_jour_github.dart';
import 'package:bibliotheque_perso/sources/empreinte_sha256.dart';
import 'package:bibliotheque_perso/sources/erreur_source.dart';
import 'package:bibliotheque_perso/sources/limite_github.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';

/// Contenu écrit par le faux client pour chaque fichier téléchargé.
const List<int> _contenu = <int>[1, 2, 3];

/// Empreinte annoncée par le faux client : celle de [_contenu], pour que la
/// revérification sur le disque du service l'accepte.
final String _empreinte = calculerSha256(_contenu);

/// Faux client : réponses programmées, appels comptés, fichier écrit sur le
/// disque comme le vrai client.
class _FauxClient implements ClientMiseAJourGithub {
  ReleaseApplication? release;
  List<ReleaseApplication> releases = <ReleaseApplication>[];
  Object? erreur;
  Object? erreurTelechargement;
  Completer<void>? attente;
  int appelsVersion = 0;
  int appelsListe = 0;
  int appelsEmpreinte = 0;
  int appelsTelechargement = 0;
  String? nomEmpreinteDemande;
  String? cheminDemande;

  /// Octets écrits sur le disque (simule un fichier modifié après la
  /// vérification du flux s'il diffère de [_contenu]).
  List<int> contenuEcrit = _contenu;

  @override
  Future<ReleaseApplication?> recupererDerniereVersion() async {
    appelsVersion++;
    await attente?.future;
    final e = erreur;
    if (e != null) throw e;
    return release;
  }

  @override
  Future<List<ReleaseApplication>> recupererReleases() async {
    appelsListe++;
    await attente?.future;
    final e = erreur;
    if (e != null) throw e;
    return releases;
  }

  @override
  Future<String> recupererEmpreinteAttendue(
    Uri url, {
    String? nomFichierAttendu,
  }) async {
    appelsEmpreinte++;
    nomEmpreinteDemande = nomFichierAttendu;
    return _empreinte;
  }

  @override
  Future<File> telechargerInstallateur(
    Uri url,
    String cheminDestination, {
    required String empreinteAttendue,
    int? tailleAttendue,
    int tailleMax = 0,
    ProgressionTelechargement? progression,
  }) async {
    appelsTelechargement++;
    cheminDemande = cheminDestination;
    await attente?.future;
    final e = erreurTelechargement;
    if (e != null) throw e;
    progression?.call(3, 3);
    return File(cheminDestination).writeAsBytes(contenuEcrit);
  }
}

/// Release de test : [version] (`X.Y.Z`), étiquette `v<version><suffixe>`.
ReleaseApplication _release(
  String version, {
  bool telechargeable = true,
  bool preVersion = false,
  String suffixe = '',
  bool apk = false,
  bool empreinteApk = false,
}) {
  final v = VersionApplication.analyser(version)!;
  final etiquette = 'v$version$suffixe';
  final dossier =
      'https://github.com/Zerma1/BibliothequePerso/releases/download/'
      '$etiquette/';
  final exe = 'bibliotheque_perso-$version$suffixe-installation.exe';
  final nomApk = 'bibliotheque_perso-$version$suffixe-android.apk';
  return ReleaseApplication(
    etiquette: etiquette,
    version: v,
    nom: 'Version $version',
    notes: '',
    datePublication: DateTime.utc(2026, 11, 27),
    urlPage:
        'https://github.com/Zerma1/BibliothequePerso/releases/tag/$etiquette',
    installateur: telechargeable
        ? FichierRelease(nom: exe, url: Uri.parse('$dossier$exe'), taille: 3)
        : null,
    fichierEmpreinte: telechargeable
        ? FichierRelease(
            nom: '$exe.sha256',
            url: Uri.parse('$dossier$exe.sha256'),
            taille: 1,
          )
        : null,
    preVersion: preVersion,
    apk: apk
        ? FichierRelease(
            nom: nomApk,
            url: Uri.parse('$dossier$nomApk'),
            taille: 3,
          )
        : null,
    fichierEmpreinteApk: apk && empreinteApk
        ? FichierRelease(
            nom: '$nomApk.sha256',
            url: Uri.parse('$dossier$nomApk.sha256'),
            taille: 1,
          )
        : null,
  );
}

/// Faux canal d'installation Android : réponses programmées, appels notés.
class _FauxCanal implements CanalInstallationApk {
  bool autorise = true;
  bool reglageOuvert = true;
  Object? erreurPeutInstaller;
  Object? erreurInstallation;
  Object? erreurReglage;
  final List<String> appels = <String>[];
  final List<String> chemins = <String>[];

  @override
  Future<bool> peutInstaller() async {
    appels.add('peutInstaller');
    final e = erreurPeutInstaller;
    if (e != null) throw e;
    return autorise;
  }

  @override
  Future<bool> ouvrirReglageSourcesInconnues() async {
    appels.add('reglage');
    final e = erreurReglage;
    if (e != null) throw e;
    return reglageOuvert;
  }

  @override
  Future<void> installerApk(String cheminAbsolu) async {
    appels.add('installer');
    chemins.add(cheminAbsolu);
    final e = erreurInstallation;
    if (e != null) throw e;
  }
}

void main() {
  late Database base;
  late DepotParametres depot;
  late _FauxClient client;
  late Directory temporaire;
  late DateTime maintenant;
  late List<List<String>> lancements;
  late _FauxCanal canal;

  setUp(() async {
    base = await ouvrirBaseDeTest();
    depot = DepotParametres(base);
    client = _FauxClient();
    canal = _FauxCanal();
    temporaire = await Directory.systemTemp.createTemp('service_maj_');
    maintenant = DateTime.utc(2026, 11, 27, 12);
    lancements = <List<String>>[];
  });

  tearDown(() async {
    await base.close();
    if (await temporaire.exists()) {
      await temporaire.delete(recursive: true);
    }
  });

  ServiceMiseAJourApplication creer({
    String version = '0.4.0+12',
    bool estWindows = true,
    bool estAndroid = false,
  }) => ServiceMiseAJourApplication(
    depot,
    client,
    versionApplication: version,
    dossierTemporaire: temporaire,
    estWindows: estWindows,
    estAndroid: estAndroid,
    canalInstallation: canal,
    horloge: () => maintenant,
    lanceur: (executable, arguments) async {
      lancements.add(<String>[executable, ...arguments]);
    },
  );

  group('règles pures', () {
    test('lit la version en retirant v, +N et -test', () {
      final lire = ServiceMiseAJourApplication.lireVersion;
      expect(lire('0.4.0+12').toString(), '0.4.0');
      expect(lire('0.3.2-test').toString(), '0.3.2');
      expect(lire('0.3.2-test+9').toString(), '0.3.2');
      expect(lire('v1.2.3').toString(), '1.2.3');
      expect(lire('0.4'), isNull);
      expect(lire(''), isNull);
    });

    test('une vérification est due après 24 h ou si la date est future', () {
      final due = ServiceMiseAJourApplication.verificationDue;
      final midi = DateTime.utc(2026, 11, 27, 12);
      expect(due(null, midi), isTrue);
      expect(due(midi.subtract(const Duration(hours: 23)), midi), isFalse);
      expect(due(midi.subtract(const Duration(hours: 24)), midi), isTrue);
      expect(due(midi.add(const Duration(hours: 1)), midi), isTrue);
    });
  });

  group('réglages', () {
    test('la vérification est activée par défaut et se désactive', () async {
      final service = creer();
      expect(await service.chargerVerificationActivee(), isTrue);
      await service.enregistrerVerificationActivee(false);
      expect(await service.chargerVerificationActivee(), isFalse);
    });

    test('les versions de test sont refusées par défaut et se reçoivent '
        'une fois le réglage activé', () async {
      final service = creer();
      expect(await service.chargerVersionsTestActivees(), isFalse);
      await service.enregistrerVersionsTestActivees(true);
      expect(await creer().chargerVersionsTestActivees(), isTrue);
      await service.enregistrerVersionsTestActivees(false);
      expect(await service.chargerVersionsTestActivees(), isFalse);
    });

    test(
      'une valeur illisible du réglage des versions de test vaut non',
      () async {
        await depot.enregistrerEntier(
          ServiceMiseAJourApplication.cleVersionsTest,
          7,
        );
        expect(await creer().chargerVersionsTestActivees(), isFalse);
      },
    );
  });

  group('choisirRelease', () {
    final choisir = ServiceMiseAJourApplication.choisirRelease;

    test('prend la plus récente, pré-version comprise', () {
      final releases = <ReleaseApplication>[
        _release('0.5.4'),
        _release('0.6.0', preVersion: true),
        _release('0.5.5', preVersion: true),
      ];
      expect(
        choisir(releases, estWindows: true, estAndroid: false)!.etiquette,
        'v0.6.0',
      );
    });

    test('sous Windows, ignore une release sans installateur vérifiable', () {
      final releases = <ReleaseApplication>[
        _release('0.6.0', telechargeable: false, apk: true),
        _release('0.5.5'),
      ];
      expect(
        choisir(releases, estWindows: true, estAndroid: false)!.etiquette,
        'v0.5.5',
      );
    });

    test("sous Android, exige l'APK mais pas son empreinte", () {
      final releases = <ReleaseApplication>[
        _release('0.6.0'),
        _release('0.5.5', apk: true),
      ];
      expect(
        choisir(releases, estWindows: false, estAndroid: true)!.etiquette,
        'v0.5.5',
      );
      expect(
        choisir(
          <ReleaseApplication>[_release('0.6.0')],
          estWindows: false,
          estAndroid: true,
        ),
        isNull,
      );
    });

    test('à version égale, garde la première de la liste', () {
      final releases = <ReleaseApplication>[
        _release('0.5.4'),
        _release('0.5.4', suffixe: '-test', preVersion: true),
      ];
      expect(
        choisir(releases, estWindows: true, estAndroid: false)!.etiquette,
        'v0.5.4',
      );
    });

    test('une liste vide ne propose rien', () {
      expect(
        choisir(<ReleaseApplication>[], estWindows: false, estAndroid: false),
        isNull,
      );
    });
  });

  group('versions de test', () {
    test("réglage inactif : seule la dernière version publiée est lue, une "
        "pré-version plus récente n'est pas proposée", () async {
      client.release = _release('0.5.4');
      client.releases = <ReleaseApplication>[
        _release('0.6.0', preVersion: true),
        _release('0.5.4'),
      ];
      final resultat = await creer(version: '0.5.4').verifier();
      expect(resultat, isA<ApplicationAJour>());
      expect(client.appelsVersion, 1);
      expect(client.appelsListe, 0);
    });

    test('réglage actif : la pré-version plus récente est proposée comme '
        'version de test', () async {
      client.releases = <ReleaseApplication>[
        _release('0.6.0', preVersion: true),
        _release('0.5.5'),
      ];
      final service = creer(version: '0.5.4');
      await service.enregistrerVersionsTestActivees(true);
      final resultat = await service.verifier() as NouvelleVersionDisponible;
      expect(resultat.release.version.toString(), '0.6.0');
      expect(resultat.estVersionDeTest, isTrue);
      expect(resultat.estTelechargeable, isTrue);
      expect(client.appelsListe, 1);
      expect(client.appelsVersion, 0);
      expect(await service.chargerDerniereVerification(), maintenant);
    });

    test('réglage actif : une version publiée plus récente passe avant la '
        'pré-version', () async {
      client.releases = <ReleaseApplication>[
        _release('0.6.1'),
        _release('0.6.0', preVersion: true),
      ];
      final service = creer(version: '0.5.4');
      await service.enregistrerVersionsTestActivees(true);
      final resultat = await service.verifier() as NouvelleVersionDisponible;
      expect(resultat.release.version.toString(), '0.6.1');
      expect(resultat.estVersionDeTest, isFalse);
    });

    test(
      "une version installée 0.5.4 ne se voit pas proposer v0.5.4-test",
      () async {
        client.releases = <ReleaseApplication>[
          _release('0.5.4', suffixe: '-test', preVersion: true),
          _release('0.5.3'),
        ];
        final service = creer(version: '0.5.4+20');
        await service.enregistrerVersionsTestActivees(true);
        final resultat = await service.verifier();
        expect(resultat, isA<ApplicationAJour>());
        expect(
          (resultat as ApplicationAJour).derniereVersion.toString(),
          '0.5.4',
        );
      },
    );

    test(
      'une ancienne étiquette -test est signalée comme version de test',
      () async {
        client.releases = <ReleaseApplication>[
          _release('0.5.4', suffixe: '-test'),
        ];
        final service = creer(version: '0.5.2');
        await service.enregistrerVersionsTestActivees(true);
        final resultat = await service.verifier() as NouvelleVersionDisponible;
        expect(resultat.estVersionDeTest, isTrue);
      },
    );

    test('réglage actif sans release utilisable : à jour', () async {
      client.releases = <ReleaseApplication>[
        _release('0.6.0', telechargeable: false, apk: true),
      ];
      final service = creer(version: '0.5.4');
      await service.enregistrerVersionsTestActivees(true);
      final resultat = await service.verifier();
      expect((resultat as ApplicationAJour).derniereVersion, isNull);
    });

    test(
      'réglage actif : une erreur de GitHub est rendue sans lever',
      () async {
        client.erreur = const ErreurSource('https://api.github.com', 'Délai');
        final service = creer(version: '0.5.4');
        await service.enregistrerVersionsTestActivees(true);
        final resultat = await service.verifier();
        expect(
          (resultat as EchecVerificationMiseAJour).message,
          contains('Délai'),
        );
        expect(await service.chargerDerniereVerification(), isNull);
      },
    );

    test("sous Android, la version est téléchargeable seulement avec l'APK "
        'et son empreinte', () async {
      client.releases = <ReleaseApplication>[
        _release('0.6.0', preVersion: true, apk: true),
      ];
      final service = creer(
        version: '0.5.4',
        estWindows: false,
        estAndroid: true,
      );
      await service.enregistrerVersionsTestActivees(true);
      final sansEmpreinte =
          await service.verifier(forcee: true) as NouvelleVersionDisponible;
      expect(sansEmpreinte.estTelechargeable, isFalse);
      client.releases = <ReleaseApplication>[
        _release('0.6.0', preVersion: true, apk: true, empreinteApk: true),
      ];
      final avecEmpreinte =
          await service.verifier(forcee: true) as NouvelleVersionDisponible;
      expect(avecEmpreinte.estTelechargeable, isTrue);
    });
  });

  group('verifier', () {
    test('propose une version plus récente et enregistre la date', () async {
      client.release = _release('0.5.0');
      final resultat = await creer().verifier();
      expect(resultat, isA<NouvelleVersionDisponible>());
      final nouvelle = resultat as NouvelleVersionDisponible;
      expect(nouvelle.release.version.toString(), '0.5.0');
      expect(nouvelle.estTelechargeable, isTrue);
      expect(nouvelle.estIgnoree, isFalse);
      expect(await creer().chargerDerniereVerification(), maintenant);
    });

    test('compare numériquement (0.10.0 plus récente que 0.9.9)', () async {
      client.release = _release('0.10.0');
      final resultat = await creer(version: '0.9.9').verifier();
      expect(resultat, isA<NouvelleVersionDisponible>());
    });

    test('une version de test X.Y.Z-test est à jour face à X.Y.Z', () async {
      client.release = _release('0.4.0');
      final resultat = await creer(version: '0.4.0-test').verifier();
      expect(resultat, isA<ApplicationAJour>());
    });

    test('un dépôt sans release est considéré à jour', () async {
      client.release = null;
      final resultat = await creer().verifier();
      expect(resultat, isA<ApplicationAJour>());
      expect((resultat as ApplicationAJour).derniereVersion, isNull);
    });

    test(
      'signale une release sans installateur comme non téléchargeable',
      () async {
        client.release = _release('0.5.0', telechargeable: false);
        final resultat = await creer().verifier() as NouvelleVersionDisponible;
        expect(resultat.estTelechargeable, isFalse);
      },
    );

    test('ne demande rien si la vérification est désactivée', () async {
      final service = creer();
      await service.enregistrerVerificationActivee(false);
      final resultat = await service.verifier();
      expect(resultat, isA<VerificationNonFaite>());
      expect(
        (resultat as VerificationNonFaite).raison,
        RaisonNonVerification.desactivee,
      );
      expect(client.appelsVersion, 0);
    });

    test('une seule vérification par 24 h, sauf si elle est forcée', () async {
      client.release = _release('0.4.0');
      final service = creer();
      await service.verifier();
      maintenant = maintenant.add(const Duration(hours: 23));
      final resultat = await service.verifier();
      expect(
        (resultat as VerificationNonFaite).raison,
        RaisonNonVerification.tropRecente,
      );
      expect(client.appelsVersion, 1);
      await service.verifier(forcee: true);
      expect(client.appelsVersion, 2);
      maintenant = maintenant.add(const Duration(hours: 25));
      await service.verifier();
      expect(client.appelsVersion, 3);
    });

    test('la vérification forcée passe outre le réglage désactivé', () async {
      client.release = _release('0.5.0');
      final service = creer();
      await service.enregistrerVerificationActivee(false);
      expect(
        await service.verifier(forcee: true),
        isA<NouvelleVersionDisponible>(),
      );
    });

    test(
      "une version ignorée n'est plus proposée, une plus récente l'est",
      () async {
        client.release = _release('0.5.0');
        final service = creer();
        await service.ignorerVersion(const VersionApplication(0, 5, 0));
        expect(await service.verifier(), isA<ApplicationAJour>());
        final forcee =
            await service.verifier(forcee: true) as NouvelleVersionDisponible;
        expect(forcee.estIgnoree, isTrue);
        client.release = _release('0.5.1');
        final suivante =
            await service.verifier(forcee: true) as NouvelleVersionDisponible;
        expect(suivante.estIgnoree, isFalse);
      },
    );

    test("rend la limite GitHub avec l'heure de reprise sans lever", () async {
      final reprise = DateTime.utc(2026, 11, 27, 13);
      client.erreur = ErreurLimiteGithub(
        'https://api.github.com',
        'Limite de requêtes GitHub atteinte : nouvel essai possible à 14:00',
        heureReprise: reprise,
      );
      final resultat = await creer().verifier();
      expect(resultat, isA<EchecVerificationMiseAJour>());
      expect((resultat as EchecVerificationMiseAJour).heureReprise, reprise);
      expect(resultat.message, contains('Limite'));
      expect(await creer().chargerDerniereVerification(), isNull);
    });

    test(
      'une erreur réseau est rendue lisible et retentée après 1 h',
      () async {
        client.erreur = const ErreurSource('https://api.github.com', 'Délai');
        final service = creer();
        final resultat = await service.verifier();
        expect(
          (resultat as EchecVerificationMiseAJour).message,
          contains('Délai'),
        );
        expect(
          (await service.verifier() as VerificationNonFaite).raison,
          RaisonNonVerification.echecRecent,
        );
        client.erreur = null;
        client.release = _release('0.4.0');
        maintenant = maintenant.add(const Duration(hours: 1));
        expect(await service.verifier(), isA<ApplicationAJour>());
        expect(client.appelsVersion, 2);
      },
    );

    test('une erreur inattendue ne lève pas', () async {
      client.erreur = StateError('bogue');
      expect(await creer().verifier(), isA<EchecVerificationMiseAJour>());
    });

    test("une version d'application illisible ne demande rien", () async {
      final resultat = await creer(version: 'inconnue').verifier();
      expect(resultat, isA<EchecVerificationMiseAJour>());
      expect(client.appelsVersion, 0);
    });

    test('deux vérifications simultanées partagent la même requête', () async {
      client.release = _release('0.5.0');
      client.attente = Completer<void>();
      final service = creer();
      final premiere = service.verifier(forcee: true);
      final seconde = service.verifier(forcee: true);
      client.attente!.complete();
      expect(identical(await premiere, await seconde), isTrue);
      expect(client.appelsVersion, 1);
    });
  });

  group('telecharger', () {
    test('télécharge dans le dossier dédié et nettoie les anciens', () async {
      final service = creer();
      final dossier = service.dossierTelechargement;
      await dossier.create(recursive: true);
      final ancien = File(
        '${dossier.path}/bibliotheque_perso-0.3.3-installation.exe',
      );
      final partiel = File(
        '${dossier.path}/bibliotheque_perso-0.4.0-installation.exe.part',
      );
      final autre = File('${dossier.path}/notes.txt');
      for (final f in <File>[ancien, partiel, autre]) {
        await f.writeAsString('x');
      }
      final progressions = <int>[];
      final fichier = await service.telecharger(
        _release('0.5.0'),
        progression: (recus, total) => progressions.add(recus),
      );
      expect(
        fichier.path,
        endsWith(
          '${ServiceMiseAJourApplication.nomDossierTelechargement}'
          '${Platform.pathSeparator}bibliotheque_perso-0.5.0-installation.exe',
        ),
      );
      expect(await fichier.exists(), isTrue);
      expect(
        client.nomEmpreinteDemande,
        'bibliotheque_perso-0.5.0-installation.exe',
      );
      expect(progressions, <int>[3]);
      expect(await ancien.exists(), isFalse);
      expect(await partiel.exists(), isFalse);
      expect(await autre.exists(), isTrue);
    });

    test("refuse une release sans installateur vérifiable", () async {
      await expectLater(
        creer().telecharger(_release('0.5.0', telechargeable: false)),
        throwsA(isA<ErreurService>()),
      );
      expect(client.appelsEmpreinte, 0);
    });

    test(
      'une empreinte incorrecte devient une ErreurService lisible',
      () async {
        client.erreurTelechargement = const ErreurEmpreinteInstallateur(
          'https://github.com',
          'refusé',
          empreinteAttendue: 'a',
          empreinteObtenue: 'b',
        );
        await expectLater(
          creer().telecharger(_release('0.5.0')),
          throwsA(
            isA<ErreurService>().having(
              (e) => e.message,
              'message',
              contains('abîmé'),
            ),
          ),
        );
      },
    );

    test(
      'deux téléchargements simultanés partagent la même connexion',
      () async {
        client.attente = Completer<void>();
        final service = creer();
        final premier = service.telecharger(_release('0.5.0'));
        final second = service.telecharger(_release('0.5.0'));
        client.attente!.complete();
        expect((await premier).path, (await second).path);
        expect(client.appelsTelechargement, 1);
      },
    );
  });

  group('lancerInstallation', () {
    test(
      'lance sous Windows le fichier téléchargé avec les bons paramètres',
      () async {
        final service = creer();
        final release = _release('0.5.0');
        final fichier = await service.telecharger(release);
        final resultat = await service.lancerInstallation(
          fichier,
          release: release,
        );
        expect(resultat.lance, isTrue);
        expect(lancements, hasLength(1));
        expect(lancements.single.first, fichier.absolute.path);
        expect(lancements.single.sublist(1), <String>[
          '/ACTION=METTREAJOUR',
          '/SILENT',
          '/NORESTART',
          '/RELANCER',
        ]);
      },
    );

    test("refuse un fichier hors du dossier dédié", () async {
      final service = creer();
      final release = _release('0.5.0');
      final etranger = File(
        '${temporaire.path}/bibliotheque_perso-0.5.0-installation.exe',
      );
      await etranger.writeAsString('x');
      final resultat = await service.lancerInstallation(
        etranger,
        release: release,
      );
      expect(resultat.lance, isFalse);
      expect(resultat.messageErreur, isNotNull);
      expect(lancements, isEmpty);
    });

    test(
      'hors Windows, renvoie la page de la release sans rien lancer',
      () async {
        final service = creer(estWindows: false);
        final release = _release('0.5.0');
        expect(service.installationAutomatiquePossible, isFalse);
        final resultat = await service.lancerInstallation(
          File('x.exe'),
          release: release,
        );
        expect(resultat.lance, isFalse);
        expect(resultat.urlPage.toString(), release.urlPage);
        expect(lancements, isEmpty);
      },
    );

    test("un échec du lancement est rendu sans lever", () async {
      final release = _release('0.5.0');
      final service = ServiceMiseAJourApplication(
        depot,
        client,
        versionApplication: '0.4.0',
        dossierTemporaire: temporaire,
        estWindows: true,
        lanceur: (_, _) async => throw const ProcessException('x', []),
      );
      final fichier = await service.telecharger(release);
      final resultat = await service.lancerInstallation(
        fichier,
        release: release,
      );
      expect(resultat.lance, isFalse);
      expect(resultat.messageErreur, isNotNull);
    });
  });

  group('installerApk', () {
    ServiceMiseAJourApplication creerAndroid() =>
        creer(version: '0.5.4', estWindows: false, estAndroid: true);

    ReleaseApplication releaseApk({bool empreinte = true}) =>
        _release('0.5.5', preVersion: true, apk: true, empreinteApk: empreinte);

    const nomApk = 'bibliotheque_perso-0.5.5-android.apk';

    test(
      "télécharge l'APK vérifié dans le cache puis ouvre l'installateur",
      () async {
        final service = creerAndroid();
        final progressions = <int>[];
        final resultat = await service.installerApk(
          releaseApk(),
          progression: (recus, total) => progressions.add(recus),
        );
        expect(resultat, isA<InstallateurApkOuvert>());
        final fichier = (resultat as InstallateurApkOuvert).fichier;
        final dossier = await service.chargerDossierTelechargementAndroid();
        expect(
          dossier.path,
          '${temporaire.path}${Platform.pathSeparator}'
          '${ServiceMiseAJourApplication.nomDossierTelechargementAndroid}',
        );
        expect(
          fichier.absolute.path,
          File('${dossier.path}${Platform.pathSeparator}$nomApk').absolute.path,
        );
        expect(await fichier.exists(), isTrue);
        expect(client.nomEmpreinteDemande, nomApk);
        expect(progressions, <int>[3]);
        expect(canal.appels, <String>['peutInstaller', 'installer']);
        expect(canal.chemins.single, fichier.absolute.path);
      },
    );

    test('sans empreinte, renvoie la page de la release sans rien '
        'télécharger', () async {
      final release = releaseApk(empreinte: false);
      final resultat = await creerAndroid().installerApk(release);
      expect(resultat, isA<InstallationApkParPage>());
      expect(
        (resultat as InstallationApkParPage).urlPage.toString(),
        release.urlPage,
      );
      expect(client.appelsEmpreinte, 0);
      expect(client.appelsTelechargement, 0);
      expect(canal.appels, isEmpty);
    });

    test("hors Android, renvoie la page sans appeler le canal", () async {
      final resultat = await creer().installerApk(releaseApk());
      expect(resultat, isA<InstallationApkParPage>());
      expect(canal.appels, isEmpty);
      expect(client.appelsTelechargement, 0);
    });

    test(
      "une empreinte fausse refuse l'APK sans ouvrir l'installateur",
      () async {
        client.erreurTelechargement = const ErreurEmpreinteInstallateur(
          'https://github.com',
          'refusé',
          empreinteAttendue: 'a',
          empreinteObtenue: 'b',
        );
        final release = releaseApk();
        final resultat = await creerAndroid().installerApk(release);
        expect(resultat, isA<EchecInstallationApk>());
        final echec = resultat as EchecInstallationApk;
        expect(echec.message, contains('abîmé'));
        expect(echec.urlPage.toString(), release.urlPage);
        expect(canal.appels, <String>['peutInstaller']);
      },
    );

    test("sans l'autorisation d'installer, ne télécharge rien et la "
        'demande', () async {
      canal.autorise = false;
      final service = creerAndroid();
      final resultat = await service.installerApk(releaseApk());
      expect(resultat, isA<AutorisationInstallationNecessaire>());
      expect(client.appelsTelechargement, 0);
      expect(await service.ouvrirReglageSourcesInconnues(), isTrue);
      expect(canal.appels, <String>['peutInstaller', 'reglage']);
      canal.autorise = true;
      expect(
        await service.installerApk(releaseApk()),
        isA<InstallateurApkOuvert>(),
      );
    });

    test(
      "l'ouverture du réglage ne lève jamais et vaut non hors Android",
      () async {
        expect(await creer().ouvrirReglageSourcesInconnues(), isFalse);
        expect(canal.appels, isEmpty);
        canal.erreurReglage = const ErreurInstallationApk(
          ErreurInstallationApk.codeCanalAbsent,
        );
        expect(await creerAndroid().ouvrirReglageSourcesInconnues(), isFalse);
      },
    );

    test("un installateur introuvable est rendu lisible, et un nouvel essai "
        'ne retélécharge pas', () async {
      canal.erreurInstallation = const ErreurInstallationApk(
        ErreurInstallationApk.codeLancementImpossible,
        'aucune activité',
      );
      final service = creerAndroid();
      final resultat = await service.installerApk(releaseApk());
      expect(resultat, isA<EchecInstallationApk>());
      expect(
        (resultat as EchecInstallationApk).message,
        contains("n'a pas pu être ouvert"),
      );
      expect(resultat.urlPage, isNotNull);
      canal.erreurInstallation = null;
      expect(
        await service.installerApk(releaseApk()),
        isA<InstallateurApkOuvert>(),
      );
      expect(client.appelsTelechargement, 1);
    });

    test('un fichier absent pour le canal oblige à retélécharger', () async {
      canal.erreurInstallation = const ErreurInstallationApk(
        ErreurInstallationApk.codeFichierAbsent,
      );
      final service = creerAndroid();
      expect(
        await service.installerApk(releaseApk()),
        isA<EchecInstallationApk>(),
      );
      canal.erreurInstallation = null;
      await service.installerApk(releaseApk());
      expect(client.appelsTelechargement, 2);
    });

    test("un APK gardé mais réécrit entre deux essais est retéléchargé et "
        "jamais passé à l'installateur", () async {
      canal.erreurInstallation = const ErreurInstallationApk(
        ErreurInstallationApk.codeLancementImpossible,
      );
      final service = creerAndroid();
      final premier = await service.installerApk(releaseApk());
      expect(premier, isA<EchecInstallationApk>());
      final chemin = canal.chemins.single;
      // Contenu remplacé sur le disque après la vérification.
      await File(chemin).writeAsBytes(<int>[9, 9, 9]);
      canal.erreurInstallation = null;
      final resultat = await service.installerApk(releaseApk());
      expect(resultat, isA<InstallateurApkOuvert>());
      expect(client.appelsTelechargement, 2);
      expect(client.appelsEmpreinte, 2);
      expect(canal.chemins, <String>[chemin, chemin]);
      // Le fichier passé au second appel est le fichier retéléchargé.
      expect(await File(chemin).readAsBytes(), _contenu);
    });

    test("un APK gardé devenu illisible n'est jamais passé à "
        "l'installateur", () async {
      canal.erreurInstallation = const ErreurInstallationApk(
        ErreurInstallationApk.codeLancementImpossible,
      );
      final service = creerAndroid();
      await service.installerApk(releaseApk());
      final chemin = canal.chemins.single;
      // Le chemin devient un dossier : existe, mais illisible comme fichier.
      await File(chemin).delete();
      await Directory(chemin).create();
      canal.erreurInstallation = null;
      final resultat = await service.installerApk(releaseApk());
      // Le service ne supprime que des fichiers : le nouveau téléchargement
      // ne peut pas écrire à la place du dossier et échoue proprement, sans
      // ouvrir l'installateur.
      expect(resultat, isA<EchecInstallationApk>());
      expect(client.appelsTelechargement, 2);
      expect(canal.chemins.length, 1);
    });

    test("un APK gardé intact est réutilisé sans retéléchargement", () async {
      canal.erreurInstallation = const ErreurInstallationApk(
        ErreurInstallationApk.codeLancementImpossible,
      );
      final service = creerAndroid();
      await service.installerApk(releaseApk());
      canal.erreurInstallation = null;
      expect(
        await service.installerApk(releaseApk()),
        isA<InstallateurApkOuvert>(),
      );
      expect(client.appelsTelechargement, 1);
      expect(canal.appels, <String>[
        'peutInstaller',
        'installer',
        'peutInstaller',
        'installer',
      ]);
    });

    test("un APK différent sur le disque après le téléchargement n'est pas "
        "passé à l'installateur et est supprimé", () async {
      client.contenuEcrit = <int>[4, 5, 6];
      final release = releaseApk();
      final resultat = await creerAndroid().installerApk(release);
      expect(resultat, isA<EchecInstallationApk>());
      final echec = resultat as EchecInstallationApk;
      expect(echec.message, contains('modifié'));
      expect(echec.urlPage.toString(), release.urlPage);
      expect(canal.appels, <String>['peutInstaller']);
      expect(await File(client.cheminDemande!).exists(), isFalse);
    });

    test('un chemin refusé par le canal est rendu sans lever', () async {
      canal.erreurInstallation = const ErreurInstallationApk(
        ErreurInstallationApk.codeHorsCache,
      );
      final resultat = await creerAndroid().installerApk(releaseApk());
      expect((resultat as EchecInstallationApk).message, contains('refusé'));
    });

    test("un canal absent ou une erreur imprévue ne lève pas", () async {
      canal.erreurPeutInstaller = const ErreurInstallationApk(
        ErreurInstallationApk.codeCanalAbsent,
      );
      final service = creerAndroid();
      final absent = await service.installerApk(releaseApk());
      expect((absent as EchecInstallationApk).message, contains('ne sait pas'));
      canal.erreurPeutInstaller = StateError('bogue');
      expect(
        await service.installerApk(releaseApk()),
        isA<EchecInstallationApk>(),
      );
      expect(client.appelsTelechargement, 0);
    });

    test('une erreur réseau est rendue lisible', () async {
      client.erreurTelechargement = const ErreurSource(
        'https://github.com',
        'Délai',
      );
      final resultat = await creerAndroid().installerApk(releaseApk());
      expect((resultat as EchecInstallationApk).message, contains('Délai'));
      expect(canal.appels, <String>['peutInstaller']);
    });

    test(
      'deux demandes simultanées partagent le même téléchargement',
      () async {
        client.attente = Completer<void>();
        final service = creerAndroid();
        final premiere = service.installerApk(releaseApk());
        final seconde = service.installerApk(releaseApk());
        client.attente!.complete();
        expect(identical(await premiere, await seconde), isTrue);
        expect(client.appelsTelechargement, 1);
      },
    );

    test(
      'le nettoyage supprime les anciens APK du cache sous Android',
      () async {
        final service = creerAndroid();
        final dossier = await service.chargerDossierTelechargementAndroid();
        await dossier.create(recursive: true);
        final ancien = File(
          '${dossier.path}/bibliotheque_perso-0.5.4-android.apk',
        );
        final partiel = File('${dossier.path}/$nomApk.part');
        final ancienTest = File(
          '${dossier.path}/bibliotheque_perso-0.5.4-test-android.apk',
        );
        final autre = File('${dossier.path}/notes.txt');
        for (final f in <File>[ancien, partiel, ancienTest, autre]) {
          await f.writeAsString('x');
        }
        await service.nettoyerInstallateurs();
        expect(await ancien.exists(), isFalse);
        expect(await partiel.exists(), isFalse);
        expect(await ancienTest.exists(), isFalse);
        expect(await autre.exists(), isTrue);
      },
    );

    test(
      'hors Android, le nettoyage ne touche pas au dossier des APK',
      () async {
        final dossier = await creerAndroid()
            .chargerDossierTelechargementAndroid();
        await dossier.create(recursive: true);
        final apk = File('${dossier.path}/$nomApk');
        await apk.writeAsString('x');
        await creer().nettoyerInstallateurs();
        expect(await apk.exists(), isTrue);
      },
    );

    test('chaque code du canal a un message lisible', () {
      final message = ServiceMiseAJourApplication.messageErreurInstallationApk;
      for (final code in <String>[
        ErreurInstallationApk.codeArgumentInvalide,
        ErreurInstallationApk.codeHorsCache,
        ErreurInstallationApk.codeFichierAbsent,
        ErreurInstallationApk.codeLancementImpossible,
        ErreurInstallationApk.codeCanalAbsent,
        ErreurInstallationApk.codeReponseInattendue,
      ]) {
        expect(message(code), isNotEmpty);
      }
    });
  });
}

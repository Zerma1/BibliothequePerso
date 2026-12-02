// Tests de ClientMiseAJourGithub, de comparerVersions et du calcul SHA-256 :
// réponses enregistrées (test/sources/exemples_json/github_release_latest.json
// et github_releases_liste.json) et flux simulés, aucun appel réseau réel.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/client_mise_a_jour_github.dart';
import 'package:bibliotheque_perso/sources/empreinte_sha256.dart';
import 'package:bibliotheque_perso/sources/erreur_source.dart';
import 'package:bibliotheque_perso/sources/limite_github.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'outils_tests_sources.dart';

const String _urlExe =
    'https://github.com/Zerma1/BibliothequePerso/releases/download/v0.4.0/'
    'bibliotheque_perso-0.4.0-installation.exe';

Map<String, Object?> _release() =>
    jsonDecode(lireExemple('exemples_json/github_release_latest.json'))
        as Map<String, Object?>;

void main() {
  late HorlogeFactice horloge;
  late List<http.BaseRequest> requetes;
  late Directory dossier;

  setUp(() async {
    horloge = HorlogeFactice();
    requetes = <http.BaseRequest>[];
    dossier = await Directory.systemTemp.createTemp('maj_test_');
  });

  tearDown(() async {
    if (await dossier.exists()) {
      await dossier.delete(recursive: true);
    }
  });

  ClientMiseAJourGithub creer(
    Future<http.Response> Function(http.Request requete) gestionnaire,
  ) {
    return ClientMiseAJourGithub(
      creerClientTest((requete) {
        requetes.add(requete);
        return gestionnaire(requete);
      }, horloge),
      limite: SuiviLimiteGithub(maintenant: horloge.lire),
    );
  }

  /// Client dont les réponses arrivent en plusieurs morceaux (flux).
  ClientMiseAJourGithub creerEnFlux(
    List<List<int>> morceaux, {
    int? tailleAnnoncee,
    int statut = 200,
  }) {
    return ClientMiseAJourGithub(
      ClientHttpPoli(
        client: MockClient.streaming((requete, _) async {
          requetes.add(requete);
          return http.StreamedResponse(
            Stream<List<int>>.fromIterable(morceaux),
            statut,
            contentLength: tailleAnnoncee,
          );
        }),
        maintenant: horloge.lire,
        attendre: horloge.attendre,
      ),
    );
  }

  group('comparerVersions', () {
    test('compare numériquement X.Y.Z', () {
      expect(comparerVersions('0.10.0', '0.9.9'), greaterThan(0));
      expect(comparerVersions('0.4.0', '0.4.0'), 0);
      expect(comparerVersions('1.0.0', '0.99.99'), greaterThan(0));
      expect(comparerVersions('0.3.3', '0.3.10'), lessThan(0));
    });

    test("refuse ce qui n'est pas X.Y.Z", () {
      for (final mauvaise in <String>[
        'v0.4.0',
        '0.4',
        '0.4.0-test',
        '0.4.0+12',
        '0.4.0.1',
        '',
        '0.a.0',
      ]) {
        expect(
          () => comparerVersions(mauvaise, '0.4.0'),
          throwsFormatException,
          reason: mauvaise,
        );
      }
    });
  });

  group('CalculEmpreinteSha256', () {
    test('vecteurs officiels (NIST)', () {
      expect(
        calculerSha256(<int>[]),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        calculerSha256(ascii.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        calculerSha256(
          ascii.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('un million de « a » par morceaux irréguliers', () {
      final calcul = CalculEmpreinteSha256();
      var restant = 1000000;
      var taille = 1;
      while (restant > 0) {
        final n = taille < restant ? taille : restant;
        calcul.ajouter(List<int>.filled(n, 0x61));
        restant -= n;
        taille = taille * 3 % 997 + 1;
      }
      expect(
        calcul.terminer(),
        'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
      );
    });
  });

  group('recupererDerniereVersion', () {
    test('lit la release et ses deux fichiers', () async {
      final client = creer(
        (_) async => reponseJson(
          lireExemple('exemples_json/github_release_latest.json'),
        ),
      );
      final release = await client.recupererDerniereVersion();
      expect(release, isNotNull);
      expect(release!.etiquette, 'v0.4.0');
      expect(release.version, const VersionApplication(0, 4, 0));
      expect(release.nom, 'Version 0.4.0');
      expect(release.notes, contains('Mise à jour automatique'));
      expect(release.datePublication, DateTime.utc(2026, 12, 1, 10, 5, 39));
      expect(
        release.urlPage,
        'https://github.com/Zerma1/BibliothequePerso/releases/tag/v0.4.0',
      );
      expect(release.installateur!.url.toString(), _urlExe);
      expect(release.installateur!.taille, 31457280);
      expect(release.fichierEmpreinte!.url.toString(), '$_urlExe.sha256');
      expect(release.estTelechargeable, isTrue);
      // Point d'accès et en-têtes de l'API.
      expect(
        requetes.single.url.toString(),
        'https://api.github.com/repos/Zerma1/BibliothequePerso/releases/latest',
      );
      expect(requetes.single.headers['Accept'], 'application/vnd.github+json');
    });

    test('release ancienne sans installateur : valide, sans fichier', () async {
      final json = _release()..['assets'] = <Object?>[];
      final client = creer((_) async => reponseJson(jsonEncode(json)));
      final release = await client.recupererDerniereVersion();
      expect(release!.version, const VersionApplication(0, 4, 0));
      expect(release.installateur, isNull);
      expect(release.fichierEmpreinte, isNull);
      expect(release.estTelechargeable, isFalse);
    });

    test("fichier en cours d'envoi (state open) : ignoré", () async {
      final json = _release();
      ((json['assets']! as List<Object?>).first!
              as Map<String, Object?>)['state'] =
          'open';
      final client = creer((_) async => reponseJson(jsonEncode(json)));
      final release = await client.recupererDerniereVersion();
      expect(release!.installateur, isNull);
      expect(release.estTelechargeable, isFalse);
    });

    test('404 (aucune release) : null', () async {
      final client = creer(
        (_) async => reponseJson('{"message":"Not Found"}', statut: 404),
      );
      expect(await client.recupererDerniereVersion(), isNull);
    });

    test('étiquette autre que vX.Y.Z : ErreurSource', () async {
      for (final etiquette in <String>['v0.4.0-test', '0.4.0', 'v0.4']) {
        final json = _release()..['tag_name'] = etiquette;
        final client = creer((_) async => reponseJson(jsonEncode(json)));
        await expectLater(
          client.recupererDerniereVersion(),
          throwsA(isA<ErreurSource>()),
          reason: etiquette,
        );
      }
    });

    test('adresse de fichier hors du dépôt : ErreurSource', () async {
      final json = _release();
      ((json['assets']! as List<Object?>).first!
              as Map<String, Object?>)['browser_download_url'] =
          'https://exemple.invalid/bibliotheque_perso-0.4.0-installation.exe';
      final client = creer((_) async => reponseJson(jsonEncode(json)));
      await expectLater(
        client.recupererDerniereVersion(),
        throwsA(isA<ErreurSource>()),
      );
    });

    test('limite atteinte : ErreurLimiteGithub, plus aucune requête', () async {
      final reset =
          horloge.maintenant
              .add(const Duration(minutes: 30))
              .millisecondsSinceEpoch ~/
          1000;
      final client = creer(
        (_) async => http.Response(
          '{"message":"API rate limit exceeded"}',
          403,
          headers: <String, String>{
            'x-ratelimit-remaining': '0',
            'x-ratelimit-reset': '$reset',
          },
        ),
      );
      await expectLater(
        client.recupererDerniereVersion(),
        throwsA(isA<ErreurLimiteGithub>()),
      );
      await expectLater(
        client.recupererDerniereVersion(),
        throwsA(isA<ErreurLimiteGithub>()),
      );
      expect(requetes, hasLength(1));
    });
  });

  group('recupererDerniereVersion (APK)', () {
    test('APK et son empreinte lus ; ancien nom .apk ignoré', () async {
      final json = _release();
      final fichiers = json['assets']! as List<Object?>;
      // L'exemple contient `bibliotheque_perso-0.4.0.apk` (pas le nom figé).
      var release = await creer((_) async => reponseJson(jsonEncode(json)))
          .recupererDerniereVersion();
      expect(release!.apk, isNull);
      expect(release.preVersion, isFalse);
      fichiers.addAll(<Object?>[
        <String, Object?>{
          'name': 'bibliotheque_perso-0.4.0-android.apk',
          'state': 'uploaded',
          'size': 1234,
          'browser_download_url':
              'https://github.com/Zerma1/BibliothequePerso/releases/download/'
              'v0.4.0/bibliotheque_perso-0.4.0-android.apk',
        },
        <String, Object?>{
          'name': 'bibliotheque_perso-0.4.0-android.apk.sha256',
          'state': 'uploaded',
          'size': 104,
          'browser_download_url':
              'https://github.com/Zerma1/BibliothequePerso/releases/download/'
              'v0.4.0/bibliotheque_perso-0.4.0-android.apk.sha256',
        },
      ]);
      release = await creer((_) async => reponseJson(jsonEncode(json)))
          .recupererDerniereVersion();
      expect(release!.apk!.taille, 1234);
      expect(
        release.fichierEmpreinteApk!.url.path,
        '/Zerma1/BibliothequePerso/releases/download/v0.4.0/'
        'bibliotheque_perso-0.4.0-android.apk.sha256',
      );
      expect(release.estTelechargeableAndroid, isTrue);
    });

    test("adresse de l'APK hors du dépôt : ErreurSource", () async {
      final json = _release();
      (json['assets']! as List<Object?>).add(<String, Object?>{
        'name': 'bibliotheque_perso-0.4.0-android.apk',
        'state': 'uploaded',
        'size': 1234,
        'browser_download_url':
            'https://github.com/Autre/Depot/releases/download/v0.4.0/'
            'bibliotheque_perso-0.4.0-android.apk',
      });
      await expectLater(
        creer((_) async => reponseJson(jsonEncode(json)))
            .recupererDerniereVersion(),
        throwsA(isA<ErreurSource>()),
      );
    });
  });

  group('adresses de fichiers', () {
    const debut =
        'https://github.com/Zerma1/BibliothequePerso/releases/download';
    const nomExe = 'bibliotheque_perso-0.4.0-installation.exe';

    /// Release d'exemple dont l'installateur a l'adresse [adresse].
    Future<ReleaseApplication?> lireAvec(String adresse) {
      final json = _release();
      ((json['assets']! as List<Object?>).first!
              as Map<String, Object?>)['browser_download_url'] =
          adresse;
      return creer((_) async => reponseJson(jsonEncode(json)))
          .recupererDerniereVersion();
    }

    test('adresse exacte de la release : acceptée', () async {
      final release = await lireAvec('$debut/v0.4.0/$nomExe');
      expect(release!.installateur!.url.toString(), _urlExe);
    });

    test('adresses détournées : ErreurSource', () async {
      final refusees = <String, String>{
        'port explicite':
            'https://github.com:8443/Zerma1/BibliothequePerso/'
            'releases/download/v0.4.0/$nomExe',
        'port par défaut':
            'https://github.com:443/Zerma1/BibliothequePerso/'
            'releases/download/v0.4.0/$nomExe',
        'userInfo':
            'https://pirate@github.com/Zerma1/BibliothequePerso/'
            'releases/download/v0.4.0/$nomExe',
        'requête': '$debut/v0.4.0/$nomExe?x=1',
        'fragment': '$debut/v0.4.0/$nomExe#x',
        '..': '$debut/v0.4.0/../v0.4.0/$nomExe',
        '.': '$debut/v0.4.0/./$nomExe',
        '%2e%2e': '$debut/v0.4.0/%2e%2e/v0.4.0/$nomExe',
        '%2E%2E': '$debut/v0.4.0/%2E%2E/v0.4.0/$nomExe',
        '%2f': '$debut/v0.4.0%2f$nomExe',
        '%5c': '$debut/v0.4.0/x%5c$nomExe',
        'mauvais dépôt':
            'https://github.com/Zerma1/AutreDepot/releases/'
            'download/v0.4.0/$nomExe',
        'mauvais propriétaire':
            'https://github.com/Autre/BibliothequePerso/'
            'releases/download/v0.4.0/$nomExe',
        'mauvaise étiquette': '$debut/v0.3.9/$nomExe',
        'segment en trop': '$debut/v0.4.0/x/$nomExe',
        'autre nom': '$debut/v0.4.0/autre.exe',
        'http':
            'http://github.com/Zerma1/BibliothequePerso/releases/'
            'download/v0.4.0/$nomExe',
        'autre hôte':
            'https://objects.githubusercontent.com/Zerma1/'
            'BibliothequePerso/releases/download/v0.4.0/$nomExe',
        'encodage invalide': '$debut/v0.4.0/%zz$nomExe',
      };
      for (final cas in refusees.entries) {
        await expectLater(
          lireAvec(cas.value),
          throwsA(
            isA<ErreurSource>().having(
              (erreur) => erreur.message,
              'message',
              contains('adresse de fichier refusée'),
            ),
          ),
          reason: cas.key,
        );
      }
    });
  });

  group('recupererReleases', () {
    Future<List<ReleaseApplication>> lireListe() => creer(
      (_) async =>
          reponseJson(lireExemple('exemples_json/github_releases_liste.json')),
    ).recupererReleases();

    test("point d'accès, en-têtes et taille de page", () async {
      await lireListe();
      expect(
        requetes.single.url.toString(),
        'https://api.github.com/repos/Zerma1/BibliothequePerso/releases'
        '?per_page=30',
      );
      expect(requetes.single.headers['Accept'], 'application/vnd.github+json');
    });

    test(
      'garde publiées, pré-versions et anciennes -test, triées par version',
      () async {
        final releases = await lireListe();
        // Ignorées : brouillon v0.5.6, « nightly », v0.5.3 (envoi en cours),
        // v0.5.2 (adresse hors du dépôt), v0.3.3 (aucun fichier utile).
        expect(releases.map((r) => r.etiquette), <String>[
          'v0.5.5',
          'v0.5.4',
          'v0.5.4-test',
          'v0.4.1',
        ]);
        expect(releases.map((r) => r.preVersion), <bool>[
          true,
          false,
          true,
          false,
        ]);
      },
    );

    test('pré-version complète : installateur et APK vérifiables', () async {
      final release = (await lireListe()).first;
      expect(release.version, const VersionApplication(0, 5, 5));
      expect(release.estEtiquetteTest, isFalse);
      expect(release.nom, '0.5.5');
      expect(release.datePublication, DateTime.utc(2026, 12, 2, 18, 20));
      expect(release.installateur!.taille, 31457281);
      expect(release.estTelechargeable, isTrue);
      expect(
        release.apk!.url.toString(),
        'https://github.com/Zerma1/BibliothequePerso/releases/download/v0.5.5/'
        'bibliotheque_perso-0.5.5-android.apk',
      );
      expect(
        release.fichierEmpreinteApk!.nom,
        'bibliotheque_perso-0.5.5-android.apk.sha256',
      );
      expect(release.estTelechargeableAndroid, isTrue);
    });

    test('APK sans empreinte (avant 0.5.5) : champ null', () async {
      final release = (await lireListe())[1];
      expect(release.version, const VersionApplication(0, 5, 4));
      expect(release.apk!.taille, 52428801);
      expect(release.fichierEmpreinteApk, isNull);
      expect(release.estTelechargeableAndroid, isFalse);
      expect(release.estTelechargeable, isTrue);
    });

    test(
      'ancienne étiquette -test : version sans suffixe, noms -test',
      () async {
        final release = (await lireListe())[2];
        expect(release.version, const VersionApplication(0, 5, 4));
        expect(release.estEtiquetteTest, isTrue);
        expect(
          release.installateur!.nom,
          'bibliotheque_perso-0.5.4-test-installation.exe',
        );
        expect(release.fichierEmpreinte, isNotNull);
        expect(release.apk!.nom, 'bibliotheque_perso-0.5.4-test-android.apk');
      },
    );

    test('APK absent : champs null, nom vide rendu null', () async {
      final release = (await lireListe()).last;
      expect(release.apk, isNull);
      expect(release.fichierEmpreinteApk, isNull);
      expect(release.nom, isNull);
    });

    test('release avec seulement un APK : gardée', () async {
      final json = <Object?>[
        <String, Object?>{
          'tag_name': 'v0.6.0',
          'draft': false,
          'prerelease': true,
          'html_url':
              'https://github.com/Zerma1/BibliothequePerso/releases/tag/v0.6.0',
          'assets': <Object?>[
            <String, Object?>{
              'name': 'bibliotheque_perso-0.6.0-android.apk',
              'state': 'uploaded',
              'size': 10,
              'browser_download_url':
                  'https://github.com/Zerma1/BibliothequePerso/releases/'
                  'download/v0.6.0/bibliotheque_perso-0.6.0-android.apk',
            },
          ],
        },
      ];
      final releases = await creer((_) async => reponseJson(jsonEncode(json)))
          .recupererReleases();
      expect(releases.single.estTelechargeable, isFalse);
      expect(releases.single.apk, isNotNull);
    });

    test('aucune release : liste vide', () async {
      final releases = await creer((_) async => reponseJson('[]'))
          .recupererReleases();
      expect(releases, isEmpty);
    });

    test("réponse qui n'est pas une liste : ErreurSource", () async {
      await expectLater(
        creer((_) async => reponseJson('{"message":"x"}')).recupererReleases(),
        throwsA(isA<ErreurSource>()),
      );
    });

    test(
      '404 (dépôt introuvable) : ErreurSource, pas une liste vide',
      () async {
        await expectLater(
          creer(
            (_) async => reponseJson('{"message":"Not Found"}', statut: 404),
          ).recupererReleases(),
          throwsA(
            isA<ErreurSource>().having((e) => e.codeStatut, 'codeStatut', 404),
          ),
        );
      },
    );

    test('limite atteinte : ErreurLimiteGithub', () async {
      final reset =
          horloge.maintenant
              .add(const Duration(minutes: 30))
              .millisecondsSinceEpoch ~/
          1000;
      final client = creer(
        (_) async => http.Response(
          '{"message":"API rate limit exceeded"}',
          403,
          headers: <String, String>{
            'x-ratelimit-remaining': '0',
            'x-ratelimit-reset': '$reset',
          },
        ),
      );
      await expectLater(
        client.recupererReleases(),
        throwsA(isA<ErreurLimiteGithub>()),
      );
    });
  });

  group('recupererEmpreinteAttendue', () {
    const empreinte =
        '574f2a4ac49af7d2700d5a80f40da2b6768b16618f57f1d5c0024321e3421372';
    final url = Uri.parse('$_urlExe.sha256');

    test('format sha256sum (deux espaces, LF)', () async {
      final client = creer(
        (_) async => http.Response(
          '$empreinte  bibliotheque_perso-0.4.0-installation.exe\n',
          200,
        ),
      );
      expect(await client.recupererEmpreinteAttendue(url), empreinte);
    });

    test('majuscules et CRLF tolérés, rendue en minuscules', () async {
      final client = creer(
        (_) async => http.Response(
          '${empreinte.toUpperCase()} *bibliotheque_perso-0.4.0-installation.exe\r\n',
          200,
        ),
      );
      expect(await client.recupererEmpreinteAttendue(url), empreinte);
    });

    test('autre nom de fichier : ErreurSource', () async {
      final client = creer(
        (_) async => http.Response(
          '$empreinte  bibliotheque_perso-0.3.3-installation.exe\n',
          200,
        ),
      );
      await expectLater(
        client.recupererEmpreinteAttendue(url),
        throwsA(isA<ErreurSource>()),
      );
    });

    test('contenu illisible : ErreurSource', () async {
      final client = creer(
        (_) async => http.Response('<html>Not Found</html>', 200),
      );
      await expectLater(
        client.recupererEmpreinteAttendue(url),
        throwsA(isA<ErreurSource>()),
      );
    });
  });

  group('telechargerInstallateur', () {
    final contenu = List<int>.generate(70000, (i) => i * 7 % 256);
    final empreinte = calculerSha256(contenu);
    List<List<int>> enMorceaux(List<int> octets) => <List<int>>[
      for (var i = 0; i < octets.length; i += 16384)
        octets.sublist(
          i,
          i + 16384 < octets.length ? i + 16384 : octets.length,
        ),
    ];

    test('écrit le fichier vérifié, sans .part restant', () async {
      final client = creerEnFlux(
        enMorceaux(contenu),
        tailleAnnoncee: contenu.length,
      );
      final chemin = '${dossier.path}${Platform.pathSeparator}installateur.exe';
      final progressions = <int>[];
      final fichier = await client.telechargerInstallateur(
        Uri.parse(_urlExe),
        chemin,
        empreinteAttendue: empreinte.toUpperCase(),
        tailleAttendue: contenu.length,
        progression: (recus, total) {
          expect(total, contenu.length);
          progressions.add(recus);
        },
      );
      expect(fichier.path, chemin);
      expect(await fichier.readAsBytes(), contenu);
      expect(await File('$chemin.part').exists(), isFalse);
      expect(progressions, <int>[16384, 32768, 49152, 65536, 70000]);
      expect(requetes.single.url.toString(), _urlExe);
    });

    test('empreinte différente : fichier supprimé, erreur dédiée', () async {
      final client = creerEnFlux(enMorceaux(contenu));
      final chemin = '${dossier.path}${Platform.pathSeparator}installateur.exe';
      await expectLater(
        client.telechargerInstallateur(
          Uri.parse(_urlExe),
          chemin,
          empreinteAttendue: 'a' * 64,
        ),
        throwsA(
          isA<ErreurEmpreinteInstallateur>().having(
            (e) => e.empreinteObtenue,
            'empreinteObtenue',
            empreinte,
          ),
        ),
      );
      expect(await File(chemin).exists(), isFalse);
      expect(await File('$chemin.part').exists(), isFalse);
    });

    test('taille annoncée trop grande : refus avant écriture', () async {
      final client = creerEnFlux(enMorceaux(contenu), tailleAnnoncee: 70000);
      final chemin = '${dossier.path}${Platform.pathSeparator}installateur.exe';
      await expectLater(
        client.telechargerInstallateur(
          Uri.parse(_urlExe),
          chemin,
          empreinteAttendue: empreinte,
          tailleMax: 50000,
        ),
        throwsA(isA<ErreurSource>()),
      );
      expect(await File('$chemin.part').exists(), isFalse);
    });

    test('flux plus long que le maximum (sans taille annoncée)', () async {
      final client = creerEnFlux(enMorceaux(contenu));
      final chemin = '${dossier.path}${Platform.pathSeparator}installateur.exe';
      await expectLater(
        client.telechargerInstallateur(
          Uri.parse(_urlExe),
          chemin,
          empreinteAttendue: empreinte,
          tailleMax: 50000,
        ),
        throwsA(isA<ErreurSource>()),
      );
      expect(await File('$chemin.part').exists(), isFalse);
    });

    test('taille reçue différente de la release : ErreurSource', () async {
      final client = creerEnFlux(enMorceaux(contenu));
      final chemin = '${dossier.path}${Platform.pathSeparator}installateur.exe';
      await expectLater(
        client.telechargerInstallateur(
          Uri.parse(_urlExe),
          chemin,
          empreinteAttendue: empreinte,
          tailleAttendue: contenu.length + 1,
        ),
        throwsA(isA<ErreurSource>()),
      );
      expect(await File('$chemin.part').exists(), isFalse);
    });

    test(
      'coupure réseau pendant le flux : ErreurSource, .part supprimé',
      () async {
        final client = ClientMiseAJourGithub(
          ClientHttpPoli(
            client: MockClient.streaming((requete, _) async {
              final sortie = StreamController<List<int>>();
              sortie.add(contenu.sublist(0, 1000));
              sortie.addError(const SocketException('Connexion coupée'));
              unawaited(sortie.close());
              return http.StreamedResponse(sortie.stream, 200);
            }),
            maintenant: horloge.lire,
            attendre: horloge.attendre,
          ),
        );
        final chemin =
            '${dossier.path}${Platform.pathSeparator}installateur.exe';
        await expectLater(
          client.telechargerInstallateur(
            Uri.parse(_urlExe),
            chemin,
            empreinteAttendue: empreinte,
          ),
          throwsA(isA<ErreurSource>()),
        );
        expect(await File('$chemin.part').exists(), isFalse);
      },
    );

    test('404 : ErreurSource sans fichier créé', () async {
      final client = creerEnFlux(<List<int>>[
        utf8.encode('Not Found'),
      ], statut: 404);
      final chemin = '${dossier.path}${Platform.pathSeparator}installateur.exe';
      await expectLater(
        client.telechargerInstallateur(
          Uri.parse(_urlExe),
          chemin,
          empreinteAttendue: empreinte,
        ),
        throwsA(
          isA<ErreurSource>().having((e) => e.codeStatut, 'codeStatut', 404),
        ),
      );
      expect(await File('$chemin.part').exists(), isFalse);
    });

    test("deux téléchargements sur github.com : 1 s d'écart", () async {
      final client = creerEnFlux(enMorceaux(contenu));
      final chemin = '${dossier.path}${Platform.pathSeparator}installateur.exe';
      for (var i = 0; i < 2; i++) {
        await client.telechargerInstallateur(
          Uri.parse(_urlExe),
          chemin,
          empreinteAttendue: empreinte,
        );
      }
      expect(horloge.attentes, <Duration>[const Duration(seconds: 1)]);
    });
  });
}

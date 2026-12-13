import 'dart:convert';

import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/journal.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/constantes_sources.dart';
import 'package:bibliotheque_perso/sources/detecteur_type_site.dart';
import 'package:bibliotheque_perso/sources/erreur_source.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:bibliotheque_perso/sources/portee_identifiants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'outils_tests_sources.dart';

const String _secret = 'Bearer jeton-tres-secret-123456';
const IdentifiantsApi _identifiants = IdentifiantsApi(
  nomEnTete: 'Authorization',
  valeur: _secret,
);

/// Valeur de l'en-tête [nom] de [requete], sans tenir compte de la casse.
String? _enTete(http.BaseRequest requete, String nom) {
  for (final entree in requete.headers.entries) {
    if (entree.key.toLowerCase() == nom.toLowerCase()) return entree.value;
  }
  return null;
}

void main() {
  late HorlogeFactice horloge;
  late List<http.Request> requetes;
  late JournalMemoire journal;
  late Journal journalPrecedent;

  setUp(() {
    horloge = HorlogeFactice();
    requetes = <http.Request>[];
    journal = JournalMemoire();
    journalPrecedent = Journal.actuel;
    Journal.actuel = journal;
  });

  tearDown(() {
    Journal.actuel = journalPrecedent;
  });

  /// Client qui note chaque requête et répond par [reponse] (200 vide par
  /// défaut).
  ClientHttpPoli clientNotant([
    http.Response Function(http.Request requete)? reponse,
  ]) {
    return creerClientTest((requete) async {
      requetes.add(requete);
      return reponse?.call(requete) ?? http.Response('ok', 200);
    }, horloge);
  }

  void verifierJournalSansSecret() {
    for (final entree in journal.entrees) {
      expect(entree.message, isNot(contains('jeton-tres-secret')));
      expect('${entree.erreur}', isNot(contains('jeton-tres-secret')));
    }
  }

  group('PorteeIdentifiants', () {
    test('depuisUrlBase couvre le domaine et ses sous-domaines', () {
      final portee = PorteeIdentifiants.depuisUrlBase('https://www.site.com/');
      expect(portee.couvre(Uri.parse('https://site.com/a')), isTrue);
      expect(portee.couvre(Uri.parse('https://www.site.com/a')), isTrue);
      expect(portee.couvre(Uri.parse('https://API.site.com./a')), isTrue);
      expect(portee.couvre(Uri.parse('https://cdn-tiers.com/a')), isFalse);
      expect(portee.couvre(Uri.parse('https://faux-site.com/a')), isFalse);
      expect(portee.couvre(Uri.parse('https://site.com.pirate.io/')), isFalse);
    });

    test("jamais de secret en http, site en http refusé", () {
      final portee = PorteeIdentifiants.depuisUrlBase('https://site.com');
      expect(portee.couvre(Uri.parse('http://site.com/a')), isFalse);
      expect(
        PorteeIdentifiants(domaines: <String>{'site.com'})
            .couvre(Uri.parse('http://site.com/a')),
        isFalse,
      );
      expect(
        () => PorteeIdentifiants.depuisUrlBase('http://site.com'),
        throwsA(isA<ErreurSource>()),
      );
    });

    test('MangaDex : api.mangadex.org seulement', () {
      final portee = PorteeIdentifiants.mangaDex();
      expect(
        portee.couvre(Uri.parse('https://api.mangadex.org/manga')),
        isTrue,
      );
      expect(portee.couvre(Uri.parse('https://mangadex.org/title/x')), isFalse);
      expect(
        portee.couvre(Uri.parse('https://uploads.mangadex.org/covers/x')),
        isFalse,
      );
      expect(
        portee.couvre(Uri.parse('https://abc.xyz.mangadex.network/data/x')),
        isFalse,
      );
      expect(
        portee.couvre(Uri.parse('https://api.mangadex.network/report')),
        isFalse,
      );
    });
  });

  group('ClientHttpPoli.avecIdentifiants', () {
    test(
      'en-tête présent sur le domaine du site, User-Agent préservé',
      () async {
        final client = clientNotant().avecIdentifiants(
          _identifiants,
          PorteeIdentifiants.depuisUrlBase('https://site.com'),
        );
        await client.recupererTexte(Uri.parse('https://api.site.com/titres'));
        await client.envoyerJson(Uri.parse('https://site.com/api'), {'a': 1});
        expect(requetes, hasLength(2));
        for (final requete in requetes) {
          expect(_enTete(requete, 'Authorization'), _secret);
          expect(_enTete(requete, 'User-Agent'), userAgentApplication);
        }
        expect(_enTete(requetes[1], 'Content-Type'), 'application/json');
      },
    );

    test('en-tête absent sur un autre domaine (CDN tiers)', () async {
      final client =
          clientNotant(
            (_) => http.Response.bytes(<int>[0xFF, 0xD8, 0xFF, 0xE0], 200),
          ).avecIdentifiants(
            _identifiants,
            PorteeIdentifiants.depuisUrlBase('https://site.com'),
          );
      await client.recupererOctets(
        Uri.parse('https://cdn-tiers.net/image.jpg'),
        referer: 'https://site.com/',
      );
      expect(_enTete(requetes.single, 'Authorization'), isNull);
      expect(_enTete(requetes.single, 'User-Agent'), userAgentApplication);
    });

    test("remplace un en-tête de même nom passé par l'appelant", () async {
      final client = clientNotant().avecIdentifiants(
        _identifiants,
        PorteeIdentifiants.depuisUrlBase('https://site.com'),
      );
      await client.recupererTexte(
        Uri.parse('https://site.com/'),
        enTetes: const <String, String>{'authorization': 'autre'},
      );
      final noms = requetes.single.headers.keys
          .where((nom) => nom.toLowerCase() == 'authorization')
          .toList();
      expect(noms, hasLength(1));
      expect(_enTete(requetes.single, 'Authorization'), _secret);
    });

    test('client sans identifiants : aucun en-tête ajouté', () async {
      final client = clientNotant();
      await client.recupererTexte(Uri.parse('https://site.com/'));
      expect(_enTete(requetes.single, 'Authorization'), isNull);
    });

    test('un nom réservé (User-Agent) est refusé, sans citer la valeur', () {
      expect(
        () => clientNotant().avecIdentifiants(
          const IdentifiantsApi(nomEnTete: 'user-agent', valeur: _secret),
          PorteeIdentifiants.depuisUrlBase('https://site.com'),
        ),
        throwsA(
          isA<ErreurSource>().having(
            (e) => e.toString(),
            'texte',
            isNot(contains('jeton-tres-secret')),
          ),
        ),
      );
    });

    test('redirection vers un autre domaine : secret retiré', () async {
      final client =
          clientNotant((requete) {
            if (requete.url.host == 'site.com') {
              return http.Response(
                '',
                302,
                headers: <String, String>{'location': 'https://ailleurs.org/x'},
              );
            }
            return http.Response('arrivee', 200);
          }).avecIdentifiants(
            _identifiants,
            PorteeIdentifiants.depuisUrlBase('https://site.com'),
          );
      final texte = await client.recupererTexte(Uri.parse('https://site.com/'));
      expect(texte, 'arrivee');
      expect(requetes, hasLength(2));
      expect(requetes[0].followRedirects, isFalse);
      expect(_enTete(requetes[0], 'Authorization'), _secret);
      expect(requetes[1].url.host, 'ailleurs.org');
      expect(_enTete(requetes[1], 'Authorization'), isNull);
      expect(_enTete(requetes[1], 'User-Agent'), userAgentApplication);
      verifierJournalSansSecret();
    });

    test('redirection dans le domaine : secret conservé', () async {
      final client =
          clientNotant((requete) {
            if (requete.url.path == '/ancien') {
              return http.Response(
                '',
                301,
                headers: <String, String>{'location': '/nouveau'},
              );
            }
            return http.Response('ok', 200);
          }).avecIdentifiants(
            _identifiants,
            PorteeIdentifiants.depuisUrlBase('https://site.com'),
          );
      await client.recupererTexte(Uri.parse('https://site.com/ancien'));
      expect(requetes, hasLength(2));
      expect(requetes[1].url.toString(), 'https://site.com/nouveau');
      expect(_enTete(requetes[1], 'Authorization'), _secret);
    });

    test(
      "valeur jamais dans le journal ni dans l'erreur, même citée",
      () async {
        final client =
            clientNotant(
              (_) => http.Response(
                'Cle refusee : $_secret (jeton jeton-tres-secret-123456)',
                401,
              ),
            ).avecIdentifiants(
              _identifiants,
              PorteeIdentifiants.depuisUrlBase('https://site.com'),
            );
        ErreurSource? erreur;
        try {
          await client.recupererTexte(Uri.parse('https://site.com/api'));
        } on ErreurSource catch (e) {
          erreur = e;
        }
        expect(erreur, isNotNull);
        expect(erreur!.codeStatut, 401);
        expect(erreur.toString(), isNot(contains('jeton-tres-secret')));
        expect(erreur.message, isNot(contains('jeton-tres-secret')));
        expect(
          erreur.extraitReponse ?? '',
          isNot(contains('jeton-tres-secret')),
        );
        expect(client.toString(), isNot(contains('jeton-tres-secret')));
        verifierJournalSansSecret();
      },
    );

    test('fermer une vue ne ferme pas le client partagé', () async {
      final parent = clientNotant();
      parent
          .avecIdentifiants(
            _identifiants,
            PorteeIdentifiants.depuisUrlBase('https://site.com'),
          )
          .fermer();
      await parent.recupererTexte(Uri.parse('https://site.com/'));
      expect(requetes, hasLength(1));
    });

    test('la vue partage les créneaux de politesse du parent', () async {
      final parent = clientNotant();
      final vue = parent.avecIdentifiants(
        _identifiants,
        PorteeIdentifiants.depuisUrlBase('https://site.com'),
      );
      await parent.recupererTexte(Uri.parse('https://site.com/a'));
      await vue.recupererTexte(Uri.parse('https://site.com/b'));
      expect(horloge.attentes, contains(delaiMinimalParDomaine));
    });
  });

  group('cause masquée (exception locale citant la valeur)', () {
    test(
      'FormatException : aucune nouvelle tentative, valeur absente',
      () async {
        var appels = 0;
        final client =
            creerClientTest((requete) async {
              appels++;
              throw const FormatException(
                'Invalid HTTP header field value: $_secret',
              );
            }, horloge).avecIdentifiants(
              _identifiants,
              PorteeIdentifiants.depuisUrlBase('https://site.com'),
            );
        ErreurSource? erreur;
        try {
          await client.recupererTexte(Uri.parse('https://site.com/'));
        } on ErreurSource catch (e) {
          erreur = e;
        }
        expect(appels, 1);
        expect(erreur, isNotNull);
        expect(erreur.toString(), isNot(contains('jeton-tres-secret')));
        expect('${erreur!.cause}', isNot(contains('jeton-tres-secret')));
        expect('${erreur.cause}', contains('***'));
        expect(journal.entrees, isNotEmpty);
        verifierJournalSansSecret();
      },
    );

    test('erreur réseau citant la valeur : masquée après les essais', () async {
      var appels = 0;
      final client =
          creerClientTest((requete) async {
            appels++;
            throw http.ClientException('connexion coupée ($_secret)');
          }, horloge).avecIdentifiants(
            _identifiants,
            PorteeIdentifiants.depuisUrlBase('https://site.com'),
          );
      ErreurSource? erreur;
      try {
        await client.recupererTexte(Uri.parse('https://site.com/'));
      } on ErreurSource catch (e) {
        erreur = e;
      }
      expect(appels, 1 + nombreMaxNouvellesTentatives);
      expect(erreur.toString(), isNot(contains('jeton-tres-secret')));
      expect(journal.entrees, isNotEmpty);
      verifierJournalSansSecret();
    });
  });

  group('FabriqueSources.creer avec identifiantsApi', () {
    test('site en http : identifiants refusés, valeur absente', () {
      final fabrique = FabriqueSources(clientNotant());
      for (final type in <TypeSource>[TypeSource.madara, TypeSource.mangaDex]) {
        final source = Source(
          nom: 'Site',
          urlBase: type == TypeSource.mangaDex
              ? 'http://mangadex.org'
              : 'http://site.com',
          typeSource: type,
          langueParDefaut: 'fr',
        );
        expect(
          () => fabrique.creer(source, identifiantsApi: _identifiants),
          throwsA(
            isA<ErreurSource>()
                .having((e) => e.message, 'message', contains('https://'))
                .having(
                  (e) => e.toString(),
                  'texte',
                  isNot(contains('jeton-tres-secret')),
                ),
          ),
        );
      }
      expect(requetes, isEmpty);
    });

    test('Madara : en-tête sur le site, absent sans identifiants', () async {
      final fabrique = FabriqueSources(clientNotant());
      const source = Source(
        nom: 'Site',
        urlBase: 'https://www.site-madara.com',
        typeSource: TypeSource.madara,
        langueParDefaut: 'fr',
      );
      Future<void> essayer(Future<Object?> Function() appel) async {
        try {
          await appel();
        } on ErreurSource {
          // Page factice vide : seule la requête envoyée compte ici.
        }
      }

      await essayer(
        () => fabrique
            .creer(source, identifiantsApi: _identifiants)
            .rechercher('abc'),
      );
      expect(requetes, isNotEmpty);
      for (final requete in requetes) {
        expect(requete.url.host, 'www.site-madara.com');
        expect(_enTete(requete, 'Authorization'), _secret);
        expect(_enTete(requete, 'User-Agent'), userAgentApplication);
      }
      requetes.clear();
      await essayer(() => fabrique.creer(source).rechercher('abc'));
      expect(requetes, isNotEmpty);
      for (final requete in requetes) {
        expect(_enTete(requete, 'Authorization'), isNull);
      }
    });

    test('MangaDex : en-tête sur api.mangadex.org seulement', () async {
      final fabrique = FabriqueSources(
        clientNotant(
          (_) => reponseJson(
            jsonEncode(<String, Object?>{
              'result': 'ok',
              'response': 'collection',
              'data': <Object?>[],
              'limit': 20,
              'offset': 0,
              'total': 0,
            }),
          ),
        ),
      );
      const source = Source(
        nom: 'MangaDex',
        urlBase: 'https://mangadex.org',
        typeSource: TypeSource.mangaDex,
        langueParDefaut: 'fr',
      );
      try {
        await fabrique
            .creer(source, identifiantsApi: _identifiants)
            .rechercher('abc');
      } on ErreurSource {
        // Réponse factice minimale : seule la requête envoyée compte ici.
      }
      expect(requetes, isNotEmpty);
      expect(requetes.first.url.host, 'api.mangadex.org');
      expect(_enTete(requetes.first, 'Authorization'), _secret);
      expect(_enTete(requetes.first, 'User-Agent'), userAgentApplication);
    });

    test('identifiants invalides : ErreurSource sans la valeur', () {
      final fabrique = FabriqueSources(clientNotant());
      const source = Source(
        nom: 'Site',
        urlBase: 'https://site.com',
        typeSource: TypeSource.madara,
        langueParDefaut: 'fr',
      );
      expect(
        () => fabrique.creer(
          source,
          identifiantsApi: const IdentifiantsApi(
            nomEnTete: 'X-Cle',
            valeur: 'jeton-tres-secret\nX-Autre: 1',
          ),
        ),
        throwsA(
          isA<ErreurSource>()
              .having((e) => e.url, 'url', 'https://site.com')
              .having(
                (e) => e.toString(),
                'texte',
                isNot(contains('jeton-tres-secret')),
              ),
        ),
      );
    });
  });

  group('DetecteurTypeSite.detecter avec identifiantsApi', () {
    test('adresse en http : refusée avant toute requête', () async {
      final detecteur = DetecteurTypeSite(clientNotant());
      for (final url in <String>[
        'http://site-inconnu.fr',
        'http://mangadex.org',
      ]) {
        await expectLater(
          detecteur.detecter(url, identifiantsApi: _identifiants),
          throwsA(
            isA<ErreurSource>().having(
              (e) => e.toString(),
              'texte',
              isNot(contains('jeton-tres-secret')),
            ),
          ),
        );
      }
      expect(requetes, isEmpty);
    });

    test('page d\'accueil demandée avec le secret sur son domaine', () async {
      final detecteur = DetecteurTypeSite(clientNotant());
      final type = await detecteur.detecter(
        'https://site-inconnu.fr',
        identifiantsApi: _identifiants,
      );
      expect(type, TypeSource.generique);
      expect(_enTete(requetes.single, 'Authorization'), _secret);
      expect(_enTete(requetes.single, 'User-Agent'), userAgentApplication);
    });

    test('sans identifiants : aucun en-tête', () async {
      final detecteur = DetecteurTypeSite(clientNotant());
      await detecteur.detecter('https://site-inconnu.fr');
      expect(_enTete(requetes.single, 'Authorization'), isNull);
    });
  });
}

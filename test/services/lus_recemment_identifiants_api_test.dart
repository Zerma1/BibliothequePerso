// Tests de la version 0.7.1 côté services : historique « Lus récemment »
// (ticket #19) et identifiants d'API par site (chargement, enregistrement,
// cache, envoi aux adaptateurs, ajout d'un site par API). Base en mémoire,
// aucun appel réseau réel (client simulé).
import 'package:bibliotheque_perso/donnees/depot_categories.dart';
import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/journal.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/constantes_services.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/services/service_ajout_site.dart';
import 'package:bibliotheque_perso/services/service_bibliotheque.dart';
import 'package:bibliotheque_perso/sources/detecteur_type_site.dart';
import 'package:bibliotheque_perso/sources/erreur_source.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';
import '../sources/outils_tests_sources.dart';

/// Valeur secrète des tests : ne doit jamais apparaître dans un message.
const String _secret = 'cle-secrete-1234567890';

const IdentifiantsApi _identifiants = IdentifiantsApi(
  nomEnTete: 'X-API-Key',
  valeur: _secret,
);

void main() {
  late Database base;
  late DepotSources depotSources;
  late DepotTitres depotTitres;
  late DepotChapitres depotChapitres;
  late ServiceAjoutSite ajoutSite;
  late ServiceBibliotheque service;
  late List<http.Request> requetes;
  late http.Response Function(http.Request) repondre;
  late DateTime heure;
  late JournalMemoire journal;
  late int idMangaDex;

  setUp(() async {
    base = await ouvrirBaseDeTest();
    journal = JournalMemoire();
    Journal.actuel = journal;
    requetes = <http.Request>[];
    repondre = (_) => http.Response('', 404);
    heure = DateTime.utc(2026, 12, 8, 9);
    final client = creerClientTest((http.Request requete) async {
      requetes.add(requete);
      return repondre(requete);
    }, HorlogeFactice());
    depotSources = DepotSources(base);
    depotTitres = DepotTitres(base);
    depotChapitres = DepotChapitres(base);
    ajoutSite = ServiceAjoutSite(
      depotSources,
      DetecteurTypeSite(client),
      client: client,
      horloge: () => heure,
    );
    service = ServiceBibliotheque(
      depotSources: depotSources,
      depotTitres: depotTitres,
      depotChapitres: depotChapitres,
      depotListes: DepotListes(base),
      depotCategories: DepotCategories(base),
      fabriqueSources: FabriqueSources(client),
      serviceAjoutSite: ajoutSite,
      client: client,
      horloge: () => heure,
    );
    idMangaDex = (await depotSources.enregistrerSource(
      const Source(
        nom: 'MangaDex',
        urlBase: 'https://mangadex.org',
        typeSource: TypeSource.mangaDex,
      ),
    )).id!;
  });

  tearDown(() => base.close());

  /// Crée un titre et ses chapitres [numeros], et renvoie leurs
  /// identifiants par numéro.
  Future<(int, Map<double, int>)> creerTitre(
    String nom,
    List<double> numeros,
  ) async {
    final titre = await depotTitres.enregistrerTitre(
      Titre(
        idSource: idMangaDex,
        urlTitre: 'https://mangadex.org/title/$nom',
        nom: nom,
      ),
    );
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      for (final numero in numeros)
        Chapitre(
          idTitre: titre.id,
          urlChapitre: 'https://mangadex.org/chapter/$nom-$numero',
          nom: 'Chapitre $numero',
          numero: numero,
          langue: 'fr',
        ),
    ]);
    return (
      titre.id!,
      <double, int>{
        for (final chapitre in await depotChapitres.chargerChapitres(titre.id!))
          chapitre.numero: chapitre.id!,
      },
    );
  }

  group('Lus récemment', () {
    test(
      "enregistre l'ouverture à l'heure de l'horloge, sans marquer lu",
      () async {
        final (_, ids) = await creerTitre('un', <double>[1, 2]);

        expect(await service.enregistrerOuvertureChapitre(ids[2]!), isTrue);

        final chapitre = await depotChapitres.chargerChapitre(ids[2]!);
        expect(chapitre!.dateOuverture, heure);
        expect(chapitre.estLu, isFalse);
      },
    );

    test('renvoie false sans lever pour un chapitre disparu', () async {
      expect(await service.enregistrerOuvertureChapitre(999), isFalse);
    });

    test('ne lève pas si la base est fermée : échec journalisé', () async {
      final (_, ids) = await creerTitre('un', <double>[1]);
      await base.close();

      expect(await service.enregistrerOuvertureChapitre(ids[1]!), isFalse);
      expect(
        journal.entrees.map((entree) => entree.message).join('\n'),
        contains('non enregistrée'),
      );
      // Rouverte pour le tearDown.
      base = await ouvrirBaseDeTest();
    });

    test('liste le dernier chapitre ouvert de chaque titre, le plus récent '
        "d'abord", () async {
      final (_, idsUn) = await creerTitre('un', <double>[1, 2]);
      final (_, idsDeux) = await creerTitre('deux', <double>[5]);
      await service.enregistrerOuvertureChapitre(idsUn[1]!);
      heure = heure.add(const Duration(minutes: 5));
      await service.enregistrerOuvertureChapitre(idsDeux[5]!);
      heure = heure.add(const Duration(minutes: 5));
      await service.enregistrerOuvertureChapitre(idsUn[2]!);

      final lus = await service.chargerLusRecemment();

      expect(lus.map((l) => l.nomTitre), <String>['un', 'deux']);
      expect(lus.first.chapitre.id, idsUn[2]);
      expect(lus.first.chapitre.dateOuverture, heure);
    });

    test('borne la limite : négative ou nulle donne une liste vide, '
        'trop grande est ramenée au maximum', () async {
      final (_, ids) = await creerTitre('un', <double>[1]);
      await service.enregistrerOuvertureChapitre(ids[1]!);

      expect(await service.chargerLusRecemment(limite: 0), isEmpty);
      expect(await service.chargerLusRecemment(limite: -3), isEmpty);
      expect(
        await service.chargerLusRecemment(limite: limiteMaxLusRecemment * 10),
        hasLength(1),
      );
    });

    test("efface l'historique d'un seul titre puis de tous", () async {
      final (idUn, idsUn) = await creerTitre('un', <double>[1, 2]);
      final (_, idsDeux) = await creerTitre('deux', <double>[5]);
      await service.enregistrerOuvertureChapitre(idsUn[1]!);
      await service.enregistrerOuvertureChapitre(idsUn[2]!);
      await service.enregistrerOuvertureChapitre(idsDeux[5]!);

      expect(await service.effacerLusRecemment(idTitre: idUn), 2);
      expect(
        (await service.chargerLusRecemment()).map((l) => l.nomTitre),
        <String>['deux'],
      );

      expect(await service.effacerLusRecemment(), 1);
      expect(await service.chargerLusRecemment(), isEmpty);
    });
  });

  group("Identifiants d'API", () {
    test('enregistre, recharge puis efface les identifiants (espaces '
        'retirés)', () async {
      await ajoutSite.enregistrerIdentifiantsApi(
        idMangaDex,
        const IdentifiantsApi(nomEnTete: ' X-API-Key ', valeur: ' $_secret '),
      );

      expect(await ajoutSite.chargerIdentifiantsApi(idMangaDex), _identifiants);
      expect(
        await ajoutSite.chargerTousIdentifiantsApi(),
        <int, IdentifiantsApi>{idMangaDex: _identifiants},
      );

      await ajoutSite.effacerIdentifiantsApi(idMangaDex);
      expect(await ajoutSite.chargerIdentifiantsApi(idMangaDex), isNull);
      expect(await ajoutSite.chargerTousIdentifiantsApi(), isEmpty);
    });

    test('refuse un en-tête invalide ou réservé avec un message clair, sans '
        'la valeur et sans rien écrire', () async {
      for (final refuses in const <IdentifiantsApi>[
        IdentifiantsApi(nomEnTete: '', valeur: _secret),
        IdentifiantsApi(nomEnTete: 'X API', valeur: _secret),
        IdentifiantsApi(nomEnTete: 'User-Agent', valeur: _secret),
        IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: '   '),
        IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: 'a\nInjecte: b'),
      ]) {
        await expectLater(
          ajoutSite.enregistrerIdentifiantsApi(idMangaDex, refuses),
          throwsA(
            isA<ErreurService>().having(
              (erreur) => erreur.message,
              'message',
              allOf(contains("Identifiants d'API"), isNot(contains(_secret))),
            ),
          ),
        );
      }
      expect(await ajoutSite.chargerIdentifiantsApi(idMangaDex), isNull);
    });

    test('le journal ne contient jamais la valeur', () async {
      await ajoutSite.enregistrerIdentifiantsApi(idMangaDex, _identifiants);
      final messages = journal.entrees.map((e) => e.message).join('\n');
      expect(messages, contains('X-API-Key'));
      expect(messages, isNot(contains(_secret)));
    });

    test('la lecture groupée est gardée en cache, vidée par une '
        'modification et après la durée de validité', () async {
      expect(await ajoutSite.chargerTousIdentifiantsApi(), isEmpty);
      // Écriture faite ailleurs (import) : invisible tant que le cache vit.
      await depotSources.enregistrerIdentifiantsApi(idMangaDex, _identifiants);
      expect(await ajoutSite.chargerTousIdentifiantsApi(), isEmpty);

      heure = heure.add(dureeCacheIdentifiantsApi);
      expect(await ajoutSite.chargerTousIdentifiantsApi(), hasLength(1));

      await ajoutSite.effacerIdentifiantsApi(idMangaDex);
      expect(await ajoutSite.chargerTousIdentifiantsApi(), isEmpty);
    });

    test('envoie les identifiants du site à son adaptateur (recherche '
        'MangaDex)', () async {
      await ajoutSite.enregistrerIdentifiantsApi(idMangaDex, _identifiants);
      final source = (await depotSources.chargerSource(idMangaDex))!;

      await expectLater(
        service.rechercherSurSource(source, 'solo'),
        throwsA(isA<ErreurSource>()),
      );

      final versApi = requetes.where(
        (requete) => requete.url.host == 'api.mangadex.org',
      );
      expect(versApi, isNotEmpty);
      expect(
        versApi.first.headers['X-API-Key'] ??
            versApi.first.headers['x-api-key'],
        _secret,
      );
    });

    test("sans identifiants, aucun en-tête d'API n'est envoyé", () async {
      final source = (await depotSources.chargerSource(idMangaDex))!;
      await expectLater(
        service.rechercherSurSource(source, 'solo'),
        throwsA(isA<ErreurSource>()),
      );
      for (final requete in requetes) {
        expect(
          requete.headers.keys.map((cle) => cle.toLowerCase()),
          isNot(contains('x-api-key')),
        );
      }
    });

    test('ajoute un site par API : identifiants envoyés pendant la détection '
        'puis enregistrés avec la source', () async {
      repondre = (_) => http.Response(
        '<html><body><div class="wp-manga">x</div></body></html>',
        200,
        headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
      );

      final source = await ajoutSite.ajouterSite(
        'https://lecture.exemple.test/manga/titre/',
        identifiantsApi: _identifiants,
      );

      expect(source.typeSource, TypeSource.madara);
      final accueil = requetes.single;
      expect(accueil.url.host, 'lecture.exemple.test');
      expect(
        accueil.headers['X-API-Key'] ?? accueil.headers['x-api-key'],
        _secret,
      );
      expect(await ajoutSite.chargerIdentifiantsApi(source.id!), _identifiants);
    });

    test(
      "refuse l'ajout avec des identifiants invalides avant toute requête",
      () async {
        await expectLater(
          ajoutSite.ajouterSite(
            'https://lecture.exemple.test',
            identifiantsApi: const IdentifiantsApi(
              nomEnTete: 'Referer',
              valeur: _secret,
            ),
          ),
          throwsA(isA<ErreurService>()),
        );
        expect(requetes, isEmpty);
        expect(await depotSources.chargerSources(), hasLength(1));
      },
    );

    test('un site déjà configuré reçoit les identifiants saisis', () async {
      final source = await ajoutSite.ajouterSite(
        'https://mangadex.org/title/abc',
        identifiantsApi: _identifiants,
      );

      expect(source.id, idMangaDex);
      expect(requetes, isEmpty);
      expect(await ajoutSite.chargerIdentifiantsApi(idMangaDex), _identifiants);
    });

    test(
      "refuse d'enregistrer des identifiants pour un site en http://",
      () async {
        final siteHttp = await depotSources.enregistrerSource(
          const Source(
            nom: 'clair',
            urlBase: 'http://clair.test',
            typeSource: TypeSource.madara,
          ),
        );

        await expectLater(
          ajoutSite.enregistrerIdentifiantsApi(siteHttp.id!, _identifiants),
          throwsA(
            isA<ErreurService>()
                .having(
                  (e) => e.message,
                  'message',
                  ServiceAjoutSite.messageIdentifiantsSansHttps,
                )
                .having((e) => '$e', 'texte', isNot(contains(_secret))),
          ),
        );
        expect(await ajoutSite.chargerIdentifiantsApi(siteHttp.id!), isNull);
      },
    );

    test("refuse l'ajout d'un site http:// avec identifiants, sans requête ni "
        'écriture, et sans le secret dans le journal', () async {
      await expectLater(
        ajoutSite.ajouterSite(
          'http://clair.test/manga/titre/',
          identifiantsApi: _identifiants,
        ),
        throwsA(
          isA<ErreurService>().having(
            (e) => e.message,
            'message',
            ServiceAjoutSite.messageIdentifiantsSansHttps,
          ),
        ),
      );
      expect(requetes, isEmpty);
      expect(await depotSources.chargerSources(), hasLength(1));
      final journalTexte = journal.entrees
          .map((e) => '${e.message} ${e.erreur}')
          .join('\n');
      expect(journalTexte, contains('refusé'));
      expect(journalTexte, isNot(contains(_secret)));
    });

    test('refuse les identifiants saisis pour un site déjà configuré en '
        'http://, même collé en https://', () async {
      await depotSources.enregistrerSource(
        const Source(
          nom: 'clair',
          urlBase: 'http://clair.test',
          typeSource: TypeSource.madara,
        ),
      );

      await expectLater(
        ajoutSite.ajouterSite(
          'https://clair.test/manga/titre/',
          identifiantsApi: _identifiants,
        ),
        throwsA(isA<ErreurService>()),
      );
      expect(await ajoutSite.chargerTousIdentifiantsApi(), isEmpty);
    });

    test("le journal d'un refus ne garde que le message, sans cause brute ni "
        'secret', () {
      final description = ServiceAjoutSite.descriptionErreurSansSecret(
        ErreurBaseDeDonnees(
          'Écriture impossible',
          cause: Exception('args [$_secret]'),
        ),
        _identifiants,
      );
      expect(description, contains('Écriture impossible'));
      expect(description, isNot(contains(_secret)));
      expect(
        ServiceAjoutSite.descriptionErreurSansSecret(
          const ErreurService('valeur $_secret'),
          _identifiants,
        ),
        isNot(contains(_secret)),
      );
    });

    test('supprimer un site vide le cache de ses identifiants', () async {
      final autre = await depotSources.enregistrerSource(
        const Source(
          nom: 'autre',
          urlBase: 'https://autre.test',
          typeSource: TypeSource.madara,
        ),
      );
      await ajoutSite.enregistrerIdentifiantsApi(autre.id!, _identifiants);
      expect(await ajoutSite.chargerTousIdentifiantsApi(), hasLength(1));

      await ajoutSite.supprimerSource(autre.id!);

      expect(await ajoutSite.chargerTousIdentifiantsApi(), isEmpty);
    });
  });
}

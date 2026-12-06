// Ticket #21 (plus de 700 titres chez le client) : lectures groupées
// branchées dans les services. L'onglet Mises à jour doit donner exactement
// le même résultat qu'avant (comparé à l'ancien calcul, titre par titre),
// avec un nombre de requêtes qui ne dépend plus du nombre de titres. Base en
// mémoire, dossier temporaire, aucun appel réseau.
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_categories.dart';
import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/depot_titres_sources.dart';
import 'package:bibliotheque_perso/donnees/stockage_telechargements.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/constantes.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/service_ajout_site.dart';
import 'package:bibliotheque_perso/services/service_bibliotheque.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:bibliotheque_perso/services/service_telechargement.dart';
import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/detecteur_type_site.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';
import '../sources/outils_tests_sources.dart';

/// Base qui compte les lectures (`query`, `rawQuery`) avant de les confier
/// à la vraie base. Toute autre opération est refusée : le chargement de
/// l'onglet Mises à jour ne doit faire que des lectures.
class _BaseComptee implements Database {
  _BaseComptee(this._base);

  final Database _base;

  /// Nombre de lectures faites depuis la création (ou la remise à zéro).
  int nombreRequetes = 0;

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    nombreRequetes++;
    return _base.rawQuery(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) {
    nombreRequetes++;
    return _base.query(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Opération inattendue pendant une lecture : ${invocation.memberName}',
  );
}

/// Ancien calcul de `ServiceBibliotheque.chargerDernieresParutions` (avant
/// le ticket #21), recopié tel quel avec les méthodes publiques : deux ou
/// trois requêtes par titre. Sert de référence au nouveau calcul groupé.
Future<List<ParutionTitre>> _parutionsReference({
  required DepotListes depotListes,
  required DepotTitres depotTitres,
  required DepotSources depotSources,
  required DepotChapitres depotChapitres,
  required DepotTitresSources? depotTitresSources,
  required List<String> general,
}) async {
  final titres = <int, Titre>{};
  final enAttente = <int>{};
  for (final nom in <String>[
    nomListeSuivis,
    nomListeFavoris,
    nomListeEnAttente,
  ]) {
    final liste = await depotListes.chargerListeParNom(nom);
    if (liste?.id == null) continue;
    for (final titre in await depotTitres.chargerTitres(idListe: liste!.id)) {
      titres[titre.id!] = titre;
      if (nom == nomListeEnAttente) enAttente.add(titre.id!);
    }
  }
  final sources = <int, Source>{
    for (final source in await depotSources.chargerSources())
      source.id!: source,
  };
  Future<bool> plusieursSites(int idTitre) async {
    if (depotTitresSources == null) return false;
    final liens = await depotTitresSources.chargerLiensTitre(idTitre);
    return liens.where((lien) => !lien.estLienSeul).length > 1;
  }

  final languesParTitre = <int, List<String>>{
    for (final MapEntry(key: id, value: titre) in titres.entries)
      id: ServiceBibliotheque.languesPreferees(
        sources[titre.idSource],
        general: general,
        titre: titre,
        plusieursSites: await plusieursSites(id),
      ),
  };
  final dates = <int, DateTime>{};
  final parJeu = <String, List<int>>{};
  for (final MapEntry(key: id, value: langues) in languesParTitre.entries) {
    parJeu.putIfAbsent(langues.join(','), () => <int>[]).add(id);
  }
  for (final MapEntry(key: jeu, value: ids) in parJeu.entries) {
    final parutions = await depotChapitres.chargerDernieresParutions(
      ServiceBibliotheque.languesEtVariantes(jeu.split(',')),
    );
    for (final id in ids) {
      final date = parutions[id];
      if (date != null) dates[id] = date;
    }
  }
  Future<DateTime?> dateAjoutSite(int idTitre, int? idSource) async {
    if (depotTitresSources == null) return null;
    final liens = await depotTitresSources.chargerLiensTitre(idTitre);
    for (final lien in liens) {
      if (lien.idSource == idSource) return lien.dateAjout;
    }
    for (final lien in liens) {
      if (lien.estPrincipale) return lien.dateAjout;
    }
    return null;
  }

  final lignes = <ParutionTitre>[];
  for (final MapEntry(key: id, value: titre) in titres.entries) {
    final langues = languesParTitre[id]!;
    final date = dates[id];
    final dernier = date == null
        ? null
        : await depotChapitres.chargerDernierChapitreParu(
            id,
            ServiceBibliotheque.languesEtVariantes(langues),
          );
    lignes.add(
      ParutionTitre(
        titre: titre,
        langues: langues,
        derniereParution: date,
        dernierChapitre: dernier,
        estEnAttente: enAttente.contains(id),
        dateAjoutSite: dernier == null
            ? null
            : await dateAjoutSite(id, dernier.idSource ?? titre.idSource),
      ),
    );
  }
  lignes.sort(ServiceBibliotheque.comparerParutions);
  return lignes;
}

/// Description complète d'une ligne, pour comparer deux résultats champ par
/// champ (ParutionTitre n'a pas d'égalité de valeur).
String _decrire(ParutionTitre ligne) =>
    '${ligne.titre} | ${ligne.langues.join(',')} | '
    '${ligne.derniereParution?.toIso8601String()} | '
    '${ligne.dernierChapitre} | ${ligne.estEnAttente} | '
    '${ligne.dateAjoutSite?.toIso8601String()}';

void main() {
  late Database base;
  late Directory dossier;
  late ClientHttpPoli client;
  late DepotSources depotSources;
  late DepotTitres depotTitres;
  late DepotChapitres depotChapitres;
  late DepotListes depotListes;
  late DepotTitresSources depotTitresSources;
  late ServiceParametres parametres;

  setUp(() async {
    base = await ouvrirBaseDeTest();
    dossier = await Directory.systemTemp.createTemp('lectures_groupees');
    client = creerClientTest(
      (http.Request requete) async => http.Response('introuvable', 404),
      HorlogeFactice(),
    );
    depotSources = DepotSources(base);
    depotTitres = DepotTitres(base);
    depotChapitres = DepotChapitres(base);
    depotListes = DepotListes(base);
    depotTitresSources = DepotTitresSources(base);
    parametres = ServiceParametres(DepotParametres(base));
  });

  tearDown(() async {
    await base.close();
    await dossier.delete(recursive: true);
  });

  /// Service de la bibliothèque sur [baseService] (la vraie base, ou une
  /// base qui compte les requêtes), avec ou sans dépôt des sites.
  ServiceBibliotheque creerService(
    Database baseService, {
    bool avecSites = true,
  }) {
    final sources = DepotSources(baseService);
    return ServiceBibliotheque(
      depotSources: sources,
      depotTitres: DepotTitres(baseService),
      depotChapitres: DepotChapitres(baseService),
      depotListes: DepotListes(baseService),
      depotCategories: DepotCategories(baseService),
      fabriqueSources: FabriqueSources(client),
      serviceAjoutSite: ServiceAjoutSite(sources, DetecteurTypeSite(client)),
      client: client,
      serviceParametres: ServiceParametres(DepotParametres(baseService)),
      depotTitresSources: avecSites ? DepotTitresSources(baseService) : null,
    );
  }

  Future<int> idListe(String nom) async =>
      (await depotListes.chargerListeParNom(nom))!.id!;

  Future<Source> source(String nom, String url, {String langues = ''}) =>
      depotSources.enregistrerSource(
        Source(
          nom: nom,
          urlBase: url,
          typeSource: TypeSource.madara,
          langueParDefaut: langues,
        ),
      );

  Future<Titre> titre(
    String nom,
    Source site, {
    List<String> listes = const <String>[nomListeSuivis],
    String? languesPropres,
  }) async {
    final enregistre = await depotTitres.enregistrerTitre(
      Titre(
        idSource: site.id,
        urlTitre: '${site.urlBase}/titre/${Uri.encodeComponent(nom)}',
        nom: nom,
        languesPreferees: languesPropres,
      ),
    );
    for (final liste in listes) {
      await depotListes.ajouterTitre(await idListe(liste), enregistre.id!);
    }
    return enregistre;
  }

  /// Chapitre [numero] de [t] dans [langue] ; sans [publication], seule la
  /// date de détection le date.
  Chapitre chapitre(
    Titre t,
    double numero,
    String langue, {
    DateTime? publication,
    int? idSource,
    bool estLu = false,
    String suffixe = '',
  }) => Chapitre(
    idTitre: t.id,
    idSource: idSource,
    urlChapitre: 'https://exemple.org/${t.id}/$numero/$langue$suffixe',
    nom: 'Chapitre $numero',
    numero: numero,
    langue: langue,
    datePublication: publication,
    estLu: estLu,
  );

  /// Jeu varié : langues générales, langues d'un site, langues propres,
  /// variantes régionales et casse, plusieurs sites, lien seul, site retiré,
  /// égalités de date, chapitres sans date de publication, titres sans
  /// parution, titre seulement planifié.
  Future<void> remplirJeuVarie() async {
    await parametres.enregistrerLangues(<String>['fr', 'pt-br']);
    final general = await source('Général', 'https://general.example');
    final siteFr = await source('Site FR', 'https://fr.example', langues: 'fr');
    final siteEn = await source(
      'Site EN',
      'https://en.example',
      langues: 'en, ja',
    );
    final siteRetire = await source('Site retiré', 'https://retire.example');
    final debut = DateTime.utc(2026, 1, 1);

    // Langues générales ; variante régionale écrite en majuscules.
    final alpha = await titre('Alpha', general);
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(alpha, 1, 'fr', publication: DateTime.utc(2026, 1, 10)),
      chapitre(alpha, 2, 'pt-BR', publication: DateTime.utc(2026, 2, 1)),
      chapitre(alpha, 3, 'ru', publication: DateTime.utc(2026, 6, 1)),
    ], dateDetection: debut);

    // Langues du site (un seul site) ; égalité de date : le plus grand
    // numéro l'emporte ; l'anglais, plus récent, est ignoré.
    final bravo = await titre(
      'Bravo',
      siteFr,
      listes: <String>[nomListeFavoris],
    );
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(bravo, 1, 'fr', publication: DateTime.utc(2026, 3, 1)),
      chapitre(bravo, 2, 'fr', publication: DateTime.utc(2026, 3, 1)),
      chapitre(bravo, 3, 'en', publication: DateTime.utc(2026, 4, 1)),
    ], dateDetection: debut);

    // Deux sites lisibles : langues des sites ignorées (langues générales) ;
    // dernier chapitre venu du site secondaire, sans date de publication.
    final charlie = await titre(
      'Charlie',
      siteFr,
      listes: <String>[nomListeSuivis, nomListeFavoris],
    );
    final ajoutEn = DateTime.utc(2026, 4, 15);
    await depotTitresSources.ajouterSourceSecondaire(
      charlie.id!,
      siteEn.id!,
      '${siteEn.urlBase}/charlie',
      dateAjout: ajoutEn,
    );
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(charlie, 1, 'fr', publication: DateTime.utc(2026, 2, 1)),
    ], dateDetection: debut);
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(charlie, 2, 'fr', idSource: siteEn.id),
      chapitre(charlie, 2, 'en', idSource: siteEn.id),
    ], dateDetection: DateTime.utc(2026, 5, 1));

    // Lien seul en plus : toujours un seul site lisible, donc langues du
    // site (en, ja) ; en attente.
    final delta = await titre(
      'Delta',
      siteEn,
      listes: <String>[nomListeSuivis, nomListeEnAttente],
    );
    await depotTitresSources.ajouterSourceSecondaire(
      delta.id!,
      general.id!,
      '${general.urlBase}/delta',
      dateAjout: DateTime.utc(2026, 1, 2),
      lienSeul: true,
    );
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(delta, 7, 'ja'),
    ], dateDetection: DateTime.utc(2026, 7, 1));

    // Langues propres au titre.
    final echo = await titre('Echo', general, languesPropres: 'ru');
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(echo, 4, 'ru', publication: DateTime.utc(2026, 5, 5)),
      chapitre(echo, 5, 'fr', publication: DateTime.utc(2026, 8, 5)),
    ], dateDetection: debut);

    // Aucun chapitre ; aucun chapitre dans ses langues.
    await titre('foxtrot', general);
    final golf = await titre('Golf', general);
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(golf, 1, 'ko', publication: DateTime.utc(2026, 9, 1)),
    ], dateDetection: debut);

    // Seulement planifié : absent de l'onglet.
    final hotel = await titre(
      'Hotel',
      general,
      listes: <String>[nomListePlanifie],
    );
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(hotel, 1, 'fr', publication: DateTime.utc(2026, 9, 2)),
    ], dateDetection: debut);

    // Site du dernier chapitre retiré depuis : date d'ajout du site
    // principal (le chapitre lu reste, avec son ancienne source).
    final india = await titre('India', general);
    await depotTitresSources.ajouterSourceSecondaire(
      india.id!,
      siteRetire.id!,
      '${siteRetire.urlBase}/india',
      dateAjout: DateTime.utc(2026, 2, 2),
    );
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      chapitre(
        india,
        9,
        'fr',
        publication: DateTime.utc(2026, 3, 3),
        idSource: siteRetire.id,
        estLu: true,
      ),
    ], dateDetection: debut);
    await depotTitresSources.retirerSourceSecondaire(india.id!, siteRetire.id!);

    // Même date de parution : départagés par le nom, sans la casse.
    for (final nom in <String>['juliet', 'Kilo']) {
      final t = await titre(nom, general);
      await depotChapitres.enregistrerChapitres(<Chapitre>[
        chapitre(t, 1, 'fr', publication: DateTime.utc(2026, 1, 20)),
        // Même date et même numéro : le plus grand identifiant l'emporte.
        chapitre(
          t,
          1,
          'fr',
          publication: DateTime.utc(2026, 1, 20),
          suffixe: '-bis',
        ),
      ], dateDetection: debut);
    }
  }

  group("onglet Mises à jour : résultat identique à l'ancien calcul", () {
    for (final avecSites in <bool>[true, false]) {
      test('même résultat que le calcul titre par titre, '
          '${avecSites ? 'avec' : 'sans'} dépôt des sites', () async {
        await remplirJeuVarie();
        final service = creerService(base, avecSites: avecSites);

        final lignes = await service.chargerDernieresParutions();
        final reference = await _parutionsReference(
          depotListes: depotListes,
          depotTitres: depotTitres,
          depotSources: depotSources,
          depotChapitres: depotChapitres,
          depotTitresSources: avecSites ? depotTitresSources : null,
          general: await parametres.chargerLangues(),
        );

        expect(lignes.map(_decrire), reference.map(_decrire));
        // Résultat figé (lu avant le passage aux lectures groupées) :
        // l'ancien calcul lui-même ne doit pas dériver.
        expect(lignes.map((l) => l.titre.nom), <String>[
          'Delta',
          'Echo',
          'Charlie',
          'India',
          'Bravo',
          'Alpha',
          'juliet',
          'Kilo',
          'foxtrot',
          'Golf',
        ]);
        final parNom = <String, ParutionTitre>{
          for (final l in lignes) l.titre.nom: l,
        };
        expect(parNom['Alpha']!.dernierChapitre!.numero, 2);
        expect(parNom['Alpha']!.derniereParution, DateTime.utc(2026, 2, 1));
        expect(parNom['Bravo']!.langues, <String>['fr']);
        expect(parNom['Bravo']!.dernierChapitre!.numero, 2);
        // Deux sites lisibles : langues générales ; sans dépôt des sites,
        // un seul site connu, donc ses langues.
        expect(
          parNom['Charlie']!.langues,
          avecSites ? <String>['fr', 'pt-br'] : <String>['fr'],
        );
        expect(parNom['Charlie']!.dernierChapitre!.langue, 'fr');
        expect(parNom['Charlie']!.dernierChapitre!.numero, 2);
        expect(parNom['Delta']!.langues, <String>['en', 'ja']);
        expect(parNom['Delta']!.estEnAttente, isTrue);
        expect(parNom['Echo']!.dernierChapitre!.numero, 4);
        expect(parNom['foxtrot']!.dernierChapitre, isNull);
        expect(parNom['Golf']!.derniereParution, isNull);
        expect(
          parNom['juliet']!.dernierChapitre!.urlChapitre,
          endsWith('-bis'),
        );
        if (avecSites) {
          expect(parNom['Charlie']!.dateAjoutSite, DateTime.utc(2026, 4, 15));
          final india = parNom['India']!;
          expect(
            india.dateAjoutSite,
            (await depotTitresSources.chargerLienPrincipal(india.titre.id!))!
                .dateAjout,
          );
        } else {
          expect(lignes.every((l) => l.dateAjoutSite == null), isTrue);
        }
      });
    }

    test('aucun titre suivi : liste vide', () async {
      expect(await creerService(base).chargerDernieresParutions(), isEmpty);
    });
  });

  test("le nombre de requêtes de l'onglet Mises à jour ne dépend pas du "
      'nombre de titres', () async {
    await parametres.enregistrerLangues(<String>['fr']);
    final site = await source('Site', 'https://site.example');
    final secondaire = await source('Second', 'https://second.example');
    var numeroTitre = 0;
    Future<void> ajouterTitres(int nombre) async {
      for (var i = 0; i < nombre; i++) {
        final t = await titre(
          'Titre ${numeroTitre++}',
          site,
          listes: <String>[
            if (i.isEven) nomListeSuivis else nomListeFavoris,
            if (i % 3 == 0) nomListeEnAttente,
          ],
        );
        // Un titre sur deux a aussi un second site.
        if (i.isOdd) {
          await depotTitresSources.ajouterSourceSecondaire(
            t.id!,
            secondaire.id!,
            '${secondaire.urlBase}/${t.id}',
          );
        }
        await depotChapitres.enregistrerChapitres(<Chapitre>[
          chapitre(t, 1, 'fr', publication: DateTime.utc(2026, 1, 1 + i)),
          chapitre(t, 2, 'fr'),
        ], dateDetection: DateTime.utc(2026, 3, 1));
      }
    }

    final comptee = _BaseComptee(base);
    final service = creerService(comptee);

    await ajouterTitres(3);
    comptee.nombreRequetes = 0;
    expect(await service.chargerDernieresParutions(), hasLength(3));
    final avecTroisTitres = comptee.nombreRequetes;

    await ajouterTitres(60);
    comptee.nombreRequetes = 0;
    expect(await service.chargerDernieresParutions(), hasLength(63));

    expect(comptee.nombreRequetes, avecTroisTitres);
  });

  group('lectures groupées de la file et des chapitres', () {
    late DepotTelechargements depotTelechargements;
    late ServiceTelechargement telechargement;
    late Titre premier;
    late Titre second;
    late List<int> idsPremier;
    late List<int> idsSecond;

    setUp(() async {
      depotTelechargements = DepotTelechargements(base);
      telechargement = ServiceTelechargement(
        depotTelechargements: depotTelechargements,
        depotChapitres: depotChapitres,
        depotTitres: depotTitres,
        depotListes: depotListes,
        depotSources: depotSources,
        stockage: StockageTelechargements(dossier.path),
        fabriqueSources: FabriqueSources(client),
        client: client,
        serviceParametres: parametres,
      );
      final site = await source('Site', 'https://site.example');
      premier = await titre('Premier', site);
      second = await titre('Second', site);
      Future<List<int>> chapitres(Titre t) async {
        await depotChapitres.enregistrerChapitres(<Chapitre>[
          for (var n = 1; n <= 3; n++) chapitre(t, n.toDouble(), 'fr'),
        ]);
        return <int>[
          for (final c in await depotChapitres.chargerChapitres(t.id!)) c.id!,
        ];
      }

      idsPremier = await chapitres(premier);
      idsSecond = await chapitres(second);
      // File : premier titre en attente, terminé, échec ; second en attente.
      for (final id in <int>[...idsPremier, idsSecond.first]) {
        await depotTelechargements.ajouterEnFile(id);
      }
      final file = await depotTelechargements.chargerFile();
      Future<void> statut(int idChapitre, StatutTelechargement s) =>
          depotTelechargements.enregistrerStatut(
            file.firstWhere((t) => t.idChapitre == idChapitre).id!,
            s,
          );
      await statut(idsPremier[1], StatutTelechargement.termine);
      await statut(idsPremier[2], StatutTelechargement.echec);
    });

    tearDown(() => telechargement.fermer());

    test(
      'chargerFile filtre par statut, et renvoie tout sans filtre',
      () async {
        expect(await telechargement.chargerFile(), hasLength(4));
        final actifs = await telechargement.chargerFile(
          statuts: <StatutTelechargement>{
            StatutTelechargement.enAttente,
            StatutTelechargement.enCours,
          },
        );
        expect(actifs.map((t) => t.idChapitre), <int>[
          idsPremier[0],
          idsSecond[0],
        ]);
        expect(
          await telechargement.chargerFile(statuts: <StatutTelechargement>{}),
          isEmpty,
        );
      },
    );

    test('compterParStatut compte chaque statut, 0 compris', () async {
      expect(
        await telechargement.compterParStatut(),
        <StatutTelechargement, int>{
          StatutTelechargement.enAttente: 2,
          StatutTelechargement.enCours: 0,
          StatutTelechargement.termine: 1,
          StatutTelechargement.echec: 1,
        },
      );
    });

    test('chargerFileDuTitre ne renvoie que les lignes du titre', () async {
      final file = await telechargement.chargerFileDuTitre(premier.id!);
      expect(file.map((t) => t.idChapitre), idsPremier);
      final echecs = await telechargement.chargerFileDuTitre(
        premier.id!,
        statuts: <StatutTelechargement>{StatutTelechargement.echec},
      );
      expect(echecs.single.idChapitre, idsPremier[2]);
      expect(
        (await telechargement.chargerFileDuTitre(second.id!)).single.idChapitre,
        idsSecond[0],
      );
    });

    test("lignes d'un chapitre et de plusieurs chapitres", () async {
      final ligne = await telechargement.chargerTelechargementDuChapitre(
        idsPremier[1],
      );
      expect(ligne!.statut, StatutTelechargement.termine);
      expect(
        await telechargement.chargerTelechargementDuChapitre(idsSecond[1]),
        isNull,
      );

      final lignes = await telechargement.chargerTelechargementsDesChapitres(
        <int>[idsPremier[0], idsSecond[1], idsSecond[0], idsPremier[0]],
      );
      expect(lignes.keys.toSet(), <int>{idsPremier[0], idsSecond[0]});
      expect(lignes[idsSecond[0]]!.statut, StatutTelechargement.enAttente);
    });

    test('chargerChapitresAvecTitre donne chapitre et nom du titre, sans '
        'les chapitres disparus', () async {
      final service = creerService(base);
      final resultat = await service.chargerChapitresAvecTitre(<int>[
        idsSecond[2],
        idsPremier[0],
        999999,
        idsSecond[2],
      ]);
      expect(resultat.keys, <int>[idsSecond[2], idsPremier[0]]);
      expect(resultat[idsSecond[2]]!.nomTitre, 'Second');
      expect(resultat[idsPremier[0]]!.chapitre.numero, 1);
      expect(await service.chargerChapitresAvecTitre(<int>[]), isEmpty);
    });
  });
}

// Ticket GitHub #2 : progression de lecture à l'export et à l'import, puis
// application d'une progression en attente à la lecture des chapitres d'un
// site. Bases en mémoire, dossier temporaire, sites simulés : aucun réseau.
import 'dart:convert';
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_categories.dart';
import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_progressions_importees.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/depot_titres_sources.dart';
import 'package:bibliotheque_perso/donnees/gestionnaire_transactions.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/contenu_chapitre.dart';
import 'package:bibliotheque_perso/modeles/fiche_titre.dart';
import 'package:bibliotheque_perso/modeles/progression_importee.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/service_ajout_site.dart';
import 'package:bibliotheque_perso/services/service_bibliotheque.dart';
import 'package:bibliotheque_perso/services/service_export.dart';
import 'package:bibliotheque_perso/services/service_import.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/detecteur_type_site.dart';
import 'package:bibliotheque_perso/sources/erreur_source.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:bibliotheque_perso/sources/source_site.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';
import '../sources/outils_tests_sources.dart';

/// Adresse du titre sur le site secondaire simulé.
const String _urlSecondaire = 'https://exemple-scan.test/titre/abc';

/// Une base en mémoire avec ses dépôts et ses services d'export et
/// d'import, assemblés comme dans l'application.
class _Bibliotheque {
  _Bibliotheque(this.base)
    : sources = DepotSources(base),
      titres = DepotTitres(base),
      chapitres = DepotChapitres(base),
      liens = DepotTitresSources(base),
      progressions = DepotProgressionsImportees(base),
      parametres = ServiceParametres(DepotParametres(base));

  final Database base;
  final DepotSources sources;
  final DepotTitres titres;
  final DepotChapitres chapitres;
  final DepotTitresSources liens;
  final DepotProgressionsImportees progressions;
  final ServiceParametres parametres;

  ServiceExport export(String dossier) => ServiceExport(
    depotSources: sources,
    depotTitres: titres,
    depotChapitres: chapitres,
    depotListes: DepotListes(base),
    depotCategories: DepotCategories(base),
    dossierExports: dossier,
    serviceParametres: parametres,
    depotTitresSources: liens,
  );

  /// Import « tout ou rien » ; [avecTransaction] à `false` : chaque
  /// écriture garde sa transaction (anciens assemblages).
  ServiceImport import({bool avecTransaction = true}) => ServiceImport(
    depotSources: sources,
    depotTitres: titres,
    depotTitresSources: liens,
    depotListes: DepotListes(base),
    depotCategories: DepotCategories(base),
    serviceParametres: parametres,
    depotParametres: DepotParametres(base),
    gestionnaireTransactions: avecTransaction
        ? GestionnaireTransactions(base)
        : null,
    depotProgressionsImportees: progressions,
  );

  /// Chapitres 1 à [nombre] du titre [idTitre] (en français), venant de
  /// [idSource].
  Future<void> ajouterChapitres(
    int idTitre,
    int nombre, {
    required int idSource,
  }) async {
    await chapitres.enregistrerChapitres(<Chapitre>[
      for (var n = 1; n <= nombre; n++)
        Chapitre(
          idTitre: idTitre,
          urlChapitre: '$urlTitreReference/chapitre/$n',
          nom: 'Chapitre $n',
          numero: n.toDouble(),
          langue: 'fr',
        ),
    ], idSource: idSource);
  }

  /// Numéros des chapitres lus du titre, triés.
  Future<List<double>> numerosLus(int idTitre) async => <double>[
    for (final chapitre in await chapitres.chargerChapitres(idTitre))
      if (chapitre.estLu) chapitre.numero,
  ]..sort();
}

/// Site simulé : une fiche et des chapitres par adresse de titre.
class _SiteSimule implements SourceSite {
  final Map<String, FicheTitre> fiches = <String, FicheTitre>{};
  final Map<String, List<Chapitre>> chapitres = <String, List<Chapitre>>{};

  @override
  Future<FicheTitre> recupererFiche(String urlTitre) async {
    final fiche = fiches[urlTitre];
    if (fiche == null) {
      throw ErreurSource(urlTitre, "Cette page n'est pas un titre");
    }
    return fiche;
  }

  @override
  Future<List<Chapitre>> recupererChapitres(String urlTitre) async =>
      chapitres[urlTitre] ?? const <Chapitre>[];

  @override
  Future<List<Titre>> rechercher(String requete) async => const <Titre>[];

  @override
  Future<ContenuChapitre> recupererContenu(String urlChapitre) async =>
      throw ErreurSource(urlChapitre, 'non simulé');
}

/// Fabrique qui renvoie le site simulé de l'hôte de la source.
class _FabriqueSimulee extends FabriqueSources {
  _FabriqueSimulee(super.client, this.sites);

  final Map<String, _SiteSimule> sites;

  @override
  SourceSite creer(
    Source source, {
    List<String>? niveauxContenuRecherche,
    IdentifiantsApi? identifiantsApi,
  }) => sites[Uri.parse(source.urlBase).host]!;
}

/// Chapitres 1 à [nombre] d'un site, tels que l'adaptateur les renvoie.
List<Chapitre> _chapitresDuSite(String racine, int nombre) => <Chapitre>[
  for (var n = 1; n <= nombre; n++)
    Chapitre(
      urlChapitre: '$racine/chapitre/$n',
      nom: 'Chapitre $n',
      numero: n.toDouble(),
      langue: 'fr',
    ),
];

void main() {
  late _Bibliotheque origine;
  late _Bibliotheque cible;
  late Directory dossier;

  setUp(() async {
    origine = _Bibliotheque(await ouvrirBaseDeTest());
    cible = _Bibliotheque(await ouvrirBaseDeTest());
    dossier = await Directory.systemTemp.createTemp('progression_lecture_');
  });

  tearDown(() async {
    await origine.base.close();
    await cible.base.close();
    if (await dossier.exists()) await dossier.delete(recursive: true);
  });

  /// Sur l'appareil d'origine : le titre de référence (MangaDex), chapitres
  /// 1 à 5, lus jusqu'au 3.
  Future<void> remplirOrigine() async {
    final source = await origine.sources.enregistrerSource(sourceMangaDex);
    final titre = await origine.titres.enregistrerTitre(
      Titre(idSource: source.id, urlTitre: urlTitreReference, nom: 'Titre'),
    );
    await origine.ajouterChapitres(titre.id!, 5, idSource: source.id!);
    await origine.chapitres.marquerLusJusqua(titre.id!, 3);
  }

  Future<String> jsonOrigine({bool inclureProgression = true}) async {
    final contenu = await origine.export(dossier.path).chargerContenu();
    return ServiceExport.produireJson(
      inclureProgression ? contenu : ServiceExport.sansProgression(contenu),
    );
  }

  Map<String, Object?> titreDuJson(String texte) =>
      ((jsonDecode(texte) as Map<String, Object?>)['titres']! as List<Object?>)
              .single!
          as Map<String, Object?>;

  group('export', () {
    test(
      "par défaut, l'export contient le dernier chapitre lu et le dit",
      () async {
        await remplirOrigine();
        final texte = await jsonOrigine();
        final json = jsonDecode(texte) as Map<String, Object?>;
        expect(json['progressionIncluse'], isTrue);
        final dernier =
            titreDuJson(texte)['dernierChapitreLu']! as Map<String, Object?>;
        expect(dernier['numero'], 3);
        expect(dernier['langue'], 'fr');
      },
    );

    test(
      'sans la progression, aucun dernier chapitre lu ni ligne Markdown',
      () async {
        await remplirOrigine();
        final contenu = ServiceExport.sansProgression(
          await origine.export(dossier.path).chargerContenu(),
        );
        final texte = ServiceExport.produireJson(contenu);
        final json = jsonDecode(texte) as Map<String, Object?>;
        expect(json['progressionIncluse'], isFalse);
        final titre = titreDuJson(texte);
        expect(titre.containsKey('dernierChapitreLu'), isTrue);
        expect(titre['dernierChapitreLu'], isNull);
        // Le reste du titre est inchangé.
        expect(titre['nombreChapitres'], 5);
        final markdown = ServiceExport.produireMarkdown(contenu);
        expect(markdown, isNot(contains('dernier chapitre lu')));
        expect(markdown, isNot(contains('aucun chapitre lu')));
      },
    );

    test(
      "avec la progression, le Markdown donne le dernier chapitre lu",
      () async {
        await remplirOrigine();
        final markdown = ServiceExport.produireMarkdown(
          await origine.export(dossier.path).chargerContenu(),
        );
        expect(markdown, contains('dernier chapitre lu : 3 (fr)'));
      },
    );

    test("exporter(inclureProgression: false) écrit des fichiers sans "
        'progression', () async {
      await remplirOrigine();
      final resultat = await origine
          .export(dossier.path)
          .exporter(inclureProgression: false);
      final texte = await File(resultat.cheminJson).readAsString();
      expect(
        (jsonDecode(texte) as Map<String, Object?>)['progressionIncluse'],
        isFalse,
      );
      expect(titreDuJson(texte)['dernierChapitreLu'], isNull);
      final markdown = await File(resultat.cheminMarkdown).readAsString();
      expect(markdown, isNot(contains('chapitre lu')));
    });

    test('exporter() garde la progression par défaut', () async {
      await remplirOrigine();
      final resultat = await origine.export(dossier.path).exporter();
      final texte = await File(resultat.cheminJson).readAsString();
      expect(
        (titreDuJson(texte)['dernierChapitreLu']!
            as Map<String, Object?>)['numero'],
        3,
      );
    });
  });

  group('lecture du fichier', () {
    String fichier(Map<String, Object?> titre, {Object? progressionIncluse}) =>
        jsonEncode(<String, Object?>{
          'format': 'bibliotheque_perso-export',
          'version': 5,
          'progressionIncluse': ?progressionIncluse,
          'titres': <Object?>[
            <String, Object?>{
              'nom': 'Titre',
              'url': 'https://mangadex.org/title/x',
              ...titre,
            },
          ],
        });

    test('un ancien fichier sans le champ inclut la progression', () {
      final contenu = ServiceImport.lireJson(
        fichier(<String, Object?>{
          'dernierChapitreLu': <String, Object?>{'numero': 12.5, 'langue': ''},
        }),
      );
      expect(contenu.progressionIncluse, isTrue);
      expect(contenu.titres.single.numeroDernierChapitreLu, 12.5);
      // Langue vide : inconnue (null), jamais un texte vide.
      expect(contenu.titres.single.langueDernierChapitreLu, isNull);
    });

    test('progressionIncluse à false fait ignorer un dernier chapitre lu', () {
      final contenu = ServiceImport.lireJson(
        fichier(<String, Object?>{
          'dernierChapitreLu': <String, Object?>{'numero': 4, 'langue': 'fr'},
        }, progressionIncluse: false),
      );
      expect(contenu.progressionIncluse, isFalse);
      expect(contenu.titres.single.numeroDernierChapitreLu, isNull);
    });

    test('un numéro illisible, négatif ou absent est ignoré sans erreur', () {
      expect(ServiceImport.numeroChapitreImporte('3'), isNull);
      expect(ServiceImport.numeroChapitreImporte(-1), isNull);
      // 0 (oneshot) marquerait tous les chapitres de numéro 0 : ignoré.
      expect(ServiceImport.numeroChapitreImporte(0), isNull);
      expect(ServiceImport.numeroChapitreImporte(null), isNull);
      expect(ServiceImport.numeroChapitreImporte(double.nan), isNull);
      expect(ServiceImport.numeroChapitreImporte(7), 7.0);
      final contenu = ServiceImport.lireJson(
        fichier(<String, Object?>{'dernierChapitreLu': 'trois'}),
      );
      expect(contenu.erreursLecture, isEmpty);
      expect(contenu.titres.single.numeroDernierChapitreLu, isNull);
    });
  });

  group('import', () {
    /// Sur l'appareil cible : la source MangaDex et, si [chapitres] > 0, le
    /// titre de référence avec ses chapitres (lus jusqu'à [lusJusqua]).
    Future<int?> preparerCible({int chapitres = 0, double? lusJusqua}) async {
      final source = await cible.sources.enregistrerSource(sourceMangaDex);
      if (chapitres == 0) return null;
      final titre = await cible.titres.enregistrerTitre(
        Titre(idSource: source.id, urlTitre: urlTitreReference, nom: 'Ici'),
      );
      await cible.ajouterChapitres(titre.id!, chapitres, idSource: source.id!);
      if (lusJusqua != null) {
        await cible.chapitres.marquerLusJusqua(titre.id!, lusJusqua);
      }
      return titre.id;
    }

    test('un titre retrouvé avec des chapitres reçoit tout de suite sa '
        'progression', () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5);
      final resultat = await cible.import().importerTexte(await jsonOrigine());
      expect(resultat.erreurs, isEmpty);
      expect(resultat.progressionsAppliquees, 1);
      expect(resultat.progressionsEnAttente, 0);
      expect(resultat.chapitresMarquesLus, 3);
      expect(resultat.progressionReprise, isTrue);
      expect(resultat.resume, contains('Progression de lecture reprise'));
      expect(await cible.numerosLus(idTitre!), <double>[1, 2, 3]);
      // Appliquée : plus rien en attente.
      expect(await cible.progressions.chargerProgressionsImportees(), isEmpty);
    });

    test(
      'un titre ajouté sans chapitre garde sa progression en attente',
      () async {
        await remplirOrigine();
        await preparerCible();
        final resultat = await cible.import().importerTexte(
          await jsonOrigine(),
        );
        expect(resultat.titresAjoutes, 1);
        expect(resultat.progressionsAppliquees, 0);
        expect(resultat.progressionsEnAttente, 1);
        expect(resultat.resume, contains('progression de lecture sera alors'));
        final idTitre = (await cible.titres.chargerTitres()).single.id!;
        final attente = await cible.progressions.chargerProgressionImportee(
          idTitre,
        );
        expect(attente?.numero, 3);
        expect(attente?.langue, 'fr');
      },
    );

    test(
      "l'import ne fait jamais reculer la progression de l'appareil",
      () async {
        await remplirOrigine();
        final idTitre = await preparerCible(chapitres: 5, lusJusqua: 5);
        final resultat = await cible.import().importerTexte(
          await jsonOrigine(),
        );
        expect(resultat.progressionsAppliquees, 0);
        expect(resultat.chapitresMarquesLus, 0);
        expect(await cible.numerosLus(idTitre!), <double>[1, 2, 3, 4, 5]);
        // Déjà en avance : la progression importée n'est pas gardée.
        expect(
          await cible.progressions.chargerProgressionsImportees(),
          isEmpty,
        );
      },
    );

    test(
      "un chapitre lu au-delà de la progression importée le reste",
      () async {
        await remplirOrigine();
        final idTitre = await preparerCible(chapitres: 5);
        final chapitre5 = (await cible.chapitres.chargerChapitres(idTitre!))
            .firstWhere((chapitre) => chapitre.numero == 5);
        await cible.chapitres.marquerLu(chapitre5.id!);
        await cible.import().importerTexte(await jsonOrigine());
        // Le 5 lu sur l'appareil est en avance : rien n'est changé.
        expect(await cible.numerosLus(idTitre), <double>[5]);
      },
    );

    test("option désactivée : la progression du fichier est ignorée", () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5);
      final resultat = await cible.import().importerTexte(
        await jsonOrigine(),
        reprendreProgression: false,
      );
      expect(resultat.progressionReprise, isFalse);
      expect(resultat.progressionsAppliquees, 0);
      expect(await cible.numerosLus(idTitre!), isEmpty);
      expect(await cible.progressions.chargerProgressionsImportees(), isEmpty);
    });

    test(
      'option désactivée : le bilan dit que les lectures ne sont pas reprises',
      () async {
        await remplirOrigine();
        await preparerCible();
        final resultat = await cible.import().importerTexte(
          await jsonOrigine(),
          reprendreProgression: false,
        );
        expect(resultat.resume, contains('déjà lus ne sont pas repris'));
        expect(
          await cible.progressions.chargerProgressionsImportees(),
          isEmpty,
        );
      },
    );

    test('un fichier exporté sans progression ne marque rien', () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5);
      final resultat = await cible.import().importerTexte(
        await jsonOrigine(inclureProgression: false),
      );
      expect(resultat.progressionReprise, isFalse);
      expect(await cible.numerosLus(idTitre!), isEmpty);
    });

    test('sans transaction, la progression est aussi reprise', () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5);
      final resultat = await cible
          .import(avecTransaction: false)
          .importerFichier(await _ecrire(dossier, await jsonOrigine()));
      expect(resultat.erreurs, isEmpty);
      expect(resultat.progressionsAppliquees, 1);
      expect(await cible.numerosLus(idTitre!), <double>[1, 2, 3]);
    });

    test("un ancien fichier sans le champ progressionIncluse reprend la "
        "progression à l'import", () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5);
      final json = jsonDecode(await jsonOrigine()) as Map<String, Object?>
        ..remove('progressionIncluse');
      final resultat = await cible.import().importerTexte(jsonEncode(json));
      expect(resultat.erreurs, isEmpty);
      expect(resultat.progressionReprise, isTrue);
      expect(resultat.progressionsAppliquees, 1);
      expect(await cible.numerosLus(idTitre!), <double>[1, 2, 3]);
    });

    test("progressionIncluse à false : le dernier chapitre lu présent dans "
        "le fichier n'est ni appliqué ni gardé en attente", () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5);
      final json = jsonDecode(await jsonOrigine()) as Map<String, Object?>;
      // Fichier incohérent (modifié à la main) : le champ l'emporte.
      json['progressionIncluse'] = false;
      final resultat = await cible.import().importerTexte(jsonEncode(json));
      expect(resultat.erreurs, isEmpty);
      expect(resultat.progressionReprise, isFalse);
      expect(resultat.progressionsAppliquees, 0);
      expect(resultat.progressionsEnAttente, 0);
      expect(await cible.numerosLus(idTitre!), isEmpty);
      expect(await cible.progressions.chargerProgressionsImportees(), isEmpty);
    });

    test("progressionIncluse à false pour un titre ajouté : rien n'est gardé "
        'en attente', () async {
      await remplirOrigine();
      await preparerCible();
      final json = jsonDecode(await jsonOrigine()) as Map<String, Object?>;
      json['progressionIncluse'] = false;
      final resultat = await cible.import().importerTexte(jsonEncode(json));
      expect(resultat.titresAjoutes, 1);
      expect(resultat.progressionsEnAttente, 0);
      expect(await cible.progressions.chargerProgressionsImportees(), isEmpty);
    });

    test("progression locale en avance (lus jusqu'au 4, fichier au 3) : "
        'aucun chapitre modifié et progression supprimée', () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5, lusJusqua: 4);
      final resultat = await cible.import().importerTexte(await jsonOrigine());
      expect(resultat.erreurs, isEmpty);
      expect(resultat.progressionsAppliquees, 0);
      expect(resultat.progressionsEnAttente, 0);
      expect(resultat.chapitresMarquesLus, 0);
      expect(await cible.numerosLus(idTitre!), <double>[1, 2, 3, 4]);
      expect(await cible.progressions.chargerProgressionsImportees(), isEmpty);
    });

    test('un dernier chapitre lu décimal (12.5) marque 12 et 12.5 mais pas '
        '13', () async {
      final source = await origine.sources.enregistrerSource(sourceMangaDex);
      final titre = await origine.titres.enregistrerTitre(
        Titre(idSource: source.id, urlTitre: urlTitreReference, nom: 'Titre'),
      );
      List<Chapitre> chapitres(int idTitre) => <Chapitre>[
        for (final numero in const <double>[12, 12.5, 13])
          Chapitre(
            idTitre: idTitre,
            urlChapitre: '$urlTitreReference/chapitre/$numero',
            nom: 'Chapitre $numero',
            numero: numero,
            langue: 'fr',
          ),
      ];
      await origine.chapitres.enregistrerChapitres(
        chapitres(titre.id!),
        idSource: source.id!,
      );
      await origine.chapitres.marquerLusJusqua(titre.id!, 12.5);

      final sourceCible = await cible.sources.enregistrerSource(sourceMangaDex);
      final titreCible = await cible.titres.enregistrerTitre(
        Titre(
          idSource: sourceCible.id,
          urlTitre: urlTitreReference,
          nom: 'Ici',
        ),
      );
      await cible.chapitres.enregistrerChapitres(
        chapitres(titreCible.id!),
        idSource: sourceCible.id!,
      );
      final resultat = await cible.import().importerTexte(await jsonOrigine());
      expect(resultat.chapitresMarquesLus, 2);
      expect(await cible.numerosLus(titreCible.id!), <double>[12, 12.5]);
    });

    test("sans dépôt des progressions, l'import ignore la progression sans "
        'erreur', () async {
      await remplirOrigine();
      final idTitre = await preparerCible(chapitres: 5);
      final ancien = ServiceImport(
        depotSources: cible.sources,
        depotTitres: cible.titres,
        depotTitresSources: cible.liens,
        depotListes: DepotListes(cible.base),
        depotCategories: DepotCategories(cible.base),
      );
      final resultat = await ancien.importerTexte(await jsonOrigine());
      expect(resultat.erreurs, isEmpty);
      expect(resultat.progressionReprise, isFalse);
      expect(await cible.numerosLus(idTitre!), isEmpty);
    });
  });

  group('après la lecture des chapitres sur un site', () {
    late _SiteSimule mangaDex;
    late _SiteSimule secondaire;
    late ServiceBibliotheque bibliotheque;

    setUp(() {
      final ClientHttpPoli client = creerClientTest(
        (http.Request requete) async => http.Response('introuvable', 404),
        HorlogeFactice(),
      );
      mangaDex = _SiteSimule()
        ..fiches[urlTitreReference] = FicheTitre(
          titre: Titre(urlTitre: urlTitreReference, nom: 'Titre du site'),
        );
      secondaire = _SiteSimule();
      bibliotheque = ServiceBibliotheque(
        depotSources: cible.sources,
        depotTitres: cible.titres,
        depotChapitres: cible.chapitres,
        depotListes: DepotListes(cible.base),
        depotCategories: DepotCategories(cible.base),
        fabriqueSources: _FabriqueSimulee(client, <String, _SiteSimule>{
          'mangadex.org': mangaDex,
          'exemple-scan.test': secondaire,
        }),
        serviceAjoutSite: ServiceAjoutSite(
          cible.sources,
          DetecteurTypeSite(client),
        ),
        client: client,
        depotTitresSources: cible.liens,
        depotProgressionsImportees: cible.progressions,
      );
    });

    /// Importe le fichier d'origine dans la cible vide (titre ajouté, sans
    /// chapitre) et renvoie le titre ajouté.
    Future<Titre> importerSansChapitre() async {
      await remplirOrigine();
      await cible.sources.enregistrerSource(sourceMangaDex);
      final resultat = await cible.import().importerTexte(await jsonOrigine());
      expect(resultat.progressionsEnAttente, 1);
      return (await cible.titres.chargerTitres()).single;
    }

    test('la première lecture du site principal applique la progression en '
        'attente', () async {
      final titre = await importerSansChapitre();
      mangaDex.chapitres[urlTitreReference] = _chapitresDuSite(
        urlTitreReference,
        6,
      );
      // Chemin de la vérification des mises à jour (ServiceMisesAJour).
      final resultat = await bibliotheque.actualiserSiteDuTitre(
        titre,
        titre.idSource!,
      );
      expect(resultat.nombreNouveauxChapitres, 6);
      expect(await cible.numerosLus(titre.id!), <double>[1, 2, 3]);
      expect(await cible.progressions.chargerProgressionsImportees(), isEmpty);
    });

    test("une fois appliquée par actualiserSiteDuTitre, la progression ne "
        "marque plus les chapitres suivants qui paraissent ensuite", () async {
      final titre = await importerSansChapitre();
      mangaDex.chapitres[urlTitreReference] = _chapitresDuSite(
        urlTitreReference,
        4,
      );
      await bibliotheque.actualiserSiteDuTitre(titre, titre.idSource!);
      expect(await cible.numerosLus(titre.id!), <double>[1, 2, 3]);
      // Nouvelle parution : le chapitre 5 arrive, il reste non lu.
      mangaDex.chapitres[urlTitreReference] = _chapitresDuSite(
        urlTitreReference,
        5,
      );
      final resultat = await bibliotheque.actualiserSiteDuTitre(
        titre,
        titre.idSource!,
      );
      expect(resultat.nombreNouveauxChapitres, 1);
      expect(await cible.numerosLus(titre.id!), <double>[1, 2, 3]);
    });

    test(
      'sans chapitre sur le site, la progression reste en attente',
      () async {
        final titre = await importerSansChapitre();
        await bibliotheque.actualiserTitre(titre);
        expect(
          (await cible.progressions.chargerProgressionImportee(titre.id!))
              ?.numero,
          3,
        );
      },
    );

    test("les chapitres d'un site secondaire appliquent aussi la "
        'progression', () async {
      final titre = await importerSansChapitre();
      final source = await cible.sources.enregistrerSource(
        const Source(
          nom: 'Exemple',
          urlBase: 'https://exemple-scan.test',
          typeSource: TypeSource.generique,
        ),
      );
      await cible.liens.ajouterSourceSecondaire(
        titre.id!,
        source.id!,
        _urlSecondaire,
      );
      // Le site principal ne donne aucun chapitre : seul le secondaire en a.
      secondaire.chapitres[_urlSecondaire] = _chapitresDuSite(
        _urlSecondaire,
        4,
      );
      await bibliotheque.actualiserTitre(titre);
      expect(await cible.numerosLus(titre.id!), <double>[1, 2, 3]);
      expect(await cible.progressions.chargerProgressionsImportees(), isEmpty);
    });

    test(
      'sans progression en attente, la lecture du site ne marque rien',
      () async {
        await cible.sources.enregistrerSource(sourceMangaDex);
        mangaDex.chapitres[urlTitreReference] = _chapitresDuSite(
          urlTitreReference,
          3,
        );
        final resultat = await bibliotheque.ajouterTitreDepuisUrl(
          urlTitreReference,
        );
        expect(resultat.nombreNouveauxChapitres, 3);
        expect(await cible.numerosLus(resultat.titre.id!), isEmpty);
      },
    );

    test("une progression enregistrée avant l'ajout d'un site est appliquée à "
        "l'ajout de ce site", () async {
      final titre = await importerSansChapitre();
      await cible.sources.enregistrerSource(
        const Source(
          nom: 'Exemple',
          urlBase: 'https://exemple-scan.test',
          typeSource: TypeSource.generique,
        ),
      );
      secondaire
        ..fiches[_urlSecondaire] = FicheTitre(
          titre: Titre(urlTitre: _urlSecondaire, nom: 'Titre secondaire'),
        )
        ..chapitres[_urlSecondaire] = _chapitresDuSite(_urlSecondaire, 5);
      await bibliotheque.ajouterSiteAuTitre(titre.id!, _urlSecondaire);
      expect(await cible.numerosLus(titre.id!), <double>[1, 2, 3]);
    });

    test('la progression en attente garde sa langue et sa date UTC', () async {
      final titre = await importerSansChapitre();
      final attente = (await cible.progressions.chargerProgressionImportee(
        titre.id!,
      ))!;
      expect(attente, isA<ProgressionImportee>());
      expect(attente.langue, 'fr');
      expect(attente.dateImport.isUtc, isTrue);
    });
  });
}

/// Écrit [texte] dans un fichier JSON de [dossier] et renvoie son chemin.
Future<String> _ecrire(Directory dossier, String texte) async {
  final fichier = File('${dossier.path}/import.json');
  await fichier.writeAsString(texte);
  return fichier.path;
}

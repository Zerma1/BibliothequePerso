// Export et import des identifiants d'API des sites (version 0.7.1,
// exigence du client) : option d'export désactivée par défaut, restauration
// à l'import, compatibilité des anciens fichiers. Bases en mémoire, dossier
// temporaire ; aucun réseau.
import 'dart:convert';
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_categories.dart';
import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/depot_titres_sources.dart';
import 'package:bibliotheque_perso/donnees/gestionnaire_transactions.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/services/constantes_services.dart';
import 'package:bibliotheque_perso/services/service_export.dart';
import 'package:bibliotheque_perso/services/service_import.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';

const String _secret = 'jeton-secret-abcdef123456';

const IdentifiantsApi _identifiants = IdentifiantsApi(
  nomEnTete: 'Authorization',
  valeur: 'Bearer $_secret',
);

const Source _siteApi = Source(
  nom: 'Site API',
  urlBase: 'https://api-lecture.test',
  typeSource: TypeSource.madara,
);

/// Une base en mémoire avec ses services d'export et d'import.
class _Bibliotheque {
  _Bibliotheque(this.base, this.dossier) : sources = DepotSources(base);

  final Database base;
  final String dossier;
  final DepotSources sources;

  ServiceExport get export => ServiceExport(
    depotSources: sources,
    depotTitres: DepotTitres(base),
    depotChapitres: DepotChapitres(base),
    depotListes: DepotListes(base),
    depotCategories: DepotCategories(base),
    dossierExports: dossier,
    serviceParametres: ServiceParametres(DepotParametres(base)),
    depotTitresSources: DepotTitresSources(base),
  );

  ServiceImport import({bool transaction = true}) => ServiceImport(
    depotSources: sources,
    depotTitres: DepotTitres(base),
    depotTitresSources: DepotTitresSources(base),
    depotListes: DepotListes(base),
    depotCategories: DepotCategories(base),
    depotParametres: DepotParametres(base),
    gestionnaireTransactions: transaction
        ? GestionnaireTransactions(base)
        : null,
  );
}

void main() {
  late Directory dossier;
  late _Bibliotheque origine;
  late _Bibliotheque cible;

  setUp(() async {
    dossier = await Directory.systemTemp.createTemp('export_identifiants');
    origine = _Bibliotheque(await ouvrirBaseDeTest(), dossier.path);
    cible = _Bibliotheque(await ouvrirBaseDeTest(), dossier.path);
    final source = await origine.sources.enregistrerSource(_siteApi);
    await origine.sources.enregistrerIdentifiantsApi(source.id!, _identifiants);
    // Un second site, sans identifiants.
    await origine.sources.enregistrerSource(sourceMangaDex);
  });

  tearDown(() async {
    await origine.base.close();
    await cible.base.close();
    await dossier.delete(recursive: true);
  });

  /// Exporte depuis l'origine et renvoie le résultat et le texte JSON.
  Future<(ResultatExport, String, String)> exporter({
    bool inclure = false,
  }) async {
    final resultat = await origine.export.exporter(
      date: DateTime(2026, 12, 8, 10),
      inclureIdentifiantsApi: inclure,
    );
    return (
      resultat,
      await File(resultat.cheminJson).readAsString(),
      await File(resultat.cheminMarkdown).readAsString(),
    );
  }

  group('Export', () {
    test("n'exporte aucun identifiant par défaut", () async {
      final (resultat, json, markdown) = await exporter();

      expect(resultat.nombreIdentifiantsApi, 0);
      expect(json, isNot(contains(_secret)));
      expect(json, isNot(contains('identifiantsApi')));
      expect(markdown, isNot(contains('identifiants')));
    });

    test('avec l\'option, écrit les identifiants avec leur site dans le JSON '
        'seulement', () async {
      final (resultat, json, markdown) = await exporter(inclure: true);

      expect(resultat.nombreIdentifiantsApi, 1);
      final donnees = jsonDecode(json) as Map<String, Object?>;
      final sources = (donnees['sources']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final avec = sources.singleWhere(
        (source) => source['urlBase'] == _siteApi.urlBase,
      );
      expect(avec['identifiantsApi'], <String, Object?>{
        'nomEnTete': 'Authorization',
        'valeur': 'Bearer $_secret',
      });
      final sans = sources.singleWhere(
        (source) => source['urlBase'] == sourceMangaDex.urlBase,
      );
      expect(sans.containsKey('identifiantsApi'), isFalse);
      // Le Markdown avertit sans jamais montrer le secret.
      expect(markdown, isNot(contains(_secret)));
      expect(markdown, contains("identifiants d'API"));
    });

    test('ne note jamais la valeur dans le résultat produit par '
        'produireMarkdown', () {
      final markdown = ServiceExport.produireMarkdown(
        ContenuExport(
          date: DateTime(2026, 12, 8),
          sources: const <Source>[_siteApi],
          identifiantsApi: const <String, IdentifiantsApi>{
            'https://api-lecture.test': _identifiants,
          },
        ),
      );
      expect(markdown, isNot(contains(_secret)));
    });
  });

  group('Import', () {
    test('restaure les identifiants du site ajouté', () async {
      final (_, json, _) = await exporter(inclure: true);

      final resultat = await cible.import().importerTexte(json);

      expect(resultat.identifiantsApiRestaures, 1);
      expect(resultat.resume, contains("Identifiants d'API restaurés"));
      final sources = await cible.sources.chargerSources();
      final site = sources.singleWhere((s) => s.urlBase == _siteApi.urlBase);
      expect(
        await cible.sources.chargerIdentifiantsApi(site.id!),
        _identifiants,
      );
      expect(await cible.sources.chargerTousIdentifiantsApi(), hasLength(1));
    });

    test('restaure aussi sans transaction (anciens assemblages)', () async {
      final (_, json, _) = await exporter(inclure: true);

      final resultat = await cible
          .import(transaction: false)
          .importerTexte(json);

      expect(resultat.identifiantsApiRestaures, 1);
    });

    test("complète un site déjà présent qui n'en a pas", () async {
      final present = await cible.sources.enregistrerSource(_siteApi);
      final (_, json, _) = await exporter(inclure: true);

      final resultat = await cible.import().importerTexte(json);

      expect(resultat.identifiantsApiRestaures, 1);
      expect(
        await cible.sources.chargerIdentifiantsApi(present.id!),
        _identifiants,
      );
    });

    test('ne remplace jamais les identifiants déjà sur l\'appareil', () async {
      const locaux = IdentifiantsApi(nomEnTete: 'X-Cle', valeur: 'locale-1');
      final present = await cible.sources.enregistrerSource(_siteApi);
      await cible.sources.enregistrerIdentifiantsApi(present.id!, locaux);
      final (_, json, _) = await exporter(inclure: true);

      final resultat = await cible.import().importerTexte(json);

      expect(resultat.identifiantsApiRestaures, 0);
      expect(await cible.sources.chargerIdentifiantsApi(present.id!), locaux);
    });

    test('un fichier sans identifiants (ancien ou option décochée) '
        "n'en restaure aucun", () async {
      final (_, json, _) = await exporter();

      final resultat = await cible.import().importerTexte(json);

      expect(resultat.identifiantsApiRestaures, 0);
      expect(resultat.erreurs, isEmpty);
      expect(await cible.sources.chargerTousIdentifiantsApi(), isEmpty);
    });

    test('des identifiants refusés laissent le site importé et notent une '
        'erreur sans la valeur', () async {
      final (_, json, _) = await exporter(inclure: true);
      // Fichier modifié à la main : en-tête réservé.
      final modifie = json.replaceFirst('"Authorization"', '"User-Agent"');

      final resultat = await cible.import().importerTexte(modifie);

      expect(resultat.identifiantsApiRestaures, 0);
      expect(resultat.sitesAjoutes, 2);
      final erreur = resultat.erreurs.single;
      expect(erreur.partie, PartieImport.site);
      expect(erreur.message, contains("identifiants d'API"));
      expect(erreur.description, isNot(contains(_secret)));
      expect(await cible.sources.chargerTousIdentifiantsApi(), isEmpty);
    });

    test("refuse les identifiants d'un site http:// du fichier : site "
        'importé sans eux, erreur sur sa ligne', () async {
      final (_, json, _) = await exporter(inclure: true);
      final modifie = json.replaceAll(
        'https://api-lecture.test',
        'http://api-lecture.test',
      );

      final resultat = await cible.import().importerTexte(modifie);

      expect(resultat.identifiantsApiRestaures, 0);
      expect(resultat.sitesAjoutes, 2);
      expect(resultat.erreurs.single.message, contains('https://'));
      expect(resultat.erreurs.single.description, isNot(contains(_secret)));
      expect(await cible.sources.chargerTousIdentifiantsApi(), isEmpty);
    });

    test('refuse les identifiants quand le site retrouvé par son hôte dans '
        'la base est la variante http://', () async {
      final present = await cible.sources.enregistrerSource(
        const Source(
          nom: 'Site API',
          urlBase: 'http://api-lecture.test',
          typeSource: TypeSource.madara,
        ),
      );
      final (_, json, _) = await exporter(inclure: true);

      final resultat = await cible.import().importerTexte(json);

      expect(resultat.identifiantsApiRestaures, 0);
      expect(resultat.erreurs.single.message, contains('https://'));
      expect(await cible.sources.chargerIdentifiantsApi(present.id!), isNull);
    });

    test('lit les identifiants du fichier (fonction pure)', () {
      final contenu = ServiceImport.lireJson(
        jsonEncode(<String, Object?>{
          'format': identifiantFormatExport,
          'version': 5,
          'titres': <Object?>[],
          'sources': <Object?>[
            <String, Object?>{
              'nom': 'a',
              'urlBase': 'https://a.test',
              'type': 'madara',
              'identifiantsApi': <String, Object?>{
                'nomEnTete': 'X-API-Key',
                'valeur': 'v',
              },
            },
            <String, Object?>{
              'nom': 'b',
              'urlBase': 'https://b.test',
              'type': 'madara',
              // Forme inattendue : ignorée.
              'identifiantsApi': 'texte',
            },
          ],
        }),
      );
      expect(
        contenu.sources.first.identifiantsApi,
        const IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: 'v'),
      );
      expect(contenu.sources.last.identifiantsApi, isNull);
    });
  });
}

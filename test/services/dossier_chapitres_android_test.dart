// Ticket #22 : sous Android (stockage limité), un dossier des chapitres où
// l'application ne peut pas écrire est refusé avant tout déplacement, avec
// un message qui donne les emplacements possibles (mémoire de l'application,
// stockage de l'appareil, carte SD). Base en mémoire, dossiers temporaires
// (Android est simulé par `estAndroid`), aucun appel réseau.
import 'dart:io';

import 'package:bibliotheque_perso/donnees/constantes_donnees.dart'
    show prefixeFichierEssaiEcriture;
import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/stockage_telechargements.dart';
import 'package:bibliotheque_perso/services/dossier_chapitres.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:bibliotheque_perso/services/service_telechargement.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';
import '../sources/outils_tests_sources.dart';

void main() {
  group('liste des emplacements Android', () {
    test('mémoire de l’application, stockage de l’appareil puis carte SD, '
        'chacun avec le sous-dossier de la bibliothèque', () {
      final emplacements = construireEmplacementsAndroid(
        memoireApplication: '/data/user/0/appli/app_flutter/bibliotheque_perso',
        dossiersExternes: <String>[
          '/storage/emulated/0/Android/data/appli/files',
          '/storage/1A2B-3C4D/Android/data/appli/files',
        ],
      );
      expect(emplacements.map((e) => e.nature), <NatureEmplacementChapitres>[
        NatureEmplacementChapitres.memoireApplication,
        NatureEmplacementChapitres.stockageAppareil,
        NatureEmplacementChapitres.carteSd,
      ]);
      expect(emplacements.first.estParDefaut, isTrue);
      expect(
        emplacements[2].chemin,
        p.join(
          '/storage/1A2B-3C4D/Android/data/appli/files',
          'bibliotheque_perso',
        ),
      );
    });

    test('sans stockage externe, seule la mémoire de l’application est '
        'proposée ; les chemins vides ou en double sont ignorés', () {
      final seule = construireEmplacementsAndroid(
        memoireApplication: '/interne/bibliotheque_perso',
        dossiersExternes: const <String>[],
      );
      expect(seule, hasLength(1));
      final filtree = construireEmplacementsAndroid(
        memoireApplication: '/interne/bibliotheque_perso',
        dossiersExternes: <String>['/ext', ' ', '/ext'],
      );
      expect(filtree, hasLength(2));
    });

    test('le message de refus explique le stockage limité et cite chaque '
        'emplacement', () {
      final message = messageDossierRefuseAndroid(
        'Accès refusé.',
        construireEmplacementsAndroid(
          memoireApplication: '/interne/bibliotheque_perso',
          dossiersExternes: <String>['/storage/1A2B/Android/data/a/files'],
        ),
      );
      expect(message, startsWith('Accès refusé.'));
      expect(message, contains('Android 10'));
      expect(message, contains('/interne/bibliotheque_perso'));
      expect(
        message,
        contains(NatureEmplacementChapitres.stockageAppareil.libelle),
      );
    });
  });

  group('changement de dossier sous Android', () {
    late Database base;
    late Directory temporaire;
    late DepotParametres depotParametres;
    late ServiceTelechargement telechargement;
    late String dossierParDefaut;
    late String dossierSd;

    setUp(() async {
      base = await ouvrirBaseDeTest();
      temporaire = await Directory.systemTemp.createTemp('dossier_android');
      dossierParDefaut = p.join(temporaire.path, 'interne');
      dossierSd = p.join(temporaire.path, 'carte_sd', 'bibliotheque_perso');
      final client = creerClientTest(
        (http.Request requete) async => http.Response('introuvable', 404),
        HorlogeFactice(),
      );
      depotParametres = DepotParametres(base);
      telechargement = ServiceTelechargement(
        depotTelechargements: DepotTelechargements(base),
        depotChapitres: DepotChapitres(base),
        depotTitres: DepotTitres(base),
        depotListes: DepotListes(base),
        depotSources: DepotSources(base),
        stockage: StockageTelechargements(dossierParDefaut),
        fabriqueSources: FabriqueSources(client),
        client: client,
        serviceParametres: ServiceParametres(depotParametres),
        identifiantVerrou: 'application',
      );
    });

    tearDown(() async {
      await telechargement.fermer();
      await base.close();
      await temporaire.delete(recursive: true);
    });

    ServiceDossierChapitres creerService({
      required bool estAndroid,
      Future<List<EmplacementDossierChapitres>> Function()? emplacements,
    }) => ServiceDossierChapitres(
      serviceTelechargement: telechargement,
      depotParametres: depotParametres,
      cheminDossierParDefaut: () async => dossierParDefaut,
      cheminFichierEmplacements: () async =>
          p.join(temporaire.path, 'appli', 'emplacements.json'),
      estAndroid: estAndroid,
      chargerEmplacementsAndroid:
          emplacements ??
          () async => construireEmplacementsAndroid(
            memoireApplication: dossierParDefaut,
            // Premier dossier : stockage de l'appareil ; second : carte SD.
            dossiersExternes: <String>[
              p.join(temporaire.path, 'appareil'),
              p.dirname(dossierSd),
            ],
          ),
    );

    /// Dossier impossible à créer : son parent est un fichier (comme un
    /// dossier partagé refusé par Android, l'essai d'écriture échoue).
    Future<String> dossierNonInscriptible() async {
      final fichier = File(p.join(temporaire.path, 'bloque'));
      await fichier.writeAsString('x');
      return p.join(fichier.path, 'Mangas');
    }

    test('un dossier non inscriptible est refusé avant tout déplacement, avec '
        'les emplacements possibles, et rien n’est enregistré', () async {
      final service = creerService(estAndroid: true);
      final refuse = await dossierNonInscriptible();

      await expectLater(
        service.changerDossierChapitres(refuse),
        throwsA(
          isA<ErreurService>()
              .having((e) => e.message, 'message', contains('Android 10'))
              .having((e) => e.message, 'message', contains(dossierSd))
              .having((e) => e.message, 'message', contains(dossierParDefaut)),
        ),
      );
      expect(await service.chargerDossierChoisi(), isNull);
      expect(await service.chargerDeplacementInacheve(), isNull);
      // Refus à la validation : la file n'a même pas été mise en pause.
      expect(service.estFileEnPause, isFalse);
      expect(service.redemarrageNecessaire, isFalse);
    });

    test('un emplacement proposé (carte SD) est accepté', () async {
      final service = creerService(estAndroid: true);
      final emplacements = await service.chargerEmplacementsPossibles();
      final carte = emplacements.firstWhere(
        (e) => e.nature == NatureEmplacementChapitres.carteSd,
      );

      final resultat = await service.changerDossierChapitres(carte.chemin);

      expect(resultat.cheminDossier, p.normalize(dossierSd));
      expect(await service.chargerDossierChoisi(), p.normalize(dossierSd));
      // L'essai d'écriture ne laisse aucun fichier derrière lui.
      final restes = Directory(dossierSd)
          .listSync()
          .map((e) => p.basename(e.path))
          .where((nom) => nom.startsWith(prefixeFichierEssaiEcriture));
      expect(restes, isEmpty);
    });

    test('hors Android, le message de refus reste celui du stockage et '
        'aucun emplacement n’est proposé', () async {
      final service = creerService(estAndroid: false);
      expect(service.estStockageLimite, isFalse);
      expect(await service.chargerEmplacementsPossibles(), isEmpty);
      await expectLater(
        service.changerDossierChapitres(await dossierNonInscriptible()),
        throwsA(
          isA<ErreurService>().having(
            (e) => e.message,
            'message',
            isNot(contains('Android')),
          ),
        ),
      );
    });

    test('une liste d’emplacements illisible ne fait jamais planter et le '
        'refus reste expliqué', () async {
      final service = creerService(
        estAndroid: true,
        emplacements: () async => throw const FileSystemException('panne'),
      );
      expect(service.estStockageLimite, isTrue);
      expect(await service.chargerEmplacementsPossibles(), isEmpty);
      await expectLater(
        service.changerDossierChapitres(await dossierNonInscriptible()),
        throwsA(
          isA<ErreurService>().having(
            (e) => e.message,
            'message',
            contains("mémoire de l'application"),
          ),
        ),
      );
    });
  });
}

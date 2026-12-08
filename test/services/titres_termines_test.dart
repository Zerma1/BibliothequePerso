// Ticket #20 : un titre rangé dans « Terminés » perd ses chapitres
// téléchargés et n'est plus téléchargé, sauf en archive complète (le NAS ne
// supprime jamais rien). Règle pure de la politique, puis application par le
// service de téléchargement (base en mémoire, dossier temporaire, aucun appel
// réseau réel).
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/stockage_telechargements.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/constantes.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/politique_telechargement.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:bibliotheque_perso/services/service_telechargement.dart';
import 'package:bibliotheque_perso/services/verrou_telechargement.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';
import '../sources/outils_tests_sources.dart';

/// Chapitre de test pour la politique (calcul pur).
Chapitre _chapitre(
  int id,
  double numero, {
  String langue = 'fr',
  bool lu = false,
  bool telecharge = false,
  String? urlExterne,
}) => Chapitre(
  id: id,
  idTitre: 1,
  urlChapitre: 'https://exemple.test/ch/$id',
  nom: 'Chapitre $numero',
  numero: numero,
  langue: langue,
  estLu: lu,
  estTelecharge: telecharge,
  urlExterne: urlExterne,
);

void main() {
  group('politique pour un titre terminé', () {
    const politique = PolitiqueTelechargement(
      languesPreferees: <String>['fr', 'en'],
    );

    test(
      'aucun chapitre voulu ni à télécharger, même pour un favori non lu',
      () {
        final plan = politique.calculer(
          <Chapitre>[for (var n = 1; n <= 5; n++) _chapitre(n, n.toDouble())],
          estFavori: true,
          estSuivi: true,
          estTermine: true,
        );
        expect(plan.idsVoulus, isEmpty);
        expect(plan.idsATelecharger, isEmpty);
        expect(plan.idsASupprimer, isEmpty);
      },
    );

    test('toutes les archives sont à supprimer, y compris externe, doublon '
        'et autre langue', () {
      final plan = politique.calculer(
        <Chapitre>[
          _chapitre(1, 1, telecharge: true, lu: true),
          _chapitre(2, 2, telecharge: true),
          // Doublon du chapitre 2 (même numéro, même langue).
          _chapitre(3, 2, telecharge: true),
          _chapitre(4, 3, langue: 'ru', telecharge: true),
          _chapitre(
            5,
            4,
            telecharge: true,
            urlExterne: 'https://mangaplus.example/4',
          ),
          _chapitre(6, 5),
        ],
        estFavori: false,
        estSuivi: true,
        estTermine: true,
      );
      expect(plan.idsASupprimer, <int>[1, 2, 3, 4, 5]);
      expect(plan.idsATelecharger, isEmpty);
    });

    test('en archive complète, un titre terminé garde tout et reste '
        'téléchargé', () {
      const archive = PolitiqueTelechargement(
        languesPreferees: <String>['fr'],
        archiveComplete: true,
      );
      final plan = archive.calculer(
        <Chapitre>[
          _chapitre(1, 1, telecharge: true, lu: true),
          _chapitre(2, 2),
        ],
        estFavori: false,
        estSuivi: false,
        estTermine: true,
      );
      expect(plan.idsASupprimer, isEmpty);
      expect(plan.idsVoulus, <int>{1, 2});
      expect(plan.idsATelecharger, <int>[2]);
    });

    test('sans le marquage terminé, les règles ordinaires sont inchangées', () {
      final chapitres = <Chapitre>[
        for (var n = 1; n <= 3; n++)
          _chapitre(n, n.toDouble(), telecharge: true),
      ];
      final plan = politique.calculer(
        chapitres,
        estFavori: true,
        estSuivi: false,
      );
      expect(plan.idsASupprimer, isEmpty);
      expect(plan.idsVoulus, <int>{1, 2, 3});
    });
  });

  group('service de téléchargement et liste « Terminés »', () {
    late Database base;
    late Directory dossier;
    late DepotChapitres depotChapitres;
    late DepotTelechargements depotTelechargements;
    late DepotListes depotListes;
    late ServiceParametres parametres;
    late ServiceTelechargement service;
    late Titre titre;
    late int idSuivis;
    late int idTermines;

    setUp(() async {
      base = await ouvrirBaseDeTest();
      dossier = await Directory.systemTemp.createTemp('titres_termines');
      // Aucun site ne répond : seules la file et les suppressions prévues
      // sont observées, sans aucun appel réseau réel.
      final client = creerClientTest(
        (http.Request requete) async => http.Response('introuvable', 404),
        HorlogeFactice(),
      );
      final depotSources = DepotSources(base);
      final depotTitres = DepotTitres(base);
      depotChapitres = DepotChapitres(base);
      depotListes = DepotListes(base);
      depotTelechargements = DepotTelechargements(base);
      parametres = ServiceParametres(DepotParametres(base));
      service = ServiceTelechargement(
        depotTelechargements: depotTelechargements,
        depotChapitres: depotChapitres,
        depotTitres: depotTitres,
        depotListes: depotListes,
        depotSources: depotSources,
        stockage: StockageTelechargements(dossier.path),
        fabriqueSources: FabriqueSources(client),
        client: client,
        serviceParametres: parametres,
        identifiantVerrou: 'application',
      );
      // Verrou tenu par une « tâche de fond » : la file n'est jamais
      // traitée, les lignes restent en attente pendant tout le test.
      await parametres.enregistrerVerrouTelechargement(
        VerrouTelechargement(
          proprietaire: 'tache-de-fond',
          expiration: DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
      );
      final source = await depotSources.enregistrerSource(
        const Source(
          nom: 'Exemple',
          urlBase: 'https://exemple.test',
          typeSource: TypeSource.generique,
        ),
      );
      titre = await depotTitres.enregistrerTitre(
        Titre(
          idSource: source.id,
          urlTitre: 'https://exemple.test/titre',
          nom: 'titre',
        ),
      );
      idSuivis = (await depotListes.chargerListeParNom(nomListeSuivis))!.id!;
      idTermines = (await depotListes.chargerListeParNom(nomListeTermines))!
          .id!;
      await depotChapitres.enregistrerChapitres(<Chapitre>[
        for (var n = 1; n <= 20; n++)
          Chapitre(
            idTitre: titre.id,
            urlChapitre: 'https://exemple.test/titre/chapitre-$n',
            nom: 'Chapitre $n',
            numero: n.toDouble(),
            langue: 'fr',
          ),
      ]);
    });

    tearDown(() async {
      await service.fermer();
      await base.close();
      await dossier.delete(recursive: true);
    });

    Future<List<Chapitre>> chapitres() =>
        depotChapitres.chargerChapitres(titre.id!);

    Future<Set<int>> enFile() async {
      final ids = <int>{for (final c in await chapitres()) c.id!};
      return <int>{
        for (final ligne in await depotTelechargements.chargerFile())
          if (ids.contains(ligne.idChapitre)) ligne.idChapitre,
      };
    }

    /// Marque les [nombre] premiers chapitres comme téléchargés.
    Future<List<Chapitre>> telechargerLesPremiers(int nombre) async {
      final premiers = (await chapitres()).take(nombre).toList();
      for (final chapitre in premiers) {
        await depotChapitres.enregistrerArchive(
          chapitre.id!,
          'titre/ch${chapitre.numero}.zip',
        );
      }
      return premiers;
    }

    test('un suivi rangé dans « Terminés » perd sa file et toutes ses '
        'archives passent en suppression différée', () async {
      await depotListes.ajouterTitre(idSuivis, titre.id!);
      await service.appliquerRegles(titre.id!);
      expect(await enFile(), hasLength(10));
      await telechargerLesPremiers(3);

      await depotListes.ajouterTitre(idTermines, titre.id!);
      final plan = await service.appliquerRegles(titre.id!);

      expect(plan.idsATelecharger, isEmpty);
      expect(plan.idsASupprimer, hasLength(3));
      expect(await enFile(), isEmpty);
      final telecharges = (await chapitres()).where((c) => c.estTelecharge);
      expect(telecharges, hasLength(3));
      for (final chapitre in telecharges) {
        // Suppression différée (décision du client) : rien n'est effacé tout
        // de suite, le compte à rebours laisse le temps de « Garder ».
        expect(chapitre.dateSuppressionPrevue, isNotNull);
      }
    });

    test('la suppression d’un titre terminé suit la durée de conservation '
        'réglée par le client, pas 24 h', () async {
      // Décision du client du 2026-12-06 : « pas 24 h mais la variable temps
      // d'un chapitre à supprimer ».
      await parametres.enregistrerDelaiSuppression(const Duration(hours: 6));
      await depotListes.ajouterTitre(idTermines, titre.id!);
      await telechargerLesPremiers(2);
      // Marge d'une seconde : les dates sont enregistrées à la milliseconde.
      final avant = DateTime.now().toUtc().subtract(const Duration(seconds: 1));

      await service.appliquerRegles(titre.id!);

      final apres = DateTime.now().toUtc().add(const Duration(seconds: 1));
      final telecharges = (await chapitres()).where((c) => c.estTelecharge);
      expect(telecharges, hasLength(2));
      for (final chapitre in telecharges) {
        final date = chapitre.dateSuppressionPrevue!;
        expect(
          date.isBefore(avant.add(const Duration(hours: 6))),
          isFalse,
          reason: 'échéance avant maintenant + 6 h',
        );
        expect(
          date.isAfter(apres.add(const Duration(hours: 6))),
          isFalse,
          reason: 'échéance après maintenant + 6 h',
        );
      }
    });

    test('un chapitre gardé par le client n’est pas supprimé', () async {
      await depotListes.ajouterTitre(idTermines, titre.id!);
      final premiers = await telechargerLesPremiers(2);
      await depotChapitres.marquerGarde(premiers.first.id!);

      await service.appliquerRegles(titre.id!);

      final relus = {for (final c in await chapitres()) c.id!: c};
      expect(relus[premiers.first.id]!.dateSuppressionPrevue, isNull);
      expect(relus[premiers.last.id]!.dateSuppressionPrevue, isNotNull);
    });

    test('l’application à tous traite un titre seulement terminé', () async {
      await depotListes.ajouterTitre(idTermines, titre.id!);
      await telechargerLesPremiers(2);

      await service.appliquerReglesATous();

      final telecharges = (await chapitres()).where((c) => c.estTelecharge);
      expect(telecharges.every((c) => c.dateSuppressionPrevue != null), isTrue);
      expect(await enFile(), isEmpty);
    });

    test('en archive complète, un titre terminé ne perd rien et reste '
        'téléchargé', () async {
      await parametres.enregistrerArchiveComplete(true);
      await depotListes.ajouterTitre(idTermines, titre.id!);
      await telechargerLesPremiers(2);

      await service.appliquerReglesATous();

      final relus = await chapitres();
      expect(relus.every((c) => c.dateSuppressionPrevue == null), isTrue);
      expect(await enFile(), hasLength(18));
    });

    test('retirer « Terminés » d’un suivi ne remet en file que la fenêtre '
        'des suivis et annule les suppressions prévues', () async {
      await depotListes.ajouterTitre(idSuivis, titre.id!);
      await depotListes.ajouterTitre(idTermines, titre.id!);
      await telechargerLesPremiers(2);
      await service.appliquerRegles(titre.id!);
      expect(await enFile(), isEmpty);

      await depotListes.retirerTitre(idTermines, titre.id!);
      await service.appliquerRegles(titre.id!);

      // Fenêtre initiale des suivis (10 chapitres), dont 2 déjà présents :
      // pas les 20 chapitres d'un coup.
      expect(await enFile(), hasLength(8));
      final relus = await chapitres();
      expect(relus.every((c) => c.dateSuppressionPrevue == null), isTrue);
    });

    test('retirer « Terminés » d’un titre sans autre liste ne télécharge '
        'rien', () async {
      await depotListes.ajouterTitre(idTermines, titre.id!);
      await telechargerLesPremiers(1);
      await service.appliquerRegles(titre.id!);

      await depotListes.retirerTitre(idTermines, titre.id!);
      await service.appliquerRegles(titre.id!);

      expect(await enFile(), isEmpty);
      // L'archive restante redevient un téléchargement conservé.
      final relu = (await chapitres()).first;
      expect(relu.estTelecharge, isTrue);
      expect(relu.dateSuppressionPrevue, isNull);
    });
  });
}

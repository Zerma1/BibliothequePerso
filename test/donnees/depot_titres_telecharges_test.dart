/// Filtre « Téléchargés » de la bibliothèque (0.8.0) :
/// `DepotChapitres.chargerIdsTitresAvecChapitresTelecharges`.
library;

import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_fichiers_importes.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/fichier_importe.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'outils_tests_donnees.dart';

void main() {
  late Database base;
  late DepotChapitres depotChapitres;
  late DepotTelechargements depotTelechargements;
  late DepotTitres depotTitres;
  late int idSource;

  Future<int> creerTitre(String nom) async {
    return (await depotTitres.enregistrerTitre(
      Titre(
        idSource: idSource,
        urlTitre: 'https://mangadex.org/title/$nom',
        nom: nom,
        typeTitre: TypeTitre.manga,
      ),
    )).id!;
  }

  /// Crée les chapitres 1 à [nombre] du titre [idTitre] ; renvoie leurs
  /// identifiants par numéro.
  Future<Map<int, int>> creerChapitres(int idTitre, int nombre) async {
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      for (var numero = 1; numero <= nombre; numero++)
        Chapitre(
          idTitre: idTitre,
          urlChapitre: 'https://mangadex.org/chapter/$idTitre-$numero',
          nom: 'Chapitre $numero',
          numero: numero.toDouble(),
        ),
    ]);
    final chapitres = await depotChapitres.chargerChapitres(idTitre);
    return <int, int>{for (final c in chapitres) c.numero.toInt(): c.id!};
  }

  /// Ajoute le chapitre [idChapitre] à la file et lui donne le [statut].
  Future<void> telecharger(
    int idChapitre,
    StatutTelechargement statut, {
    String? nomArchive,
  }) async {
    final telechargement = await depotTelechargements.ajouterEnFile(idChapitre);
    await depotTelechargements.enregistrerStatut(
      telechargement.id!,
      statut,
      messageErreur: statut == StatutTelechargement.echec ? 'erreur' : null,
      nomArchive: nomArchive,
    );
  }

  setUp(() async {
    base = await ouvrirBaseDeTest();
    depotChapitres = DepotChapitres(base);
    depotTelechargements = DepotTelechargements(base);
    depotTitres = DepotTitres(base);
    idSource = (await DepotSources(base).enregistrerSource(sourceMangaDex)).id!;
  });

  tearDown(() async {
    await base.close();
  });

  test('base vide : aucun titre', () async {
    expect(
      await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(),
      isEmpty,
    );
  });

  test('titres sans chapitre téléchargé : aucun titre', () async {
    final idTitre = await creerTitre('a');
    await creerChapitres(idTitre, 3);
    expect(
      await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(),
      isEmpty,
    );
  });

  test('un chapitre téléchargé (terminé) : son titre est renvoyé', () async {
    final idA = await creerTitre('a');
    final idB = await creerTitre('b');
    final chapitresA = await creerChapitres(idA, 3);
    await creerChapitres(idB, 3);

    await telecharger(
      chapitresA[2]!,
      StatutTelechargement.termine,
      nomArchive: 'manga/a/ch2.en.zip',
    );

    expect(await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(), {
      idA,
    });
  });

  test(
    'téléchargement terminé sans chemin enregistré : le titre compte',
    () async {
      final idTitre = await creerTitre('a');
      final chapitres = await creerChapitres(idTitre, 1);
      await telecharger(chapitres[1]!, StatutTelechargement.termine);

      expect(await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(), {
        idTitre,
      });
    },
  );

  test('téléchargements en attente, en cours ou en échec : exclus', () async {
    final idA = await creerTitre('a');
    final idB = await creerTitre('b');
    final idC = await creerTitre('c');
    final chapitresA = await creerChapitres(idA, 1);
    final chapitresB = await creerChapitres(idB, 1);
    final chapitresC = await creerChapitres(idC, 1);

    await depotTelechargements.ajouterEnFile(chapitresA[1]!);
    await telecharger(chapitresB[1]!, StatutTelechargement.enCours);
    await telecharger(chapitresC[1]!, StatutTelechargement.echec);

    expect(
      await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(),
      isEmpty,
    );
  });

  test(
    'terminé retiré de la file : le titre compte toujours (archive gardée)',
    () async {
      final idTitre = await creerTitre('a');
      final chapitres = await creerChapitres(idTitre, 1);
      await telecharger(
        chapitres[1]!,
        StatutTelechargement.termine,
        nomArchive: 'manga/a/ch1.en.zip',
      );
      await depotTelechargements.supprimerTermines();

      expect(await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(), {
        idTitre,
      });
    },
  );

  test('archive supprimée : le titre ne compte plus', () async {
    final idTitre = await creerTitre('a');
    final chapitres = await creerChapitres(idTitre, 1);
    await telecharger(
      chapitres[1]!,
      StatutTelechargement.termine,
      nomArchive: 'manga/a/ch1.en.zip',
    );
    await depotChapitres.enregistrerArchive(chapitres[1]!, null);

    expect(
      await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(),
      isEmpty,
    );
  });

  test('fichier importé : son titre est renvoyé', () async {
    final import = await DepotFichiersImportes(base).enregistrerImport(
      nom: 'Mon livre',
      format: FormatFichierLocal.epub,
      empreinteSha256: 'a' * 64,
      taille: 1234,
      nomOrigine: 'mon_livre.epub',
      nomArchive: 'fichiers_locaux/mon_livre.epub',
    );
    final idImporte = import.titre.id!;

    expect(await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(), {
      idImporte,
    });

    // Même si `est_telecharge` était remis à 0, le fichier importé compte.
    await base.update(
      'chapitres',
      <String, Object?>{'est_telecharge': 0},
      where: 'id = ?',
      whereArgs: <Object?>[import.chapitre.id],
    );
    expect(await depotChapitres.chargerIdsTitresAvecChapitresTelecharges(), {
      idImporte,
    });
  });

  test('plusieurs chapitres téléchargés du même titre : un seul identifiant, '
      'avec un titre importé', () async {
    final idTitre = await creerTitre('a');
    final chapitres = await creerChapitres(idTitre, 4);
    for (final numero in <int>[1, 2, 4]) {
      await telecharger(
        chapitres[numero]!,
        StatutTelechargement.termine,
        nomArchive: 'manga/a/ch$numero.en.zip',
      );
    }
    final import = await DepotFichiersImportes(base).enregistrerImport(
      nom: 'Ma BD',
      format: FormatFichierLocal.cbz,
      empreinteSha256: 'b' * 64,
      taille: 10,
      nomOrigine: 'ma_bd.cbz',
      nomArchive: 'fichiers_locaux/ma_bd.cbz',
    );

    final ids = await depotChapitres.chargerIdsTitresAvecChapitresTelecharges();
    expect(ids, {idTitre, import.titre.id});
    expect(ids, hasLength(2));
  });

  test('700 titres et 21 000 chapitres : résultat exact et rapide', () async {
    // Insertion directe en un lot (plus rapide que les dépôts) : seul le
    // contenu des tables compte pour la requête testée.
    const nombreTitres = 700;
    const chapitresParTitre = 30;
    final attendus = <int>{};
    await base.transaction((txn) async {
      final lot = txn.batch();
      for (var t = 1; t <= nombreTitres; t++) {
        lot.insert(
          'titres',
          Titre(
            id: t,
            idSource: idSource,
            urlTitre: 'https://mangadex.org/title/perf-$t',
            nom: 'Titre $t',
            typeTitre: TypeTitre.manga,
          ).versMap(),
        );
        for (var n = 1; n <= chapitresParTitre; n++) {
          // Un titre sur 7 a ses chapitres 3 et 5 téléchargés.
          lot.insert(
            'chapitres',
            Chapitre(
              idTitre: t,
              idSource: idSource,
              urlChapitre: 'https://mangadex.org/chapter/perf-$t-$n',
              nom: 'Chapitre $n',
              numero: n.toDouble(),
              langue: 'en',
              estTelecharge: t % 7 == 0 && (n == 3 || n == 5),
            ).versMap(),
          );
        }
        if (t % 7 == 0) attendus.add(t);
      }
      await lot.commit(noResult: true);
    });

    final chrono = Stopwatch()..start();
    final ids = await depotChapitres.chargerIdsTitresAvecChapitresTelecharges();
    chrono.stop();

    expect(ids, attendus);
    // Large marge : la requête prend quelques millisecondes ; le seuil ne
    // sert qu'à repérer une requête par titre (N+1) ou un produit cartésien.
    expect(chrono.elapsedMilliseconds, lessThan(1000));
  });
}

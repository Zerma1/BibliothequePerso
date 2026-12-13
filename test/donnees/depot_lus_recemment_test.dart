/// Historique « Lus récemment » (ticket #19, migration 17) :
/// `DepotChapitres.enregistrerOuvertureChapitre`, `chargerLusRecemment` et
/// `effacerOuvertures`.
library;

import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'outils_tests_donnees.dart';

void main() {
  late Database base;
  late DepotChapitres depotChapitres;
  late DepotTitres depotTitres;
  late int idSource;

  /// Date de référence + [minutes].
  DateTime date(int minutes) =>
      DateTime.utc(2026, 12, 8, 10).add(Duration(minutes: minutes));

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

  setUp(() async {
    base = await ouvrirBaseDeTest();
    depotChapitres = DepotChapitres(base);
    depotTitres = DepotTitres(base);
    idSource = (await DepotSources(base).enregistrerSource(sourceMangaDex)).id!;
  });

  tearDown(() async {
    await base.close();
  });

  test('aucun chapitre ouvert : historique vide', () async {
    final idTitre = await creerTitre('a');
    await creerChapitres(idTitre, 3);
    expect(await depotChapitres.chargerLusRecemment(), isEmpty);
  });

  test(
    "enregistrerOuvertureChapitre n'écrit que la date d'ouverture",
    () async {
      final idTitre = await creerTitre('a');
      final ids = await creerChapitres(idTitre, 2);
      final avant = await depotChapitres.chargerChapitre(ids[1]!);

      expect(
        await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, date(5)),
        isTrue,
      );

      final apres = await depotChapitres.chargerChapitre(ids[1]!);
      expect(avant!.dateOuverture, isNull);
      expect(apres!.dateOuverture, date(5));
      expect(apres.dateOuverture!.isUtc, isTrue);
      // Rien d'autre ne change (le chapitre n'est pas marqué lu).
      expect(apres, avant.copierAvec(dateOuverture: date(5)));
      expect(apres.estLu, isFalse);
      // L'autre chapitre n'est pas touché.
      expect(
        (await depotChapitres.chargerChapitre(ids[2]!))!.dateOuverture,
        isNull,
      );
    },
  );

  test('enregistrerOuvertureChapitre : chapitre inconnu → false', () async {
    expect(
      await depotChapitres.enregistrerOuvertureChapitre(999, date(0)),
      isFalse,
    );
  });

  test('une date locale est enregistrée en UTC', () async {
    final idTitre = await creerTitre('a');
    final ids = await creerChapitres(idTitre, 1);
    final locale = DateTime(2026, 12, 8, 11, 30);
    await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, locale);
    final chapitre = await depotChapitres.chargerChapitre(ids[1]!);
    expect(chapitre!.dateOuverture, locale.toUtc());
  });

  test('une entrée par titre : son dernier chapitre ouvert, même non lu et '
      'de numéro plus petit', () async {
    final idTitre = await creerTitre('Titre A');
    final ids = await creerChapitres(idTitre, 3);
    await depotChapitres.enregistrerOuvertureChapitre(ids[3]!, date(1));
    await depotChapitres.marquerLu(ids[3]!);
    // Le client revient au chapitre 1 : c'est lui le dernier ouvert.
    await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, date(2));

    final lus = await depotChapitres.chargerLusRecemment();
    expect(lus, hasLength(1));
    expect(lus.single.nomTitre, 'Titre A');
    expect(lus.single.chapitre.id, ids[1]);
    expect(lus.single.chapitre.idTitre, idTitre);
    expect(lus.single.chapitre.dateOuverture, date(2));
  });

  test('tri du plus récent au plus ancien, sur plusieurs titres', () async {
    final idA = await creerTitre('A');
    final idB = await creerTitre('B');
    final idC = await creerTitre('C');
    final chapitresA = await creerChapitres(idA, 2);
    final chapitresB = await creerChapitres(idB, 2);
    final chapitresC = await creerChapitres(idC, 2);

    await depotChapitres.enregistrerOuvertureChapitre(chapitresA[1]!, date(1));
    await depotChapitres.enregistrerOuvertureChapitre(chapitresB[2]!, date(3));
    await depotChapitres.enregistrerOuvertureChapitre(chapitresC[1]!, date(2));
    // Une ouverture plus récente de A le fait remonter en tête.
    await depotChapitres.enregistrerOuvertureChapitre(chapitresA[2]!, date(4));

    final lus = await depotChapitres.chargerLusRecemment();
    expect(lus.map((e) => e.nomTitre), <String>['A', 'B', 'C']);
    expect(lus.map((e) => e.chapitre.id), <int>[
      chapitresA[2]!,
      chapitresB[2]!,
      chapitresC[1]!,
    ]);
    expect(lus.map((e) => e.chapitre.dateOuverture), <DateTime>[
      date(4),
      date(3),
      date(2),
    ]);
  });

  test('la dernière ouverture remplace la précédente', () async {
    final idTitre = await creerTitre('A');
    final ids = await creerChapitres(idTitre, 1);
    await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, date(10));
    await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, date(20));
    expect(
      (await depotChapitres.chargerLusRecemment())
          .single
          .chapitre
          .dateOuverture,
      date(20),
    );
  });

  test('à date égale, le chapitre de plus grand identifiant gagne', () async {
    final idTitre = await creerTitre('A');
    final ids = await creerChapitres(idTitre, 2);
    await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, date(1));
    await depotChapitres.enregistrerOuvertureChapitre(ids[2]!, date(1));
    expect(
      (await depotChapitres.chargerLusRecemment()).single.chapitre.id,
      ids[2],
    );
  });

  test('limite : au plus N titres, les plus récents ; 0 → vide', () async {
    for (var i = 0; i < 5; i++) {
      final idTitre = await creerTitre('T$i');
      final ids = await creerChapitres(idTitre, 1);
      await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, date(i));
    }
    final lus = await depotChapitres.chargerLusRecemment(limite: 2);
    expect(lus.map((e) => e.nomTitre), <String>['T4', 'T3']);
    expect(await depotChapitres.chargerLusRecemment(limite: 0), isEmpty);
    expect(await depotChapitres.chargerLusRecemment(limite: -1), isEmpty);
    expect(await depotChapitres.chargerLusRecemment(), hasLength(5));
  });

  test('chapitre supprimé : le titre garde le chapitre ouvert avant ; titre '
      "supprimé : il sort de l'historique", () async {
    final idA = await creerTitre('A');
    final idB = await creerTitre('B');
    final chapitresA = await creerChapitres(idA, 2);
    final chapitresB = await creerChapitres(idB, 1);
    await depotChapitres.enregistrerOuvertureChapitre(chapitresA[1]!, date(1));
    await depotChapitres.enregistrerOuvertureChapitre(chapitresA[2]!, date(2));
    await depotChapitres.enregistrerOuvertureChapitre(chapitresB[1]!, date(3));

    await base.delete(
      'chapitres',
      where: 'id = ?',
      whereArgs: <Object?>[chapitresA[2]],
    );
    var lus = await depotChapitres.chargerLusRecemment();
    expect(lus.map((e) => e.chapitre.id), <int>[
      chapitresB[1]!,
      chapitresA[1]!,
    ]);

    await depotTitres.supprimerTitre(idB);
    lus = await depotChapitres.chargerLusRecemment();
    expect(lus.map((e) => e.nomTitre), <String>['A']);
  });

  test('effacerOuvertures : un titre, puis tout', () async {
    final idA = await creerTitre('A');
    final idB = await creerTitre('B');
    final chapitresA = await creerChapitres(idA, 2);
    final chapitresB = await creerChapitres(idB, 1);
    await depotChapitres.enregistrerOuvertureChapitre(chapitresA[1]!, date(1));
    await depotChapitres.enregistrerOuvertureChapitre(chapitresA[2]!, date(2));
    await depotChapitres.enregistrerOuvertureChapitre(chapitresB[1]!, date(3));
    await depotChapitres.marquerLu(chapitresA[1]!);

    expect(await depotChapitres.effacerOuvertures(idTitre: idA), 2);
    final lus = await depotChapitres.chargerLusRecemment();
    expect(lus.map((e) => e.nomTitre), <String>['B']);
    // L'état lu n'est pas touché.
    expect((await depotChapitres.chargerChapitre(chapitresA[1]!))!.estLu, true);

    expect(await depotChapitres.effacerOuvertures(), 1);
    expect(await depotChapitres.chargerLusRecemment(), isEmpty);
  });

  test(
    "l'actualisation depuis le site n'efface pas la date d'ouverture",
    () async {
      final idTitre = await creerTitre('A');
      final ids = await creerChapitres(idTitre, 1);
      await depotChapitres.enregistrerOuvertureChapitre(ids[1]!, date(1));
      // Le site renvoie le même chapitre (sans date d'ouverture).
      await creerChapitres(idTitre, 2);
      expect(
        (await depotChapitres.chargerChapitre(ids[1]!))!.dateOuverture,
        date(1),
      );
    },
  );

  test('plan de requête : le dernier chapitre ouvert de chaque titre est lu '
      'par index_chapitres_ouverture', () async {
    final lignes = await base.rawQuery(
      'EXPLAIN QUERY PLAN '
      'SELECT c2.id FROM chapitres c2 '
      'WHERE c2.id_titre = ? AND c2.date_ouverture IS NOT NULL '
      'ORDER BY c2.date_ouverture DESC, c2.id DESC LIMIT 1',
      <Object?>[1],
    );
    final plan = lignes.map((ligne) => '${ligne['detail']}').join(' | ');
    expect(plan, contains('index_chapitres_ouverture'));
    expect(plan, isNot(contains('TEMP B-TREE')));
  });

  test(
    'grande bibliothèque (700 titres) : une entrée par titre, triée',
    () async {
      final idsChapitres = <int>[];
      await base.transaction((txn) async {
        for (var i = 0; i < 700; i++) {
          final idTitre = await txn.insert('titres', <String, Object?>{
            'id_source': idSource,
            'url_titre': 'https://mangadex.org/title/g$i',
            'nom': 'G$i',
            'type_titre': 'manga',
          });
          for (var n = 1; n <= 3; n++) {
            final id = await txn.insert('chapitres', <String, Object?>{
              'id_titre': idTitre,
              'url_chapitre': 'https://mangadex.org/chapter/g$i-$n',
              'nom': 'Chapitre $n',
              'numero': n.toDouble(),
              // Le chapitre 2 de chaque titre est le dernier ouvert.
              'date_ouverture': n == 3 ? null : i * 10 + n,
            });
            if (n == 2) idsChapitres.add(id);
          }
        }
      });
      final lus = await depotChapitres.chargerLusRecemment(limite: 1000);
      expect(lus, hasLength(700));
      expect(lus.first.nomTitre, 'G699');
      expect(lus.last.nomTitre, 'G0');
      expect(lus.map((e) => e.chapitre.id).toSet(), idsChapitres.toSet());
    },
  );
}

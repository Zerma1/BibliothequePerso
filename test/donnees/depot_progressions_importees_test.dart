import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_progressions_importees.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/gestionnaire_transactions.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/progression_importee.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'outils_tests_donnees.dart';

void main() {
  late Database base;
  late DepotProgressionsImportees depot;
  late DepotChapitres chapitres;
  late int idTitre;
  late int idAutreTitre;

  final dateImport = DateTime.utc(2026, 12, 2, 10, 30);

  ProgressionImportee progression(
    double numero, {
    int? titre,
    String? langue,
  }) => ProgressionImportee(
    idTitre: titre ?? idTitre,
    numero: numero,
    langue: langue,
    dateImport: dateImport,
  );

  Chapitre chapitre(double numero, {String langue = 'en', int? titre}) =>
      Chapitre(
        idTitre: titre ?? idTitre,
        urlChapitre: 'https://exemple.org/${titre ?? idTitre}/$numero-$langue',
        nom: 'Chapitre $numero',
        numero: numero,
        langue: langue,
      );

  /// Numéros (et langue) des chapitres lus de [titre].
  Future<List<String>> lus(int titre) async => <String>[
    for (final c in await chapitres.chargerChapitres(titre))
      if (c.estLu) '${c.numero}.${c.langue}',
  ];

  Future<void> marquerLusNumeros(List<double> numeros) async {
    await chapitres.marquerLus(<int>[
      for (final c in await chapitres.chargerChapitres(idTitre))
        if (numeros.contains(c.numero)) c.id!,
    ]);
  }

  setUp(() async {
    base = await ouvrirBaseDeTest();
    depot = DepotProgressionsImportees(base);
    chapitres = DepotChapitres(base);
    final idSource = (await DepotSources(
      base,
    ).enregistrerSource(sourceMangaDex)).id!;
    final titres = DepotTitres(base);
    idTitre = (await titres.enregistrerTitre(titreReference(idSource))).id!;
    idAutreTitre = (await titres.enregistrerTitre(
      Titre(
        idSource: idSource,
        urlTitre: 'https://mangadex.org/title/autre',
        nom: 'Autre titre',
        typeTitre: TypeTitre.manga,
      ),
    )).id!;
  });

  tearDown(() async {
    await base.close();
  });

  group('enregistrer, charger, supprimer', () {
    test('rien par défaut', () async {
      expect(await depot.chargerProgressionImportee(idTitre), isNull);
      expect(await depot.chargerProgressionsImportees(), isEmpty);
    });

    test('enregistre et recharge à l\'identique', () async {
      await depot.enregistrerProgressionImportee(
        progression(12.5, langue: 'fr'),
      );
      expect(
        await depot.chargerProgressionImportee(idTitre),
        progression(12.5, langue: 'fr'),
      );
      expect(await depot.chargerProgressionImportee(idAutreTitre), isNull);
    });

    test('un numéro entier relu depuis SQLite reste un double', () async {
      await depot.enregistrerProgressionImportee(progression(7));
      final relue = (await depot.chargerProgressionImportee(idTitre))!;
      expect(relue.numero, 7.0);
      expect(relue.langue, isNull);
      expect(relue.dateImport.isUtc, isTrue);
    });

    test(
      'un nouvel enregistrement remplace le précédent du même titre',
      () async {
        await depot.enregistrerProgressionImportee(progression(3));
        await depot.enregistrerProgressionImportee(
          progression(9, langue: 'en'),
        );
        await depot.enregistrerProgressionImportee(
          progression(1, titre: idAutreTitre),
        );
        expect(
          await depot.chargerProgressionsImportees(),
          <ProgressionImportee>[
            progression(9, langue: 'en'),
            progression(1, titre: idAutreTitre),
          ],
        );
      },
    );

    test('titre inexistant : ErreurBaseDeDonnees', () async {
      await expectLater(
        depot.enregistrerProgressionImportee(progression(3, titre: 999)),
        throwsA(isA<ErreurBaseDeDonnees>()),
      );
    });

    test('supprimer renvoie true seulement si elle existait', () async {
      await depot.enregistrerProgressionImportee(progression(3));
      expect(await depot.supprimerProgressionImportee(idTitre), isTrue);
      expect(await depot.supprimerProgressionImportee(idTitre), isFalse);
      expect(await depot.chargerProgressionImportee(idTitre), isNull);
    });

    test('supprimée avec son titre (cascade)', () async {
      await depot.enregistrerProgressionImportee(progression(3));
      await DepotTitres(base).supprimerTitre(idTitre);
      expect(await depot.chargerProgressionsImportees(), isEmpty);
    });

    test('enregistrement dans une transaction extérieure annulée', () async {
      await expectLater(
        GestionnaireTransactions(base).executerEnTransaction((txn) async {
          await depot.enregistrerProgressionImportee(
            progression(3),
            executeur: txn,
          );
          throw StateError('annulation');
        }),
        throwsStateError,
      );
      expect(await depot.chargerProgressionImportee(idTitre), isNull);
    });
  });

  group('marquerLusSelonProgressionImportee', () {
    test('sans progression : null, rien n\'est écrit', () async {
      await chapitres.enregistrerChapitres(<Chapitre>[chapitre(1)]);
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), isNull);
      expect(await lus(idTitre), isEmpty);
    });

    test('titre encore sans chapitre : null, la progression est gardée, puis '
        'appliquée à l\'arrivée des chapitres', () async {
      await depot.enregistrerProgressionImportee(progression(2));
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), isNull);
      expect(await depot.chargerProgressionImportee(idTitre), isNotNull);

      await chapitres.enregistrerChapitres(<Chapitre>[
        chapitre(0),
        chapitre(1),
        chapitre(2),
        chapitre(2, langue: 'fr'),
        chapitre(3),
      ]);
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), 3);
      // Bornes : 2 inclus, 3 exclu, oneshot (0) exclu.
      expect(await lus(idTitre), <String>['1.0.en', '2.0.en', '2.0.fr']);
      expect(await depot.chargerProgressionImportee(idTitre), isNull);
      // Déjà appliquée : plus rien à faire.
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), isNull);
    });

    test('progression locale en retard : complétée, lus conservés', () async {
      await chapitres.enregistrerChapitres(<Chapitre>[
        for (var n = 1; n <= 6; n++) chapitre(n.toDouble()),
      ]);
      await marquerLusNumeros(<double>[1, 2]);
      await depot.enregistrerProgressionImportee(progression(4));
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), 2);
      expect(await lus(idTitre), <String>[
        '1.0.en',
        '2.0.en',
        '3.0.en',
        '4.0.en',
      ]);
    });

    test('progression locale en avance ou égale : rien n\'est marqué, la '
        'progression est supprimée', () async {
      await chapitres.enregistrerChapitres(<Chapitre>[
        for (var n = 1; n <= 6; n++) chapitre(n.toDouble()),
      ]);
      // Trou volontaire (3 non lu) : il n'est pas comblé.
      await marquerLusNumeros(<double>[1, 2, 5]);
      await depot.enregistrerProgressionImportee(progression(4));
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), 0);
      expect(await lus(idTitre), <String>['1.0.en', '2.0.en', '5.0.en']);
      expect(await depot.chargerProgressionImportee(idTitre), isNull);

      await depot.enregistrerProgressionImportee(progression(5));
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), 0);
      expect(await lus(idTitre), hasLength(3));
    });

    test('jamais de lu repassé en non lu, autre titre non touché', () async {
      await chapitres.enregistrerChapitres(<Chapitre>[
        chapitre(1),
        chapitre(2),
        chapitre(1, titre: idAutreTitre),
        chapitre(2, titre: idAutreTitre),
      ]);
      await depot.enregistrerProgressionImportee(progression(10));
      await depot.enregistrerProgressionImportee(
        progression(1, titre: idAutreTitre),
      );
      expect(await depot.marquerLusSelonProgressionImportee(idTitre), 2);
      expect(await lus(idTitre), hasLength(2));
      expect(await lus(idAutreTitre), isEmpty);
      expect(
        await depot.chargerProgressionImportee(idAutreTitre),
        progression(1, titre: idAutreTitre),
      );
    });

    test(
      'parLangue : comparaison et marquage dans la langue importée',
      () async {
        await chapitres.enregistrerChapitres(<Chapitre>[
          chapitre(1),
          chapitre(2),
          chapitre(3),
          chapitre(1, langue: 'fr'),
          chapitre(2, langue: 'fr'),
        ]);
        // Anglais lu jusqu'à 3, français non lu.
        await chapitres.marquerLusJusqua(idTitre, 3, langue: 'en');
        await depot.enregistrerProgressionImportee(
          progression(2, langue: 'fr'),
        );
        expect(
          await depot.marquerLusSelonProgressionImportee(
            idTitre,
            parLangue: true,
          ),
          2,
        );
        expect(await lus(idTitre), containsAll(<String>['1.0.fr', '2.0.fr']));

        // Sans parLangue, l'anglais (3) est déjà en avance sur 2 : rien.
        await chapitres.marquerLus(<int>[
          for (final c in await chapitres.chargerChapitres(idTitre))
            if (c.langue == 'fr') c.id!,
        ], lu: false);
        await depot.enregistrerProgressionImportee(
          progression(2, langue: 'fr'),
        );
        expect(await depot.marquerLusSelonProgressionImportee(idTitre), 0);
        expect(await lus(idTitre), <String>['1.0.en', '2.0.en', '3.0.en']);
      },
    );

    test(
      'dans une transaction extérieure annulée, rien n\'est écrit',
      () async {
        await chapitres.enregistrerChapitres(<Chapitre>[chapitre(1)]);
        await depot.enregistrerProgressionImportee(progression(1));
        await expectLater(
          GestionnaireTransactions(base).executerEnTransaction((txn) async {
            expect(
              await depot.marquerLusSelonProgressionImportee(
                idTitre,
                executeur: txn,
              ),
              1,
            );
            throw StateError('annulation');
          }),
          throwsStateError,
        );
        expect(await lus(idTitre), isEmpty);
        expect(await depot.chargerProgressionImportee(idTitre), isNotNull);
      },
    );
  });
}

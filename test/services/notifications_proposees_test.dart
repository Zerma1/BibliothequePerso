// Réglage « question de la notification déjà posée » (0.8.0) : base en
// mémoire, aucun réseau.
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';

void main() {
  late Database base;
  late ServiceParametres parametres;

  setUp(() async {
    base = await ouvrirBaseDeTest();
    parametres = ServiceParametres(DepotParametres(base));
  });

  tearDown(() => base.close());

  test("la question n'est pas encore posée tant que rien n'est "
      'enregistré', () async {
    expect(await parametres.chargerNotificationsProposees(), isFalse);
  });

  test('la question posée est retenue, et peut être oubliée', () async {
    await parametres.enregistrerNotificationsProposees(true);
    expect(await parametres.chargerNotificationsProposees(), isTrue);
    // Nouvelle instance : le choix est bien en base, pas en mémoire.
    expect(
      await ServiceParametres(DepotParametres(base))
          .chargerNotificationsProposees(),
      isTrue,
    );
    await parametres.enregistrerNotificationsProposees(false);
    expect(await parametres.chargerNotificationsProposees(), isFalse);
  });

  test('une valeur illisible en base vaut « pas encore posée »', () async {
    await DepotParametres(base)
        .enregistrerEntier(ServiceParametres.cleNotificationsProposees, 7);
    expect(await parametres.chargerNotificationsProposees(), isFalse);
  });
}

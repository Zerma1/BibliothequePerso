// Réglage « Télécharger automatiquement en arrière-plan » (0.8.1) : base en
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

  test("le téléchargement en arrière-plan est autorisé tant que rien n'est "
      'enregistré (décision du client)', () async {
    expect(ServiceParametres.telechargementArrierePlanParDefaut, isTrue);
    expect(await parametres.chargerTelechargementArrierePlan(), isTrue);
  });

  test(
    "l'autorisation est enregistrée en base, et peut être retirée",
    () async {
      await parametres.enregistrerTelechargementArrierePlan(true);
      expect(await parametres.chargerTelechargementArrierePlan(), isTrue);
      // Nouvelle instance : le choix est bien en base, pas en mémoire.
      expect(
        await ServiceParametres(DepotParametres(base))
            .chargerTelechargementArrierePlan(),
        isTrue,
      );
      expect(
        await DepotParametres(base)
            .chargerEntier(ServiceParametres.cleTelechargementArrierePlan),
        1,
      );
      await parametres.enregistrerTelechargementArrierePlan(false);
      expect(await parametres.chargerTelechargementArrierePlan(), isFalse);
    },
  );

  test('une valeur illisible en base vaut la valeur par défaut', () async {
    await DepotParametres(base)
        .enregistrerEntier(ServiceParametres.cleTelechargementArrierePlan, 7);
    expect(
      await parametres.chargerTelechargementArrierePlan(),
      ServiceParametres.telechargementArrierePlanParDefaut,
    );
  });

  test('la clé du réglage est celle convenue avec la tâche de fond', () {
    expect(
      ServiceParametres.cleTelechargementArrierePlan,
      'telechargement.arriere_plan',
    );
  });
}

import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/progression_importee.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final date = DateTime.utc(2026, 12, 2, 10, 30);
  final reference = ProgressionImportee(
    idTitre: 4,
    numero: 10.5,
    langue: 'fr',
    dateImport: date,
  );

  test('versMap puis depuisMap redonne la même progression', () {
    final map = reference.versMap();
    expect(map, <String, Object?>{
      'id_titre': 4,
      'numero': 10.5,
      'langue': 'fr',
      'date_import': date.millisecondsSinceEpoch,
    });
    expect(ProgressionImportee.depuisMap(map), reference);
  });

  test('depuisMap accepte un numéro entier (colonne REAL) et une langue '
      'NULL', () {
    final progression = ProgressionImportee.depuisMap(<String, Object?>{
      'id_titre': 4,
      'numero': 7,
      'langue': null,
      'date_import': 0,
    });
    expect(progression.numero, 7.0);
    expect(progression.langue, isNull);
    expect(progression.dateImport.isUtc, isTrue);
  });

  test('depuisMap refuse une donnée invalide', () {
    expect(
      () => ProgressionImportee.depuisMap(<String, Object?>{
        'id_titre': 4,
        'numero': 'dix',
        'date_import': 0,
      }),
      throwsA(isA<ErreurBaseDeDonnees>()),
    );
    expect(
      () => ProgressionImportee.depuisMap(<String, Object?>{
        'id_titre': 4,
        'numero': 1,
        'langue': '',
        'date_import': 0,
      }),
      throwsA(isA<ErreurBaseDeDonnees>()),
    );
  });

  test('le constructeur refuse un numéro non fini et une langue vide', () {
    expect(
      () =>
          ProgressionImportee(idTitre: 1, numero: double.nan, dateImport: date),
      throwsArgumentError,
    );
    expect(
      () => ProgressionImportee(
        idTitre: 1,
        numero: double.infinity,
        dateImport: date,
      ),
      throwsArgumentError,
    );
    expect(
      () => ProgressionImportee(
        idTitre: 1,
        numero: 1,
        langue: ' ',
        dateImport: date,
      ),
      throwsArgumentError,
    );
  });

  test('copierAvec, == et hashCode', () {
    final copie = reference.copierAvec(numero: 11);
    expect(copie.numero, 11.0);
    expect(copie.langue, 'fr');
    expect(copie, isNot(reference));
    expect(reference.copierAvec(), reference);
    expect(reference.copierAvec().hashCode, reference.hashCode);
  });
}

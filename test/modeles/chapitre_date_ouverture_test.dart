import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/chapitre_avec_titre.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const chapitre = Chapitre(
    id: 3,
    idTitre: 1,
    urlChapitre: 'https://mangadex.org/chapter/3',
    nom: 'Chapitre 3',
    numero: 3,
  );
  final ouverture = DateTime.utc(2026, 12, 8, 9, 15);

  test("sans date d'ouverture, versMap n'a pas la colonne", () {
    expect(chapitre.dateOuverture, isNull);
    expect(chapitre.versMap().containsKey('date_ouverture'), isFalse);
    expect(Chapitre.depuisMap(chapitre.versMap()), chapitre);
  });

  test("date d'ouverture : millisecondes UTC, aller-retour", () {
    final ouvert = chapitre.copierAvec(dateOuverture: ouverture);
    expect(
      ouvert.versMap()['date_ouverture'],
      ouverture.millisecondsSinceEpoch,
    );
    final relu = Chapitre.depuisMap(ouvert.versMap());
    expect(relu, ouvert);
    expect(relu.dateOuverture!.isUtc, isTrue);
  });

  test("la date d'ouverture compte dans == et hashCode", () {
    final ouvert = chapitre.copierAvec(dateOuverture: ouverture);
    expect(ouvert, isNot(chapitre));
    expect(
      ouvert.hashCode,
      chapitre.copierAvec(dateOuverture: ouverture).hashCode,
    );
    expect(ouvert.toString(), contains('dateOuverture'));
  });

  test('colonne mal typée → ErreurBaseDeDonnees', () {
    final map = chapitre.versMap()..['date_ouverture'] = 'hier';
    expect(() => Chapitre.depuisMap(map), throwsA(isA<ErreurBaseDeDonnees>()));
  });

  test('ChapitreAvecTitre porte la date du chapitre', () {
    final element = ChapitreAvecTitre(
      chapitre: chapitre.copierAvec(dateOuverture: ouverture),
      nomTitre: 'Titre',
    );
    expect(ChapitreAvecTitre.depuisMap(element.versMap()), element);
    expect(
      ChapitreAvecTitre.depuisMap(element.versMap()).chapitre.dateOuverture,
      ouverture,
    );
  });
}

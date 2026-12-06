import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/chapitre_avec_titre.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final chapitre = Chapitre(
    id: 7,
    idTitre: 3,
    urlChapitre: 'https://mangadex.org/chapter/7',
    nom: 'Chapitre 7',
    numero: 7,
    langue: 'fr',
    datePublication: DateTime.utc(2026, 12, 1),
    idSource: 1,
  );
  final element = ChapitreAvecTitre(chapitre: chapitre, nomTitre: 'One Piece');

  test('versMap puis depuisMap redonne le même objet', () {
    final map = element.versMap();
    expect(map[ChapitreAvecTitre.colonneNomTitre], 'One Piece');
    // Le nom du chapitre garde sa colonne.
    expect(map['nom'], 'Chapitre 7');
    expect(ChapitreAvecTitre.depuisMap(map), element);
  });

  test('depuisMap refuse une ligne sans nom de titre', () {
    expect(
      () => ChapitreAvecTitre.depuisMap(chapitre.versMap()),
      throwsA(isA<ErreurBaseDeDonnees>()),
    );
  });

  test('copierAvec, == et hashCode', () {
    final copie = element.copierAvec(nomTitre: 'Autre');
    expect(copie.nomTitre, 'Autre');
    expect(copie.chapitre, chapitre);
    expect(copie, isNot(element));
    expect(element.copierAvec(), element);
    expect(element.copierAvec().hashCode, element.hashCode);
    final autreChapitre = element.copierAvec(
      chapitre: chapitre.copierAvec(estLu: true),
    );
    expect(autreChapitre.chapitre.estLu, isTrue);
    expect(autreChapitre, isNot(element));
  });
}

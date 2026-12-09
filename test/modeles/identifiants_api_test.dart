import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const identifiants = IdentifiantsApi(
    nomEnTete: 'Authorization',
    valeur: 'Bearer abcdef0123456789xyz',
  );

  test('versMap / depuisMap : aller-retour', () {
    final map = identifiants.versMap();
    expect(map, <String, Object?>{
      'api_nom_en_tete': 'Authorization',
      'api_valeur': 'Bearer abcdef0123456789xyz',
    });
    expect(IdentifiantsApi.depuisMap(map), identifiants);
  });

  test('depuisMapOptionnel : null si la colonne est absente ou NULL', () {
    expect(IdentifiantsApi.depuisMapOptionnel(<String, Object?>{}), isNull);
    expect(
      IdentifiantsApi.depuisMapOptionnel(<String, Object?>{
        'api_nom_en_tete': null,
        'api_valeur': null,
      }),
      isNull,
    );
    expect(
      IdentifiantsApi.depuisMapOptionnel(identifiants.versMap()),
      identifiants,
    );
  });

  test('depuisMap : valeur manquante ou mal typée → ErreurBaseDeDonnees', () {
    expect(
      () => IdentifiantsApi.depuisMap(<String, Object?>{
        'api_nom_en_tete': 'X-API-Key',
      }),
      throwsA(isA<ErreurBaseDeDonnees>()),
    );
    expect(
      () => IdentifiantsApi.depuisMap(<String, Object?>{
        'api_nom_en_tete': 'X-API-Key',
        'api_valeur': 12,
      }),
      throwsA(isA<ErreurBaseDeDonnees>()),
    );
  });

  test('masquee : début et fin seulement, rien pour une valeur courte', () {
    expect(identifiants.masquee(), 'Bea…xyz');
    expect(
      const IdentifiantsApi(nomEnTete: 'X', valeur: 'abc123456xyz').masquee(),
      'abc…xyz',
    );
    expect(
      const IdentifiantsApi(nomEnTete: 'X', valeur: 'court').masquee(),
      '…',
    );
    expect(
      const IdentifiantsApi(nomEnTete: 'X', valeur: 'abc12345xyz').masquee(),
      '…',
    );
  });

  test('toString ne révèle jamais la valeur, même en partie', () {
    final texte = identifiants.toString();
    expect(texte, contains('Authorization'));
    expect(texte, isNot(contains('Bearer')));
    expect(texte, isNot(contains('xyz')));
    expect(texte, isNot(contains(identifiants.masquee())));
    expect('$identifiants', texte);
  });

  test('verifier : accepte des en-têtes courants', () {
    const IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: 'cle').verifier();
    identifiants.verifier();
  });

  test('verifier : refuse les noms et valeurs dangereux, sans montrer la '
      'valeur', () {
    for (final invalide in const <IdentifiantsApi>[
      IdentifiantsApi(nomEnTete: '', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X API', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X:Y', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X-Clé', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X\nY', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: ''),
    ]) {
      expect(
        invalide.verifier,
        throwsArgumentError,
        reason: invalide.nomEnTete,
      );
    }
    for (final valeur in const <String>[
      'sec\rret',
      'sec\nret',
      'sec\x00ret',
      // Caractères que dart:io refuse dans un en-tête (relecture 0.7.1).
      'sec\xA0ret', // espace insécable
      'sec’ret', // apostrophe typographique
      '“secret”', // guillemets typographiques
      'sec\x0Bret', // tabulation verticale
      'secrét', // lettre accentuée
      'sec\x7Fret', // DEL
    ]) {
      final invalide = IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: valeur);
      try {
        invalide.verifier();
        fail('valeur acceptée : ${valeur.codeUnits}');
      } on ArgumentError catch (erreur) {
        expect(erreur.toString(), isNot(contains('sec')));
      }
    }
  });

  test('verifier : un nom refusé ne figure pas dans le message (clé collée '
      'dans le mauvais champ)', () {
    const invalide = IdentifiantsApi(
      nomEnTete: 'Bearer secret-colle',
      valeur: 'x',
    );
    try {
      invalide.verifier();
      fail('nom accepté');
    } on ArgumentError catch (erreur) {
      expect(erreur.toString(), isNot(contains('secret-colle')));
    }
  });

  test('verifier : accepte la tabulation et tout l\'ASCII imprimable', () {
    IdentifiantsApi(
      nomEnTete: 'X-API-Key',
      valeur:
          '\t${String.fromCharCodes(List<int>.generate(95, (i) => 0x20 + i))}',
    ).verifier();
  });

  test('depuisMap : valeur mal typée → erreur sans le contenu', () {
    try {
      IdentifiantsApi.depuisMap(<String, Object?>{
        'api_nom_en_tete': 'X-API-Key',
        'api_valeur': 123456789,
      });
      fail('valeur acceptée');
    } on ErreurBaseDeDonnees catch (erreur) {
      expect(erreur.toString(), isNot(contains('123456789')));
      expect(erreur.toString(), contains('int'));
    }
  });

  test('copierAvec, == et hashCode', () {
    final copie = identifiants.copierAvec(valeur: 'autre');
    expect(copie.nomEnTete, 'Authorization');
    expect(copie.valeur, 'autre');
    expect(copie, isNot(identifiants));
    expect(identifiants.copierAvec(), identifiants);
    expect(identifiants.copierAvec().hashCode, identifiants.hashCode);
  });
}

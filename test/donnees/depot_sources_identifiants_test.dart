/// Identifiants d'API des sites (migration 17) : lecture et écriture par
/// `DepotSources`, à part du modèle `Source`.
library;

import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'outils_tests_donnees.dart';

void main() {
  late Database base;
  late DepotSources depot;
  late Source source;

  const cle = IdentifiantsApi(
    nomEnTete: 'X-API-Key',
    valeur: 'abcdef-0123456789-secret',
  );

  setUp(() async {
    base = await ouvrirBaseDeTest();
    depot = DepotSources(base);
    source = await depot.enregistrerSource(sourceMangaDex);
  });

  tearDown(() async {
    await base.close();
  });

  test('par défaut, une source n\'a pas d\'identifiants', () async {
    expect(await depot.chargerIdentifiantsApi(source.id!), isNull);
    expect(await depot.chargerTousIdentifiantsApi(), isEmpty);
  });

  test('source inconnue : lecture null, écriture refusée', () async {
    expect(await depot.chargerIdentifiantsApi(999), isNull);
    await expectLater(
      depot.enregistrerIdentifiantsApi(999, cle),
      throwsA(isA<ErreurBaseDeDonnees>()),
    );
  });

  test('écriture puis lecture, remplacement, effacement', () async {
    await depot.enregistrerIdentifiantsApi(source.id!, cle);
    expect(await depot.chargerIdentifiantsApi(source.id!), cle);

    const jeton = IdentifiantsApi(
      nomEnTete: 'Authorization',
      valeur: 'Bearer jeton',
    );
    await depot.enregistrerIdentifiantsApi(source.id!, jeton);
    expect(await depot.chargerIdentifiantsApi(source.id!), jeton);

    await depot.enregistrerIdentifiantsApi(source.id!, null);
    expect(await depot.chargerIdentifiantsApi(source.id!), isNull);
    final ligne = (await base.query('sources')).single;
    expect(ligne['api_nom_en_tete'], isNull);
    expect(ligne['api_valeur'], isNull);
  });

  test('identifiants invalides refusés sans rien écrire', () async {
    await depot.enregistrerIdentifiantsApi(source.id!, cle);
    for (final invalide in const <IdentifiantsApi>[
      IdentifiantsApi(nomEnTete: '', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X API', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X-Cle:', valeur: 'x'),
      IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: ''),
      IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: 'a\r\nX-Autre: b'),
    ]) {
      await expectLater(
        depot.enregistrerIdentifiantsApi(source.id!, invalide),
        throwsArgumentError,
        reason: invalide.nomEnTete,
      );
    }
    expect(await depot.chargerIdentifiantsApi(source.id!), cle);
  });

  test('enregistrerSource ne touche pas aux identifiants, et Source ne les '
      'porte pas', () async {
    await depot.enregistrerIdentifiantsApi(source.id!, cle);
    final renommee = await depot.enregistrerSource(
      source.copierAvec(nom: 'MangaDex (clé)', estActive: false),
    );
    expect(await depot.chargerIdentifiantsApi(source.id!), cle);
    final relue = await depot.chargerSource(source.id!);
    expect(relue, renommee);
    expect(relue.toString(), isNot(contains(cle.valeur)));
    expect(relue!.versMap().values, isNot(contains(cle.valeur)));
  });

  test('chargerTousIdentifiantsApi : seulement les sites qui en ont', () async {
    final autre = await depot.enregistrerSource(
      const Source(
        nom: 'Autre',
        urlBase: 'https://autre.example',
        typeSource: TypeSource.generique,
      ),
    );
    final troisieme = await depot.enregistrerSource(
      const Source(
        nom: 'Troisième',
        urlBase: 'https://troisieme.example',
        typeSource: TypeSource.generique,
      ),
    );
    const jeton = IdentifiantsApi(
      nomEnTete: 'Authorization',
      valeur: 'Bearer jeton',
    );
    await depot.enregistrerIdentifiantsApi(source.id!, cle);
    await depot.enregistrerIdentifiantsApi(troisieme.id!, jeton);

    expect(await depot.chargerTousIdentifiantsApi(), <int, IdentifiantsApi>{
      source.id!: cle,
      troisieme.id!: jeton,
    });
    expect(await depot.chargerIdentifiantsApi(autre.id!), isNull);
  });

  test('transaction : écriture annulée avec la transaction', () async {
    await expectLater(
      base.transaction((txn) async {
        await depot.enregistrerIdentifiantsApi(source.id!, cle, executeur: txn);
        expect(
          await depot.chargerIdentifiantsApi(source.id!, executeur: txn),
          cle,
        );
        throw StateError('annulation');
      }),
      throwsStateError,
    );
    expect(await depot.chargerIdentifiantsApi(source.id!), isNull);
  });

  test('supprimer la source supprime ses identifiants', () async {
    await depot.enregistrerIdentifiantsApi(source.id!, cle);
    await depot.supprimerSource(source.id!);
    expect(await depot.chargerTousIdentifiantsApi(), isEmpty);
  });

  test("échec SQLite : l'erreur ne contient pas la valeur et ne garde pas "
      "l'exception d'origine (qui recopie les arguments)", () async {
    // Déclencheur de test : toute écriture des identifiants échoue.
    await base.execute('''
      CREATE TRIGGER test_refus_identifiants
      BEFORE UPDATE OF api_valeur ON sources
      BEGIN
        SELECT RAISE(ABORT, 'refus de test');
      END
      ''');
    // Vérifie d'abord que sqflite recopie bien les arguments, ce qui rend
    // la précaution nécessaire.
    try {
      await base.update('sources', cle.versMap());
      fail('écriture acceptée');
    } on DatabaseException catch (erreur) {
      expect(erreur.toString(), contains(cle.valeur));
    }

    try {
      await depot.enregistrerIdentifiantsApi(source.id!, cle);
      fail('écriture acceptée');
    } on ErreurBaseDeDonnees catch (erreur) {
      expect(erreur.cause, isNull);
      expect(erreur.toString(), isNot(contains(cle.valeur)));
      expect(erreur.toString(), isNot(contains('secret')));
      expect(erreur.message, contains('code SQLite'));
    }
  });
}

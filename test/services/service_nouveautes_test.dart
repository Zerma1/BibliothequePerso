// « Voir les nouveautés » proposé une seule fois après une mise à jour :
// règle pure et mémoire de la dernière version vue (base en mémoire).
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/services/service_nouveautes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';

void main() {
  group('règle doitProposerNouveautes', () {
    bool proposer(String installee, String? vue) =>
        ServiceNouveautes.doitProposerNouveautes(
          versionInstallee: installee,
          derniereVersionVue: vue,
        );

    test("ne propose rien lors d'une installation neuve", () {
      expect(proposer('0.5.0', null), isFalse);
    });

    test('propose après une mise à jour vers une version plus récente', () {
      expect(proposer('0.5.0', '0.4.1'), isTrue);
      expect(proposer('1.0.0', '0.9.9'), isTrue);
      expect(proposer('0.4.2', '0.4.1'), isTrue);
    });

    test('compare les nombres et non le texte', () {
      expect(proposer('0.10.0', '0.9.0'), isTrue);
      expect(proposer('0.9.0', '0.10.0'), isFalse);
    });

    test('ignore le suffixe -test, le +N et le v initial', () {
      expect(proposer('0.5.0-test', '0.4.1'), isTrue);
      expect(proposer('0.5.0', '0.5.0-test'), isFalse);
      expect(proposer('0.5.0-test', '0.5.0'), isFalse);
      expect(proposer('0.5.1+12', 'v0.5.0'), isTrue);
    });

    test(
      'ne propose rien pour la même version ou une version plus ancienne',
      () {
        expect(proposer('0.5.0', '0.5.0'), isFalse);
        expect(proposer('0.4.1', '0.5.0'), isFalse);
      },
    );

    test("ne propose rien si l'une des versions est illisible", () {
      expect(proposer('abc', '0.4.1'), isFalse);
      expect(proposer('0.5.0', 'n/a'), isFalse);
    });
  });

  group('mémoire de la dernière version vue', () {
    late Database base;
    late DepotParametres depot;
    late ServiceNouveautes service;

    setUp(() async {
      base = await ouvrirBaseDeTest();
      depot = DepotParametres(base);
      service = ServiceNouveautes(depot);
    });

    tearDown(() async {
      if (base.isOpen) await base.close();
    });

    test("ne connaît aucune version tant que rien n'est enregistré", () async {
      expect(await service.chargerDerniereVersionVue(), isNull);
    });

    test('relit la version enregistrée telle quelle', () async {
      await service.enregistrerDerniereVersionVue(' 0.5.0-test ');
      expect(await service.chargerDerniereVersionVue(), '0.5.0-test');
      expect(
        await depot.chargerTexte(ServiceNouveautes.cleDerniereVersionVue),
        '0.5.0-test',
      );
    });

    test("n'enregistre pas une version illisible ou trop longue", () async {
      await service.enregistrerDerniereVersionVue('0.4.1');
      await service.enregistrerDerniereVersionVue('pas une version');
      await service.enregistrerDerniereVersionVue('1.2.3-${'x' * 100}');
      expect(await service.chargerDerniereVersionVue(), '0.4.1');
    });

    test('ne plante pas si la base ne répond plus', () async {
      await base.close();
      expect(await service.chargerDerniereVersionVue(), isNull);
      await service.enregistrerDerniereVersionVue('0.5.0');
      expect(await service.verifierNouveautesAuDemarrage('0.5.0'), isFalse);
    });
  });

  group('vérification au démarrage', () {
    late Database base;
    late DepotParametres depot;
    late ServiceNouveautes service;

    setUp(() async {
      base = await ouvrirBaseDeTest();
      depot = DepotParametres(base);
      service = ServiceNouveautes(depot);
    });

    tearDown(() => base.close());

    test(
      "après une installation neuve, ne propose rien mais retient la version",
      () async {
        expect(await service.verifierNouveautesAuDemarrage('0.5.0'), isFalse);
        expect(await service.chargerDerniereVersionVue(), '0.5.0');
        // Démarrage suivant, même version : toujours rien.
        expect(await service.verifierNouveautesAuDemarrage('0.5.0'), isFalse);
      },
    );

    test('propose une seule fois après une mise à jour', () async {
      await service.enregistrerDerniereVersionVue('0.4.1');
      expect(await service.verifierNouveautesAuDemarrage('0.5.0'), isTrue);
      // La proposition reste due tant que l'accueil ne l'a pas marquée vue.
      expect(await service.verifierNouveautesAuDemarrage('0.5.0'), isTrue);
      await service.enregistrerDerniereVersionVue('0.5.0');
      expect(await service.verifierNouveautesAuDemarrage('0.5.0'), isFalse);
    });

    test(
      "ne propose rien après un retour à une version plus ancienne",
      () async {
        await service.enregistrerDerniereVersionVue('0.5.0');
        expect(await service.verifierNouveautesAuDemarrage('0.4.1'), isFalse);
        expect(await service.chargerDerniereVersionVue(), '0.5.0');
      },
    );

    test(
      'repart de la version installée si la valeur enregistrée est abîmée',
      () async {
        await depot.enregistrerTexte(
          ServiceNouveautes.cleDerniereVersionVue,
          'abîmée',
        );
        expect(await service.verifierNouveautesAuDemarrage('0.5.0'), isFalse);
        expect(await service.chargerDerniereVersionVue(), '0.5.0');
      },
    );
  });
}

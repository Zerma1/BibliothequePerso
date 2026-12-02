// Tests de EtatExport avec un faux service.
import 'dart:async';

import 'package:bibliotheque_perso/etat/description_erreur.dart';
import 'package:bibliotheque_perso/etat/etat_export.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outils_tests_etat.dart';

void main() {
  late FauxServiceExport service;
  late EtatExport etat;

  setUp(() {
    service = FauxServiceExport();
    etat = EtatExport(service);
  });

  tearDown(() => etat.dispose());

  test('un export réussi renvoie le résultat et le garde', () async {
    final resultat = await etat.exporter();

    expect(resultat.estReussi, isTrue);
    expect(resultat.donnee!.nombreTitres, 12);
    expect(etat.dernierResultat?.cheminMarkdown, 'C:/exports/export.md');
    expect(etat.erreur, isNull);
    expect(etat.estEnCours, isFalse);
    expect(etat.dossierExports, 'C:/exports');
  });

  test('estEnCours vaut true pendant l\'export, avec notifications', () async {
    final retenue = Completer<void>();
    service.retenue = retenue;
    var notifications = 0;
    etat.addListener(() => notifications++);

    final enCours = etat.exporter();
    expect(etat.estEnCours, isTrue);
    retenue.complete();
    await enCours;

    expect(etat.estEnCours, isFalse);
    expect(notifications, 2);
  });

  test('une ErreurService devient un refus lisible', () async {
    service.erreur = const ErreurService('Disque plein.');

    final resultat = await etat.exporter();

    expect(resultat.estReussi, isFalse);
    expect(resultat.erreur!.nature, NatureErreur.refus);
    expect(resultat.erreur!.detail, 'Disque plein.');
    expect(etat.erreur, isNotNull);
    expect(etat.estEnCours, isFalse);
  });

  test('une ErreurBaseDeDonnees devient une erreur de base', () async {
    service.erreur = const ErreurBaseDeDonnees('Base illisible.');

    final resultat = await etat.exporter();

    expect(resultat.erreur!.nature, NatureErreur.baseDeDonnees);
  });

  group('progression de lecture (ticket #2)', () {
    test('incluse par défaut dans l\'export', () async {
      expect(etat.inclureProgression, isTrue);

      await etat.exporter();

      expect(service.inclureProgressionRecus, <bool>[true]);
    });

    test('décochée : l\'export la transmet ; une seule notification par '
        'changement', () async {
      var notifications = 0;
      etat.addListener(() => notifications++);

      etat.modifierInclureProgression(false);
      etat.modifierInclureProgression(false);
      expect(etat.inclureProgression, isFalse);
      expect(notifications, 1);

      await etat.exporter();
      etat.modifierInclureProgression(true);
      await etat.exporter();

      expect(service.inclureProgressionRecus, <bool>[false, true]);
    });

    test('l\'import reprend la progression par défaut, sauf demande '
        'contraire', () async {
      final importation = FauxServiceImport();
      final avecImport = EtatExport(service, serviceImport: importation);
      addTearDown(avecImport.dispose);

      await avecImport.importer('C:/a.json');
      await avecImport.importer('C:/b.json', reprendreProgression: false);

      expect(importation.chemins, <String>['C:/a.json', 'C:/b.json']);
      expect(importation.reprendreProgressionRecus, <bool>[true, false]);
    });
  });

  group('envoi d\'une copie (ticket #17)', () {
    test(
      'copie enregistrée : réussite true, estEnEnvoi pendant l\'envoi',
      () async {
        final retenue = Completer<bool>();
        var notifications = 0;
        etat.addListener(() => notifications++);

        final envoi = etat.envoyerCopie(() => retenue.future);
        expect(etat.estEnEnvoi, isTrue);
        retenue.complete(true);
        final resultat = await envoi;

        expect(resultat.estReussi, isTrue);
        expect(resultat.donnee, isTrue);
        expect(etat.estEnEnvoi, isFalse);
        expect(notifications, 2);
      },
    );

    test('annulation : réussite false, aucune erreur', () async {
      final resultat = await etat.envoyerCopie(() async => false);

      expect(resultat.estReussi, isTrue);
      expect(resultat.donnee, isFalse);
      expect(etat.erreur, isNull);
    });

    test('une exception devient un échec lisible, sans planter', () async {
      final resultat = await etat.envoyerCopie(
        () async => throw StateError('écriture refusée'),
      );

      expect(resultat.estReussi, isFalse);
      expect(resultat.erreur!.nature, NatureErreur.inattendue);
      expect(resultat.erreur!.detail, contains('écriture refusée'));
      expect(etat.estEnEnvoi, isFalse);
    });

    test('un second envoi pendant le premier n\'ouvre rien', () async {
      final retenue = Completer<bool>();
      var appels = 0;
      final premier = etat.envoyerCopie(() {
        appels++;
        return retenue.future;
      });

      final second = await etat.envoyerCopie(() async {
        appels++;
        return true;
      });
      retenue.complete(true);
      await premier;

      expect(appels, 1);
      expect(second.donnee, isFalse);
    });
  });
}

// Tests de l'import d'un export (U1) depuis la section « Sauvegarde et
// export » de EcranParametres, avec de faux services (aucun fichier lu).
import 'dart:async';

import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/etat/etat_export.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/services/service_import.dart';
import 'package:bibliotheque_perso/widgets/selecteur_fichier_export.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';
import '../widgets/outils_sections_pliables.dart';

void main() {
  late FauxServiceBibliotheque bibliotheque;
  late FauxServiceExport export;
  late FauxServiceImport importation;

  const cheminRecent = 'C:/exports/bibliotheque_2026-11-17.json';
  const cheminAncien = r'C:\exports\bibliotheque_2026-11-01.json';

  setUp(() {
    bibliotheque = FauxServiceBibliotheque();
    export = FauxServiceExport();
    importation = FauxServiceImport();
  });

  Future<void> afficher(
    WidgetTester tester, {
    bool avecImport = true,
    List<String> exports = const <String>[cheminRecent, cheminAncien],
    ChoisirFichierExport? choisir,
  }) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Faux explorateur de fichiers : aucun vrai dialogue n'est ouvert. Sans
    // [choisir], un appui sur « Parcourir… » fait échouer le test.
    await tester.pumpWidget(
      Provider<SelecteurFichierExport>.value(
        value: SelecteurFichierExport(
          choisir ??
              ({String? dossierInitial}) =>
                  fail('explorateur ouvert sans être attendu'),
        ),
        child: envelopper(
          const EcranParametres(),
          bibliotheque: bibliotheque,
          export: export,
          importation: avecImport ? importation : null,
          listerExports: () async => exports,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await basculerSection(tester, Textes.sectionSauvegardeExport);
  }

  Future<void> ouvrirDialogue(WidgetTester tester) async {
    await tester.tap(find.text(Textes.importerUnExport));
    await tester.pumpAndSettle();
  }

  Finder boutonImporter() => find.widgetWithText(FilledButton, Textes.importer);

  testWidgets('sans service d\'import, pas de bouton « Importer »', (
    tester,
  ) async {
    await afficher(tester, avecImport: false);
    expect(find.text(Textes.exporterTitresEtSites), findsOneWidget);
    expect(find.text(Textes.importerUnExport), findsNothing);
  });

  testWidgets('choisir un export trouvé, importer, voir le bilan et les '
      'erreurs ; les écrans sont relus', (tester) async {
    importation.resultat = const ResultatImport(
      versionFormat: 1,
      titresAjoutes: 3,
      titresIgnores: 1,
      erreurs: <ErreurLigneImport>[
        ErreurLigneImport(
          partie: PartieImport.titre,
          numero: 4,
          nom: 'Titre cassé',
          message: 'adresse invalide',
        ),
      ],
    );
    await afficher(tester);
    await ouvrirDialogue(tester);

    // Liste des exports : nom du fichier, chemin complet en sous-titre.
    expect(find.text('bibliotheque_2026-11-17.json'), findsOneWidget);
    expect(find.text('bibliotheque_2026-11-01.json'), findsOneWidget);
    expect(find.text(cheminAncien), findsOneWidget);
    // Rien de choisi : « Importer » inactif.
    expect(tester.widget<FilledButton>(boutonImporter()).onPressed, isNull);

    await tester.tap(find.text('bibliotheque_2026-11-01.json'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      cheminAncien,
    );
    final lectures = bibliotheque.nombreLecturesParutions;
    await tester.tap(boutonImporter());
    await tester.pumpAndSettle();

    expect(importation.chemins, <String>[cheminAncien]);
    expect(find.text(Textes.importTermine), findsOneWidget);
    expect(find.text(importation.resultat.resume), findsOneWidget);
    expect(find.text(Textes.erreursImport(1)), findsOneWidget);
    expect(
      find.text('• Titre n°4 « Titre cassé » : adresse invalide'),
      findsOneWidget,
    );
    // Mises à jour (et bibliothèque, sites, réglages) relues.
    expect(bibliotheque.nombreLecturesParutions, greaterThan(lectures));

    await tester.tap(find.text(Textes.fermer));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('aucun export trouvé : chemin collé ; un fichier refusé '
      'laisse la boîte ouverte avec le message', (tester) async {
    importation.erreur = const ErreurService(
      "Ce fichier n'est pas un export de la bibliothèque.",
    );
    await afficher(tester, exports: const <String>[]);
    await ouvrirDialogue(tester);
    expect(find.text(Textes.aucunExportTrouve), findsOneWidget);

    await tester.enterText(find.byType(TextField), '  D:/autre.json  ');
    await tester.pump();
    await tester.tap(boutonImporter());
    await tester.pumpAndSettle();

    expect(importation.chemins, <String>['D:/autre.json']);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining("n'est pas un export"), findsOneWidget);
    expect(find.text(Textes.importTermine), findsNothing);

    // Annuler ferme la boîte sans rien importer d'autre.
    await tester.tap(find.text(Textes.annuler));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(importation.chemins, hasLength(1));
  });

  group('« Reprendre la progression de lecture » (ticket #2)', () {
    Finder caseProgression() => find.widgetWithText(
      CheckboxListTile,
      Textes.reprendreProgressionLecture,
    );

    testWidgets('cochée par défaut, avec son aide, et transmise', (
      tester,
    ) async {
      await afficher(tester);
      await ouvrirDialogue(tester);
      expect(caseProgression(), findsOneWidget);
      expect(find.text(Textes.aideReprendreProgressionLecture), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(caseProgression()).value, isTrue);

      await tester.tap(find.text('bibliotheque_2026-11-17.json'));
      await tester.pump();
      await tester.tap(boutonImporter());
      await tester.pumpAndSettle();

      expect(importation.reprendreProgressionRecus, <bool>[true]);
    });

    testWidgets('décochée : l\'import la transmet ; cochée de nouveau à la '
        'prochaine ouverture', (tester) async {
      await afficher(tester);
      await ouvrirDialogue(tester);
      await tester.tap(caseProgression());
      await tester.pump();
      expect(tester.widget<CheckboxListTile>(caseProgression()).value, isFalse);

      await tester.tap(find.text('bibliotheque_2026-11-17.json'));
      await tester.pump();
      await tester.tap(boutonImporter());
      await tester.pumpAndSettle();
      expect(importation.reprendreProgressionRecus, <bool>[false]);

      await tester.tap(find.text(Textes.fermer));
      await tester.pumpAndSettle();
      await ouvrirDialogue(tester);
      expect(tester.widget<CheckboxListTile>(caseProgression()).value, isTrue);
    });

    testWidgets('le bilan signale les progressions gardées en attente', (
      tester,
    ) async {
      importation.resultat = const ResultatImport(
        versionFormat: 1,
        titresAjoutes: 2,
        progressionsAppliquees: 1,
        chapitresMarquesLus: 5,
        progressionsEnAttente: 2,
        progressionReprise: true,
      );
      await afficher(tester);
      await ouvrirDialogue(tester);
      await tester.tap(find.text('bibliotheque_2026-11-17.json'));
      await tester.pump();
      await tester.tap(boutonImporter());
      await tester.pumpAndSettle();

      expect(find.text(importation.resultat.resume), findsOneWidget);
      expect(importation.resultat.resume, contains('5 chapitres marqués lus'));
      expect(find.text(Textes.progressionsEnAttente(2)), findsOneWidget);
    });

    testWidgets('sans progression en attente, pas de ligne en plus', (
      tester,
    ) async {
      await afficher(tester);
      await ouvrirDialogue(tester);
      await tester.tap(find.text('bibliotheque_2026-11-17.json'));
      await tester.pump();
      await tester.tap(boutonImporter());
      await tester.pumpAndSettle();

      expect(find.text(Textes.importTermine), findsOneWidget);
      expect(find.textContaining('encore sans chapitre'), findsNothing);
    });
  });

  testWidgets('pendant l\'import, les boutons sont inactifs', (tester) async {
    final retenue = Completer<void>();
    importation.retenue = retenue;
    await afficher(tester);
    await ouvrirDialogue(tester);
    await tester.tap(find.text('bibliotheque_2026-11-17.json'));
    await tester.pump();
    await tester.tap(boutonImporter());
    await tester.pump();

    expect(find.text(Textes.importEnCours), findsOneWidget);
    expect(tester.widget<FilledButton>(boutonImporter()).onPressed, isNull);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.widgetWithText(
              CheckboxListTile,
              Textes.reprendreProgressionLecture,
            ),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, Textes.annuler))
          .onPressed,
      isNull,
    );

    retenue.complete();
    await tester.pumpAndSettle();
    expect(find.text(Textes.importTermine), findsOneWidget);
  });

  group('bouton « Parcourir… »', () {
    Finder boutonParcourir() =>
        find.widgetWithText(OutlinedButton, Textes.parcourir);
    String champ(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;

    testWidgets('le fichier choisi remplit le champ, ouvert sur le dossier '
        'des exports, puis « Importer » importe ce fichier', (tester) async {
      final dossiers = <String?>[];
      await afficher(
        tester,
        choisir: ({String? dossierInitial}) async {
          dossiers.add(dossierInitial);
          return r'E:\Sauvegardes\mon_export.json';
        },
      );
      await ouvrirDialogue(tester);
      expect(boutonParcourir(), findsOneWidget);

      await tester.tap(boutonParcourir());
      await tester.pumpAndSettle();

      expect(dossiers, <String?>['C:/exports']);
      expect(champ(tester), r'E:\Sauvegardes\mon_export.json');
      // Rien n'est importé avant la confirmation.
      expect(importation.chemins, isEmpty);

      await tester.tap(boutonImporter());
      await tester.pumpAndSettle();
      expect(importation.chemins, <String>[r'E:\Sauvegardes\mon_export.json']);
      expect(find.text(Textes.importTermine), findsOneWidget);
    });

    testWidgets('annuler l\'explorateur ne change rien', (tester) async {
      var appels = 0;
      await afficher(
        tester,
        choisir: ({String? dossierInitial}) async {
          appels++;
          return null;
        },
      );
      await ouvrirDialogue(tester);
      await tester.tap(find.text('bibliotheque_2026-11-17.json'));
      await tester.pump();

      await tester.tap(boutonParcourir());
      await tester.pumpAndSettle();

      expect(appels, 1);
      expect(champ(tester), cheminRecent);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(importation.chemins, isEmpty);
    });

    testWidgets('explorateur impossible à ouvrir : message, le champ reste '
        'utilisable', (tester) async {
      await afficher(
        tester,
        choisir: ({String? dossierInitial}) async =>
            throw StateError('pas de portail'),
      );
      await ouvrirDialogue(tester);
      await tester.tap(boutonParcourir());
      await tester.pumpAndSettle();

      expect(find.text(Textes.explorateurIndisponible), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'D:/autre.json');
      await tester.pump();
      expect(
        tester.widget<FilledButton>(boutonImporter()).onPressed,
        isNotNull,
      );
    });

    testWidgets('pendant le choix, « Parcourir… » est inactif', (tester) async {
      final choix = Completer<String?>();
      await afficher(
        tester,
        choisir: ({String? dossierInitial}) => choix.future,
      );
      await ouvrirDialogue(tester);
      await tester.tap(boutonParcourir());
      await tester.pump();
      expect(
        tester.widget<OutlinedButton>(boutonParcourir()).onPressed,
        isNull,
      );

      choix.complete('D:/choisi.json');
      await tester.pumpAndSettle();
      expect(
        tester.widget<OutlinedButton>(boutonParcourir()).onPressed,
        isNotNull,
      );
      expect(champ(tester), 'D:/choisi.json');
    });
  });

  group('EtatExport : import', () {
    test('propose le dernier export de la session et tolère un dossier '
        'illisible', () async {
      final etat = EtatExport(
        export,
        serviceImport: importation,
        listerExports: () async => throw const ErreurService('illisible'),
      );
      addTearDown(etat.dispose);
      expect(await etat.chargerExportsDisponibles(), isEmpty);

      await etat.exporter();
      expect(await etat.chargerExportsDisponibles(), <String>[
        'C:/exports/export.json',
      ]);
    });

    test('chemin vide ou sans service : refus sans appel', () async {
      final etat = EtatExport(export, serviceImport: importation);
      addTearDown(etat.dispose);
      expect((await etat.importer('   ')).estReussi, isFalse);
      expect(importation.chemins, isEmpty);

      final sansImport = EtatExport(export);
      addTearDown(sansImport.dispose);
      expect(sansImport.peutImporter, isFalse);
      expect((await sansImport.importer('C:/a.json')).estReussi, isFalse);
    });
  });
}

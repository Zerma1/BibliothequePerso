// Tests de la section « Sauvegarde et export » de EcranParametres (R7).
import 'dart:async';

import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/widgets/envoi_fichier_export.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';
import '../widgets/outils_sections_pliables.dart';

void main() {
  late FauxServiceBibliotheque bibliotheque;
  late FauxServiceExport export;

  setUp(() {
    bibliotheque = FauxServiceBibliotheque();
    export = FauxServiceExport();
  });

  // [envoi] : plateforme simulée (ticket #17). Sans lui, l'envoi du système
  // est utilisé : les tests tournent sous Windows ou Linux, où il n'est pas
  // proposé.
  Future<void> afficher(
    WidgetTester tester, {
    bool avecExport = true,
    EnvoiFichierExport? envoi,
  }) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ecran = envelopper(
      const EcranParametres(),
      bibliotheque: bibliotheque,
      export: avecExport ? export : null,
    );
    await tester.pumpWidget(
      envoi == null
          ? ecran
          : Provider<EnvoiFichierExport>.value(value: envoi, child: ecran),
    );
    await tester.pump();
    await tester.pump();
    await deplierParametres(tester);
  }

  testWidgets('sans service d\'export, la section est masquée', (tester) async {
    await afficher(tester, avecExport: false);

    expect(find.text(Textes.sectionSauvegardeExport), findsNothing);
    // Liste construite à la demande : « À propos », en bas, peut être hors
    // de la vue (réglages propres à Android en plus depuis la 0.8.1).
    await tester.scrollUntilVisible(
      find.text(Textes.sectionAPropos),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(Textes.sectionAPropos), findsOneWidget);
  });

  testWidgets('l\'export affiche les nombres et les deux chemins '
      'sélectionnables', (tester) async {
    await afficher(tester);
    expect(find.text(Textes.sectionSauvegardeExport), findsOneWidget);

    await tester.tap(find.text(Textes.exporterTitresEtSites));
    await tester.pumpAndSettle();

    expect(export.nombreExports, 1);
    expect(find.text(Textes.exportEnregistre), findsOneWidget);
    expect(find.text(Textes.resumeExport(12, 2)), findsOneWidget);
    expect(
      find.widgetWithText(SelectableText, 'C:/exports/export.json'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(SelectableText, 'C:/exports/export.md'),
      findsOneWidget,
    );
    expect(find.text(Textes.ouvrirDossier), findsOneWidget);

    await tester.tap(find.text(Textes.fermer));
    await tester.pumpAndSettle();
    expect(find.text(Textes.exportEnregistre), findsNothing);
  });

  testWidgets('« Inclure la progression de lecture » est cochée par défaut ; '
      'décochée, l\'export la transmet', (tester) async {
    await afficher(tester);
    final caseProgression = find.widgetWithText(
      CheckboxListTile,
      Textes.inclureProgressionLecture,
    );
    expect(caseProgression, findsOneWidget);
    expect(find.text(Textes.aideInclureProgressionLecture), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(caseProgression).value, isTrue);

    await tester.tap(find.text(Textes.exporterTitresEtSites));
    await tester.pumpAndSettle();
    await tester.tap(find.text(Textes.fermer));
    await tester.pumpAndSettle();

    await tester.tap(caseProgression);
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(caseProgression).value, isFalse);
    await tester.tap(find.text(Textes.exporterTitresEtSites));
    await tester.pumpAndSettle();

    expect(export.inclureProgressionRecus, <bool>[true, false]);
  });

  testWidgets('le bouton est désactivé pendant l\'export', (tester) async {
    final retenue = Completer<void>();
    export.retenue = retenue;
    await afficher(tester);

    await tester.tap(find.text(Textes.exporterTitresEtSites));
    await tester.pump();
    await tester.tap(find.text(Textes.exporterTitresEtSites));
    await tester.pump();
    expect(export.nombreExports, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    retenue.complete();
    await tester.pumpAndSettle();
    expect(find.text(Textes.exportEnregistre), findsOneWidget);
  });

  testWidgets('une ErreurService est affichée en message', (tester) async {
    export.erreur = const ErreurService("L'export n'a pas pu être enregistré.");
    await afficher(tester);

    await tester.tap(find.text(Textes.exporterTitresEtSites));
    await tester.pumpAndSettle();

    expect(find.text(Textes.exportEnregistre), findsNothing);
    expect(
      find.textContaining("L'export n'a pas pu être enregistré."),
      findsOneWidget,
    );
  });

  testWidgets('une ErreurBaseDeDonnees est affichée en message', (
    tester,
  ) async {
    export.erreur = const ErreurBaseDeDonnees('Base illisible.');
    await afficher(tester);

    await tester.tap(find.text(Textes.exporterTitresEtSites));
    await tester.pumpAndSettle();

    expect(find.text(Textes.exportEnregistre), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  group('Android : envoi vers un emplacement choisi (ticket #17)', () {
    // Faux envoi : note les chemins reçus et renvoie [reponse] (ou lève
    // [panne]) au lieu d'ouvrir la fenêtre « Enregistrer sous ».
    late List<String> envoyes;
    late bool reponse;
    Object? panne;

    EnvoiFichierExport fauxEnvoi({bool estNecessaire = true}) =>
        EnvoiFichierExport(
          estNecessaire: estNecessaire,
          envoyer: ({required String chemin}) async {
            envoyes.add(chemin);
            final erreur = panne;
            if (erreur != null) throw erreur;
            return reponse;
          },
        );

    setUp(() {
      envoyes = <String>[];
      reponse = true;
      panne = null;
    });

    Future<void> exporter(WidgetTester tester) async {
      await tester.tap(find.text(Textes.exporterTitresEtSites));
      await tester.pumpAndSettle();
    }

    Finder boutonsEnvoi() =>
        find.widgetWithText(OutlinedButton, Textes.enregistrerSous);

    testWidgets('la boîte « Export prêt » propose un envoi par fichier, '
        'sans chemin privé ni « Ouvrir le dossier »', (tester) async {
      await afficher(tester, envoi: fauxEnvoi());
      await exporter(tester);

      expect(find.text(Textes.exportPret), findsOneWidget);
      expect(find.text(Textes.exportEnregistre), findsNothing);
      expect(find.text(Textes.resumeExport(12, 2)), findsOneWidget);
      expect(find.text(Textes.explicationEnvoiExport), findsOneWidget);
      expect(boutonsEnvoi(), findsNWidgets(2));
      // Seuls les noms des fichiers sont montrés.
      expect(find.text('export.json'), findsOneWidget);
      expect(find.text('export.md'), findsOneWidget);
      expect(find.text('C:/exports/export.json'), findsNothing);
      expect(find.text(Textes.ouvrirDossier), findsNothing);
      expect(envoyes, isEmpty);

      await tester.tap(find.text(Textes.fermer));
      await tester.pumpAndSettle();
      expect(find.text(Textes.exportPret), findsNothing);
    });

    testWidgets('« Enregistrer sous… » envoie le JSON puis le Markdown et '
        'affiche « Copie enregistrée. »', (tester) async {
      await afficher(tester, envoi: fauxEnvoi());
      await exporter(tester);

      await tester.tap(boutonsEnvoi().first);
      await tester.pumpAndSettle();
      expect(envoyes, <String>['C:/exports/export.json']);
      expect(find.text(Textes.copieEnregistree), findsOneWidget);

      await tester.tap(boutonsEnvoi().last);
      await tester.pumpAndSettle();
      expect(envoyes, <String>[
        'C:/exports/export.json',
        'C:/exports/export.md',
      ]);
      expect(find.text(Textes.copieEnregistree), findsNWidgets(2));
      // La boîte reste ouverte : le client ferme quand il a fini.
      expect(find.text(Textes.exportPret), findsOneWidget);
    });

    testWidgets('annulation : message neutre, rien d\'autre', (tester) async {
      reponse = false;
      await afficher(tester, envoi: fauxEnvoi());
      await exporter(tester);

      await tester.tap(boutonsEnvoi().first);
      await tester.pumpAndSettle();

      expect(find.text(Textes.envoiAnnule), findsOneWidget);
      expect(find.text(Textes.copieEnregistree), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('une erreur d\'écriture est affichée sous le bouton, sans '
        'fermer la boîte', (tester) async {
      panne = StateError('emplacement en lecture seule');
      await afficher(tester, envoi: fauxEnvoi());
      await exporter(tester);

      await tester.tap(boutonsEnvoi().first);
      await tester.pumpAndSettle();

      expect(find.textContaining(Textes.envoiImpossible), findsOneWidget);
      // Erreur imprévue : le détail technique reste au journal, il n'est pas
      // affiché (texte souvent en anglais, parfois avec un chemin privé).
      expect(find.textContaining('emplacement en lecture seule'), findsNothing);
      expect(find.text(Textes.exportPret), findsOneWidget);
    });

    testWidgets('les boutons sont désactivés pendant un envoi', (tester) async {
      final retenue = Completer<bool>();
      await afficher(
        tester,
        envoi: EnvoiFichierExport(
          estNecessaire: true,
          envoyer: ({required String chemin}) {
            envoyes.add(chemin);
            return retenue.future;
          },
        ),
      );
      await exporter(tester);

      await tester.tap(boutonsEnvoi().first);
      await tester.pump();
      for (final bouton in tester.widgetList<OutlinedButton>(boutonsEnvoi())) {
        expect(bouton.onPressed, isNull);
      }

      retenue.complete(true);
      await tester.pumpAndSettle();
      for (final bouton in tester.widgetList<OutlinedButton>(boutonsEnvoi())) {
        expect(bouton.onPressed, isNotNull);
      }
      expect(envoyes, hasLength(1));
    });

    testWidgets('ordinateur (envoi non nécessaire) : boîte habituelle avec '
        'les chemins', (tester) async {
      await afficher(tester, envoi: fauxEnvoi(estNecessaire: false));
      await exporter(tester);

      expect(find.text(Textes.exportEnregistre), findsOneWidget);
      expect(find.text(Textes.exportPret), findsNothing);
      expect(find.text(Textes.ouvrirDossier), findsOneWidget);
      expect(boutonsEnvoi(), findsNothing);
    });
  });
}

// Ticket #22 : bouton « Parcourir… » du changement de dossier des chapitres
// (explorateur simulé, aucune vraie fenêtre) et liste des emplacements
// possibles sous Android.
import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/etat/etat_dossier_chapitres.dart';
import 'package:bibliotheque_perso/services/dossier_chapitres.dart'
    show NatureEmplacementChapitres;
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/widgets/section_dossier_chapitres.dart';
import 'package:bibliotheque_perso/widgets/selecteur_dossier.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';
import 'outils_sections_pliables.dart';

void main() {
  late FauxServiceBibliotheque bibliotheque;
  late FauxServiceDossierChapitres service;

  /// Réponse du faux explorateur et dossiers initiaux reçus.
  String? reponse;
  late List<String?> dossiersInitiaux;

  setUp(() {
    bibliotheque = FauxServiceBibliotheque();
    service = FauxServiceDossierChapitres();
    reponse = null;
    dossiersInitiaux = <String?>[];
  });

  Future<void> afficher(WidgetTester tester, {double largeur = 900}) async {
    tester.view.physicalSize = Size(largeur, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider<SelecteurDossier>.value(
        value: SelecteurDossier(({dossierInitial}) async {
          dossiersInitiaux.add(dossierInitial);
          return reponse;
        }),
        child: envelopper(
          const EcranParametres(),
          bibliotheque: bibliotheque,
          dossierChapitres: service,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await basculerSection(tester, Textes.sectionDossierChapitres);
  }

  Finder boutonChanger() => find.ancestor(
    of: find.text(Textes.changerDeDossier),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );

  Future<void> ouvrirDialogue(WidgetTester tester) async {
    await tester.ensureVisible(boutonChanger());
    await tester.tap(boutonChanger());
    await tester.pumpAndSettle();
  }

  Future<void> parcourir(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(DialogueChangementDossier),
        matching: find.text(Textes.parcourir),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('« Parcourir… »', () {
    testWidgets('le dossier choisi remplit le champ, puis le changement '
        'se fait comme une saisie', (tester) async {
      reponse = r'E:\Mangas';
      await afficher(tester);
      await ouvrirDialogue(tester);

      await parcourir(tester);

      // L'explorateur s'ouvre sur le dossier actuel (champ vide).
      expect(dossiersInitiaux, <String?>[r'C:\appli\telechargements']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        r'E:\Mangas',
      );
      expect(service.demandes, isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, Textes.changer));
      await tester.pumpAndSettle();

      expect(service.demandes.single, (dossier: r'E:\Mangas', deplacer: true));
      expect(find.text(Textes.dossierChange), findsOneWidget);
    });

    testWidgets('annulé : le champ garde sa saisie', (tester) async {
      await afficher(tester);
      await ouvrirDialogue(tester);
      await tester.enterText(find.byType(TextField), r'Z:\Saisi');
      await tester.pump();

      await parcourir(tester);

      // Le dossier saisi sert de point de départ à l'explorateur.
      expect(dossiersInitiaux, <String?>[r'Z:\Saisi']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        r'Z:\Saisi',
      );
    });

    testWidgets('dossier refusé (Android) : le message du service reste '
        'dans la boîte', (tester) async {
      const refus =
          "L'application n'a pas le droit d'écrire dans ce dossier. "
          'Choisissez un emplacement proposé.';
      service.erreurChangement = const ErreurService(refus);
      reponse = '/';
      await afficher(tester);
      await ouvrirDialogue(tester);

      await parcourir(tester);
      await tester.tap(find.widgetWithText(FilledButton, Textes.changer));
      await tester.pumpAndSettle();

      expect(find.text(refus), findsOneWidget);
      expect(find.text(Textes.dossierChange), findsNothing);
    });

    testWidgets('téléphone étroit : bouton sous le champ, sans '
        'débordement', (tester) async {
      await afficher(tester, largeur: 360);
      await ouvrirDialogue(tester);

      final champ = tester.getRect(find.byType(TextField));
      final bouton = tester.getRect(
        find.descendant(
          of: find.byType(DialogueChangementDossier),
          matching: find.text(Textes.parcourir),
        ),
      );
      expect(bouton.top, greaterThan(champ.bottom));
      expect(tester.takeException(), isNull);
    });
  });

  group('emplacements Android', () {
    const memoire = EmplacementDossierChapitres(
      chemin: '/data/user/0/app/files/telechargements',
      nature: NatureEmplacementChapitres.memoireApplication,
    );
    const appareil = EmplacementDossierChapitres(
      chemin: '/storage/emulated/0/Android/data/app/files/telechargements',
      nature: NatureEmplacementChapitres.stockageAppareil,
    );

    testWidgets('hors Android : pas de liste', (tester) async {
      service.emplacements = const <EmplacementDossierChapitres>[
        memoire,
        appareil,
      ];
      await afficher(tester);

      expect(find.text(Textes.emplacementsPossibles), findsNothing);
      expect(find.text(avertissementEmplacementsAndroid), findsNothing);
    });

    testWidgets('liste avec avertissement ; un appui prépare le changement '
        'vers cet emplacement', (tester) async {
      service
        ..estAndroid = true
        ..dossierActuel = memoire.chemin
        ..emplacements = const <EmplacementDossierChapitres>[memoire, appareil];
      await afficher(tester);

      expect(find.text(Textes.emplacementsPossibles), findsOneWidget);
      expect(find.text(avertissementEmplacementsAndroid), findsOneWidget);
      expect(find.text(memoire.libelle), findsOneWidget);
      expect(memoire.libelle, contains('par défaut'));
      expect(find.text(appareil.libelle), findsOneWidget);
      expect(find.text(appareil.chemin), findsOneWidget);
      // L'emplacement actuel est marqué et ne se choisit pas à nouveau.
      final ligneMemoire = tester.widget<ListTile>(
        find.byKey(ValueKey<String>('emplacement-${memoire.chemin}')),
      );
      expect(ligneMemoire.selected, isTrue);
      expect(ligneMemoire.onTap, isNull);

      await tester.ensureVisible(find.text(appareil.libelle));
      await tester.tap(find.text(appareil.libelle));
      await tester.pumpAndSettle();

      // Même boîte qu'un chemin saisi : champ prérempli, case « Déplacer ».
      expect(find.byType(DialogueChangementDossier), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        appareil.chemin,
      );
      expect(service.demandes, isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, Textes.changer));
      await tester.pumpAndSettle();

      expect(service.demandes.single, (
        dossier: appareil.chemin,
        deplacer: true,
      ));
      expect(find.text(Textes.dossierChange), findsOneWidget);
    });
  });
}

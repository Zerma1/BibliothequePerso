// Tests du bandeau « Nouveautés de la version X.Y.Z » de l'accueil : proposé
// une seule fois après une mise à jour, jamais après une installation neuve.
import 'package:bibliotheque_perso/ecrans/ecran_accueil.dart';
import 'package:bibliotheque_perso/ecrans/ecran_notes_de_version.dart';
import 'package:bibliotheque_perso/widgets/chargeur_notes_de_version.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';

/// Notes minimales : l'écran des notes s'ouvre sans lire l'asset.
const String _notes = '## 0.5.0 — 2026-12-02\n\n- Nouveautés proposées.\n';

void main() {
  Future<void> afficher(
    WidgetTester tester,
    FauxServiceNouveautes? service, {
    double largeur = 400,
  }) async {
    tester.view.physicalSize = Size(largeur, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider<ChargeurNotesDeVersion>.value(
        value: const ChargeurNotesDeVersion(_chargerNotes),
        child: envelopper(
          const EcranAccueil(),
          bibliotheque: FauxServiceBibliotheque(),
          nouveautes: service,
          versionInstallee: '0.5.0',
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  final titreBandeau = Textes.nouveautesDeLaVersion('0.5.0');

  testWidgets('proposé après une mise à jour (téléphone)', (tester) async {
    await afficher(tester, FauxServiceNouveautes(derniereVersionVue: '0.4.1'));

    expect(find.text(titreBandeau), findsOneWidget);
    expect(find.text(Textes.voirLesNouveautes), findsOneWidget);
    expect(find.text(Textes.fermer), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('proposé après une mise à jour (ordinateur)', (tester) async {
    await afficher(
      tester,
      FauxServiceNouveautes(derniereVersionVue: '0.4.1'),
      largeur: 1000,
    );

    expect(find.text(titreBandeau), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  testWidgets("jamais au premier lancement d'une installation neuve", (
    tester,
  ) async {
    final service = FauxServiceNouveautes();
    await afficher(tester, service);

    expect(find.text(titreBandeau), findsNothing);
    expect(find.text(Textes.voirLesNouveautes), findsNothing);
    // Version retenue pour proposer la prochaine mise à jour.
    expect(service.derniereVersionVue, '0.5.0');
  });

  testWidgets('aucun bandeau sans service', (tester) async {
    await afficher(tester, null);

    expect(find.text(Textes.voirLesNouveautes), findsNothing);
  });

  testWidgets("version marquée vue dès l'affichage, sans clic", (tester) async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.4.1');
    await afficher(tester, service);
    await tester.pump();

    expect(find.text(titreBandeau), findsOneWidget);
    expect(service.versionsEnregistrees, <String>['0.5.0']);

    // D'autres images construites : toujours un seul enregistrement.
    await tester.tap(find.text(Textes.ongletSources));
    await tester.pumpAndSettle();
    expect(service.versionsEnregistrees, <String>['0.5.0']);
  });

  testWidgets('« Voir les nouveautés » ouvre les notes et masque le bandeau', (
    tester,
  ) async {
    await afficher(tester, FauxServiceNouveautes(derniereVersionVue: '0.4.1'));

    await tester.tap(find.text(Textes.voirLesNouveautes));
    await tester.pumpAndSettle();

    expect(find.byType(EcranNotesDeVersion), findsOneWidget);
    expect(find.text(Textes.notesDeMiseAJour), findsOneWidget);

    // Retour à l'accueil : le bandeau ne revient pas.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(EcranNotesDeVersion), findsNothing);
    expect(find.text(titreBandeau), findsNothing);
  });

  testWidgets('« Fermer » masque le bandeau sans ouvrir les notes', (
    tester,
  ) async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.4.1');
    await afficher(tester, service);

    await tester.tap(find.text(Textes.fermer));
    await tester.pumpAndSettle();

    expect(find.text(titreBandeau), findsNothing);
    expect(find.byType(EcranNotesDeVersion), findsNothing);
    expect(service.versionsEnregistrees, <String>['0.5.0']);
  });

  testWidgets('pas reproposé au démarrage suivant', (tester) async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.4.1');
    await afficher(tester, service);
    expect(find.text(titreBandeau), findsOneWidget);

    // Nouveau démarrage : nouvel arbre, même service (même « base »).
    await tester.pumpWidget(const SizedBox.shrink());
    await afficher(tester, service);

    expect(find.text(titreBandeau), findsNothing);
    expect(service.verifications, 2);
  });
}

Future<String> _chargerNotes() async => _notes;

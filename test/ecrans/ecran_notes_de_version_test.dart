// Tests de EcranNotesDeVersion et de son entrée dans « À propos » des
// paramètres, avec un texte en mémoire (aucun asset lu).
import 'dart:async';

import 'package:bibliotheque_perso/ecrans/ecran_notes_de_version.dart';
import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/widgets/chargeur_notes_de_version.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';
import '../widgets/outils_sections_pliables.dart';

const String _notes = '''
## 0.3.3 (2026-11-27)

- **Nouveau logo**.

## 0.4.1 (2026-12-02)

- **Mes tickets** : signalez un bug.
''';

void main() {
  Future<void> afficherEcran(
    WidgetTester tester,
    Future<String> Function() charger,
  ) async {
    await tester.pumpWidget(
      Provider<ChargeurNotesDeVersion>.value(
        value: ChargeurNotesDeVersion(charger),
        child: const MaterialApp(home: EcranNotesDeVersion()),
      ),
    );
  }

  testWidgets('chargement, puis versions de la plus récente à la plus '
      'ancienne, gras compris', (tester) async {
    final texte = Completer<String>();
    await afficherEcran(tester, () => texte.future);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    texte.complete(_notes);
    await tester.pumpAndSettle();

    final recente = find.text(
      Textes.titreNoteDeVersion('0.4.1', DateTime(2026, 12, 2)),
    );
    final ancienne = find.text(
      Textes.titreNoteDeVersion('0.3.3', DateTime(2026, 11, 27)),
    );
    expect(recente, findsOneWidget);
    expect(ancienne, findsOneWidget);
    expect(
      tester.getTopLeft(recente).dy,
      lessThan(tester.getTopLeft(ancienne).dy),
    );
    // Texte riche : le gras est un TextSpan à part.
    final riche = tester.widget<SelectableText>(
      find.byWidgetPredicate(
        (w) =>
            w is SelectableText &&
            (w.textSpan?.toPlainText().startsWith('Mes tickets') ?? false),
      ),
    );
    final gras = riche.textSpan!.children!.first as TextSpan;
    expect(gras.text, 'Mes tickets');
    expect(gras.style?.fontWeight, FontWeight.bold);
  });

  testWidgets('lecture impossible : message et « Réessayer »', (tester) async {
    var appels = 0;
    await afficherEcran(tester, () async {
      appels++;
      if (appels == 1) throw StateError('asset absent');
      return _notes;
    });
    await tester.pumpAndSettle();

    expect(find.text(Textes.notesIndisponibles), findsOneWidget);
    await tester.tap(find.text(Textes.reessayer));
    await tester.pumpAndSettle();

    expect(find.text(Textes.notesIndisponibles), findsNothing);
    expect(find.textContaining('Version 0.4.1'), findsOneWidget);
  });

  testWidgets('fichier vide : message « aucune note »', (tester) async {
    await afficherEcran(tester, () async => '');
    await tester.pumpAndSettle();

    expect(find.text(Textes.aucuneNoteDeMiseAJour), findsOneWidget);
  });

  testWidgets('« Notes de mise à jour » dans « À propos » ouvre l\'écran', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider<ChargeurNotesDeVersion>.value(
        value: ChargeurNotesDeVersion(() async => _notes),
        child: envelopper(
          const EcranParametres(),
          bibliotheque: FauxServiceBibliotheque(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await basculerSection(tester, Textes.sectionAPropos);

    final entree = find.text(Textes.notesDeMiseAJour);
    await tester.ensureVisible(entree);
    await tester.pumpAndSettle();
    await tester.tap(entree);
    await tester.pumpAndSettle();

    expect(find.byType(EcranNotesDeVersion), findsOneWidget);
    expect(find.textContaining('Version 0.4.1'), findsOneWidget);
  });
}

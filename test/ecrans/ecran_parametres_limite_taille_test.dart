// Version 0.6.2 : limite de taille du dossier des chapitres (Paramètres,
// section Téléchargements) et aide de la section des recherches. Faux
// services : aucune base, aucun disque, aucun réseau.
import 'dart:async';

import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/etat/etat_parametres.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../etat/outils_tests_etat.dart';
import '../widgets/outils_sections_pliables.dart';

/// Octets dans un gigaoctet.
const int _go = 1024 * 1024 * 1024;

void main() {
  late FauxServiceBibliotheque bibliotheque;
  late FauxServiceTelechargement telechargement;
  late FauxServiceParametres parametres;

  setUp(() {
    bibliotheque = FauxServiceBibliotheque();
    telechargement = FauxServiceTelechargement(bibliotheque);
    parametres = FauxServiceParametres();
  });

  Future<void> afficher(WidgetTester tester, {bool deplier = true}) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      envelopper(
        const EcranParametres(),
        bibliotheque: bibliotheque,
        telechargement: telechargement,
        parametres: parametres,
      ),
    );
    await tester.pump();
    await tester.pump();
    if (deplier) await basculerSection(tester, Textes.sectionTelechargements);
  }

  Finder interrupteur() =>
      find.widgetWithText(SwitchListTile, Textes.limiterTailleChapitres);

  Finder champ() => find.byKey(const ValueKey<String>('champ.tailleMaximale'));

  group('conversion de la saisie', () {
    test('Go et Mo, virgule décimale, bornes', () {
      expect(EtatParametres.convertirEnMo('5', enGo: true), 5120);
      expect(EtatParametres.convertirEnMo('1,5', enGo: true), 1536);
      expect(EtatParametres.convertirEnMo(' 350 ', enGo: false), 350);
      // 100 Mo – 10 To.
      expect(EtatParametres.convertirEnMo('99', enGo: false), isNull);
      expect(EtatParametres.convertirEnMo('100', enGo: false), 100);
      expect(EtatParametres.convertirEnMo('10240', enGo: true), 10485760);
      expect(EtatParametres.convertirEnMo('10241', enGo: true), isNull);
      expect(EtatParametres.convertirEnMo('beaucoup', enGo: true), isNull);
    });
  });

  testWidgets('aide des recherches : seuls Favoris et Suivis', (tester) async {
    await afficher(tester, deplier: false);
    await basculerSection(tester, Textes.sectionMisesAJour);

    expect(find.text(Textes.explicationTitresRecherches), findsOneWidget);
  });

  testWidgets('sans limite : interrupteur éteint et place occupée mesurée', (
    tester,
  ) async {
    telechargement.occupationDossier = const OccupationDossierChapitres(
      octetsOccupes: 3 * _go,
      nombreArchives: 120,
    );
    await afficher(tester);

    expect(tester.widget<SwitchListTile>(interrupteur()).value, isFalse);
    expect(find.text(Textes.explicationLimiteTaille), findsOneWidget);
    expect(champ(), findsNothing);
    expect(telechargement.nombreMesuresOccupation, 1);
    expect(find.text(Textes.occupationSansLimite('3 Go', 120)), findsOneWidget);
  });

  testWidgets('activer : rien n\'est enregistré avant « Appliquer », puis '
      'limite en Go et règles réappliquées', (tester) async {
    await afficher(tester);
    final reglesAvant = telechargement.nombreAppelsReglesATous;

    await tester.tap(interrupteur());
    await tester.pumpAndSettle();
    expect(champ(), findsOneWidget);
    expect(parametres.tailleMaximaleChapitresMo, isNull);

    await tester.enterText(champ(), '1,5');
    await tester.tap(find.text(Textes.appliquerLimite));
    await tester.pumpAndSettle();

    expect(parametres.tailleMaximaleChapitresMo, 1536);
    expect(telechargement.nombreAppelsReglesATous, reglesAvant + 1);
    expect(find.text(Textes.limiteTailleEnregistree(1536)), findsOneWidget);
    // Place remesurée après le changement.
    expect(telechargement.nombreMesuresOccupation, 2);
  });

  testWidgets('saisie hors bornes : message, rien d\'enregistré', (
    tester,
  ) async {
    await afficher(tester);
    await tester.tap(interrupteur());
    await tester.pumpAndSettle();

    await tester.tap(find.text(Textes.uniteMo));
    await tester.pump();
    await tester.enterText(champ(), '50');
    await tester.tap(find.text(Textes.appliquerLimite));
    await tester.pumpAndSettle();

    expect(find.text(Textes.tailleMaximaleInvalide), findsOneWidget);
    expect(parametres.tailleMaximaleChapitresMo, isNull);
  });

  testWidgets('limite enregistrée : « 3,2 Go sur 5 Go », jauge, puis '
      'désactivation', (tester) async {
    parametres.tailleMaximaleChapitresMo = 5120;
    telechargement.occupationDossier = OccupationDossierChapitres(
      octetsOccupes: (3.2 * _go).round(),
      nombreArchives: 80,
      octetsMaximum: 5 * _go,
      estLimiteAppliquee: true,
    );
    await afficher(tester);

    expect(tester.widget<SwitchListTile>(interrupteur()).value, isTrue);
    expect(tester.widget<TextField>(champ()).controller!.text, '5');
    expect(find.text(Textes.occupationSurLimite('3,2 Go', '5 Go')), findsOne);
    final jauge = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(jauge.value, closeTo(0.64, 0.001));

    await tester.tap(interrupteur());
    await tester.pumpAndSettle();

    expect(parametres.tailleMaximaleChapitresMo, isNull);
    expect(find.text(Textes.limiteTailleEnregistree(null)), findsOneWidget);
    expect(champ(), findsNothing);
  });

  testWidgets('limite dépassée : jauge pleine et avertissement', (
    tester,
  ) async {
    parametres.tailleMaximaleChapitresMo = 1024;
    telechargement.occupationDossier = const OccupationDossierChapitres(
      octetsOccupes: 2 * _go,
      nombreArchives: 50,
      octetsMaximum: _go,
      estLimiteAppliquee: true,
    );
    await afficher(tester);

    expect(find.text(Textes.limiteDepassee), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      1,
    );
  });

  testWidgets('archive complète : la limite est indiquée inactive', (
    tester,
  ) async {
    parametres
      ..archiveComplete = true
      ..tailleMaximaleChapitresMo = 5120;
    await afficher(tester);

    expect(find.text(Textes.limiteInactiveArchiveComplete), findsOneWidget);
  });

  testWidgets('mesure longue : indicateur pendant le calcul', (tester) async {
    final retenue = Completer<void>();
    telechargement.retenueOccupation = retenue;
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      envelopper(
        const EcranParametres(),
        bibliotheque: bibliotheque,
        telechargement: telechargement,
        parametres: parametres,
      ),
    );
    await tester.pump();
    await tester.pump();
    // Dépliage sans pumpAndSettle : l'indicateur tourne tant que la
    // mesure n'est pas finie.
    final entete = find.text(Textes.sectionTelechargements);
    await tester.ensureVisible(entete);
    await tester.tap(entete);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text(Textes.calculOccupation), findsOneWidget);

    retenue.complete();
    await tester.pumpAndSettle();

    expect(find.text(Textes.calculOccupation), findsNothing);
    expect(find.text(Textes.occupationSansLimite('0 Mo', 0)), findsOneWidget);
  });
}

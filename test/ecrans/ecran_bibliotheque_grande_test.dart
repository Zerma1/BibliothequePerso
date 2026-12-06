// Ticket #21 : bibliothèque de 800 titres sur un téléphone. Faux services :
// aucune base, aucun réseau.
import 'package:bibliotheque_perso/ecrans/ecran_bibliotheque.dart';
import 'package:bibliotheque_perso/widgets/carte_titre.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../etat/outils_tests_etat.dart';

/// Nombre de titres de la bibliothèque de test (le client en a plus de 700).
const int _nombreTitres = 800;

void main() {
  late FauxServiceBibliotheque service;

  setUp(() {
    service = FauxServiceBibliotheque()..octetsCouverture = pngMinimal;
    for (var i = 1; i <= _nombreTitres; i++) {
      service.ajouterTitreDeTest(
        'Titre $i',
        urlCouverture: 'https://exemple.test/couverture-$i.jpg',
      );
    }
  });

  /// Écran d'un téléphone : 400 × 800 points, 2,5 pixels par point.
  Future<void> afficher(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      envelopper(const EcranBibliotheque(), bibliotheque: service),
    );
    await tester.pump();
  }

  int cartesConstruites() =>
      find.byType(CarteTitre, skipOffstage: false).evaluate().length;

  testWidgets('800 titres : seules les cartes proches de l\'écran sont '
      'construites et demandent leur couverture', (tester) async {
    final chrono = Stopwatch()..start();
    await afficher(tester);
    chrono.stop();

    final construites = cartesConstruites();
    // Deux colonnes, quelques rangées visibles plus la marge de
    // pré-construction de la grille : bien moins que les 800 titres.
    expect(construites, greaterThan(0));
    expect(construites, lessThan(40));
    expect(service.couverturesChargees.toSet().length, construites);
    // Mesure indicative (ticket #21), lue dans la sortie du test.
    // ignore: avoid_print
    print(
      'Bibliothèque de $_nombreTitres titres : $construites cartes '
      'construites, premier affichage en ${chrono.elapsedMilliseconds} ms',
    );
  });

  testWidgets('les miniatures sont décodées à la taille affichée', (
    tester,
  ) async {
    await afficher(tester);
    await tester.pump();

    final images = tester.widgetList<Image>(find.byType(Image));
    expect(images, isNotEmpty);
    for (final image in images) {
      final fournisseur = image.image;
      expect(fournisseur, isA<ResizeImage>());
      // Carte de moins de 200 points de large, à 2,5 pixels par point.
      expect((fournisseur as ResizeImage).width, lessThanOrEqualTo(500));
    }
  });

  testWidgets('un lancer rapide dans la grille ne demande pas la couverture '
      'de chaque carte survolée', (tester) async {
    await afficher(tester);
    final demandesAvant = service.couverturesChargees.length;
    final hauteurCarte = tester.getSize(find.byType(CarteTitre).first).height;
    final colonnes = (400 / tester.getSize(find.byType(CarteTitre).first).width)
        .floor();

    await tester.fling(find.byType(GridView), const Offset(0, -300), 20000);
    // Laisse le défilement aller jusqu'au bout, image par image.
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    final position = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(GridView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    final cartesSurvolees = (position.pixels / hauteurCarte * colonnes).round();
    final demandes = service.couverturesChargees.length - demandesAvant;
    // ignore: avoid_print
    print(
      'Lancer : ${position.pixels.round()} points parcourus (environ '
      '$cartesSurvolees cartes survolées), $demandes couvertures demandées',
    );
    // La grille a bien parcouru des dizaines de rangées.
    expect(cartesSurvolees, greaterThan(40));
    // Seules les cartes où le défilement a ralenti demandent leur
    // couverture (avant le correctif : une par carte survolée).
    expect(demandes, lessThan(cartesSurvolees ~/ 2));
  });
}

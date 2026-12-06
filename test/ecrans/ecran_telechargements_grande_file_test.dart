// Ticket #21 : onglet Téléchargements avec des milliers de chapitres dans la
// file. Faux services : aucune base, aucun réseau.
import 'dart:async';

import 'package:bibliotheque_perso/ecrans/ecran_telechargements.dart';
import 'package:bibliotheque_perso/etat/etat_telechargements.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';

/// Nombre de chapitres terminés dans la file.
const int _nombreLignes = 3000;

/// Chapitres et titres lus dans des tables ; au-delà de [lecturesLibres]
/// lectures de chapitres, chaque lecture attend [retenueDetails].
class _BibliothequeLente extends FauxServiceBibliotheque {
  final Map<int, Chapitre> chapitresParId = <int, Chapitre>{};
  final Map<int, Titre> titresParId = <int, Titre>{};
  int lecturesChapitres = 0;
  int lecturesLibres = 1 << 30;

  /// Créé dans le corps du test (zone au temps simulé), sinon sa fin ne
  /// serait pas vue par `tester.pump`.
  Completer<void> retenueDetails = Completer<void>();

  @override
  Future<Chapitre?> chargerChapitre(int idChapitre) async {
    lecturesChapitres++;
    if (lecturesChapitres > lecturesLibres) await retenueDetails.future;
    return chapitresParId[idChapitre];
  }

  @override
  Future<Titre?> chargerTitre(int idTitre) async => titresParId[idTitre];
}

void main() {
  late _BibliothequeLente bibliotheque;
  late FauxServiceTelechargement service;

  setUp(() {
    bibliotheque = _BibliothequeLente();
    service = FauxServiceTelechargement(bibliotheque);
    for (var i = 1; i <= _nombreLignes; i++) {
      bibliotheque.titresParId[i] = Titre(
        id: i,
        urlTitre: 'https://exemple.test/t$i',
        nom: 'Titre $i',
      );
      bibliotheque.chapitresParId[i] = Chapitre(
        id: i,
        idTitre: i,
        urlChapitre: 'https://exemple.test/c$i',
        nom: 'Chapitre $i',
        numero: 1,
      );
      service.file.add(
        Telechargement(
          id: i,
          idChapitre: i,
          statut: StatutTelechargement.termine,
          nombrePagesFaites: 3,
          nombrePagesTotal: 3,
        ),
      );
    }
  });

  Future<EtatTelechargements> afficher(
    WidgetTester tester, {
    int tailleLotDetails = 100,
  }) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final etat = EtatTelechargements(
      service,
      bibliotheque,
      controlerEcheances: false,
      tailleLotDetails: tailleLotDetails,
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<EtatTelechargements>.value(
        value: etat,
        child: const MaterialApp(home: EcranTelechargements()),
      ),
    );
    unawaited(etat.charger());
    await tester.pump();
    await tester.pump();
    return etat;
  }

  testWidgets('3 000 chapitres : seules les lignes visibles sont '
      'construites', (tester) async {
    final etat = await afficher(tester);
    addTearDown(etat.dispose);

    expect(find.text('Titre 1'), findsOneWidget);
    final lignes = find.byType(ListTile, skipOffstage: false).evaluate().length;
    expect(lignes, greaterThan(0));
    expect(lignes, lessThan(40));
    // ignore: avoid_print
    print('File de $_nombreLignes chapitres : $lignes lignes construites');
  });

  testWidgets('les noms pas encore lus s\'affichent « Chargement… », puis '
      'arrivent sans action du client', (tester) async {
    bibliotheque
      ..lecturesLibres = 5
      ..retenueDetails = Completer<void>();
    final etat = await afficher(tester, tailleLotDetails: 5);
    addTearDown(etat.dispose);

    // Premier lot lu : lignes complètes ; la suivante attend son nom, et
    // n'est pas présentée comme introuvable.
    expect(find.text('Titre 5'), findsOneWidget);
    expect(find.text('Titre 6'), findsNothing);
    expect(find.text(Textes.titreEnLecture), findsWidgets);
    expect(find.text(Textes.chapitreEnLecture(6)), findsOneWidget);
    expect(find.text(Textes.chapitreIntrouvable(6)), findsNothing);

    bibliotheque.retenueDetails.complete();
    await tester.pump();
    await tester.pump();

    expect(find.text('Titre 6'), findsOneWidget);
    expect(find.text('Chapitre 6'), findsOneWidget);
  });
}

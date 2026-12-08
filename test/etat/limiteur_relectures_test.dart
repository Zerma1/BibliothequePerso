// Tests de LimiteurRelectures (ticket #21) : temps simulé par testWidgets.
import 'package:bibliotheque_perso/etat/limiteur_relectures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('pendant un téléchargement : une relecture tout de suite, puis '
      'une seule par intervalle tant que les demandes arrivent', (
    tester,
  ) async {
    var relectures = 0;
    var actif = true;
    final limiteur = LimiteurRelectures(
      relire: () => relectures++,
      estActif: () => actif,
      intervalle: const Duration(seconds: 1),
    );
    addTearDown(limiteur.annuler);

    for (var i = 0; i < 10; i++) {
      limiteur.demander();
    }
    expect(relectures, 1);
    expect(limiteur.aUneDemandeEnAttente, isTrue);

    await tester.pump(const Duration(milliseconds: 999));
    expect(relectures, 1);
    await tester.pump(const Duration(milliseconds: 1));
    expect(relectures, 2);

    // Nouvelle fenêtre (téléchargement toujours en cours) sans demande :
    // rien de plus à sa fin.
    await tester.pump(const Duration(seconds: 1));
    expect(relectures, 2);

    // Fin du téléchargement : chaque demande relit de nouveau tout de suite.
    actif = false;
    limiteur.demander();
    limiteur.demander();
    expect(relectures, 4);
  });

  testWidgets('annuler oublie la demande en attente', (tester) async {
    var relectures = 0;
    final limiteur = LimiteurRelectures(
      relire: () => relectures++,
      estActif: () => true,
      intervalle: const Duration(seconds: 1),
    );
    limiteur
      ..demander()
      ..demander()
      ..annuler();
    await tester.pump(const Duration(seconds: 2));
    expect(relectures, 1);
  });

  test('intervalle nul : aucune limite', () {
    var relectures = 0;
    final limiteur = LimiteurRelectures(
      relire: () => relectures++,
      estActif: () => true,
      intervalle: Duration.zero,
    );
    limiteur
      ..demander()
      ..demander()
      ..demander();
    expect(relectures, 3);
  });
}

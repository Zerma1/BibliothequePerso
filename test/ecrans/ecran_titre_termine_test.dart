// Ticket #20 : ranger un titre dans « Terminés » annonce la suppression de
// ses chapitres téléchargés, avec le délai réglé (sauf archive complète).
import 'package:bibliotheque_perso/ecrans/ecran_titre.dart';
import 'package:bibliotheque_perso/etat/etat_titre.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/constantes.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';

void main() {
  late FauxServiceBibliotheque service;
  late FauxServiceTelechargement telechargement;
  late FauxServiceParametres parametres;

  setUp(() {
    service = FauxServiceBibliotheque();
    telechargement = FauxServiceTelechargement(service);
    parametres = FauxServiceParametres();
    service.ajouterTitreDeTest(
      'Shinigami',
      chapitres: const <Chapitre>[
        Chapitre(id: 1, urlChapitre: 'u1', nom: 'Un', numero: 1),
      ],
    );
    telechargement.ajouterChapitreTelecharge(1);
  });

  Future<void> rangerDansTermines(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      envelopper(
        ChangeNotifierProvider<EtatTitre>(
          create: (_) => EtatTitre(
            service,
            1,
            serviceTelechargement: telechargement,
            serviceParametres: parametres,
          )..charger(),
          child: const EcranTitre(),
        ),
        bibliotheque: service,
        telechargement: telechargement,
        parametres: parametres,
      ),
    );
    await tester.pumpAndSettle();
    final puce = find.widgetWithText(FilterChip, nomListeTermines);
    await tester.ensureVisible(puce);
    await tester.tap(puce);
    await tester.pumpAndSettle();
  }

  testWidgets('message avec le délai de conservation réglé', (tester) async {
    parametres.delaiSuppression = const Duration(days: 2);

    await rangerDansTermines(tester);

    expect(
      find.text(Textes.titreTermineSuppression(const Duration(days: 2))),
      findsOneWidget,
    );
    expect(
      Textes.titreTermineSuppression(const Duration(days: 2)),
      'Titre terminé : ses chapitres téléchargés seront supprimés dans '
      '2 jours (sauf ceux marqués « Garder »).',
    );
  });

  testWidgets('archive complète : aucun message', (tester) async {
    parametres.archiveComplete = true;

    await rangerDansTermines(tester);

    expect(find.byType(SnackBar), findsNothing);
    expect(service.listesParTitre[1], contains(idListeTermines));
  });
}

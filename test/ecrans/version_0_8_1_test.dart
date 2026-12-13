// Tests de l'interface 0.8.1 : réglage « Télécharger automatiquement en
// arrière-plan » (Android seulement) dans Paramètres → Téléchargements, qui
// remplace la boîte de proposition des notifications de la 0.8.0. Faux
// services, aucun réseau.
import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/etat/etat_parametres.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../etat/outils_tests_etat.dart';
import '../widgets/outils_sections_pliables.dart';

void main() {
  late FauxServiceBibliotheque bibliotheque;
  late FauxServiceParametres parametres;
  late FauxServiceTelechargement telechargement;

  setUp(() {
    bibliotheque = FauxServiceBibliotheque();
    parametres = FauxServiceParametres();
    telechargement = FauxServiceTelechargement(bibliotheque);
  });

  /// Change la plateforme simulée pour la durée du test (E33).
  void simulerPlateforme(TargetPlatform plateforme) {
    debugDefaultTargetPlatformOverride = plateforme;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
  }

  // ------------------------------------------------------------------ État

  group('EtatParametres (téléchargement en arrière-plan)', () {
    test('vrai par défaut (décision du client), lu au chargement', () async {
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      expect(etat.telechargementArrierePlan, isTrue);
      await etat.charger();
      expect(etat.telechargementArrierePlan, isTrue);

      parametres.telechargementArrierePlan = false;
      await etat.charger();
      expect(etat.telechargementArrierePlan, isFalse);
    });

    test('activation : permission demandée puis réglage enregistré', () async {
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = true;
      int? demandesAvantEnregistrement;
      parametres.avantEnregistrementArrierePlan = () =>
          demandesAvantEnregistrement = telechargement.nombreDemandesPermission;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);

      final resultat = await etat.modifierTelechargementArrierePlan(true);
      expect(resultat.estReussi, isTrue);
      expect(resultat.donnee, isTrue);
      expect(demandesAvantEnregistrement, 1);
      expect(parametres.enregistrementsArrierePlan, <bool>[true]);
      expect(etat.telechargementArrierePlan, isTrue);
      expect(etat.notificationsPermises, isTrue);
      expect(etat.estEnEnregistrementArrierePlan, isFalse);
      // Appliqué tout de suite à la file en cours.
      expect(telechargement.nombreApplicationsArrierePlan, 1);
    });

    test('activation avec permission refusée : réglage enregistré vrai '
        'quand même', () async {
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = false;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);

      final resultat = await etat.modifierTelechargementArrierePlan(true);
      expect(resultat.estReussi, isTrue);
      expect(telechargement.nombreDemandesPermission, 1);
      expect(parametres.telechargementArrierePlan, isTrue);
      expect(etat.telechargementArrierePlan, isTrue);
      expect(etat.notificationsPermises, isFalse);
    });

    test('désactivation : enregistrée sans demande de permission', () async {
      parametres.telechargementArrierePlan = true;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      await etat.charger();

      final resultat = await etat.modifierTelechargementArrierePlan(false);
      expect(resultat.estReussi, isTrue);
      expect(telechargement.nombreDemandesPermission, 0);
      expect(parametres.enregistrementsArrierePlan, <bool>[false]);
      expect(etat.telechargementArrierePlan, isFalse);
      expect(telechargement.nombreApplicationsArrierePlan, 1);
    });
  });

  // ------------------------------------------------------------ Paramètres

  group('Paramètres → Téléchargements : arrière-plan (0.8.1)', () {
    Future<void> afficherParametres(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        envelopper(
          const EcranParametres(),
          bibliotheque: bibliotheque,
          parametres: parametres,
          telechargement: telechargement,
        ),
      );
      await tester.pump();
      await tester.pump();
      await deplierParametres(tester);
    }

    final interrupteur = find.byKey(
      const ValueKey<String>('interrupteur.arrierePlan'),
    );

    bool valeurInterrupteur(WidgetTester tester) =>
        tester.widget<SwitchListTile>(interrupteur).value;

    Future<void> basculer(WidgetTester tester) async {
      await tester.ensureVisible(interrupteur);
      await tester.pumpAndSettle();
      await tester.tap(interrupteur);
      await tester.pumpAndSettle();
    }

    for (final plateforme in <TargetPlatform>[
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      testWidgets('sous ${plateforme.name} : pas d\'interrupteur', (
        tester,
      ) async {
        simulerPlateforme(plateforme);
        await afficherParametres(tester);
        expect(interrupteur, findsNothing);
        expect(find.text(Textes.telechargementArrierePlan), findsNothing);
      });
    }

    testWidgets('sous Android : interrupteur visible, allumé par défaut, '
        'avec son explication', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      await afficherParametres(tester);
      expect(interrupteur, findsOneWidget);
      expect(find.text(Textes.telechargementArrierePlan), findsOneWidget);
      expect(
        find.text(Textes.explicationTelechargementArrierePlan),
        findsOneWidget,
      );
      expect(valeurInterrupteur(tester), isTrue);
    });

    testWidgets('sous Android : activation → permission demandée puis '
        'réglage enregistré', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      parametres.telechargementArrierePlan = false;
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = true;
      int? demandesAvantEnregistrement;
      parametres.avantEnregistrementArrierePlan = () =>
          demandesAvantEnregistrement = telechargement.nombreDemandesPermission;
      await afficherParametres(tester);

      await basculer(tester);
      expect(demandesAvantEnregistrement, 1);
      expect(parametres.enregistrementsArrierePlan, <bool>[true]);
      expect(valeurInterrupteur(tester), isTrue);
      expect(
        find.text(Textes.telechargementArrierePlanModifie(true)),
        findsOneWidget,
      );
      expect(find.text(Textes.arrierePlanSansNotification), findsNothing);
    });

    testWidgets('sous Android : permission refusée → réglage vrai et message '
        'vers les réglages Android', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      parametres.telechargementArrierePlan = false;
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = false;
      await afficherParametres(tester);

      await basculer(tester);
      expect(telechargement.nombreDemandesPermission, 1);
      expect(parametres.telechargementArrierePlan, isTrue);
      expect(valeurInterrupteur(tester), isTrue);
      expect(find.text(Textes.arrierePlanSansNotification), findsOneWidget);
    });

    testWidgets('sous Android : désactivation enregistrée sans autre '
        'question', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      parametres.telechargementArrierePlan = true;
      await afficherParametres(tester);
      expect(valeurInterrupteur(tester), isTrue);

      await basculer(tester);
      expect(telechargement.nombreDemandesPermission, 0);
      expect(find.byType(AlertDialog), findsNothing);
      expect(parametres.enregistrementsArrierePlan, <bool>[false]);
      expect(valeurInterrupteur(tester), isFalse);
      expect(
        find.text(Textes.telechargementArrierePlanModifie(false)),
        findsOneWidget,
      );
    });
  });
}

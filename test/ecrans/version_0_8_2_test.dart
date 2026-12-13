// Tests de l'interface 0.8.2 : case « Téléchargés » visible sur téléphone
// (la ligne des catégories passe à la ligne au lieu de défiler) et demande
// de la permission des notifications au premier démarrage sous Android.
// Faux services, aucun réseau.
import 'package:bibliotheque_perso/ecrans/ecran_accueil.dart';
import 'package:bibliotheque_perso/ecrans/ecran_bibliotheque.dart';
import 'package:bibliotheque_perso/etat/etat_parametres.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../etat/outils_tests_etat.dart';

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

  // ------------------------------------------------- Case « Téléchargés »

  group('Bibliothèque : case « Téléchargés » visible (0.8.2)', () {
    final caseTelecharges = find.byKey(
      const ValueKey<String>('case.telecharges'),
    );

    Future<void> afficherBibliotheque(WidgetTester tester, Size taille) async {
      tester.view.physicalSize = taille;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      bibliotheque.ajouterTitreDeTest('Shinigami');
      await tester.pumpWidget(
        envelopper(
          const EcranBibliotheque(),
          bibliotheque: bibliotheque,
          parametres: parametres,
          telechargement: telechargement,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('téléphone (412 × 915) : la case est entièrement dans '
        "l'écran", (tester) async {
      const taille = Size(412, 915);
      await afficherBibliotheque(tester, taille);
      expect(caseTelecharges, findsOneWidget);
      expect(find.text(Textes.boutonContenu), findsOneWidget);
      final rectangle = tester.getRect(caseTelecharges);
      final ecran = Offset.zero & taille;
      expect(rectangle.left, greaterThanOrEqualTo(ecran.left));
      expect(rectangle.top, greaterThanOrEqualTo(ecran.top));
      expect(rectangle.right, lessThanOrEqualTo(ecran.right));
      expect(rectangle.bottom, lessThanOrEqualTo(ecran.bottom));

      // Toujours utilisable : un appui coche la case.
      await tester.tap(caseTelecharges);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Checkbox>(
              find.descendant(
                of: caseTelecharges,
                matching: find.byType(Checkbox),
              ),
            )
            .value,
        isTrue,
      );
    });

    testWidgets('grand écran (1280 px) : la case est sur la même ligne que '
        '« Toutes les catégories »', (tester) async {
      await afficherBibliotheque(tester, const Size(1280, 900));
      final centreCase = tester.getCenter(caseTelecharges);
      final centreCategories = tester.getCenter(
        find.text(Textes.toutesLesCategories),
      );
      expect((centreCase.dy - centreCategories.dy).abs(), lessThan(4));
      expect(centreCase.dx, greaterThan(centreCategories.dx));
    });
  });

  // ------------------------------------- Notifications au premier démarrage

  group('EtatParametres : demande des notifications au premier démarrage', () {
    Future<EtatParametres> etatCharge() async {
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      await etat.charger();
      return etat;
    }

    test('demande faite puis retenue ; pas de seconde demande', () async {
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = true;
      final etat = await etatCharge();

      expect(await etat.demanderNotificationsAuPremierDemarrage(), isTrue);
      expect(telechargement.nombreDemandesPermission, 1);
      expect(parametres.notificationsProposees, isTrue);
      expect(etat.notificationsPermises, isTrue);

      // Même instance : une seule tentative.
      expect(await etat.demanderNotificationsAuPremierDemarrage(), isFalse);
      // Second démarrage (nouvel état), permission retirée entre-temps :
      // la mémoire empêche toute nouvelle demande automatique.
      telechargement.notificationsAutorisees = false;
      final second = await etatCharge();
      expect(await second.demanderNotificationsAuPremierDemarrage(), isFalse);
      expect(telechargement.nombreDemandesPermission, 1);
    });

    test('refus : mémoire enregistrée quand même, sans erreur', () async {
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = false;
      final etat = await etatCharge();

      expect(await etat.demanderNotificationsAuPremierDemarrage(), isTrue);
      expect(telechargement.nombreDemandesPermission, 1);
      expect(parametres.notificationsProposees, isTrue);
      expect(etat.notificationsPermises, isFalse);
      expect(etat.erreur, isNull);
    });

    test('réglage arrière-plan faux : aucune demande', () async {
      parametres.telechargementArrierePlan = false;
      telechargement.notificationsAutorisees = false;
      final etat = await etatCharge();

      expect(await etat.demanderNotificationsAuPremierDemarrage(), isFalse);
      expect(telechargement.nombreDemandesPermission, 0);
      expect(parametres.notificationsProposees, isFalse);
    });

    test('permission déjà accordée : aucune demande', () async {
      telechargement.notificationsAutorisees = true;
      final etat = await etatCharge();

      expect(await etat.demanderNotificationsAuPremierDemarrage(), isFalse);
      expect(telechargement.nombreDemandesPermission, 0);
    });

    test('déjà proposée (boîte de la 0.8.0) : aucune demande', () async {
      parametres.notificationsProposees = true;
      telechargement.notificationsAutorisees = false;
      final etat = await etatCharge();

      expect(await etat.demanderNotificationsAuPremierDemarrage(), isFalse);
      expect(telechargement.nombreDemandesPermission, 0);
    });

    test('réglages pas encore lus : rien, et la tentative reste '
        'possible', () async {
      telechargement.notificationsAutorisees = false;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);

      expect(await etat.demanderNotificationsAuPremierDemarrage(), isFalse);
      await etat.charger();
      expect(await etat.demanderNotificationsAuPremierDemarrage(), isTrue);
      expect(telechargement.nombreDemandesPermission, 1);
    });
  });

  group('Accueil : demande des notifications au démarrage', () {
    Future<void> demarrer(
      WidgetTester tester, {
      bool auPremierPlan = true,
    }) async {
      // Le banc de test ne fixe pas l'état du cycle de vie (`null`) : on le
      // place au premier plan, comme Android au lancement.
      if (auPremierPlan &&
          tester.binding.lifecycleState != AppLifecycleState.resumed) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        // Clé neuve : chaque démarrage recrée les fournisseurs et l'accueil.
        KeyedSubtree(
          key: UniqueKey(),
          child: envelopper(
            const EcranAccueil(),
            bibliotheque: bibliotheque,
            parametres: parametres,
            telechargement: telechargement,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Android : demandée au premier démarrage seulement, même '
        'refusée, sans boîte ni message', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = false;

      await demarrer(tester);
      expect(telechargement.nombreDemandesPermission, 1);
      expect(parametres.notificationsProposees, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      await demarrer(tester);
      expect(telechargement.nombreDemandesPermission, 1);
    });

    testWidgets('Android, application en arrière-plan au chargement : '
        'demande reportée au retour au premier plan', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = true;
      void changerCycle(List<AppLifecycleState> etats) {
        for (final etat in etats) {
          tester.binding.handleAppLifecycleStateChanged(etat);
        }
      }

      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      changerCycle(<AppLifecycleState>[
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);

      await demarrer(tester, auPremierPlan: false);
      expect(telechargement.nombreDemandesPermission, 0);
      expect(parametres.notificationsProposees, isFalse);

      changerCycle(<AppLifecycleState>[
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pumpAndSettle();
      expect(telechargement.nombreDemandesPermission, 1);
      expect(parametres.notificationsProposees, isTrue);

      // Un autre retour au premier plan ne redemande pas.
      changerCycle(<AppLifecycleState>[
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pumpAndSettle();
      expect(telechargement.nombreDemandesPermission, 1);
    });

    testWidgets('Android, réglage arrière-plan faux : aucune demande', (
      tester,
    ) async {
      simulerPlateforme(TargetPlatform.android);
      parametres.telechargementArrierePlan = false;
      telechargement.notificationsAutorisees = false;
      await demarrer(tester);
      expect(telechargement.nombreDemandesPermission, 0);
    });

    testWidgets('Android, permission déjà accordée : aucune demande', (
      tester,
    ) async {
      simulerPlateforme(TargetPlatform.android);
      telechargement.notificationsAutorisees = true;
      await demarrer(tester);
      expect(telechargement.nombreDemandesPermission, 0);
    });

    for (final plateforme in <TargetPlatform>[
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      testWidgets('${plateforme.name} : aucune demande', (tester) async {
        simulerPlateforme(plateforme);
        telechargement.notificationsAutorisees = false;
        await demarrer(tester);
        expect(telechargement.nombreDemandesPermission, 0);
        expect(parametres.notificationsProposees, isFalse);
      });
    }
  });
}

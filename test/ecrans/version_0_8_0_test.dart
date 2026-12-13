// Tests de l'interface 0.8.0 : connexion limitée sous Android, Windows et
// Linux, notification de progression (Android) et filtre « Téléchargés » de
// la bibliothèque. Faux services, aucun réseau.
import 'dart:async';

import 'package:bibliotheque_perso/ecrans/ecran_accueil.dart';
import 'package:bibliotheque_perso/ecrans/ecran_bibliotheque.dart';
import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/ecrans/ecran_titre.dart';
import 'package:bibliotheque_perso/etat/constantes_etat.dart';
import 'package:bibliotheque_perso/etat/etat_bibliotheque.dart';
import 'package:bibliotheque_perso/etat/etat_parametres.dart';
import 'package:bibliotheque_perso/etat/etat_titre.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/widgets/carte_titre.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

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

  // ------------------------------------------------------------ Paramètres

  group('Paramètres → Téléchargements (0.8.0)', () {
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
      const ValueKey<String>('interrupteur.wifiSeulement'),
    );
    final ligneNotification = find.byKey(
      const ValueKey<String>('ligne.notificationProgression'),
    );

    for (final plateforme in <TargetPlatform>[
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      testWidgets('sous ${plateforme.name} : interrupteur « connexion '
          'limitée » avec le sous-titre ordinateur, sans ligne de '
          'notification', (tester) async {
        simulerPlateforme(plateforme);
        await afficherParametres(tester);

        expect(interrupteur, findsOneWidget);
        expect(find.text(Textes.telechargerWifiSeulement), findsOneWidget);
        expect(
          find.text(Textes.explicationConnexionLimiteeOrdinateur),
          findsOneWidget,
        );
        expect(find.text(Textes.explicationWifiSeulement), findsNothing);
        expect(ligneNotification, findsNothing);

        // Même logique que sous Android : enregistré puis file relancée.
        await tester.ensureVisible(interrupteur);
        await tester.pumpAndSettle();
        await tester.tap(interrupteur);
        await tester.pumpAndSettle();
        expect(parametres.telechargementWifiSeulement, isTrue);
        expect(telechargement.nombreReprisesReseau, 1);
        expect(find.text(Textes.wifiSeulementModifie(true)), findsOneWidget);
      });
    }

    testWidgets('sous Android : sous-titre Android ; notification autorisée '
        'sans bouton', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      await afficherParametres(tester);

      expect(find.text(Textes.explicationWifiSeulement), findsOneWidget);
      expect(
        find.text(Textes.explicationConnexionLimiteeOrdinateur),
        findsNothing,
      );
      expect(ligneNotification, findsOneWidget);
      expect(
        find.descendant(
          of: ligneNotification,
          matching: find.text(Textes.etatNotificationProgression(true)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: ligneNotification,
          matching: find.text(Textes.autoriser),
        ),
        findsNothing,
      );
    });

    testWidgets('sous Android : notification refusée → « Autoriser » demande '
        'la permission puis la ligne passe à « Autorisée »', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = true;
      await afficherParametres(tester);

      expect(
        find.descendant(
          of: ligneNotification,
          matching: find.text(Textes.etatNotificationProgression(false)),
        ),
        findsOneWidget,
      );
      final bouton = find.descendant(
        of: ligneNotification,
        matching: find.text(Textes.autoriser),
      );
      await tester.ensureVisible(bouton);
      await tester.pumpAndSettle();
      await tester.tap(bouton);
      await tester.pumpAndSettle();

      expect(telechargement.nombreDemandesPermission, 1);
      expect(
        find.descendant(
          of: ligneNotification,
          matching: find.text(Textes.etatNotificationProgression(true)),
        ),
        findsOneWidget,
      );
    });

    testWidgets('sous Android : refus du système → message vers les réglages '
        'Android', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = false;
      await afficherParametres(tester);

      final bouton = find.descendant(
        of: ligneNotification,
        matching: find.text(Textes.autoriser),
      );
      await tester.ensureVisible(bouton);
      await tester.pumpAndSettle();
      await tester.tap(bouton);
      await tester.pumpAndSettle();

      expect(telechargement.nombreDemandesPermission, 1);
      expect(find.text(Textes.notificationsToujoursRefusees), findsOneWidget);
    });
  });

  // ---------------------------------------- Notification : état et boîte

  group('EtatParametres (notification de progression)', () {
    test('lue au chargement', () async {
      telechargement.notificationsAutorisees = false;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      expect(etat.notificationsPermises, isNull);
      await etat.charger();
      expect(etat.notificationsPermises, isFalse);
    });

    test('proposée une seule fois, seulement si refusée ; la proposition est '
        'enregistrée', () async {
      telechargement.notificationsAutorisees = false;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      expect(await etat.doitProposerNotifications(), isTrue);
      expect(parametres.notificationsProposees, isTrue);
      expect(await etat.doitProposerNotifications(), isFalse);
      expect(telechargement.nombreDemandesPermission, 0);
    });

    test('nouvelle instance (redémarrage) : plus jamais proposée', () async {
      telechargement.notificationsAutorisees = false;
      final premier = EtatParametres(parametres, telechargement);
      addTearDown(premier.dispose);
      expect(await premier.doitProposerNotifications(), isTrue);

      final apresRedemarrage = EtatParametres(parametres, telechargement);
      addTearDown(apresRedemarrage.dispose);
      await apresRedemarrage.charger();
      expect(await apresRedemarrage.doitProposerNotifications(), isFalse);
    });

    test('réglage déjà enregistré : rien à proposer', () async {
      telechargement.notificationsAutorisees = false;
      parametres.notificationsProposees = true;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      expect(await etat.doitProposerNotifications(), isFalse);
    });

    test('déjà autorisée : rien à proposer ni à enregistrer', () async {
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      expect(await etat.doitProposerNotifications(), isFalse);
      expect(parametres.notificationsProposees, isFalse);
    });

    test('demande : réponse du système gardée', () async {
      telechargement
        ..notificationsAutorisees = false
        ..reponseDemandePermission = true;
      final etat = EtatParametres(parametres, telechargement);
      addTearDown(etat.dispose);
      expect(await etat.demanderPermissionNotifications(), isTrue);
      expect(etat.notificationsPermises, isTrue);
      expect(etat.estEnDemandeNotifications, isFalse);
      // Une demande compte comme une proposition : pas de boîte ensuite.
      expect(parametres.notificationsProposees, isTrue);
      expect(await etat.doitProposerNotifications(), isFalse);
    });
  });

  group(
    'Fiche du titre : boîte « notification » au premier téléchargement',
    () {
      void preparer() {
        bibliotheque.sources.add(
          const Source(
            id: 1,
            nom: 'Site de test',
            urlBase: 'https://mangadex.org',
            typeSource: TypeSource.mangaDex,
          ),
        );
        bibliotheque.ajouterTitreDeTest(
          'Shinigami',
          idSource: 1,
          idsListes: <int>{1},
          chapitres: <Chapitre>[
            const Chapitre(
              id: 1,
              urlChapitre: 'https://mangadex.org/chapter/1',
              nom: 'Le début',
              numero: 1,
              langue: 'en',
            ),
            const Chapitre(
              id: 2,
              urlChapitre: 'https://mangadex.org/chapter/2',
              nom: 'La suite',
              numero: 2,
              langue: 'en',
            ),
          ],
        );
      }

      Future<void> afficherFiche(WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          envelopper(
            ChangeNotifierProvider<EtatTitre>(
              create: (_) => EtatTitre(
                bibliotheque,
                1,
                serviceTelechargement: telechargement,
              )..charger(),
              child: const EcranTitre(),
            ),
            bibliotheque: bibliotheque,
            parametres: parametres,
            telechargement: telechargement,
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();
      }

      /// Télécharge le chapitre [nom] par le menu d'appui sur sa ligne.
      Future<void> telechargerPar(WidgetTester tester, String nom) async {
        await tester.tap(find.text(nom));
        await tester.pumpAndSettle();
        await tester.tap(find.text(Textes.telecharger));
        await tester.pumpAndSettle();
      }

      testWidgets('Android, refusée : boîte, « Autoriser » demande la '
          'permission ; plus de boîte au téléchargement suivant', (
        tester,
      ) async {
        simulerPlateforme(TargetPlatform.android);
        telechargement.notificationsAutorisees = false;
        preparer();
        await afficherFiche(tester);

        await telechargerPar(tester, 'Le début');
        expect(telechargement.journal, contains('telecharger:1'));
        expect(find.text(Textes.questionNotifications), findsOneWidget);
        await tester.tap(find.text(Textes.autoriser));
        await tester.pumpAndSettle();
        expect(telechargement.nombreDemandesPermission, 1);
        expect(find.text(Textes.questionNotifications), findsNothing);

        telechargement.notificationsAutorisees = false;
        await telechargerPar(tester, 'La suite');
        expect(find.text(Textes.questionNotifications), findsNothing);
        expect(telechargement.nombreDemandesPermission, 1);
      });

      testWidgets('Android : « Plus tard » ne demande rien et ne repose pas la '
          'question', (tester) async {
        simulerPlateforme(TargetPlatform.android);
        telechargement.notificationsAutorisees = false;
        preparer();
        await afficherFiche(tester);

        await telechargerPar(tester, 'Le début');
        await tester.tap(find.text(Textes.plusTard));
        await tester.pumpAndSettle();
        expect(telechargement.nombreDemandesPermission, 0);

        await telechargerPar(tester, 'La suite');
        expect(find.text(Textes.questionNotifications), findsNothing);
      });

      testWidgets('Android, déjà autorisée : aucune boîte', (tester) async {
        simulerPlateforme(TargetPlatform.android);
        preparer();
        await afficherFiche(tester);

        await telechargerPar(tester, 'Le début');
        expect(find.text(Textes.questionNotifications), findsNothing);
      });

      testWidgets('Android : déjà proposée lors d\'un lancement précédent, '
          'aucune boîte', (tester) async {
        simulerPlateforme(TargetPlatform.android);
        telechargement.notificationsAutorisees = false;
        parametres.notificationsProposees = true;
        preparer();
        await afficherFiche(tester);

        await telechargerPar(tester, 'Le début');
        expect(telechargement.journal, contains('telecharger:1'));
        expect(find.text(Textes.questionNotifications), findsNothing);
        expect(telechargement.nombreDemandesPermission, 0);
      });

      testWidgets('Windows : jamais de boîte', (tester) async {
        simulerPlateforme(TargetPlatform.windows);
        telechargement.notificationsAutorisees = false;
        preparer();
        await afficherFiche(tester);

        await telechargerPar(tester, 'Le début');
        expect(telechargement.journal, contains('telecharger:1'));
        expect(find.text(Textes.questionNotifications), findsNothing);
        expect(telechargement.nombreDemandesPermission, 0);
      });
    },
  );

  // ------------------------------------------------ Filtre « Téléchargés »

  group('EtatBibliotheque (filtre « Téléchargés »)', () {
    test('filtre, combinaison avec la recherche et retrait', () async {
      bibliotheque
        ..ajouterTitreDeTest('Shinigami')
        ..ajouterTitreDeTest('Solo Leveling')
        ..ajouterTitreDeTest('Sakamoto')
        ..idsTitresTelecharges = <int>{1, 3};
      final etat = EtatBibliotheque(
        bibliotheque,
        serviceTelechargement: telechargement,
      );
      addTearDown(etat.dispose);
      await etat.charger();
      expect(etat.titres, hasLength(3));
      expect(etat.aUnFiltre, isFalse);

      await etat.choisirFiltreTelecharges(true);
      expect(etat.filtreTelecharges, isTrue);
      expect(etat.aUnFiltre, isTrue);
      expect(etat.titres.map((t) => t.nom), <String>['Shinigami', 'Sakamoto']);

      await etat.modifierRecherche('Saka', immediat: true);
      expect(etat.titres.map((t) => t.nom), <String>['Sakamoto']);

      await etat.modifierRecherche('', immediat: true);
      await etat.choisirFiltreTelecharges(false);
      expect(etat.titres, hasLength(3));
      expect(etat.aucunTitreTelecharge, isFalse);
    });

    test('aucun titre téléchargé', () async {
      bibliotheque.ajouterTitreDeTest('Shinigami');
      final etat = EtatBibliotheque(bibliotheque);
      addTearDown(etat.dispose);
      await etat.choisirFiltreTelecharges(true);
      expect(etat.titres, isEmpty);
      expect(etat.aucunTitreTelecharge, isTrue);
    });

    test('fin de téléchargement : le titre apparaît sans relire la '
        'bibliothèque', () async {
      bibliotheque
        ..ajouterTitreDeTest('Shinigami')
        ..ajouterTitreDeTest('Solo Leveling')
        ..idsTitresTelecharges = <int>{1};
      final etat = EtatBibliotheque(
        bibliotheque,
        serviceTelechargement: telechargement,
      );
      addTearDown(etat.dispose);
      await etat.choisirFiltreTelecharges(true);
      expect(etat.titres.map((t) => t.id), <int>[1]);

      bibliotheque.idsTitresTelecharges = <int>{1, 2};
      telechargement.signaler();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(etat.titres.map((t) => t.id), <int>[1, 2]);

      // Filtre retiré : les changements de la file ne sont plus suivis.
      await etat.choisirFiltreTelecharges(false);
      bibliotheque.idsTitresTelecharges = <int>{};
      telechargement.signaler();
      await Future<void>.delayed(Duration.zero);
      expect(etat.titres, hasLength(2));
    });
  });

  group('EtatBibliotheque : changement de la file pendant un chargement', () {
    test(
      'relecture des identifiants reportée à la fin du chargement',
      () async {
        final service = _BibliothequeComptee()
          ..ajouterTitreDeTest('Shinigami')
          ..ajouterTitreDeTest('Solo Leveling')
          ..idsTitresTelecharges = <int>{1};
        final fauxTelechargement = FauxServiceTelechargement(service);
        final etat = EtatBibliotheque(
          service,
          serviceTelechargement: fauxTelechargement,
        );
        addTearDown(etat.dispose);
        await etat.choisirFiltreTelecharges(true);
        expect(service.appelsIds, 1);

        // Chargement retenu : un changement de la file arrive pendant lui.
        final retenue = Completer<void>();
        service.retenue = retenue;
        final chargement = etat.charger();
        expect(etat.estEnChargement, isTrue);
        service.idsTitresTelecharges = <int>{1, 2};
        fauxTelechargement.signaler();
        await Future<void>.delayed(Duration.zero);
        // Aucune relecture en parallèle du chargement.
        expect(service.appelsIds, 1);

        service.retenue = null;
        retenue.complete();
        await chargement;
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        // Celle du chargement, puis la relecture reportée.
        expect(service.appelsIds, 3);
        expect(etat.titres.map((t) => t.id), <int>[1, 2]);
      },
    );
  });

  group('Accueil : retour au premier plan', () {
    Future<EtatParametres> afficherAccueil(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        envelopper(
          const EcranAccueil(),
          bibliotheque: bibliotheque,
          parametres: parametres,
          telechargement: telechargement,
        ),
      );
      await tester.pumpAndSettle();
      return tester.element(find.byType(EcranAccueil)).read<EtatParametres>();
    }

    void revenirAuPremierPlan(WidgetTester tester) {
      for (final etat in <AppLifecycleState>[
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(etat);
      }
    }

    testWidgets('Android : la permission accordée dans les réglages est '
        'relue', (tester) async {
      simulerPlateforme(TargetPlatform.android);
      telechargement.notificationsAutorisees = false;
      final etat = await afficherAccueil(tester);
      expect(etat.notificationsPermises, isFalse);

      telechargement.notificationsAutorisees = true;
      revenirAuPremierPlan(tester);
      await tester.pumpAndSettle();
      expect(etat.notificationsPermises, isTrue);
    });

    testWidgets('Windows : pas de relecture', (tester) async {
      simulerPlateforme(TargetPlatform.windows);
      telechargement.notificationsAutorisees = false;
      final etat = await afficherAccueil(tester);
      expect(etat.notificationsPermises, isFalse);

      telechargement.notificationsAutorisees = true;
      revenirAuPremierPlan(tester);
      await tester.pumpAndSettle();
      expect(etat.notificationsPermises, isFalse);
    });
  });

  group('Bibliothèque : puce « Téléchargés »', () {
    Future<void> afficherBibliotheque(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        envelopper(
          const EcranBibliotheque(),
          bibliotheque: bibliotheque,
          telechargement: telechargement,
        ),
      );
      await tester.pump();
    }

    final puce = find.byKey(const ValueKey<String>('case.telecharges'));

    testWidgets('n\'affiche que les titres téléchargés, se combine avec la '
        'recherche et se retire', (tester) async {
      bibliotheque
        ..ajouterTitreDeTest('Shinigami')
        ..ajouterTitreDeTest('Solo Leveling')
        ..ajouterTitreDeTest('Sakamoto')
        ..idsTitresTelecharges = <int>{1, 3};
      await afficherBibliotheque(tester);
      expect(find.byType(CarteTitre), findsNWidgets(3));
      expect(puce, findsOneWidget);
      expect(find.text(Textes.filtreTelecharges), findsOneWidget);

      await tester.tap(puce);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Checkbox>(
              find.descendant(of: puce, matching: find.byType(Checkbox)),
            )
            .value,
        isTrue,
      );
      expect(find.byType(CarteTitre), findsNWidgets(2));
      expect(find.text('Solo Leveling'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Shini');
      await tester.pump(delaiAvantRecherche);
      await tester.pumpAndSettle();
      expect(find.byType(CarteTitre), findsOneWidget);
      expect(find.text('Shinigami'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump(delaiAvantRecherche);
      await tester.pumpAndSettle();
      await tester.tap(puce);
      await tester.pumpAndSettle();
      expect(find.byType(CarteTitre), findsNWidgets(3));
    });

    testWidgets('aucun titre téléchargé : message dédié', (tester) async {
      bibliotheque.ajouterTitreDeTest('Shinigami');
      await afficherBibliotheque(tester);

      await tester.tap(puce);
      await tester.pumpAndSettle();
      expect(find.text(Textes.aucunTitreTelecharge), findsOneWidget);
      expect(find.text(Textes.aucunResultat), findsNothing);
    });

    testWidgets('un téléchargement terminé fait apparaître le titre', (
      tester,
    ) async {
      bibliotheque
        ..ajouterTitreDeTest('Shinigami')
        ..ajouterTitreDeTest('Solo Leveling');
      await afficherBibliotheque(tester);
      await tester.tap(puce);
      await tester.pumpAndSettle();
      expect(find.text(Textes.aucunTitreTelecharge), findsOneWidget);

      bibliotheque.idsTitresTelecharges = <int>{2};
      telechargement.modifierLigne(1, StatutTelechargement.termine);
      await tester.pumpAndSettle();
      expect(find.byType(CarteTitre), findsOneWidget);
      expect(find.text('Solo Leveling'), findsOneWidget);
    });
  });
}

/// Faux service qui compte les lectures des titres téléchargés.
class _BibliothequeComptee extends FauxServiceBibliotheque {
  /// Appels à [chargerIdsTitresAvecChapitresTelecharges].
  int appelsIds = 0;

  @override
  Future<Set<int>> chargerIdsTitresAvecChapitresTelecharges() {
    appelsIds++;
    return super.chargerIdsTitresAvecChapitresTelecharges();
  }
}

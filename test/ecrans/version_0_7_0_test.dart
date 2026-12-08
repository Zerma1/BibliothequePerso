// Version 0.7.0 : réglage « Télécharger seulement en Wi-Fi » (ticket #15,
// Android seulement), bandeau d'attente du Wi-Fi de l'onglet
// Téléchargements, et boutons « Bientôt disponible » des fonctions
// annoncées (lus récemment, ajout d'un site par API). Faux services, aucun
// réseau.
import 'package:bibliotheque_perso/ecrans/ecran_ajout_site.dart';
import 'package:bibliotheque_perso/ecrans/ecran_bibliotheque.dart';
import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/ecrans/ecran_telechargements.dart';
import 'package:bibliotheque_perso/etat/etat_parametres.dart';
import 'package:bibliotheque_perso/etat/etat_telechargements.dart';
import 'package:bibliotheque_perso/services/planification_mises_a_jour.dart';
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

  /// Fenêtre haute : toutes les sections dépliées tiennent à l'écran.
  void agrandirFenetre(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('EtatParametres (Wi-Fi seulement)', () {
    test('lecture du réglage, enregistrement et reprise de la file', () async {
      parametres.telechargementWifiSeulement = true;
      final etat = EtatParametres(parametres, telechargement);
      await etat.charger();
      expect(etat.telechargementWifiSeulement, isTrue);

      final resultat = await etat.modifierTelechargementWifiSeulement(false);
      expect(resultat.estReussi, isTrue);
      expect(resultat.donnee, isFalse);
      expect(parametres.telechargementWifiSeulement, isFalse);
      expect(etat.telechargementWifiSeulement, isFalse);
      expect(etat.estEnEnregistrementWifi, isFalse);

      await etat.reprendreTelechargementsSiReseauPermis();
      expect(telechargement.nombreReprisesReseau, 1);
    });
  });

  group('EtatTelechargements (attente du Wi-Fi)', () {
    test('suit le service à chaque changement et relance la file', () async {
      final etat = EtatTelechargements(
        telechargement,
        bibliotheque,
        controlerEcheances: false,
      );
      addTearDown(etat.dispose);
      expect(etat.enAttenteWifi, isFalse);

      telechargement
        ..attenteWifi = true
        ..signaler();
      await Future<void>.delayed(Duration.zero);
      expect(etat.enAttenteWifi, isTrue);

      telechargement.attenteWifi = false;
      await etat.reprendreSiReseauPermis();
      expect(telechargement.nombreReprisesReseau, 1);
      expect(etat.enAttenteWifi, isFalse);
    });
  });

  group('Paramètres : interrupteur « Télécharger seulement en Wi-Fi »', () {
    testWidgets('sous Android : visible ; au changement, enregistré, tâche '
        'de fond replanifiée puis file relancée', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      agrandirFenetre(tester);
      final ordre = <String>[];
      await tester.pumpWidget(
        envelopper(
          const EcranParametres(),
          bibliotheque: bibliotheque,
          parametres: parametres,
          telechargement: telechargement,
          surChangementPlanification: (PlanificationMisesAJour _) async {
            // Au moment de la replanification, le réglage est déjà
            // enregistré et la file pas encore relancée.
            ordre.add(
              'replanifier(wifi=${parametres.telechargementWifiSeulement}, '
              'reprises=${telechargement.nombreReprisesReseau})',
            );
          },
        ),
      );
      await tester.pump();
      await tester.pump();
      await deplierParametres(tester);

      final interrupteur = find.byKey(
        const ValueKey<String>('interrupteur.wifiSeulement'),
      );
      expect(interrupteur, findsOneWidget);
      expect(find.text(Textes.telechargerWifiSeulement), findsOneWidget);
      expect(find.text(Textes.explicationWifiSeulement), findsOneWidget);
      expect(tester.widget<SwitchListTile>(interrupteur).value, isFalse);

      await tester.ensureVisible(interrupteur);
      await tester.pumpAndSettle();
      await tester.tap(interrupteur);
      await tester.pumpAndSettle();

      expect(parametres.telechargementWifiSeulement, isTrue);
      expect(ordre, <String>['replanifier(wifi=true, reprises=0)']);
      expect(telechargement.nombreReprisesReseau, 1);
      expect(tester.widget<SwitchListTile>(interrupteur).value, isTrue);
      expect(find.text(Textes.wifiSeulementModifie(true)), findsOneWidget);
    });

    testWidgets('sous Windows : absent', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      agrandirFenetre(tester);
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

      // La section est bien dépliée (un autre réglage y est visible)…
      expect(find.text(Textes.archiveComplete), findsOneWidget);
      // … mais sans l'interrupteur propre à Android.
      expect(find.text(Textes.telechargerWifiSeulement), findsNothing);
    });
  });

  group('Téléchargements : bandeau « En attente du Wi-Fi »', () {
    testWidgets('caché hors attente', (tester) async {
      await tester.pumpWidget(
        envelopper(
          const EcranTelechargements(),
          bibliotheque: bibliotheque,
          telechargement: telechargement,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(Textes.bandeauAttenteWifi), findsNothing);
    });

    testWidgets('visible en attente ; « Réessayer » relance la file', (
      tester,
    ) async {
      telechargement.attenteWifi = true;
      await tester.pumpWidget(
        envelopper(
          const EcranTelechargements(),
          bibliotheque: bibliotheque,
          telechargement: telechargement,
        ),
      );
      await tester.pumpAndSettle();

      final bandeau = find.byKey(const ValueKey<String>('bandeau.attenteWifi'));
      expect(bandeau, findsOneWidget);
      expect(find.text(Textes.bandeauAttenteWifi), findsOneWidget);

      // Le Wi-Fi revient : le bouton relit le réseau, le bandeau disparaît.
      telechargement.attenteWifi = false;
      await tester.tap(
        find.descendant(of: bandeau, matching: find.text(Textes.reessayer)),
      );
      await tester.pumpAndSettle();
      expect(telechargement.nombreReprisesReseau, 1);
      expect(find.text(Textes.bandeauAttenteWifi), findsNothing);
    });

    testWidgets('apparaît dès que le service annonce l\'attente', (
      tester,
    ) async {
      await tester.pumpWidget(
        envelopper(
          const EcranTelechargements(),
          bibliotheque: bibliotheque,
          telechargement: telechargement,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(Textes.bandeauAttenteWifi), findsNothing);

      telechargement
        ..attenteWifi = true
        ..signaler();
      await tester.pumpAndSettle();
      expect(find.text(Textes.bandeauAttenteWifi), findsOneWidget);
    });
  });

  group('Boutons « Bientôt disponible »', () {
    testWidgets('Bibliothèque : « Lus récemment » affiche le message', (
      tester,
    ) async {
      await tester.pumpWidget(
        envelopper(const EcranBibliotheque(), bibliotheque: bibliotheque),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(Textes.lusRecemment));
      await tester.pump();
      expect(find.text(Textes.bientotDisponible), findsOneWidget);
    });

    testWidgets('Ajout de site : « Ajouter un site par API » affiche le '
        'message', (tester) async {
      agrandirFenetre(tester);
      await tester.pumpWidget(
        envelopper(const EcranAjoutSite(), bibliotheque: bibliotheque),
      );
      await tester.pumpAndSettle();

      final bouton = find.text(Textes.ajouterSiteParApi);
      expect(bouton, findsOneWidget);
      await tester.tap(bouton);
      await tester.pump();
      expect(find.text(Textes.bientotDisponible), findsOneWidget);
      // Rien d'autre : le formulaire reste affiché, aucun site ajouté.
      expect(find.text(Textes.champUrlSite), findsOneWidget);
    });
  });
}

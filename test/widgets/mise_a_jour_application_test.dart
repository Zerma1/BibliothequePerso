// Tests de la mise à jour de l'application côté interface : état, bandeau
// de l'accueil et section des Paramètres, avec un faux service (aucun
// réseau, aucun processus lancé).
import 'dart:async';
import 'dart:io';

import 'package:bibliotheque_perso/etat/etat_mise_a_jour_application.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/services/service_mise_a_jour_application.dart';
import 'package:bibliotheque_perso/widgets/mise_a_jour_application.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Faux service : résultats réglables, appels notés. La plateforme est
/// simulée par [estWindows] et [estAndroid] (comme le vrai service).
class FauxServiceMiseAJour implements ServiceMiseAJourApplication {
  FauxServiceMiseAJour({this.estWindows = true, this.estAndroid = false});

  final bool estWindows;
  final bool estAndroid;
  final List<String> appels = <String>[];
  ResultatVerificationMiseAJour resultat = const ApplicationAJour();
  bool verificationActivee = true;
  bool versionsTest = false;
  Object? erreurReglageVersionsTest;
  DateTime? derniere;

  /// Résultats successifs de [installerApk] (le dernier est répété).
  final List<ResultatInstallationApk> installationsApk =
      <ResultatInstallationApk>[InstallateurApkOuvert(File('maj.apk'))];
  Completer<void>? attenteInstallationApk;
  bool reglageSourcesOuvert = true;

  @override
  bool get installationAndroidPossible => estAndroid;

  @override
  Future<bool> chargerVersionsTestActivees() async => versionsTest;

  @override
  Future<void> enregistrerVersionsTestActivees(bool actives) async {
    final erreur = erreurReglageVersionsTest;
    if (erreur != null) throw erreur;
    appels.add('versions test $actives');
    versionsTest = actives;
  }

  @override
  Future<ResultatInstallationApk> installerApk(
    ReleaseApplication release, {
    ProgressionTelechargement? progression,
  }) async {
    appels.add('installer apk');
    progression?.call(50, 100);
    await attenteInstallationApk?.future;
    return installationsApk.length > 1
        ? installationsApk.removeAt(0)
        : installationsApk.single;
  }

  @override
  Future<bool> ouvrirReglageSourcesInconnues() async {
    appels.add('reglage sources');
    return reglageSourcesOuvert;
  }

  Object? erreurTelechargement;
  Completer<void>? attenteTelechargement;
  ResultatLancementInstallation lancement = const ResultatLancementInstallation(
    lance: true,
  );
  final List<VersionApplication> ignorees = <VersionApplication>[];

  @override
  bool get installationAutomatiquePossible => estWindows;

  @override
  Future<void> nettoyerInstallateurs() async => appels.add('nettoyer');

  @override
  Future<bool> chargerVerificationActivee() async => verificationActivee;

  @override
  Future<void> enregistrerVerificationActivee(bool active) async {
    appels.add('reglage $active');
    verificationActivee = active;
  }

  @override
  Future<DateTime?> chargerDerniereVerification() async => derniere;

  @override
  Future<ResultatVerificationMiseAJour> verifier({bool forcee = false}) async {
    appels.add('verifier $forcee');
    return resultat;
  }

  @override
  Future<void> ignorerVersion(VersionApplication version) async =>
      ignorees.add(version);

  @override
  Future<File> telecharger(
    ReleaseApplication release, {
    ProgressionTelechargement? progression,
  }) async {
    appels.add('telecharger');
    progression?.call(50, 100);
    await attenteTelechargement?.future;
    final erreur = erreurTelechargement;
    if (erreur != null) throw erreur;
    return File('installateur.exe');
  }

  @override
  Future<ResultatLancementInstallation> lancerInstallation(
    File installateur, {
    required ReleaseApplication release,
  }) async {
    appels.add('lancer');
    return lancement;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final Uri _page = Uri.parse(
  'https://github.com/exemple/depot/releases/tag/v9.1.0',
);

ReleaseApplication _release({
  bool telechargeable = true,
  bool preVersion = false,
  bool apk = false,
  String? urlPage,
}) {
  final fichier = FichierRelease(
    nom: 'f',
    url: Uri.parse('https://github.com/exemple/depot/releases/download/f'),
    taille: 100,
  );
  return ReleaseApplication(
    etiquette: 'v9.1.0',
    version: VersionApplication.analyser('9.1.0')!,
    nom: null,
    notes: 'Correction du lecteur.',
    datePublication: null,
    urlPage: urlPage ?? _page.toString(),
    installateur: telechargeable ? fichier : null,
    fichierEmpreinte: telechargeable ? fichier : null,
    preVersion: preVersion,
    apk: apk ? fichier : null,
  );
}

/// Version proposée sous Android : `estTelechargeable` est donné
/// explicitement (sinon il dépendrait de la plateforme qui lance les tests).
NouvelleVersionDisponible _nouvelleAndroid({
  bool telechargeable = true,
  bool preVersion = false,
}) => NouvelleVersionDisponible(
  _release(telechargeable: false, preVersion: preVersion, apk: true),
  estTelechargeable: telechargeable,
);

void main() {
  late FauxServiceMiseAJour service;
  late EtatMiseAJourApplication etat;
  late int fermetures;

  void creer({bool estWindows = true, bool estAndroid = false}) {
    service = FauxServiceMiseAJour(
      estWindows: estWindows,
      estAndroid: estAndroid,
    );
    fermetures = 0;
    etat = EtatMiseAJourApplication(
      service,
      quitterApplication: () async => fermetures++,
    );
  }

  Future<void> afficher(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<EtatMiseAJourApplication>.value(
        value: etat,
        child: MaterialApp(
          home: Scaffold(
            body: ZoneBandeauMiseAJour(
              child: ListView(
                children: const <Widget>[SectionMiseAJourApplication()],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('EtatMiseAJourApplication', () {
    test('le démarrage nettoie puis vérifie sans forcer', () async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release());
      await etat.demarrer();
      expect(service.appels, <String>['nettoyer', 'verifier false']);
      expect(etat.bandeauVisible, isTrue);
      expect(etat.estCharge, isTrue);
    });

    test(
      'pas de bandeau pour une version ignorée ou sans installateur',
      () async {
        creer();
        service.resultat = NouvelleVersionDisponible(
          _release(),
          estIgnoree: true,
        );
        await etat.demarrer();
        expect(etat.bandeauVisible, isFalse);
        service.resultat = NouvelleVersionDisponible(
          _release(telechargeable: false),
        );
        await etat.verifierMaintenant();
        expect(etat.bandeauVisible, isFalse);
      },
    );

    test('hors Windows, la page est renvoyée sans téléchargement', () async {
      creer(estWindows: false);
      service.resultat = NouvelleVersionDisponible(_release());
      await etat.demarrer();
      final resultat = await etat.mettreAJour();
      expect(resultat.urlPage, isNotNull);
      expect(service.appels, isNot(contains('telecharger')));
      expect(fermetures, 0);
    });

    test(
      "une erreur de téléchargement est gardée et rien n'est lancé",
      () async {
        creer();
        service.resultat = NouvelleVersionDisponible(_release());
        service.erreurTelechargement = const ErreurService('Réseau absent.');
        await etat.demarrer();
        final resultat = await etat.mettreAJour();
        expect(resultat.erreur?.detail, 'Réseau absent.');
        expect(etat.erreurMiseAJour, isNotNull);
        expect(etat.estEnTelechargement, isFalse);
        expect(service.appels, isNot(contains('lancer')));
      },
    );
  });

  group('Bandeau de mise à jour', () {
    testWidgets('« Plus tard » masque le bandeau', (tester) async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release());
      await etat.demarrer();
      await afficher(tester);
      expect(find.text(Textes.versionDisponible('9.1.0')), findsOneWidget);
      await tester.tap(find.text(Textes.plusTard));
      await tester.pumpAndSettle();
      expect(find.text(Textes.versionDisponible('9.1.0')), findsNothing);
    });

    testWidgets('« Ignorer cette version » enregistre la version', (
      tester,
    ) async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release());
      await etat.demarrer();
      await afficher(tester);
      await tester.tap(find.text(Textes.ignorerCetteVersion));
      await tester.pumpAndSettle();
      expect(service.ignorees.single.toString(), '9.1.0');
      expect(find.text(Textes.versionDisponible('9.1.0')), findsNothing);
      expect(find.text(Textes.versionIgnoree('9.1.0')), findsOneWidget);
    });

    testWidgets('les notes de version sont affichées', (tester) async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release());
      await etat.demarrer();
      await afficher(tester);
      await tester.tap(find.text(Textes.notesDeVersion).first);
      await tester.pumpAndSettle();
      expect(find.text('Correction du lecteur.'), findsOneWidget);
      expect(find.text(Textes.ouvrirPageVersion), findsOneWidget);
      await tester.tap(find.text(Textes.fermer));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('« Mettre à jour » : confirmation, progression, lancement puis '
        'fermeture', (tester) async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release());
      service.attenteTelechargement = Completer<void>();
      await etat.demarrer();
      await afficher(tester);
      await tester.tap(find.widgetWithText(FilledButton, Textes.mettreAJour));
      await tester.pumpAndSettle();
      expect(find.text(Textes.confirmationMiseAJour), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(Textes.mettreAJour),
        ),
      );
      await tester.pump();
      await tester.pump();
      // Téléchargement en cours : la barre remplace les boutons.
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        find.text(Textes.telechargementMiseAJour('9.1.0', 0.5)),
        findsOneWidget,
      );
      expect(find.text(Textes.plusTard), findsNothing);
      service.attenteTelechargement!.complete();
      await tester.pumpAndSettle();
      expect(
        service.appels,
        containsAllInOrder(<String>['telecharger', 'lancer']),
      );
      expect(fermetures, 1);
    });

    testWidgets("un échec de lancement affiche l'erreur sans fermer", (
      tester,
    ) async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release());
      service.lancement = const ResultatLancementInstallation(
        messageErreur: "L'installateur n'a pas pu être lancé.",
      );
      await etat.demarrer();
      await afficher(tester);
      await tester.tap(find.widgetWithText(FilledButton, Textes.mettreAJour));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(Textes.mettreAJour),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text("L'installateur n'a pas pu être lancé."),
        findsOneWidget,
      );
      expect(fermetures, 0);
    });
  });

  group('Section des Paramètres', () {
    testWidgets('« Vérifier maintenant » force la vérification', (
      tester,
    ) async {
      creer();
      await etat.demarrer();
      await afficher(tester);
      await tester.tap(find.text(Textes.sectionMiseAJourApplication));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.verifierMaintenant));
      await tester.pumpAndSettle();
      expect(service.appels.last, 'verifier true');
      // Résultat dans la section et dans le message temporaire.
      expect(find.text(Textes.applicationAJour), findsWidgets);
    });

    testWidgets("l'échec affiche le message et l'heure de reprise", (
      tester,
    ) async {
      creer();
      await etat.demarrer();
      final reprise = DateTime.utc(2026, 11, 27, 13, 5);
      service.resultat = EchecVerificationMiseAJour(
        'Limite de GitHub atteinte.',
        heureReprise: reprise,
      );
      await afficher(tester);
      await tester.tap(find.text(Textes.sectionMiseAJourApplication));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.verifierMaintenant));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Limite de GitHub atteinte. ${Textes.heureRepriseGithub(reprise)}',
        ),
        findsOneWidget,
      );
    });

    testWidgets("l'interrupteur enregistre le réglage", (tester) async {
      creer();
      await etat.demarrer();
      await afficher(tester);
      await tester.tap(find.text(Textes.sectionMiseAJourApplication));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(SwitchListTile, Textes.verifierChaqueJour),
      );
      await tester.pumpAndSettle();
      expect(service.appels, contains('reglage false'));
      expect(etat.verificationActivee, isFalse);
    });

    testWidgets(
      "l'interrupteur des versions de test est lu, enregistré, puis relance "
      'la vérification',
      (tester) async {
        creer();
        await etat.demarrer();
        await afficher(tester);
        await tester.tap(find.text(Textes.sectionMiseAJourApplication));
        await tester.pumpAndSettle();
        final interrupteur = find.widgetWithText(
          SwitchListTile,
          Textes.recevoirVersionsTest,
        );
        // Désactivé par défaut, avec son explication.
        expect(tester.widget<SwitchListTile>(interrupteur).value, isFalse);
        expect(find.text(Textes.explicationVersionsTest), findsOneWidget);
        service.resultat = NouvelleVersionDisponible(
          _release(preVersion: true),
        );
        await tester.tap(interrupteur);
        await tester.pumpAndSettle();
        expect(
          service.appels,
          containsAllInOrder(<String>['versions test true', 'verifier true']),
        );
        expect(etat.versionsTestActivees, isTrue);
        expect(tester.widget<SwitchListTile>(interrupteur).value, isTrue);
        // La version de test trouvée est annoncée dans la section et dans
        // le bandeau.
        expect(
          find.text(Textes.nouvelleVersionTestTrouvee('9.1.0')),
          findsOneWidget,
        );
        expect(
          find.text(Textes.versionTestDisponible('9.1.0')),
          findsOneWidget,
        );
      },
    );
  });

  group('Versions de test (état)', () {
    test('le réglage est lu au démarrage', () async {
      creer();
      service.versionsTest = true;
      await etat.demarrer();
      expect(etat.versionsTestActivees, isTrue);
    });

    test(
      'le désactiver relance la vérification et retire la version de test',
      () async {
        creer();
        service.versionsTest = true;
        service.resultat = NouvelleVersionDisponible(
          _release(preVersion: true),
        );
        await etat.demarrer();
        expect(etat.nouvelleVersion?.estVersionDeTest, isTrue);
        service.resultat = const ApplicationAJour();
        final resultat = await etat.modifierVersionsTestActivees(false);
        expect(resultat.erreur, isNull);
        expect(service.appels.last, 'verifier true');
        expect(etat.versionsTestActivees, isFalse);
        expect(etat.nouvelleVersion, isNull);
        expect(etat.bandeauVisible, isFalse);
      },
    );

    test(
      "un échec d'enregistrement ne change rien et ne vérifie pas",
      () async {
        creer();
        await etat.demarrer();
        service.appels.clear();
        service.erreurReglageVersionsTest = const ErreurService('Base fermée.');
        final resultat = await etat.modifierVersionsTestActivees(true);
        expect(resultat.erreur?.detail, 'Base fermée.');
        expect(etat.versionsTestActivees, isFalse);
        expect(service.appels, isEmpty);
      },
    );
  });

  group('Android (état)', () {
    test(
      "installateur ouvert : APK installé, l'application reste ouverte",
      () async {
        creer(estWindows: false, estAndroid: true);
        service.resultat = _nouvelleAndroid();
        await etat.demarrer();
        expect(etat.bandeauVisible, isTrue);
        final resultat = await etat.mettreAJour();
        expect(resultat.issue, IssueMiseAJour.installateurAndroidOuvert);
        expect(resultat.estLance, isFalse);
        expect(service.appels, contains('installer apk'));
        expect(service.appels, isNot(contains('telecharger')));
        expect(fermetures, 0);
        expect(etat.estEnTelechargement, isFalse);
      },
    );

    test('autorisation nécessaire', () async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid();
      service.installationsApk
        ..clear()
        ..add(const AutorisationInstallationNecessaire());
      await etat.demarrer();
      final resultat = await etat.mettreAJour();
      expect(resultat.issue, IssueMiseAJour.autorisationNecessaire);
      expect(etat.erreurMiseAJour, isNull);
    });

    test('installation par la page', () async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid();
      service.installationsApk
        ..clear()
        ..add(InstallationApkParPage(_page));
      await etat.demarrer();
      final resultat = await etat.mettreAJour();
      expect(resultat.issue, IssueMiseAJour.page);
      expect(resultat.urlPage, _page);
    });

    test("échec : message gardé et page proposée en secours", () async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid();
      service.installationsApk
        ..clear()
        ..add(EchecInstallationApk('APK abîmé.', urlPage: _page));
      await etat.demarrer();
      final resultat = await etat.mettreAJour();
      expect(resultat.issue, IssueMiseAJour.echec);
      expect(resultat.erreur?.detail, 'APK abîmé.');
      expect(resultat.urlPage, _page);
      expect(etat.erreurMiseAJour, isNotNull);
    });

    test('sans APK vérifiable : la page, sans rien télécharger', () async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid(telechargeable: false);
      await etat.demarrer();
      // APK joint sans empreinte : le bandeau la signale quand même.
      expect(etat.bandeauVisible, isTrue);
      final resultat = await etat.mettreAJour();
      expect(resultat.issue, IssueMiseAJour.page);
      expect(service.appels, isNot(contains('installer apk')));
    });

    // Correction de relecture 0.5.5 : hors Windows, une page illisible ne
    // doit jamais mener au téléchargement de l'installateur Windows.
    for (final android in <bool>[true, false]) {
      test(
        '${android ? 'Android' : 'Linux'} : page illisible, échec clair sans '
        'rien télécharger',
        () async {
          // Adresse que Uri.tryParse refuse (crochet non fermé).
          const pageIllisible = 'https://[';
          expect(Uri.tryParse(pageIllisible), isNull);
          creer(estWindows: false, estAndroid: android);
          service.resultat = NouvelleVersionDisponible(
            _release(apk: android, urlPage: pageIllisible),
            estTelechargeable: false,
          );
          await etat.demarrer();
          final resultat = await etat.mettreAJour();
          expect(resultat.issue, IssueMiseAJour.echec);
          expect(resultat.erreur?.detail, isNotEmpty);
          expect(resultat.urlPage, isNull);
          expect(etat.erreurMiseAJour, isNotNull);
          expect(etat.estEnTelechargement, isFalse);
          expect(service.appels, isNot(contains('telecharger')));
          expect(service.appels, isNot(contains('lancer')));
          expect(service.appels, isNot(contains('installer apk')));
          expect(fermetures, 0);
        },
      );
    }
  });

  group('Android (bandeau)', () {
    Future<void> toucherMettreAJour(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, Textes.mettreAJour));
    }

    testWidgets(
      'progression puis « Installateur ouvert », sans confirmation ni '
      'fermeture',
      (tester) async {
        creer(estWindows: false, estAndroid: true);
        service.resultat = _nouvelleAndroid(preVersion: true);
        service.attenteInstallationApk = Completer<void>();
        await etat.demarrer();
        await afficher(tester);
        expect(
          find.text(Textes.versionTestDisponible('9.1.0')),
          findsOneWidget,
        );
        await toucherMettreAJour(tester);
        await tester.pump();
        await tester.pump();
        // Aucune confirmation sous Android : le téléchargement commence.
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(
          find.text(Textes.telechargementMiseAJour('9.1.0', 0.5)),
          findsOneWidget,
        );
        service.attenteInstallationApk!.complete();
        await tester.pumpAndSettle();
        expect(find.text(Textes.installateurAndroidOuvert), findsOneWidget);
        expect(fermetures, 0);
      },
    );

    testWidgets(
      "autorisation : la fenêtre ouvre le réglage, puis le retour dans "
      "l'application relance l'installation",
      (tester) async {
        creer(estWindows: false, estAndroid: true);
        service.resultat = _nouvelleAndroid();
        service.installationsApk
          ..clear()
          ..addAll(<ResultatInstallationApk>[
            const AutorisationInstallationNecessaire(),
            InstallateurApkOuvert(File('maj.apk')),
          ]);
        await etat.demarrer();
        await afficher(tester);
        await toucherMettreAJour(tester);
        await tester.pumpAndSettle();
        expect(find.text(Textes.titreAutorisationInstallation), findsOneWidget);
        expect(
          find.text(Textes.explicationAutorisationInstallation),
          findsOneWidget,
        );
        await tester.tap(find.text(Textes.ouvrirReglageInstallation));
        await tester.pumpAndSettle();
        expect(service.appels, contains('reglage sources'));
        // Fenêtre toujours ouverte tant que le client n'est pas revenu.
        expect(find.text(Textes.titreAutorisationInstallation), findsOneWidget);
        // Retour dans l'application après le réglage d'Android.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.text(Textes.titreAutorisationInstallation), findsNothing);
        expect(
          service.appels.where((appel) => appel == 'installer apk'),
          hasLength(2),
        );
        expect(find.text(Textes.installateurAndroidOuvert), findsOneWidget);
      },
    );

    testWidgets('autorisation : « Réessayer » et « Annuler »', (tester) async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid();
      service.installationsApk
        ..clear()
        ..add(const AutorisationInstallationNecessaire());
      await etat.demarrer();
      await afficher(tester);
      await toucherMettreAJour(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.reessayer));
      await tester.pumpAndSettle();
      // Toujours pas autorisée : la fenêtre revient.
      expect(
        service.appels.where((appel) => appel == 'installer apk'),
        hasLength(2),
      );
      expect(find.text(Textes.titreAutorisationInstallation), findsOneWidget);
      await tester.tap(find.text(Textes.annuler));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        service.appels.where((appel) => appel == 'installer apk'),
        hasLength(2),
      );
    });

    testWidgets("réglage impossible à ouvrir : message d'aide", (tester) async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid();
      service.reglageSourcesOuvert = false;
      service.installationsApk
        ..clear()
        ..add(const AutorisationInstallationNecessaire());
      await etat.demarrer();
      await afficher(tester);
      await toucherMettreAJour(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.ouvrirReglageInstallation));
      await tester.pumpAndSettle();
      expect(find.text(Textes.reglageInstallationImpossible), findsOneWidget);
    });

    testWidgets('échec avec page : fenêtre avec le message et la page', (
      tester,
    ) async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid();
      service.installationsApk
        ..clear()
        ..add(EchecInstallationApk('APK abîmé.', urlPage: _page));
      await etat.demarrer();
      await afficher(tester);
      await toucherMettreAJour(tester);
      await tester.pumpAndSettle();
      expect(find.text(Textes.titreEchecMiseAJour), findsOneWidget);
      expect(find.text('APK abîmé.'), findsOneWidget);
      expect(find.text(Textes.ouvrirPageVersion), findsOneWidget);
      await tester.tap(find.text(Textes.fermer));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(fermetures, 0);
    });

    testWidgets('échec sans page : message temporaire', (tester) async {
      creer(estWindows: false, estAndroid: true);
      service.resultat = _nouvelleAndroid();
      service.installationsApk
        ..clear()
        ..add(const EchecInstallationApk('Réseau absent.'));
      await etat.demarrer();
      await afficher(tester);
      await toucherMettreAJour(tester);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Réseau absent.'), findsOneWidget);
    });
  });

  group('Mention « version de test »', () {
    testWidgets('bandeau et notes de version', (tester) async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release(preVersion: true));
      await etat.demarrer();
      await afficher(tester);
      expect(find.text(Textes.versionTestDisponible('9.1.0')), findsOneWidget);
      expect(find.text(Textes.versionDisponible('9.1.0')), findsNothing);
      await tester.tap(find.text(Textes.notesDeVersion).first);
      await tester.pumpAndSettle();
      expect(find.text(Textes.titreNotesVersionTest('9.1.0')), findsOneWidget);
      expect(find.text(Textes.versionDeTestMention), findsOneWidget);
    });

    testWidgets('une version publiée ne porte pas la mention', (tester) async {
      creer();
      service.resultat = NouvelleVersionDisponible(_release());
      await etat.demarrer();
      await afficher(tester);
      await tester.tap(find.text(Textes.notesDeVersion).first);
      await tester.pumpAndSettle();
      expect(find.text(Textes.versionDeTestMention), findsNothing);
      expect(find.text(Textes.titreNotesDeVersion('9.1.0')), findsOneWidget);
    });
  });
}

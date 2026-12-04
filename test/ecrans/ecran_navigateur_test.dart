// Tests de EcranNavigateur : la vraie vue web est remplacée par un faux
// (aucune page chargée, aucun réseau) ; les événements de la page sont
// simulés par le test.
import 'dart:async';

import 'package:bibliotheque_perso/ecrans/ecran_navigateur.dart';
import 'package:bibliotheque_perso/etat/etat_navigateur.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:bibliotheque_perso/widgets/vue_web.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';
import '../etat/outils_tests_navigateur.dart';
import 'outils_mode_systeme.dart';

/// Fausse vue web : donne la fausse page à l'écran dès sa création.
class _FausseVueWeb extends StatefulWidget {
  const _FausseVueWeb(this.parametres, this.page);

  final ParametresVueWeb parametres;
  final FaussePage page;

  @override
  State<_FausseVueWeb> createState() => _EtatFausseVueWeb();
}

class _EtatFausseVueWeb extends State<_FausseVueWeb> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.parametres.surCreation(widget.page),
    );
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Colors.white, child: Text('FAUSSE PAGE'));
}

void main() {
  const adresse1 = 'https://site.test/manga/titre/chapitre-1';

  late FauxServiceLectureWeb service;
  late FauxServiceBibliotheque bibliotheque;
  late FaussePage page;
  late ParametresVueWeb parametres;
  late EtatNavigateur etat;

  setUp(() {
    service = FauxServiceLectureWeb();
    service.chapitresParAdresse[adresse1] = chapitreDeTest(1, 1);
    bibliotheque = FauxServiceBibliotheque()..ajouterTitreDeTest('Mon titre');
    page = FaussePage();
  });

  /// Modes du système demandés par l'écran (canal `flutter/platform`).
  late List<String> modesSysteme;

  Future<void> afficher(
    WidgetTester tester, {
    double largeur = 1000,
    int? idTitre = 1,
    Future<void> Function(Duration duree)? attendre,
  }) async {
    tester.view.physicalSize = Size(largeur, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    modesSysteme = observerModesSysteme(tester);
    etat = EtatNavigateur(
      service,
      adresseInitiale: adresse1,
      idTitre: idTitre,
      serviceBibliotheque: bibliotheque,
      attendre: attendre ?? (_) async {},
      maintenant: () => DateTime(2026, 12, 4),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<EtatNavigateur>.value(
          value: etat,
          child: EcranNavigateur(
            constructeurVueWeb: (p) {
              parametres = p;
              return _FausseVueWeb(p, page);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    // Page « chargée » : sinon la barre de chargement indéterminée tourne
    // sans fin (pumpAndSettle n'aboutirait jamais).
    parametres.surProgression(100);
    await tester.pump();
  }

  /// Ouvre le panneau des commandes par la bulle.
  Future<void> ouvrirCommandes(WidgetTester tester) async {
    await tester.tap(find.byTooltip(Textes.afficherCommandesNavigateur));
    await tester.pumpAndSettle();
  }

  testWidgets('plein écran par défaut : seulement la page et la bulle, '
      'barres du système masquées (#14, #16, #18)', (tester) async {
    await afficher(tester);

    expect(find.text('FAUSSE PAGE'), findsOneWidget);
    expect(find.byTooltip(Textes.afficherCommandesNavigateur), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text(Textes.enregistrerCeChapitre), findsNothing);
    expect(find.text(Textes.retourAuTitre), findsNothing);
    expect(modesSysteme.last, modeLecture);

    // La bulle ouvre les commandes et rend les barres du système.
    await ouvrirCommandes(tester);
    expect(find.text(Textes.retourAuTitre), findsOneWidget);
    expect(find.text(Textes.enregistrerCeChapitre), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip(Textes.afficherCommandesNavigateur), findsNothing);
    expect(modesSysteme.last, modeNormal);

    // « Masquer les commandes » revient au plein écran.
    await tester.tap(find.byTooltip(Textes.masquerCommandesNavigateur));
    await tester.pumpAndSettle();
    expect(find.text(Textes.enregistrerCeChapitre), findsNothing);
    expect(modesSysteme.last, modeLecture);
  });

  testWidgets('en quittant l\'écran, le mode normal du système est rendu', (
    tester,
  ) async {
    await afficher(tester);
    expect(modesSysteme.last, modeLecture);

    await tester.pumpWidget(const MaterialApp(home: Text('ailleurs')));
    expect(modesSysteme.last, modeNormal);
  });

  testWidgets('sous Windows, les barres du système ne sont pas touchées', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await afficher(tester);
    await ouvrirCommandes(tester);
    await tester.pumpWidget(const MaterialApp(home: Text('ailleurs')));

    expect(modesSysteme, isEmpty);
  });

  testWidgets('la bulle se déplace en la faisant glisser', (tester) async {
    await afficher(tester);
    final bulle = find.byTooltip(Textes.afficherCommandesNavigateur);
    final avant = tester.getCenter(bulle);

    await tester.drag(bulle, const Offset(-300, -200));
    await tester.pumpAndSettle();

    final apres = tester.getCenter(bulle);
    expect(apres.dx, lessThan(avant.dx));
    expect(apres.dy, lessThan(avant.dy));
    // Toujours dans l'écran, même glissée trop loin.
    await tester.drag(bulle, const Offset(5000, 5000));
    await tester.pumpAndSettle();
    final bord = tester.getBottomRight(bulle);
    expect(bord.dx, lessThanOrEqualTo(1000));
    expect(bord.dy, lessThanOrEqualTo(800));
  });

  /// Affiche une fausse fiche de titre puis ouvre le navigateur par-dessus.
  Future<void> afficherDepuisFiche(
    WidgetTester tester, {
    Future<void> Function(Duration duree)? attendre,
  }) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    modesSysteme = observerModesSysteme(tester);
    etat = EtatNavigateur(
      service,
      adresseInitiale: adresse1,
      idTitre: 1,
      serviceBibliotheque: bibliotheque,
      attendre: attendre ?? (_) async {},
      maintenant: () => DateTime(2026, 12, 4),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => ChangeNotifierProvider<EtatNavigateur>.value(
                    value: etat,
                    child: EcranNavigateur(
                      constructeurVueWeb: (p) {
                        parametres = p;
                        return _FausseVueWeb(p, page);
                      },
                    ),
                  ),
                ),
              ),
              child: const Text('FICHE DU TITRE'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('FICHE DU TITRE'));
    await tester.pump();
    await tester.pump();
    parametres.surProgression(100);
    await tester.pumpAndSettle();
    expect(find.byType(EcranNavigateur), findsOneWidget);
  }

  testWidgets('« Retour au titre » ferme le navigateur', (tester) async {
    await afficherDepuisFiche(tester);

    await ouvrirCommandes(tester);
    await tester.tap(find.text(Textes.retourAuTitre));
    await tester.pumpAndSettle();

    expect(find.byType(EcranNavigateur), findsNothing);
    expect(find.text('FICHE DU TITRE'), findsOneWidget);
    expect(modesSysteme.last, modeNormal);
  });

  testWidgets('« Retour au titre » pendant un enregistrement : confirmation, '
      'puis annulation de l\'enregistrement', (tester) async {
    final jamais = Completer<void>();
    await afficherDepuisFiche(tester, attendre: (_) => jamais.future);
    parametres.surFinChargement(adresse1);
    await tester.pumpAndSettle();
    page.images['https://img.test/1.png'] = octetsPng;
    page.images['https://img.test/2.png'] = octetsPng;
    await ouvrirCommandes(tester);
    await tester.tap(find.text(Textes.enregistrerCeChapitre));
    await tester.pump();
    await tester.pump();
    expect(etat.estEnEnregistrement, isTrue);

    // « Continuer l'enregistrement » : rien ne change.
    await tester.tap(find.text(Textes.retourAuTitre));
    await tester.pump();
    expect(
      find.text(Textes.confirmationQuitterPendantEnregistrement),
      findsOneWidget,
    );
    await tester.tap(find.text(Textes.continuerEnregistrement));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(etat.estEnEnregistrement, isTrue);
    expect(find.byType(EcranNavigateur), findsOneWidget);

    // « Quitter » : enregistrement annulé, retour à la fiche.
    await tester.tap(find.text(Textes.retourAuTitre));
    await tester.pump();
    await tester.tap(find.text(Textes.quitterNavigateur));
    await tester.pumpAndSettle();
    expect(find.byType(EcranNavigateur), findsNothing);
    expect(find.text('FICHE DU TITRE'), findsOneWidget);
    expect(service.nombreEnregistrements, 0);
  });

  testWidgets('ouvert sans titre : « Fermer le navigateur »', (tester) async {
    await afficher(tester, idTitre: null);
    await ouvrirCommandes(tester);

    expect(find.text(Textes.retourAuTitre), findsNothing);
    expect(find.text(Textes.fermerNavigateur), findsOneWidget);
  });

  testWidgets('enregistrement en cours, commandes fermées : bandeau discret '
      'avec la progression et « Annuler »', (tester) async {
    // Le délai entre deux images du même site ne finit jamais : seul
    // « Annuler » arrête l'enregistrement.
    final jamais = Completer<void>();
    await afficher(tester, attendre: (_) => jamais.future);
    parametres.surFinChargement(adresse1);
    await tester.pumpAndSettle();
    page.images['https://img.test/1.png'] = octetsPng;
    page.images['https://img.test/2.png'] = octetsPng;

    await ouvrirCommandes(tester);
    await tester.tap(find.text(Textes.enregistrerCeChapitre));
    await tester.pump();
    await tester.pump();
    expect(etat.estEnEnregistrement, isTrue);
    await tester.tap(find.byTooltip(Textes.masquerCommandesNavigateur));
    await tester.pump();

    final progression = find.textContaining('Enregistrement : page');
    expect(find.text(Textes.enregistrerCeChapitre), findsNothing);
    expect(progression, findsOneWidget);
    // Anneau d'avancement autour de la bulle.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.text(Textes.annuler));
    await tester.pumpAndSettle();
    expect(etat.estEnEnregistrement, isFalse);
    expect(service.nombreEnregistrements, 0);
    expect(progression, findsNothing);
  });

  testWidgets('chapitre reconnu : repère et enregistrement', (tester) async {
    await afficher(tester);
    expect(find.text('FAUSSE PAGE'), findsOneWidget);
    expect(parametres.adresseInitiale, adresse1);

    parametres.surFinChargement(adresse1);
    await tester.pumpAndSettle();
    await ouvrirCommandes(tester);
    expect(
      find.text(
        Textes.repereChapitreWeb(
          numero: 1,
          nomTitre: 'Mon titre',
          estLu: false,
        ),
      ),
      findsOneWidget,
    );

    page.images['https://img.test/1.png'] = octetsPng;
    await tester.tap(find.text(Textes.enregistrerCeChapitre));
    await tester.pumpAndSettle();

    expect(service.nombreEnregistrements, 1);
    expect(find.text(Textes.chapitreWebEnregistre), findsOneWidget);
    expect(
      find.text(
        Textes.repereChapitreWeb(
          numero: 1,
          nomTitre: 'Mon titre',
          estLu: false,
          estTelecharge: true,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('images protégées : message clair du service', (tester) async {
    await afficher(tester);
    parametres.surFinChargement(adresse1);
    await tester.pumpAndSettle();
    page.canvas = 2;

    await ouvrirCommandes(tester);
    await tester.tap(find.text(Textes.enregistrerCeChapitre));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Ce site protège ses images : elles ne peuvent pas être '
        'enregistrées.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('page non reconnue : explication et bouton grisé', (
    tester,
  ) async {
    await afficher(tester);
    parametres.surAdresse('https://site.test/accueil');
    await tester.pumpAndSettle();
    await ouvrirCommandes(tester);

    expect(find.text(Textes.pageNonReconnue), findsOneWidget);
    final bouton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(Textes.enregistrerCeChapitre),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(bouton.onPressed, isNull);
  });

  testWidgets('barre d\'adresse : adresse suivie, saisie ouverte ou refusée', (
    tester,
  ) async {
    await afficher(tester);
    parametres.surAdresse('https://site.test/autre');
    await tester.pumpAndSettle();
    await ouvrirCommandes(tester);
    expect(find.text('https://site.test/autre'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'deux mots');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.text(Textes.adresseNavigateurInvalide), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'exemple.com');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(page.chargees, <String>['https://exemple.com']);
  });

  testWidgets('navigation : précédente active selon l\'historique, '
      'recharger', (tester) async {
    await afficher(tester);
    parametres.surAdresse(adresse1);
    await tester.pumpAndSettle();
    await ouvrirCommandes(tester);

    await tester.tap(find.byTooltip(Textes.pagePrecedente));
    await tester.tap(find.byTooltip(Textes.rechargerPage));
    await tester.pump();
    expect(page.commandes, <String>['reculer', 'recharger']);
    // Page suivante : pas d'historique en avant.
    final suivante = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.arrow_forward),
    );
    expect(suivante.onPressed, isNull);
    expect(find.byTooltip(Textes.ouvrirNavigateurExterne), findsOneWidget);
  });

  testWidgets('erreur de chargement : message et « Réessayer »', (
    tester,
  ) async {
    await afficher(tester);
    parametres.surErreur('Hôte introuvable');
    await tester.pumpAndSettle();

    expect(
      find.text(Textes.erreurChargementPage('Hôte introuvable')),
      findsOneWidget,
    );
    await tester.tap(find.text(Textes.reessayer));
    await tester.pump();
    expect(page.commandes, <String>['recharger']);
  });

  testWidgets('écran étroit : recharger et navigateur externe dans le menu', (
    tester,
  ) async {
    await afficher(tester, largeur: 400);
    await ouvrirCommandes(tester);
    expect(find.byTooltip(Textes.rechargerPage), findsNothing);

    await tester.tap(find.byTooltip(Textes.autresActions));
    await tester.pumpAndSettle();
    expect(find.text(Textes.ouvrirNavigateurExterne), findsOneWidget);
    await tester.tap(find.text(Textes.rechargerPage));
    await tester.pumpAndSettle();
    expect(page.commandes, <String>['recharger']);
  });

  testWidgets('sans navigateur intégré (Linux) : jamais d\'écran intégré', (
    tester,
  ) async {
    forcerNavigateurIntegrePossible = false;
    addTearDown(() => forcerNavigateurIntegrePossible = null);
    await tester.pumpWidget(
      Provider<FabriqueEtatNavigateur>(
        create: (_) => FabriqueEtatNavigateur(service),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => EcranNavigateur.ouvrir(context, adresse1),
                child: Text(
                  EcranNavigateur.estDisponible(context) ? 'oui' : 'non',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('non'), findsOneWidget);
    await tester.tap(find.text('non'));
    await tester.pumpAndSettle();
    expect(find.byType(EcranNavigateur), findsNothing);
  });
}

// Tickets #9 et #10 (interface) : après l'ajout d'un titre ou d'un site à un
// titre, fenêtre « Ajout terminé » avec l'adresse du titre retrouvée depuis
// un chapitre et le site ajouté automatiquement ; textes d'aide des champs
// d'adresse ; liste « Sources » relue. Faux services, aucun réseau.
import 'package:bibliotheque_perso/ecrans/ecran_bibliotheque.dart';
import 'package:bibliotheque_perso/ecrans/ecran_titre.dart';
import 'package:bibliotheque_perso/etat/etat_sources.dart';
import 'package:bibliotheque_perso/etat/etat_titre.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/services/service_bibliotheque.dart';
import 'package:bibliotheque_perso/widgets/confirmation_ajout.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';
import '../widgets/outils_sections_pliables.dart';

void main() {
  late FauxServiceBibliotheque service;

  const urlTitre = 'https://scans.exemple/manga/shinigami/';
  const urlChapitre = 'https://scans.exemple/manga/shinigami/chapitre-3/';
  const madara = Source(
    id: 7,
    nom: 'Scans Exemple',
    urlBase: 'https://scans.exemple',
    typeSource: TypeSource.madara,
  );
  final texteSite = Textes.siteAjouteAutomatiquement(
    'Scans Exemple',
    ServiceBibliotheque.nomTypeSource(TypeSource.madara),
  );

  setUp(() {
    service = FauxServiceBibliotheque();
  });

  /// Liste des sources de l'application affichée.
  List<Source> sourcesAffichees(WidgetTester tester) =>
      Provider.of<EtatSources>(
        tester.element(find.byType(Scaffold).first),
        listen: false,
      ).sources;

  group('ajout d\'un titre', () {
    Future<void> afficher(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        envelopper(const EcranBibliotheque(), bibliotheque: service),
      );
      await tester.pumpAndSettle();
    }

    Future<void> ajouter(WidgetTester tester, String url) async {
      await tester.tap(
        find.widgetWithText(FloatingActionButton, Textes.boutonAjouterTitre),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, Textes.champUrlTitre),
        url,
      );
      await tester.tap(find.widgetWithText(FilledButton, Textes.ajouter));
      await tester.pumpAndSettle();
    }

    testWidgets('le champ précise : page du titre ou d\'un chapitre', (
      tester,
    ) async {
      await afficher(tester);
      await tester.tap(
        find.widgetWithText(FloatingActionButton, Textes.boutonAjouterTitre),
      );
      await tester.pumpAndSettle();
      expect(find.text(Textes.precisionUrlTitre), findsOneWidget);
    });

    testWidgets('ajout ordinaire : message temporaire, pas de fenêtre', (
      tester,
    ) async {
      await afficher(tester);
      await ajouter(tester, urlTitre);
      expect(find.byType(FenetreConfirmationAjout), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('adresse d\'un chapitre et site ajouté : fenêtre avec les deux '
        'précisions, Sources relue', (tester) async {
      service.urlTitreRetrouvee = urlTitre;
      service.siteAjouteAutomatiquement = madara;
      await afficher(tester);
      expect(sourcesAffichees(tester), isEmpty);
      await ajouter(tester, urlChapitre);

      expect(find.byType(FenetreConfirmationAjout), findsOneWidget);
      expect(find.text(Textes.ajoutTermine), findsOneWidget);
      expect(find.textContaining('ajouté : '), findsOneWidget);
      expect(
        find.text(Textes.titreRetrouveDepuisChapitre(urlTitre)),
        findsOneWidget,
      );
      expect(find.text(texteSite), findsOneWidget);
      expect(sourcesAffichees(tester).map((s) => s.id), <int>[7]);

      await tester.tap(find.widgetWithText(FilledButton, Textes.fermer));
      await tester.pumpAndSettle();
      expect(find.byType(FenetreConfirmationAjout), findsNothing);
    });

    testWidgets('adresse d\'un chapitre seule : fenêtre sans site ajouté', (
      tester,
    ) async {
      service.urlTitreRetrouvee = urlTitre;
      await afficher(tester);
      await ajouter(tester, urlChapitre);
      expect(
        find.text(Textes.titreRetrouveDepuisChapitre(urlTitre)),
        findsOneWidget,
      );
      expect(find.textContaining('ajouté automatiquement'), findsNothing);
    });

    testWidgets(
      'titre déjà présent depuis un chapitre : fenêtre, puis la fiche',
      (tester) async {
        service.sources.add(
          const Source(
            id: 1,
            nom: 'MangaDex',
            urlBase: 'https://mangadex.org',
            typeSource: TypeSource.mangaDex,
          ),
        );
        service.ajouterTitreDeTest('Shinigami', idSource: 1);
        service.idTitreDejaPresent = 1;
        service.urlTitreRetrouvee = urlTitre;
        await afficher(tester);
        await ajouter(tester, urlChapitre);
        expect(find.text(Textes.titreDejaPresent), findsOneWidget);
        expect(find.byType(EcranTitre), findsNothing);

        await tester.tap(find.widgetWithText(FilledButton, Textes.fermer));
        await tester.pumpAndSettle();
        expect(find.byType(EcranTitre), findsOneWidget);
      },
    );
  });

  group('ajout d\'un site à un titre', () {
    Future<void> afficherFiche(WidgetTester tester) async {
      service.sources.add(
        const Source(
          id: 1,
          nom: 'MangaDex',
          urlBase: 'https://mangadex.org',
          typeSource: TypeSource.mangaDex,
        ),
      );
      service.ajouterTitreDeTest('Shinigami', idSource: 1);
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        envelopper(
          ChangeNotifierProvider<EtatTitre>(
            create: (_) => EtatTitre(service, 1)..charger(),
            child: const EcranTitre(),
          ),
          bibliotheque: service,
        ),
      );
      await tester.pumpAndSettle();
      await basculerSitesDuTitre(tester);
      await tester.tap(find.text(Textes.ajouterAutreSite));
      await tester.pumpAndSettle();
    }

    testWidgets('l\'explication cite les chapitres et l\'ajout automatique', (
      tester,
    ) async {
      await afficherFiche(tester);
      final explication = Textes.explicationAjoutSite('Shinigami');
      expect(find.text(explication), findsOneWidget);
      expect(explication, contains("d'un de ses chapitres"));
      expect(explication, contains('ajouté automatiquement'));
    });

    testWidgets('site ajouté depuis un chapitre : fenêtre, Sources relue', (
      tester,
    ) async {
      service.urlTitreRetrouvee = urlTitre;
      service.siteAjouteAutomatiquement = madara;
      await afficherFiche(tester);
      await tester.enterText(find.byType(TextField), urlChapitre);
      await tester.tap(find.widgetWithText(FilledButton, Textes.ajouter));
      await tester.pumpAndSettle();

      expect(find.byType(FenetreConfirmationAjout), findsOneWidget);
      expect(find.text(Textes.siteAjouteAuTitre(0)), findsOneWidget);
      expect(
        find.text(Textes.titreRetrouveDepuisChapitre(urlTitre)),
        findsOneWidget,
      );
      expect(find.text(texteSite), findsOneWidget);
      expect(sourcesAffichees(tester).map((s) => s.id), contains(7));
    });
  });
}

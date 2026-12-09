// Version 0.7.1 : écran « Lus récemment » (ticket #19), ajout d'un site par
// API, identifiants d'API dans l'onglet Sources, option d'export des
// identifiants et bilan d'import. Faux services, aucun réseau.
import 'package:bibliotheque_perso/ecrans/ecran_ajout_site.dart';
import 'package:bibliotheque_perso/ecrans/ecran_bibliotheque.dart';
import 'package:bibliotheque_perso/ecrans/ecran_lecteur.dart';
import 'package:bibliotheque_perso/ecrans/ecran_lus_recemment.dart';
import 'package:bibliotheque_perso/ecrans/ecran_parametres.dart';
import 'package:bibliotheque_perso/ecrans/ecran_sources.dart';
import 'package:bibliotheque_perso/ecrans/ecran_titre.dart';
import 'package:bibliotheque_perso/etat/etat_export.dart';
import 'package:bibliotheque_perso/etat/etat_lus_recemment.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/widgets/dialogue_import.dart';
import 'package:bibliotheque_perso/widgets/envoi_fichier_export.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/outils_tests_etat.dart';
import '../widgets/outils_sections_pliables.dart';

void main() {
  late FauxServiceBibliotheque bibliotheque;
  late FauxServiceTelechargement telechargement;

  setUp(() {
    bibliotheque = FauxServiceBibliotheque();
    telechargement = FauxServiceTelechargement(bibliotheque);
  });

  void agrandirFenetre(WidgetTester tester, {double hauteur = 1200}) {
    tester.view.physicalSize = Size(900, hauteur);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('Textes.dateOuvertureRelative', () {
    final maintenant = DateTime(2026, 12, 8, 15, 30);
    test('minutes et heures le même jour', () {
      expect(
        Textes.dateOuvertureRelative(
          maintenant.subtract(const Duration(seconds: 20)),
          maintenant,
        ),
        "à l'instant",
      );
      expect(
        Textes.dateOuvertureRelative(
          maintenant.subtract(const Duration(minutes: 5)),
          maintenant,
        ),
        'il y a 5 min',
      );
      expect(
        Textes.dateOuvertureRelative(DateTime(2026, 12, 8, 13, 10), maintenant),
        'il y a 2 h',
      );
    });

    test('hier, jours, date ; date à venir', () {
      expect(
        Textes.dateOuvertureRelative(DateTime(2026, 12, 7, 23), maintenant),
        'hier',
      );
      expect(
        Textes.dateOuvertureRelative(DateTime(2026, 12, 5, 10), maintenant),
        'il y a 3 jours',
      );
      expect(
        Textes.dateOuvertureRelative(DateTime(2026, 11, 20), maintenant),
        '20/11/2026',
      );
      expect(
        Textes.dateOuvertureRelative(
          maintenant.add(const Duration(hours: 1)),
          maintenant,
        ),
        "à l'instant",
      );
    });
  });

  group('Écran « Lus récemment »', () {
    final maintenant = DateTime(2026, 12, 8, 15, 30);

    void preparerTitres() {
      bibliotheque
        ..ajouterTitreDeTest(
          'Alpha',
          chapitres: const <Chapitre>[
            Chapitre(id: 1, urlChapitre: 'a1', nom: 'Un', numero: 1),
          ],
        )
        ..ajouterTitreDeTest(
          'Beta',
          chapitres: const <Chapitre>[
            Chapitre(id: 2, urlChapitre: 'b1', nom: '', numero: 7),
          ],
        );
      telechargement.ajouterChapitreTelecharge(1, nombrePages: 1);
      bibliotheque.ouvertures
        ..[1] = DateTime(2026, 12, 7, 20).toUtc()
        ..[2] = DateTime(2026, 12, 8, 13, 10).toUtc();
    }

    Future<void> afficher(WidgetTester tester) async {
      agrandirFenetre(tester);
      await tester.pumpWidget(
        envelopper(
          ChangeNotifierProvider<EtatLusRecemment>(
            create: (_) => EtatLusRecemment(
              bibliotheque,
              serviceTelechargement: telechargement,
              maintenant: () => maintenant,
            )..charger(),
            child: const EcranLusRecemment(),
          ),
          bibliotheque: bibliotheque,
          telechargement: telechargement,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('le bouton horloge de la Bibliothèque ouvre l\'écran', (
      tester,
    ) async {
      agrandirFenetre(tester);
      await tester.pumpWidget(
        envelopper(
          const EcranBibliotheque(),
          bibliotheque: bibliotheque,
          telechargement: telechargement,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(Textes.lusRecemment));
      await tester.pumpAndSettle();

      expect(find.byType(EcranLusRecemment), findsOneWidget);
      // Bibliothèque vide : état vide clair.
      expect(find.text(Textes.lusRecemmentVide), findsOneWidget);
    });

    testWidgets('titre, chapitre et date relative, du plus récent au plus '
        'ancien', (tester) async {
      preparerTitres();
      await afficher(tester);

      final beta = find.text('Beta');
      final alpha = find.text('Alpha');
      expect(beta, findsOneWidget);
      expect(alpha, findsOneWidget);
      expect(tester.getTopLeft(beta).dy, lessThan(tester.getTopLeft(alpha).dy));
      expect(
        find.text(Textes.ligneLuRecemment('Chapitre 7', 'il y a 2 h')),
        findsOneWidget,
      );
      expect(find.text(Textes.ligneLuRecemment('Un', 'hier')), findsOneWidget);
      // Reprise directe seulement pour le chapitre téléchargé (Alpha).
      expect(find.byTooltip(Textes.reprendreLecture), findsOneWidget);
    });

    testWidgets('chargement puis erreur avec « Réessayer »', (tester) async {
      bibliotheque.erreurLecture = const ErreurBaseDeDonnees('Disque plein');
      await afficher(tester);
      expect(find.textContaining(Textes.erreurBaseDeDonnees), findsOneWidget);

      bibliotheque.erreurLecture = null;
      await tester.tap(find.text(Textes.reessayer));
      await tester.pumpAndSettle();
      expect(find.text(Textes.lusRecemmentVide), findsOneWidget);
    });

    testWidgets('toucher une ligne ouvre la fiche du titre', (tester) async {
      preparerTitres();
      await afficher(tester);

      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(find.byType(EcranTitre), findsOneWidget);
    });

    testWidgets('« Reprendre la lecture » ouvre le lecteur', (tester) async {
      preparerTitres();
      await afficher(tester);

      await tester.tap(find.byTooltip(Textes.reprendreLecture));
      await tester.pumpAndSettle();
      expect(find.byType(EcranLecteur), findsOneWidget);
    });

    testWidgets('« Effacer l\'historique » demande confirmation', (
      tester,
    ) async {
      preparerTitres();
      await afficher(tester);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.effacerHistorique));
      await tester.pumpAndSettle();
      expect(find.text(Textes.confirmationEffacerHistorique), findsOneWidget);

      // Annuler : rien n'est effacé.
      await tester.tap(find.text(Textes.annuler));
      await tester.pumpAndSettle();
      expect(bibliotheque.ouvertures, hasLength(2));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.effacerHistorique));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, Textes.effacer));
      await tester.pumpAndSettle();

      expect(bibliotheque.ouvertures, isEmpty);
      expect(find.text(Textes.historiqueEfface), findsOneWidget);
      expect(find.text(Textes.lusRecemmentVide), findsOneWidget);
      // Liste vide : le menu est désactivé.
      final menu = tester.widget<PopupMenuButton<Object?>>(
        find.byWidgetPredicate((widget) => widget is PopupMenuButton),
      );
      expect(menu.enabled, isFalse);
    });
  });

  group('Ajout d\'un site par API', () {
    late FauxServiceAjoutSite ajoutSite;

    setUp(() => ajoutSite = FauxServiceAjoutSite(bibliotheque));

    Future<void> afficher(WidgetTester tester) async {
      agrandirFenetre(tester, hauteur: 2000);
      await tester.pumpWidget(
        envelopper(
          const EcranAjoutSite(),
          bibliotheque: bibliotheque,
          ajoutSite: ajoutSite,
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder champ(String libelle) => find.widgetWithText(TextFormField, libelle);

    testWidgets('le bouton affiche puis retire les champs', (tester) async {
      await afficher(tester);
      expect(champ(Textes.champNomEnTete), findsNothing);

      await tester.tap(find.text(Textes.ajouterSiteParApi));
      await tester.pumpAndSettle();
      expect(champ(Textes.champNomEnTete), findsOneWidget);
      expect(champ(Textes.champValeurApi), findsOneWidget);
      expect(find.text(Textes.aideNomEnTete), findsOneWidget);

      await tester.tap(find.text(Textes.retirerIdentifiantsApi));
      await tester.pumpAndSettle();
      expect(champ(Textes.champNomEnTete), findsNothing);
    });

    testWidgets('valeur masquée ; le bouton œil la montre', (tester) async {
      await afficher(tester);
      await tester.tap(find.text(Textes.ajouterSiteParApi));
      await tester.pumpAndSettle();

      TextField valeur() => tester.widget<TextField>(
        find.descendant(
          of: champ(Textes.champValeurApi),
          matching: find.byType(TextField),
        ),
      );
      expect(valeur().obscureText, isTrue);
      await tester.tap(find.byTooltip(Textes.afficherValeur));
      await tester.pump();
      expect(valeur().obscureText, isFalse);
      await tester.tap(find.byTooltip(Textes.masquerValeur));
      await tester.pump();
      expect(valeur().obscureText, isTrue);
    });

    testWidgets('saisies refusées : messages sous les champs, aucun ajout', (
      tester,
    ) async {
      await afficher(tester);
      await tester.enterText(
        champ(Textes.champUrlSite),
        'https://api.exemple.test',
      );
      await tester.tap(find.text(Textes.ajouterSiteParApi));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, Textes.ajouter));
      await tester.pumpAndSettle();
      expect(find.text(Textes.champObligatoire), findsOneWidget);
      expect(find.text(Textes.erreurValeurApiVide), findsOneWidget);

      await tester.enterText(champ(Textes.champNomEnTete), 'Mauvais nom');
      await tester.enterText(champ(Textes.champValeurApi), 'secret');
      await tester.tap(find.widgetWithText(FilledButton, Textes.ajouter));
      await tester.pumpAndSettle();
      expect(
        find.textContaining("n'est pas un nom d'en-tête HTTP valide"),
        findsOneWidget,
      );
      expect(ajoutSite.dernierAppel, isNull);
    });

    testWidgets('l\'ajout transmet les identifiants au service', (
      tester,
    ) async {
      await afficher(tester);
      await tester.enterText(
        champ(Textes.champUrlSite),
        'https://api.exemple.test',
      );
      await tester.tap(find.text(Textes.ajouterSiteParApi));
      await tester.pumpAndSettle();
      await tester.enterText(champ(Textes.champNomEnTete), 'X-API-Key');
      await tester.enterText(champ(Textes.champValeurApi), 'cle-secrete');
      await tester.tap(find.widgetWithText(FilledButton, Textes.ajouter));
      await tester.pumpAndSettle();

      expect(
        ajoutSite.dernierIdentifiantsApi,
        const IdentifiantsApi(nomEnTete: 'X-API-Key', valeur: 'cle-secrete'),
      );
      expect(find.byType(EcranAjoutSite), findsNothing);
    });

    testWidgets('sans les champs d\'API, aucun identifiant transmis', (
      tester,
    ) async {
      await afficher(tester);
      await tester.enterText(
        champ(Textes.champUrlSite),
        'https://site.exemple.test',
      );
      await tester.tap(find.widgetWithText(FilledButton, Textes.ajouter));
      await tester.pumpAndSettle();
      expect(ajoutSite.dernierAppel, isNotNull);
      expect(ajoutSite.dernierIdentifiantsApi, isNull);
    });
  });

  group('Onglet Sources : identifiants d\'API', () {
    late FauxServiceAjoutSite ajoutSite;
    const secret = 'abcdefghijklmnop';

    setUp(() {
      ajoutSite = FauxServiceAjoutSite(bibliotheque);
      bibliotheque.sources.addAll(const <Source>[
        Source(
          id: 1,
          nom: 'Site API',
          urlBase: 'https://api.exemple.test',
          typeSource: TypeSource.generique,
        ),
        Source(
          id: 2,
          nom: 'Site simple',
          urlBase: 'https://simple.exemple.test',
          typeSource: TypeSource.generique,
        ),
      ]);
      ajoutSite.identifiantsApi[1] = const IdentifiantsApi(
        nomEnTete: 'X-API-Key',
        valeur: secret,
      );
    });

    Future<void> afficher(WidgetTester tester) async {
      agrandirFenetre(tester);
      await tester.pumpWidget(
        envelopper(
          const EcranSources(),
          bibliotheque: bibliotheque,
          ajoutSite: ajoutSite,
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder boutonCle(String nomSite) => find.descendant(
      of: find.widgetWithText(ListTile, nomSite),
      matching: find.byTooltip(Textes.gererIdentifiantsApi),
    );

    testWidgets('identifiants masqués dans la liste, jamais la valeur', (
      tester,
    ) async {
      await afficher(tester);
      expect(
        find.textContaining(
          Textes.identifiantsApiMasques('X-API-Key', 'abc…nop'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining(secret), findsNothing);
      expect(boutonCle('Site API'), findsOneWidget);
      expect(boutonCle('Site simple'), findsOneWidget);
    });

    testWidgets('modifier : nom prérempli, valeur vide gardée', (tester) async {
      await afficher(tester);
      await tester.tap(boutonCle('Site API'));
      await tester.pumpAndSettle();

      expect(find.text(Textes.identifiantsApi), findsOneWidget);
      expect(find.textContaining(secret), findsNothing);
      expect(find.text(Textes.aideValeurApiModification), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, Textes.champNomEnTete),
        'Authorization',
      );
      await tester.tap(find.widgetWithText(FilledButton, Textes.enregistrer));
      await tester.pumpAndSettle();

      expect(
        ajoutSite.identifiantsApi[1],
        const IdentifiantsApi(nomEnTete: 'Authorization', valeur: secret),
      );
      expect(
        find.text(Textes.identifiantsApiEnregistres('Site API')),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          Textes.identifiantsApiMasques('Authorization', 'abc…nop'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('site sans identifiants : la valeur est obligatoire', (
      tester,
    ) async {
      await afficher(tester);
      await tester.tap(boutonCle('Site simple'));
      await tester.pumpAndSettle();

      expect(find.text(Textes.aucunIdentifiantApi), findsOneWidget);
      expect(find.text(Textes.effacerIdentifiantsApi), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, Textes.champNomEnTete),
        'X-API-Key',
      );
      await tester.tap(find.widgetWithText(FilledButton, Textes.enregistrer));
      await tester.pumpAndSettle();
      expect(find.text(Textes.erreurValeurApiVide), findsOneWidget);
      expect(ajoutSite.identifiantsApi.containsKey(2), isFalse);

      await tester.enterText(
        find.widgetWithText(TextFormField, Textes.champValeurApi),
        'nouvelle-cle',
      );
      await tester.tap(find.widgetWithText(FilledButton, Textes.enregistrer));
      await tester.pumpAndSettle();
      expect(ajoutSite.identifiantsApi[2]!.valeur, 'nouvelle-cle');
    });

    testWidgets('effacer après confirmation', (tester) async {
      await afficher(tester);
      await tester.tap(boutonCle('Site API'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.effacerIdentifiantsApi));
      await tester.pumpAndSettle();

      expect(
        find.text(Textes.confirmationEffacerIdentifiantsApi('Site API')),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, Textes.effacer));
      await tester.pumpAndSettle();

      expect(ajoutSite.identifiantsApi, isEmpty);
      expect(
        find.text(Textes.identifiantsApiEffaces('Site API')),
        findsOneWidget,
      );
      expect(find.textContaining("Identifiants d'API :"), findsNothing);
    });
  });

  group('Export et import : identifiants d\'API', () {
    late FauxServiceExport export;

    setUp(() => export = FauxServiceExport()..nombreIdentifiantsApi = 3);

    Future<void> afficher(
      WidgetTester tester, {
      EnvoiFichierExport? envoi,
    }) async {
      agrandirFenetre(tester, hauteur: 4000);
      final ecran = envelopper(
        const EcranParametres(),
        bibliotheque: bibliotheque,
        export: export,
      );
      await tester.pumpWidget(
        envoi == null
            ? ecran
            : Provider<EnvoiFichierExport>.value(value: envoi, child: ecran),
      );
      await tester.pump();
      await tester.pump();
      await deplierParametres(tester);
    }

    final caseIdentifiants = find.byKey(
      const ValueKey<String>('case.inclureIdentifiantsApi'),
    );

    testWidgets('case décochée par défaut ; avertissement visible une fois '
        'cochée ; rappel après l\'export', (tester) async {
      await afficher(tester);
      expect(caseIdentifiants, findsOneWidget);
      expect(tester.widget<CheckboxListTile>(caseIdentifiants).value, isFalse);
      expect(
        find.text(Textes.avertissementIdentifiantsApiExport),
        findsNothing,
      );

      // Export sans l'option : aucun rappel.
      await tester.tap(find.text(Textes.exporterTitresEtSites));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(Textes.rappelIdentifiantsApiExport(3)),
        findsNothing,
      );
      await tester.tap(find.text(Textes.fermer));
      await tester.pumpAndSettle();

      await tester.ensureVisible(caseIdentifiants);
      await tester.tap(caseIdentifiants);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(caseIdentifiants).value, isTrue);
      expect(
        find.text(Textes.avertissementIdentifiantsApiExport),
        findsOneWidget,
      );

      await tester.tap(find.text(Textes.exporterTitresEtSites));
      await tester.pumpAndSettle();
      expect(export.inclureIdentifiantsApiRecus, <bool>[false, true]);
      expect(find.text(Textes.rappelIdentifiantsApiExport(3)), findsOneWidget);
    });

    testWidgets('Android : rappel dans la boîte « Export prêt »', (
      tester,
    ) async {
      await afficher(
        tester,
        envoi: EnvoiFichierExport(
          envoyer: ({required chemin}) async => true,
          estNecessaire: true,
        ),
      );
      await tester.ensureVisible(caseIdentifiants);
      await tester.tap(caseIdentifiants);
      await tester.pumpAndSettle();
      await tester.tap(find.text(Textes.exporterTitresEtSites));
      await tester.pumpAndSettle();

      expect(find.text(Textes.exportPret), findsOneWidget);
      expect(find.text(Textes.rappelIdentifiantsApiExport(3)), findsOneWidget);
    });

    testWidgets('le bilan d\'import mentionne les identifiants restaurés', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: DialogueBilanImport(
            resultat: ResultatImport(
              versionFormat: 4,
              titresAjoutes: 1,
              identifiantsApiRestaures: 2,
            ),
          ),
        ),
      );
      expect(
        find.textContaining("Identifiants d'API restaurés pour 2 sites"),
        findsOneWidget,
      );
    });
  });
}

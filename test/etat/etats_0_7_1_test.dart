// Version 0.7.1 : états de « Lus récemment » (ticket #19), enregistrement
// des ouvertures (lecteur, fiche), identifiants d'API des sites et option
// d'export des identifiants. Faux services, aucun réseau.
import 'package:bibliotheque_perso/etat/description_erreur.dart';
import 'package:bibliotheque_perso/etat/etat_export.dart';
import 'package:bibliotheque_perso/etat/etat_lecteur.dart';
import 'package:bibliotheque_perso/etat/etat_lus_recemment.dart';
import 'package:bibliotheque_perso/etat/etat_sources.dart';
import 'package:bibliotheque_perso/etat/etat_titre.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outils_tests_etat.dart';

void main() {
  late FauxServiceBibliotheque bibliotheque;
  late FauxServiceTelechargement telechargement;

  setUp(() {
    bibliotheque = FauxServiceBibliotheque();
    telechargement = FauxServiceTelechargement(bibliotheque);
  });

  /// Deux titres de deux chapitres (1, 2 puis 3, 4) ; le chapitre 1 est
  /// téléchargé.
  void preparerTitres() {
    bibliotheque
      ..ajouterTitreDeTest(
        'Alpha',
        chapitres: const <Chapitre>[
          Chapitre(id: 1, urlChapitre: 'a1', nom: 'Un', numero: 1),
          Chapitre(id: 2, urlChapitre: 'a2', nom: 'Deux', numero: 2),
        ],
      )
      ..ajouterTitreDeTest(
        'Beta',
        chapitres: const <Chapitre>[
          Chapitre(id: 3, urlChapitre: 'b1', nom: '', numero: 1),
          Chapitre(id: 4, urlChapitre: 'b2', nom: '', numero: 2),
        ],
      );
    telechargement.ajouterChapitreTelecharge(1, nombrePages: 2);
  }

  group('EtatLusRecemment', () {
    test(
      'charge un chapitre par titre, du plus récent au plus ancien',
      () async {
        preparerTitres();
        bibliotheque.ouvertures
          ..[1] = DateTime.utc(2026, 12, 8, 9)
          ..[2] = DateTime.utc(2026, 12, 8, 10)
          ..[3] = DateTime.utc(2026, 12, 8, 11);
        final etat = EtatLusRecemment(
          bibliotheque,
          serviceTelechargement: telechargement,
        );
        addTearDown(etat.dispose);
        expect(etat.estCharge, isFalse);

        await etat.charger();

        expect(etat.estCharge, isTrue);
        expect(etat.erreur, isNull);
        expect(etat.estVide, isFalse);
        expect(
          <String>[for (final e in etat.elements) e.nomTitre],
          <String>['Beta', 'Alpha'],
        );
        // Pour Alpha, le chapitre 2 (ouvert après le 1).
        expect(etat.elements.last.chapitre.id, 2);
      },
    );

    test('historique vide', () async {
      preparerTitres();
      final etat = EtatLusRecemment(bibliotheque);
      addTearDown(etat.dispose);
      await etat.charger();
      expect(etat.estVide, isTrue);
    });

    test('erreur de lecture, puis réessai réussi', () async {
      bibliotheque.erreurLecture = const ErreurBaseDeDonnees('Disque plein');
      final etat = EtatLusRecemment(bibliotheque);
      addTearDown(etat.dispose);
      await etat.charger();
      expect(etat.erreur?.nature, NatureErreur.baseDeDonnees);
      expect(etat.estVide, isFalse);

      bibliotheque.erreurLecture = null;
      await etat.charger();
      expect(etat.erreur, isNull);
      expect(etat.estVide, isTrue);
    });

    test('effacer l\'historique vide la liste', () async {
      preparerTitres();
      bibliotheque.ouvertures
        ..[1] = DateTime.utc(2026, 12, 8, 9)
        ..[3] = DateTime.utc(2026, 12, 8, 11);
      final etat = EtatLusRecemment(bibliotheque);
      addTearDown(etat.dispose);
      await etat.charger();
      expect(etat.elements, hasLength(2));

      final resultat = await etat.effacerHistorique();

      expect(resultat.estReussi, isTrue);
      expect(resultat.donnee, 2);
      expect(bibliotheque.ouvertures, isEmpty);
      expect(etat.estVide, isTrue);
      expect(etat.estEnEffacement, isFalse);
    });

    test('reprise directe seulement pour un chapitre téléchargé', () async {
      preparerTitres();
      bibliotheque.ouvertures
        ..[1] = DateTime.utc(2026, 12, 8, 9)
        ..[3] = DateTime.utc(2026, 12, 8, 11);
      final etat = EtatLusRecemment(
        bibliotheque,
        serviceTelechargement: telechargement,
      );
      addTearDown(etat.dispose);
      await etat.charger();
      final beta = etat.elements.first;
      final alpha = etat.elements.last;

      expect(etat.peutReprendre(alpha), isTrue);
      expect(etat.peutReprendre(beta), isFalse);
      expect(etat.creerEtatLecteur(beta), isNull);
      final lecteur = etat.creerEtatLecteur(alpha)!;
      addTearDown(lecteur.dispose);
      expect(lecteur.idTitre, 1);

      // Sans service de téléchargement : jamais de reprise directe.
      final sansLecteur = EtatLusRecemment(bibliotheque);
      addTearDown(sansLecteur.dispose);
      expect(sansLecteur.peutReprendre(alpha), isFalse);
    });

    test('maintenant() suit l\'horloge donnée', () {
      final heure = DateTime.utc(2026, 12, 8, 15);
      final etat = EtatLusRecemment(bibliotheque, maintenant: () => heure);
      addTearDown(etat.dispose);
      expect(etat.maintenant(), heure);
    });
  });

  group('Enregistrement des ouvertures', () {
    EtatLecteur creerLecteur(int idChapitre, int idTitre) {
      final etat = EtatLecteur(
        serviceBibliotheque: bibliotheque,
        serviceTelechargement: telechargement,
        idTitre: idTitre,
        idChapitre: idChapitre,
      );
      addTearDown(etat.dispose);
      return etat;
    }

    test('le lecteur note un chapitre affiché depuis le disque', () async {
      preparerTitres();
      telechargement.ajouterChapitreTelecharge(2, nombrePages: 1);
      final etat = creerLecteur(1, 1);
      await etat.charger();
      expect(etat.nature, NatureContenu.images);
      expect(bibliotheque.ouvertures.keys, <int>[1]);

      // Chapitre suivant : noté lui aussi.
      await etat.allerAuSuivant();
      expect(bibliotheque.ouvertures.keys, containsAll(<int>[1, 2]));
    });

    test('un chapitre non téléchargé n\'est noté qu\'à l\'ouverture sur le '
        'site', () async {
      preparerTitres();
      final etat = creerLecteur(3, 2);
      await etat.charger();
      expect(etat.nature, NatureContenu.nonTelecharge);
      expect(bibliotheque.ouvertures, isEmpty);

      etat.noterOuvertureSurSite();
      await Future<void>.delayed(Duration.zero);
      expect(bibliotheque.ouvertures.keys, <int>[3]);
    });

    test('la fiche note une ouverture hors du lecteur', () async {
      preparerTitres();
      final etat = EtatTitre(bibliotheque, 2);
      addTearDown(etat.dispose);
      await etat.enregistrerOuverture(bibliotheque.chapitresParTitre[2]!.first);
      expect(bibliotheque.ouvertures.keys, <int>[3]);
    });
  });

  group('EtatSources : identifiants d\'API', () {
    late FauxServiceAjoutSite ajoutSite;
    late EtatSources etat;
    const source = Source(
      id: 1,
      nom: 'Site API',
      urlBase: 'https://api.exemple.test',
      typeSource: TypeSource.generique,
    );

    setUp(() async {
      ajoutSite = FauxServiceAjoutSite(bibliotheque);
      bibliotheque.sources.add(source);
      ajoutSite.identifiantsApi[1] = const IdentifiantsApi(
        nomEnTete: 'X-API-Key',
        valeur: 'abcdefghijklmnop',
      );
      etat = EtatSources(bibliotheque, ajoutSite);
      addTearDown(etat.dispose);
      await etat.charger();
    });

    test('seule la forme masquée est exposée', () {
      final masques = etat.identifiantsMasques(1)!;
      expect(masques.nomEnTete, 'X-API-Key');
      expect(masques.valeurMasquee, 'abc…nop');
      expect(etat.identifiantsMasques(2), isNull);
      expect(etat.identifiantsMasques(null), isNull);
    });

    test('vérification des saisies avec les règles du service', () {
      expect(
        EtatSources.erreurIdentifiantsApi('Authorization', 'Bearer x'),
        isNull,
      );
      expect(
        EtatSources.erreurIdentifiantsApi('Mauvais nom', 'x'),
        contains("n'est pas un nom d'en-tête HTTP valide"),
      );
      expect(EtatSources.erreurIdentifiantsApi('User-Agent', 'x'), isNotNull);
      expect(EtatSources.erreurIdentifiantsApi('', 'x'), isNotNull);
    });

    test('modifier : une valeur vide garde la valeur actuelle', () async {
      final resultat = await etat.enregistrerIdentifiantsApi(
        source,
        nomEnTete: 'Authorization',
        valeur: '',
      );
      expect(resultat.estReussi, isTrue);
      expect(
        ajoutSite.identifiantsApi[1],
        const IdentifiantsApi(
          nomEnTete: 'Authorization',
          valeur: 'abcdefghijklmnop',
        ),
      );
      expect(etat.identifiantsMasques(1)!.nomEnTete, 'Authorization');
    });

    test('modifier : nouvelle valeur ; refus au message clair', () async {
      var resultat = await etat.enregistrerIdentifiantsApi(
        source,
        nomEnTete: 'X-API-Key',
        valeur: 'nouvelle-valeur-secrete',
      );
      expect(resultat.estReussi, isTrue);
      expect(ajoutSite.identifiantsApi[1]!.valeur, 'nouvelle-valeur-secrete');

      resultat = await etat.enregistrerIdentifiantsApi(
        source,
        nomEnTete: 'Nom invalide',
        valeur: 'x',
      );
      expect(resultat.erreur?.nature, NatureErreur.refus);
      expect(ajoutSite.identifiantsApi[1]!.nomEnTete, 'X-API-Key');
    });

    test('effacer', () async {
      final resultat = await etat.effacerIdentifiantsApi(source);
      expect(resultat.estReussi, isTrue);
      expect(ajoutSite.identifiantsApi, isEmpty);
      expect(etat.identifiantsMasques(1), isNull);
    });

    test('l\'ajout d\'un site transmet les identifiants', () async {
      const identifiants = IdentifiantsApi(
        nomEnTete: 'Authorization',
        valeur: 'Bearer jeton',
      );
      final resultat = await etat.ajouterSite(
        'https://autre.exemple.test',
        identifiantsApi: identifiants,
      );
      expect(resultat.estReussi, isTrue);
      expect(ajoutSite.dernierIdentifiantsApi, identifiants);
    });
  });

  group('EtatExport : identifiants d\'API', () {
    test('décochée par défaut, transmise au service', () async {
      final service = FauxServiceExport()..nombreIdentifiantsApi = 2;
      final etat = EtatExport(service);
      addTearDown(etat.dispose);
      expect(etat.inclureIdentifiantsApi, isFalse);

      var resultat = await etat.exporter();
      expect(resultat.donnee!.nombreIdentifiantsApi, 0);

      var notifications = 0;
      etat.addListener(() => notifications++);
      etat.modifierInclureIdentifiantsApi(true);
      etat.modifierInclureIdentifiantsApi(true);
      expect(notifications, 1);
      resultat = await etat.exporter();
      expect(resultat.donnee!.nombreIdentifiantsApi, 2);
      expect(service.inclureIdentifiantsApiRecus, <bool>[false, true]);
    });
  });
}

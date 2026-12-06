// Version 0.6.2 côté états : lectures ciblées de la file (ticket #21),
// annonce de la suppression des chapitres d'un titre terminé (ticket #20),
// emplacements Android du dossier des chapitres (ticket #22). Faux services :
// aucune base, aucun réseau.
import 'package:bibliotheque_perso/etat/etat_dossier_chapitres.dart';
import 'package:bibliotheque_perso/etat/etat_lecteur.dart';
import 'package:bibliotheque_perso/etat/etat_telechargements.dart';
import 'package:bibliotheque_perso/etat/etat_titre.dart';
import 'package:bibliotheque_perso/etat/outils_chapitres.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/chapitre_avec_titre.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/services/dossier_chapitres.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outils_tests_etat.dart';

/// File dont les compteurs viennent d'un comptage en base distinct de la
/// file lue (prouve que le badge ne compte plus les lignes en mémoire).
class _TelechargementCompte extends FauxServiceTelechargement {
  _TelechargementCompte(super.bibliotheque);

  Map<StatutTelechargement, int> compteurs = <StatutTelechargement, int>{};

  @override
  Future<Map<StatutTelechargement, int>> compterParStatut() async {
    await super.compterParStatut();
    return compteurs;
  }
}

/// Bibliothèque qui compte les lectures une par une (plus utilisées par
/// l'onglet Téléchargements).
class _BibliothequeComptee extends FauxServiceBibliotheque {
  int lecturesUnitaires = 0;
  int lecturesGroupees = 0;

  @override
  Future<Chapitre?> chargerChapitre(int idChapitre) {
    lecturesUnitaires++;
    return super.chargerChapitre(idChapitre);
  }

  @override
  Future<Map<int, ChapitreAvecTitre>> chargerChapitresAvecTitre(
    Iterable<int> idsChapitres,
  ) {
    lecturesGroupees++;
    return super.chargerChapitresAvecTitre(idsChapitres);
  }
}

void main() {
  late _BibliothequeComptee bibliotheque;
  late _TelechargementCompte telechargement;

  setUp(() {
    bibliotheque = _BibliothequeComptee();
    telechargement = _TelechargementCompte(bibliotheque);
    bibliotheque.ajouterTitreDeTest(
      'Titre A',
      chapitres: const <Chapitre>[
        Chapitre(id: 1, urlChapitre: 'u1', nom: 'Un', numero: 1),
        Chapitre(id: 2, urlChapitre: 'u2', nom: 'Deux', numero: 2),
      ],
    );
    bibliotheque.ajouterTitreDeTest(
      'Titre B',
      chapitres: const <Chapitre>[
        Chapitre(id: 10, urlChapitre: 'u10', nom: 'Dix', numero: 1),
        Chapitre(id: 11, urlChapitre: 'u11', nom: 'Onze', numero: 2),
      ],
    );
  });

  group('ticket #21 : lectures ciblées', () {
    test('la fiche d\'un titre lit seulement la file de ce titre', () async {
      telechargement
        ..modifierLigne(1, StatutTelechargement.enAttente)
        ..modifierLigne(10, StatutTelechargement.enCours);
      final etat = EtatTitre(
        bibliotheque,
        1,
        serviceTelechargement: telechargement,
      );
      addTearDown(etat.dispose);
      telechargement.lecturesFile.clear();

      await etat.charger();
      // Relecture après un changement signalé par le service.
      telechargement.modifierLigne(2, StatutTelechargement.enAttente);
      await pumpEventQueue();

      expect(telechargement.lecturesFile, isNotEmpty);
      expect(telechargement.lecturesFile, everyElement('titre:1'));
      for (final chapitre in etat.chapitres) {
        expect(etat.etatHorsLigne(chapitre).statut, StatutHorsLigne.enFile);
      }
    });

    test('le lecteur lit seulement la ligne de son chapitre', () async {
      telechargement.ajouterChapitreTelecharge(1);
      final etat = EtatLecteur(
        serviceBibliotheque: bibliotheque,
        serviceTelechargement: telechargement,
        idTitre: 1,
        idChapitre: 1,
      );
      addTearDown(etat.dispose);
      telechargement.lecturesFile.clear();

      await etat.charger();

      expect(telechargement.lecturesFile, isNotEmpty);
      expect(telechargement.lecturesFile, everyElement('chapitre:1'));
    });

    test(
      'le badge vient du comptage par statut, pas des lignes lues',
      () async {
        telechargement
          ..modifierLigne(1, StatutTelechargement.enAttente)
          ..modifierLigne(2, StatutTelechargement.termine);
        // Comptage « en base » différent des lignes : c'est lui qui compte.
        telechargement.compteurs = <StatutTelechargement, int>{
          StatutTelechargement.enAttente: 7,
          StatutTelechargement.enCours: 1,
          StatutTelechargement.termine: 1200,
          StatutTelechargement.echec: 3,
        };
        final etat = EtatTelechargements(
          telechargement,
          bibliotheque,
          controlerEcheances: false,
        );
        addTearDown(etat.dispose);

        await etat.charger();

        expect(telechargement.nombreComptages, greaterThanOrEqualTo(1));
        expect(etat.nombreActifs, 8);
        expect(etat.nombreTermines, 1200);
        expect(etat.nombreEchecs, 3);
      },
    );

    test('en cours, en attente et échecs avant les terminés ; noms lus par '
        'lot', () async {
      // Ordre d'ajout : terminé, échec, en attente, terminé, en cours.
      telechargement
        ..modifierLigne(1, StatutTelechargement.termine)
        ..modifierLigne(2, StatutTelechargement.echec, messageErreur: 'x')
        ..modifierLigne(10, StatutTelechargement.enAttente)
        ..modifierLigne(11, StatutTelechargement.termine)
        ..modifierLigne(99, StatutTelechargement.enCours);
      final etat = EtatTelechargements(
        telechargement,
        bibliotheque,
        controlerEcheances: false,
      );
      addTearDown(etat.dispose);

      await etat.charger();
      await pumpEventQueue();

      expect(etat.elements.map((e) => e.idChapitre), <int>[99, 10, 2, 1, 11]);
      expect(etat.elements[1].nomTitre, 'Titre B');
      expect(etat.elements[1].chapitre!.nom, 'Dix');
      expect(etat.elements[3].nomTitre, 'Titre A');
      // Chapitre disparu : détails « chargés » mais introuvables.
      expect(etat.elements[0].detailsCharges, isTrue);
      expect(etat.elements[0].nomTitre, isNull);
      // Aucun chapitre ni titre lu un par un.
      expect(bibliotheque.lecturesUnitaires, 0);
      expect(bibliotheque.lecturesGroupees, greaterThanOrEqualTo(1));
    });
  });

  group('ticket #20 : titre rangé dans « Terminés »', () {
    late FauxServiceParametres parametres;

    setUp(() => parametres = FauxServiceParametres());

    Future<EtatTitre> creer({
      bool avecParametres = true,
      bool avecTelecharge = true,
    }) async {
      if (avecTelecharge) telechargement.ajouterChapitreTelecharge(1);
      final etat = EtatTitre(
        bibliotheque,
        1,
        serviceTelechargement: telechargement,
        serviceParametres: avecParametres ? parametres : null,
      );
      addTearDown(etat.dispose);
      await etat.charger();
      return etat;
    }

    test(
      'avec des chapitres téléchargés : délai de conservation réglé',
      () async {
        parametres.delaiSuppression = const Duration(hours: 48);
        final etat = await creer();

        final resultat = await etat.ajouterALaListe(idListeTermines);

        expect(resultat.estReussi, isTrue);
        expect(resultat.donnee, const Duration(hours: 48));
        expect(telechargement.reglesAppliquees, contains(1));
      },
    );

    test('sans réglages : délai par défaut (24 h)', () async {
      final etat = await creer(avecParametres: false);

      final resultat = await etat.ajouterALaListe(idListeTermines);

      expect(resultat.donnee, const Duration(hours: 24));
    });

    test('archive complète : rien ne sera supprimé, pas d\'annonce', () async {
      parametres.archiveComplete = true;
      final etat = await creer();

      final resultat = await etat.ajouterALaListe(idListeTermines);

      expect(resultat.estReussi, isTrue);
      expect(resultat.donnee, isNull);
    });

    test('aucun chapitre téléchargé : pas d\'annonce', () async {
      final etat = await creer(avecTelecharge: false);

      final resultat = await etat.ajouterALaListe(idListeTermines);

      expect(resultat.estReussi, isTrue);
      expect(resultat.donnee, isNull);
    });

    test('une autre liste : pas d\'annonce', () async {
      final etat = await creer();

      final resultat = await etat.ajouterALaListe(2);

      expect(resultat.estReussi, isTrue);
      expect(resultat.donnee, isNull);
    });
  });

  group('ticket #22 : emplacements Android', () {
    late FauxServiceDossierChapitres service;

    setUp(() => service = FauxServiceDossierChapitres());

    EtatDossierChapitres creer() {
      final etat = EtatDossierChapitres(
        service,
        chargerDossierInstallation: service.chargerInstallationEnAttente,
        ignorerDossierInstallation: service.ignorerInstallationEnAttente,
        estStockageLimite: service.lireStockageLimite,
        chargerEmplacements: service.chargerEmplacements,
      );
      addTearDown(etat.dispose);
      return etat;
    }

    const memoire = EmplacementDossierChapitres(
      chemin: '/data/user/0/app/files/telechargements',
      nature: NatureEmplacementChapitres.memoireApplication,
    );
    const carte = EmplacementDossierChapitres(
      chemin: '/storage/1234-5678/Android/data/app/files/telechargements',
      nature: NatureEmplacementChapitres.carteSd,
    );

    test('hors Android : aucun emplacement proposé', () async {
      service.emplacements = const <EmplacementDossierChapitres>[memoire];
      final etat = creer();
      await etat.charger();

      expect(etat.estStockageLimite, isFalse);
      expect(etat.emplacementsPossibles, isEmpty);
    });

    test('Android : emplacements lus, le dossier choisi est repéré', () async {
      service
        ..estAndroid = true
        ..emplacements = const <EmplacementDossierChapitres>[memoire, carte];
      final etat = creer();
      await etat.charger();

      expect(etat.estStockageLimite, isTrue);
      expect(etat.emplacementsPossibles, <EmplacementDossierChapitres>[
        memoire,
        carte,
      ]);
      // Aucun dossier choisi : l'emplacement par défaut est l'actuel.
      expect(etat.estEmplacementChoisi(memoire), isTrue);
      expect(etat.estEmplacementChoisi(carte), isFalse);

      service.dossierChoisi = '${carte.chemin}/';
      await etat.charger();
      expect(etat.estEmplacementChoisi(memoire), isFalse);
      expect(etat.estEmplacementChoisi(carte), isTrue);
    });

    test('faux service sans extension : la section reste utilisable', () async {
      // Valeurs par défaut : l'extension du vrai service lève sur un faux.
      final etat = EtatDossierChapitres(
        service,
        chargerDossierInstallation: service.chargerInstallationEnAttente,
      );
      addTearDown(etat.dispose);

      await etat.charger();

      expect(etat.erreur, isNull);
      expect(etat.estCharge, isTrue);
      expect(etat.estStockageLimite, isFalse);
    });
  });
}

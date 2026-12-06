// Ticket #21 : file de téléchargement de milliers de chapitres (grosse
// bibliothèque, chapitres terminés gardés dans la file). Faux services :
// aucune base, aucun réseau.
import 'package:bibliotheque_perso/etat/etat_telechargements.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outils_tests_etat.dart';

/// Bibliothèque dont les chapitres et les titres sont lus dans des tables
/// (le faux service général parcourt tous les chapitres à chaque lecture),
/// avec le compte des lectures.
class _BibliothequeIndexee extends FauxServiceBibliotheque {
  final Map<int, Chapitre> chapitresParId = <int, Chapitre>{};
  final Map<int, Titre> titresParId = <int, Titre>{};
  int lecturesChapitres = 0;

  @override
  Future<Chapitre?> chargerChapitre(int idChapitre) async {
    lecturesChapitres++;
    return chapitresParId[idChapitre];
  }

  @override
  Future<Titre?> chargerTitre(int idTitre) async => titresParId[idTitre];
}

/// File de téléchargement dont on choisit si un traitement est en cours.
class _TelechargementPilote extends FauxServiceTelechargement {
  _TelechargementPilote(super.bibliotheque);

  bool enCours = false;

  @override
  bool get estEnCours => enCours;
}

/// [nombre] chapitres terminés répartis sur des titres de 10 chapitres, puis
/// un chapitre en cours (le dernier ajouté).
void _remplir(
  _BibliothequeIndexee bibliotheque,
  _TelechargementPilote service,
  int nombre,
) {
  for (var i = 1; i <= nombre + 1; i++) {
    final idTitre = (i - 1) ~/ 10 + 1;
    bibliotheque.titresParId[idTitre] ??= Titre(
      id: idTitre,
      urlTitre: 'https://exemple.test/t$idTitre',
      nom: 'Titre $idTitre',
    );
    bibliotheque.chapitresParId[i] = Chapitre(
      id: i,
      idTitre: idTitre,
      urlChapitre: 'https://exemple.test/c$i',
      nom: '',
      numero: i.toDouble(),
    );
    service.file.add(
      Telechargement(
        id: i,
        idChapitre: i,
        statut: i <= nombre
            ? StatutTelechargement.termine
            : StatutTelechargement.enCours,
        nombrePagesFaites: 1,
        nombrePagesTotal: 4,
      ),
    );
  }
}

/// Laisse tourner la lecture des détails en arrière-plan jusqu'au bout.
Future<void> _attendreDetails(EtatTelechargements etat) async {
  for (var tour = 0; tour < 100000; tour++) {
    if (etat.elements.every((element) => element.detailsCharges)) return;
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _BibliothequeIndexee bibliotheque;
  late _TelechargementPilote service;

  setUp(() {
    bibliotheque = _BibliothequeIndexee();
    service = _TelechargementPilote(bibliotheque);
  });

  test('5 000 lignes : la file s\'affiche après un seul lot de chapitres lus, '
      'les autres arrivent ensuite par lots', () async {
    _remplir(bibliotheque, service, 5000);
    final etat = EtatTelechargements(
      service,
      bibliotheque,
      controlerEcheances: false,
    );
    addTearDown(etat.dispose);
    int? lecturesAuPremierAffichage;
    ElementTelechargement? enCoursAuPremierAffichage;
    etat.addListener(() {
      if (etat.estCharge && lecturesAuPremierAffichage == null) {
        lecturesAuPremierAffichage = bibliotheque.lecturesChapitres;
        enCoursAuPremierAffichage = etat.elements.last;
      }
    });

    await etat.charger();

    // Avant le correctif, les 5 001 chapitres étaient lus un par un avant
    // le premier affichage.
    expect(lecturesAuPremierAffichage, lessThanOrEqualTo(100));
    expect(etat.elements, hasLength(5001));
    // Le chapitre en cours est lu en premier : sa ligne est complète dès
    // le premier affichage.
    expect(enCoursAuPremierAffichage!.detailsCharges, isTrue);
    expect(enCoursAuPremierAffichage!.titre!.nom, 'Titre 501');
    // Compteurs calculés une fois par relecture.
    expect(etat.nombreActifs, 1);
    expect(etat.nombreTermines, 5000);
    expect(etat.nombreEchecs, 0);
    expect(
      etat.telechargementDuChapitre(5001)!.statut,
      StatutTelechargement.enCours,
    );
    expect(etat.telechargementDuChapitre(99999), isNull);

    await _attendreDetails(etat);

    expect(etat.elements.every((element) => element.detailsCharges), isTrue);
    expect(etat.elements.first.titre!.nom, 'Titre 1');
    expect(etat.elements[4999].chapitre!.id, 5000);
    // Chaque chapitre n'est lu qu'une fois.
    expect(bibliotheque.lecturesChapitres, 5001);
  });

  test('pendant un téléchargement, une rafale de changements ne relit la '
      'file qu\'une fois par intervalle', () async {
    _remplir(bibliotheque, service, 50);
    final etat = EtatTelechargements(
      service,
      bibliotheque,
      controlerEcheances: false,
      intervalleRelecture: const Duration(milliseconds: 50),
    );
    addTearDown(etat.dispose);
    await etat.charger();
    await _attendreDetails(etat);
    service.enCours = true;
    final lecturesAvant = service.nombreLecturesFile;

    // Le service prévient à chaque page : 30 pages d'affilée.
    for (var page = 0; page < 30; page++) {
      service.signaler();
    }
    await pumpEventQueue();

    // La première demande relit tout de suite, les autres attendent.
    expect(service.nombreLecturesFile - lecturesAvant, 1);

    await Future<void>.delayed(const Duration(milliseconds: 120));
    // Une seule relecture regroupe toutes les demandes de la fenêtre.
    expect(service.nombreLecturesFile - lecturesAvant, 2);
  });

  test('hors téléchargement, chaque changement relit tout de suite', () async {
    _remplir(bibliotheque, service, 5);
    final etat = EtatTelechargements(
      service,
      bibliotheque,
      controlerEcheances: false,
    );
    addTearDown(etat.dispose);
    await etat.charger();
    final lecturesAvant = service.nombreLecturesFile;

    service.signaler();
    await pumpEventQueue();
    service.signaler();
    await pumpEventQueue();

    expect(service.nombreLecturesFile - lecturesAvant, 2);
  });
}

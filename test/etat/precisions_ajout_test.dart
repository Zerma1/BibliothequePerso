// Tickets #9 et #10 : précisions d'un ajout réussi (adresse d'un chapitre,
// site ajouté automatiquement) et relecture de la liste des sources.
// Faux services, aucun réseau.
import 'package:bibliotheque_perso/etat/etat_sources.dart';
import 'package:bibliotheque_perso/etat/etat_titre.dart';
import 'package:bibliotheque_perso/etat/precisions_ajout.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/service_bibliotheque.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outils_tests_etat.dart';

void main() {
  final titre = Titre(id: 1, nom: 'Shinigami', urlTitre: 'https://x.test/t');
  const madara = Source(
    id: 7,
    nom: 'Scans Exemple',
    urlBase: 'https://scans.exemple',
    typeSource: TypeSource.madara,
  );

  group('PrecisionsAjout.depuis', () {
    test('ajout ordinaire : aucune précision', () {
      final precisions = PrecisionsAjout.depuis(ResultatAjoutTitre(titre, 3));
      expect(precisions.estVide, isTrue);
      expect(precisions.aSiteAjoute, isFalse);
      expect(precisions.urlTitreRetrouvee, isNull);
    });

    test('adresse d\'un chapitre et site ajouté : nom et type lisible', () {
      final precisions = PrecisionsAjout.depuis(
        ResultatAjoutTitre(
          titre,
          3,
          urlTitreRetrouvee: 'https://scans.exemple/manga/shinigami/',
          siteAjoute: madara,
        ),
      );
      expect(precisions.estVide, isFalse);
      expect(
        precisions.urlTitreRetrouvee,
        'https://scans.exemple/manga/shinigami/',
      );
      expect(precisions.aSiteAjoute, isTrue);
      expect(precisions.nomSiteAjoute, 'Scans Exemple');
      expect(
        precisions.typeSiteAjoute,
        ServiceBibliotheque.nomTypeSource(TypeSource.madara),
      );
    });
  });

  group('EtatSources.actualiserSiCharge', () {
    test('liste déjà chargée : relue avec le site ajouté', () async {
      final service = FauxServiceBibliotheque();
      final etat = EtatSources(service, FauxServiceAjoutSite(service));
      addTearDown(etat.dispose);
      await etat.charger();
      expect(etat.sources, isEmpty);
      service.sources.add(madara);
      await etat.actualiserSiCharge();
      expect(etat.sources.map((s) => s.id), <int>[7]);
    });

    test('jamais chargée : rien n\'est lu', () async {
      final service = FauxServiceBibliotheque();
      final etat = EtatSources(service, FauxServiceAjoutSite(service));
      addTearDown(etat.dispose);
      service.sources.add(madara);
      await etat.actualiserSiCharge();
      expect(etat.estCharge, isFalse);
      expect(etat.sources, isEmpty);
    });
  });

  test('EtatTitre.ajouterSite rend les précisions du service', () async {
    final service = FauxServiceBibliotheque();
    service.sources.add(
      const Source(
        id: 1,
        nom: 'MangaDex',
        urlBase: 'https://mangadex.org',
        typeSource: TypeSource.mangaDex,
      ),
    );
    service.ajouterTitreDeTest('Shinigami', idSource: 1);
    service.urlTitreRetrouvee = 'https://scans.exemple/manga/shinigami/';
    service.siteAjouteAutomatiquement = madara;
    final etat = EtatTitre(service, 1);
    addTearDown(etat.dispose);
    await etat.charger();
    final resultat = await etat.ajouterSite(
      'https://scans.exemple/manga/shinigami/chapitre-3/',
    );
    expect(resultat.estReussi, isTrue);
    final precisions = PrecisionsAjout.depuis(resultat.donnee!);
    expect(precisions.urlTitreRetrouvee, service.urlTitreRetrouvee);
    expect(precisions.nomSiteAjoute, 'Scans Exemple');
  });
}

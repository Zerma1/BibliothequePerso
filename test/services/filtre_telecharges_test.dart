// Filtre « Téléchargés » de la bibliothèque (0.8.0) côté services : titres
// qui ont au moins un chapitre lisible hors ligne. Base en mémoire, aucun
// appel réseau (client simulé qui ne reçoit aucune requête).
import 'package:bibliotheque_perso/donnees/depot_categories.dart';
import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/service_ajout_site.dart';
import 'package:bibliotheque_perso/services/service_bibliotheque.dart';
import 'package:bibliotheque_perso/sources/detecteur_type_site.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';
import '../sources/outils_tests_sources.dart';

void main() {
  late Database base;
  late DepotChapitres depotChapitres;
  late DepotTitres depotTitres;
  late ServiceBibliotheque service;
  late int requetes;

  setUp(() async {
    base = await ouvrirBaseDeTest();
    requetes = 0;
    final client = creerClientTest((http.Request requete) async {
      requetes++;
      return http.Response('', 404);
    }, HorlogeFactice());
    final depotSources = DepotSources(base);
    depotTitres = DepotTitres(base);
    depotChapitres = DepotChapitres(base);
    service = ServiceBibliotheque(
      depotSources: depotSources,
      depotTitres: depotTitres,
      depotChapitres: depotChapitres,
      depotListes: DepotListes(base),
      depotCategories: DepotCategories(base),
      fabriqueSources: FabriqueSources(client),
      serviceAjoutSite: ServiceAjoutSite(
        depotSources,
        DetecteurTypeSite(client),
      ),
      client: client,
    );
  });

  tearDown(() => base.close());

  /// Crée un titre d'un chapitre et renvoie (id du titre, id du chapitre).
  Future<(int, int)> creerTitre(int idSource, String nom) async {
    final titre = await depotTitres.enregistrerTitre(
      Titre(idSource: idSource, urlTitre: 'https://site.test/$nom', nom: nom),
    );
    await depotChapitres.enregistrerChapitres(<Chapitre>[
      Chapitre(
        idTitre: titre.id,
        urlChapitre: 'https://site.test/$nom/1',
        nom: 'Chapitre 1',
        numero: 1,
        langue: 'fr',
      ),
    ]);
    final chapitre = (await depotChapitres.chargerChapitres(titre.id!)).single;
    return (titre.id!, chapitre.id!);
  }

  test('seuls les titres qui ont un chapitre téléchargé sont renvoyés, sans '
      'aucune requête réseau', () async {
    final source = await DepotSources(base).enregistrerSource(
      const Source(
        nom: 'Site',
        urlBase: 'https://site.test',
        typeSource: TypeSource.madara,
        langueParDefaut: 'fr',
      ),
    );
    final (idTelecharge, idChapitre) = await creerTitre(source.id!, 'a');
    await creerTitre(source.id!, 'b');
    expect(await service.chargerIdsTitresAvecChapitresTelecharges(), isEmpty);

    await depotChapitres.enregistrerArchive(idChapitre, 'a/ch1.fr.zip');

    expect(await service.chargerIdsTitresAvecChapitresTelecharges(), <int>{
      idTelecharge,
    });
    expect(requetes, 0);
  });
}

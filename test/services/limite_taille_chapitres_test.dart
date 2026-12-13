// Limite de taille du dossier des chapitres (ticket #22, décision du client
// du 2026-12-06) : calculs purs, réglage, et application par la file de
// téléchargement. Base en mémoire, archives dans un dossier temporaire
// (fichiers agrandis sans écrire leur contenu), faux site derrière un
// `MockClient` : aucun appel réseau réel.
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/stockage_telechargements.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/constantes.dart';
import 'package:bibliotheque_perso/modeles/contenu_chapitre.dart';
import 'package:bibliotheque_perso/modeles/fiche_titre.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/limite_taille_chapitres.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:bibliotheque_perso/services/service_telechargement.dart';
import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:bibliotheque_perso/sources/source_site.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';

const int _mo = LimiteTailleChapitres.octetsParMo;

/// Faux site : une page de chapitre puis une image, sur le même domaine.
class _FausseSource implements SourceSite {
  _FausseSource(this._client, this._urlBase);

  final ClientHttpPoli _client;
  final String _urlBase;

  @override
  Future<List<Titre>> rechercher(String requete) async => const <Titre>[];

  @override
  Future<FicheTitre> recupererFiche(String urlTitre) =>
      throw UnimplementedError();

  @override
  Future<List<Chapitre>> recupererChapitres(String urlTitre) async =>
      const <Chapitre>[];

  @override
  Future<ContenuChapitre> recupererContenu(String urlChapitre) async {
    await _client.recupererTexte(Uri.parse(urlChapitre));
    return ContenuChapitre.images(<String>['$_urlBase/img/1.jpg']);
  }
}

/// Fabrique qui renvoie le faux site pour toute source.
class _FausseFabrique extends FabriqueSources {
  _FausseFabrique(this._clientSite) : super(_clientSite);

  final ClientHttpPoli _clientSite;

  @override
  SourceSite creer(
    Source source, {
    List<String>? niveauxContenuRecherche,
    IdentifiantsApi? identifiantsApi,
  }) => _FausseSource(_clientSite, source.urlBase);
}

void main() {
  group('calcul de la limite (LimiteTailleChapitres)', () {
    test('la taille estimée est la moyenne des archives, bornée', () {
      expect(
        LimiteTailleChapitres.estimerTailleChapitre(const <int>[]),
        LimiteTailleChapitres.tailleChapitreParDefaut,
      );
      expect(
        LimiteTailleChapitres.estimerTailleChapitre(<int>[10 * _mo, 30 * _mo]),
        20 * _mo,
      );
      expect(
        LimiteTailleChapitres.estimerTailleChapitre(<int>[10]),
        LimiteTailleChapitres.tailleChapitreMinimale,
      );
      expect(
        LimiteTailleChapitres.estimerTailleChapitre(<int>[5000 * _mo]),
        LimiteTailleChapitres.tailleChapitreMaximale,
      );
    });

    test('avec assez de place, rien n’est supprimé', () {
      final decision = LimiteTailleChapitres.decider(
        limite: 100 * _mo,
        occupe: 50 * _mo,
        besoin: 20 * _mo,
        estPrioritaire: true,
        supprimables: <ArchiveSupprimable>[
          const ArchiveSupprimable(idChapitre: 1, taille: 40 * _mo),
        ],
      );
      expect(decision.estAutorise, isTrue);
      expect(decision.idsASupprimer, isEmpty);
    });

    test('un favori libère la place en supprimant les plus anciennes '
        'd’abord, juste ce qu’il faut', () {
      final decision = LimiteTailleChapitres.decider(
        limite: 100 * _mo,
        occupe: 100 * _mo,
        besoin: 30 * _mo,
        estPrioritaire: true,
        supprimables: <ArchiveSupprimable>[
          ArchiveSupprimable(
            idChapitre: 3,
            taille: 20 * _mo,
            dateTelechargement: DateTime.utc(2026, 3),
          ),
          ArchiveSupprimable(
            idChapitre: 1,
            taille: 20 * _mo,
            dateTelechargement: DateTime.utc(2026, 1),
          ),
          ArchiveSupprimable(
            idChapitre: 2,
            taille: 20 * _mo,
            dateTelechargement: DateTime.utc(2026, 2),
          ),
        ],
      );
      expect(decision.estAutorise, isTrue);
      expect(decision.idsASupprimer, <int>[1, 2]);
      expect(decision.octetsLiberes, 40 * _mo);
    });

    test('sans assez d’archives supprimables, rien n’est supprimé et le '
        'chapitre est refusé', () {
      final decision = LimiteTailleChapitres.decider(
        limite: 100 * _mo,
        occupe: 100 * _mo,
        besoin: 50 * _mo,
        estPrioritaire: true,
        supprimables: <ArchiveSupprimable>[
          const ArchiveSupprimable(idChapitre: 1, taille: 20 * _mo),
        ],
      );
      expect(decision.estAutorise, isFalse);
      expect(decision.idsASupprimer, isEmpty);
    });

    test('un chapitre non prioritaire ne supprime jamais rien', () {
      final decision = LimiteTailleChapitres.decider(
        limite: 100 * _mo,
        occupe: 90 * _mo,
        besoin: 20 * _mo,
        estPrioritaire: false,
        supprimables: <ArchiveSupprimable>[
          const ArchiveSupprimable(idChapitre: 1, taille: 50 * _mo),
        ],
      );
      expect(decision.estAutorise, isFalse);
      expect(decision.idsASupprimer, isEmpty);
    });

    test('une date inconnue passe après les dates connues', () {
      final decision = LimiteTailleChapitres.decider(
        limite: 100 * _mo,
        occupe: 100 * _mo,
        besoin: 10 * _mo,
        estPrioritaire: true,
        supprimables: <ArchiveSupprimable>[
          const ArchiveSupprimable(idChapitre: 1, taille: 20 * _mo),
          ArchiveSupprimable(
            idChapitre: 2,
            taille: 20 * _mo,
            dateTelechargement: DateTime.utc(2026),
          ),
        ],
      );
      expect(decision.idsASupprimer, <int>[2]);
    });

    test('les tailles s’affichent en Mo puis en Go', () {
      expect(LimiteTailleChapitres.formaterTaille(350 * _mo), '350 Mo');
      expect(LimiteTailleChapitres.formaterTaille(2048 * _mo), '2 Go');
      expect(LimiteTailleChapitres.formaterTaille(1536 * _mo), '1,5 Go');
    });
  });

  group('réglage de la taille maximale', () {
    late Database base;
    late ServiceParametres parametres;

    setUp(() async {
      base = await ouvrirBaseDeTest();
      parametres = ServiceParametres(DepotParametres(base));
    });

    tearDown(() => base.close());

    test('aucune limite par défaut', () async {
      expect(await parametres.chargerTailleMaximaleChapitresMo(), isNull);
    });

    test(
      'la valeur est ramenée dans les bornes et 0 retire la limite',
      () async {
        await parametres.enregistrerTailleMaximaleChapitresMo(5);
        expect(
          await parametres.chargerTailleMaximaleChapitresMo(),
          ServiceParametres.tailleMaximaleChapitresMinimumMo,
        );
        await parametres.enregistrerTailleMaximaleChapitresMo(20 * 1024);
        expect(await parametres.chargerTailleMaximaleChapitresMo(), 20 * 1024);
        await parametres.enregistrerTailleMaximaleChapitresMo(0);
        expect(await parametres.chargerTailleMaximaleChapitresMo(), isNull);
      },
    );

    test(
      'une valeur hors bornes écrite à la main vaut « aucune limite »',
      () async {
        await DepotParametres(base)
            .enregistrerEntier(ServiceParametres.cleTailleMaximaleChapitres, 3);
        expect(await parametres.chargerTailleMaximaleChapitresMo(), isNull);
      },
    );
  });

  group('file de téléchargement et limite de taille', () {
    late Database base;
    late Directory dossier;
    late DepotChapitres depotChapitres;
    late DepotTitres depotTitres;
    late DepotListes depotListes;
    late DepotTelechargements depotTelechargements;
    late StockageTelechargements stockage;
    late ServiceParametres parametres;
    late ServiceTelechargement service;
    late int idSource;
    late List<String> chapitresDemandes;
    late ServiceTelechargement Function({bool estTacheDeFond}) creerService;

    setUp(() async {
      base = await ouvrirBaseDeTest();
      dossier = await Directory.systemTemp.createTemp('limite_taille');
      chapitresDemandes = <String>[];
      final client = ClientHttpPoli(
        client: MockClient((http.Request requete) async {
          if (requete.url.pathSegments.first == 'img') {
            return http.Response.bytes(
              <int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3],
              200,
              headers: <String, String>{'content-type': 'image/jpeg'},
            );
          }
          chapitresDemandes.add(requete.url.path);
          return http.Response(
            '<html><body>chapitre</body></html>',
            200,
            headers: <String, String>{
              'content-type': 'text/html; charset=utf-8',
            },
          );
        }),
        delaiParDomaine: const Duration(milliseconds: 1),
      );
      final depotSources = DepotSources(base);
      depotTitres = DepotTitres(base);
      depotChapitres = DepotChapitres(base);
      depotListes = DepotListes(base);
      depotTelechargements = DepotTelechargements(base);
      stockage = StockageTelechargements(dossier.path);
      parametres = ServiceParametres(DepotParametres(base));
      // Un chapitre à la fois : les décisions sont prévisibles.
      await parametres.enregistrerTelechargementsSimultanes(1);
      creerService = ({bool estTacheDeFond = false}) => ServiceTelechargement(
        depotTelechargements: depotTelechargements,
        depotChapitres: depotChapitres,
        depotTitres: depotTitres,
        depotListes: depotListes,
        depotSources: depotSources,
        stockage: stockage,
        fabriqueSources: _FausseFabrique(client),
        client: client,
        serviceParametres: parametres,
        identifiantVerrou: estTacheDeFond ? 'tache-de-fond' : 'application',
        estTacheDeFond: estTacheDeFond,
      );
      service = creerService();
      idSource = (await depotSources.enregistrerSource(
        const Source(
          nom: 'Exemple',
          urlBase: 'https://exemple.test',
          typeSource: TypeSource.madara,
          langueParDefaut: 'fr',
        ),
      )).id!;
    });

    tearDown(() async {
      await service.fermer();
      await base.close();
      await dossier.delete(recursive: true);
    });

    /// Crée un titre de [nombre] chapitres, rangé dans [listes].
    Future<List<Chapitre>> creerTitre(
      String nom,
      List<String> listes, {
      int nombre = 5,
    }) async {
      final titre = await depotTitres.enregistrerTitre(
        Titre(
          idSource: idSource,
          urlTitre: 'https://exemple.test/$nom',
          nom: nom,
        ),
      );
      for (final nomListe in listes) {
        final liste = await depotListes.chargerListeParNom(nomListe);
        await depotListes.ajouterTitre(liste!.id!, titre.id!);
      }
      await depotChapitres.enregistrerChapitres(<Chapitre>[
        for (var n = 1; n <= nombre; n++)
          Chapitre(
            idTitre: titre.id,
            urlChapitre: 'https://exemple.test/$nom/chapitre-$n',
            nom: 'Chapitre $n',
            numero: n.toDouble(),
            langue: 'fr',
          ),
      ]);
      return depotChapitres.chargerChapitres(titre.id!);
    }

    /// Écrit une archive de [mo] Mo pour [chapitre] (fichier agrandi sans
    /// écrire son contenu), datée de [date], et la note en base.
    Future<void> creerArchive(
      Chapitre chapitre,
      int mo, {
      required DateTime date,
      String? nom,
    }) async {
      final nomArchive =
          nom ?? 'manga/t${chapitre.idTitre}/ch${chapitre.id}.zip';
      final fichier = File(stockage.cheminDepuisNomArchive(nomArchive));
      await fichier.parent.create(recursive: true);
      final acces = await fichier.open(mode: FileMode.write);
      await acces.truncate(mo * _mo);
      await acces.close();
      await fichier.setLastModified(date);
      await depotChapitres.enregistrerArchive(chapitre.id!, nomArchive);
    }

    Future<Chapitre> relire(Chapitre chapitre) async =>
        (await depotChapitres.chargerChapitre(chapitre.id!))!;

    Future<Telechargement?> ligneDe(Chapitre chapitre) =>
        depotTelechargements.chargerParChapitre(chapitre.id!);

    test(
      'limite désactivée : comportement inchangé, rien n’est supprimé',
      () async {
        final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
        final favori = await creerTitre('favori', <String>[nomListeFavoris]);
        await creerArchive(suivi[0], 60, date: DateTime(2026));
        await creerArchive(suivi[1], 60, date: DateTime(2026, 2));
        await depotTelechargements.ajouterEnFile(favori[0].id!);

        await service.lancerTraitement();

        expect((await relire(favori[0])).estTelecharge, isTrue);
        expect((await relire(suivi[0])).estTelecharge, isTrue);
        expect((await relire(suivi[1])).estTelecharge, isTrue);
      },
    );

    test('un nouveau chapitre de favori supprime tout de suite le plus '
        'ancien chapitre d’un titre seulement suivi', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final favori = await creerTitre('favori', <String>[nomListeFavoris]);
      await creerArchive(suivi[1], 40, date: DateTime(2026, 2));
      await creerArchive(suivi[0], 40, date: DateTime(2026));
      await depotTelechargements.ajouterEnFile(favori[0].id!);

      await service.lancerTraitement();

      // 80 Mo occupés + 40 Mo estimés > 100 Mo : le plus ancien (chapitre
      // 1, janvier) part, sans délai ; le chapitre 2 reste.
      expect((await relire(suivi[0])).estTelecharge, isFalse);
      expect((await relire(suivi[1])).estTelecharge, isTrue);
      expect((await relire(favori[0])).estTelecharge, isTrue);
      final occupation = await service.chargerOccupationDossier();
      expect(occupation.estLimiteAppliquee, isTrue);
      expect(occupation.octetsMaximum, 100 * _mo);
      expect(occupation.octetsOccupes, greaterThan(40 * _mo));
      expect(occupation.octetsOccupes, lessThan(41 * _mo));
    });

    test('sans assez de chapitres de suivis à supprimer, le favori n’est pas '
        'téléchargé et aucun chapitre n’est supprimé', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final favori = await creerTitre('favori', <String>[nomListeFavoris]);
      // Chapitre gardé par le client : jamais supprimé par la limite.
      await creerArchive(suivi[0], 40, date: DateTime(2026));
      await depotChapitres.marquerGarde(suivi[0].id!);
      // Chapitre d'un favori : jamais supprimé par la limite.
      await creerArchive(favori[0], 60, date: DateTime(2025));
      await depotTelechargements.ajouterEnFile(favori[1].id!);

      await service.lancerTraitement();

      expect((await relire(favori[1])).estTelecharge, isFalse);
      expect((await relire(favori[0])).estTelecharge, isTrue);
      expect((await relire(suivi[0])).estTelecharge, isTrue);
      final ligne = await ligneDe(favori[1]);
      expect(ligne!.statut, StatutTelechargement.echec);
      expect(ligne.messageErreur, contains('Limite de taille'));
      expect(ligne.messageErreur, contains('pas assez'));
      // Aucune requête vers le site pour un chapitre refusé.
      expect(chapitresDemandes, isEmpty);
    });

    test('un chapitre d’un titre seulement suivi n’est téléchargé que s’il '
        'y a la place, sans rien supprimer', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final autre = await creerTitre('autre', <String>[nomListeSuivis]);
      await creerArchive(autre[0], 40, date: DateTime(2026));
      await creerArchive(autre[1], 40, date: DateTime(2026, 2));
      await depotTelechargements.ajouterEnFile(suivi[0].id!);

      await service.lancerTraitement();

      expect((await relire(suivi[0])).estTelecharge, isFalse);
      expect((await relire(autre[0])).estTelecharge, isTrue);
      expect((await relire(autre[1])).estTelecharge, isTrue);
      final ligne = await ligneDe(suivi[0]);
      expect(ligne!.statut, StatutTelechargement.echec);
      expect(ligne.messageErreur, contains('quand de la place se libérera'));
      expect(chapitresDemandes, isEmpty);

      // Place libérée par le client : les règles le remettent en file et il
      // passe (le refus ne compte pas comme un échec du site).
      await service.supprimerTelechargement(autre[0].id!);
      await service.appliquerRegles(suivi[0].idTitre!);
      await service.lancerTraitement();
      expect((await relire(suivi[0])).estTelecharge, isTrue);
    });

    test('en archive complète, la limite ne s’applique pas et rien n’est '
        'supprimé', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      await parametres.enregistrerArchiveComplete(true);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final favori = await creerTitre('favori', <String>[nomListeFavoris]);
      await creerArchive(suivi[0], 60, date: DateTime(2026));
      await creerArchive(suivi[1], 60, date: DateTime(2026, 2));
      await depotTelechargements.ajouterEnFile(favori[0].id!);
      await depotTelechargements.ajouterEnFile(suivi[2].id!);

      await service.lancerTraitement();

      expect((await relire(favori[0])).estTelecharge, isTrue);
      expect((await relire(suivi[2])).estTelecharge, isTrue);
      expect((await relire(suivi[0])).estTelecharge, isTrue);
      expect((await relire(suivi[1])).estTelecharge, isTrue);
      final occupation = await service.chargerOccupationDossier();
      expect(occupation.estLimiteAppliquee, isFalse);
    });

    test('les chapitres gardés, importés ou ouverts dans le lecteur ne sont '
        'jamais supprimés pour faire de la place', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(150);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final favori = await creerTitre('favori', <String>[nomListeFavoris]);
      // Du plus ancien au plus récent : importé, gardé, ouvert, ordinaire.
      await creerArchive(
        suivi[0],
        30,
        date: DateTime(2025),
        nom: 'manga/suivi/import.pdf',
      );
      await creerArchive(suivi[1], 30, date: DateTime(2025, 6));
      await depotChapitres.marquerGarde(suivi[1].id!);
      await creerArchive(suivi[2], 30, date: DateTime(2025, 9));
      service.protegerChapitre(suivi[2].id!);
      await creerArchive(suivi[3], 40, date: DateTime(2026));
      await depotTelechargements.ajouterEnFile(favori[0].id!);

      await service.lancerTraitement();

      expect((await relire(favori[0])).estTelecharge, isTrue);
      expect((await relire(suivi[3])).estTelecharge, isFalse);
      expect((await relire(suivi[0])).estTelecharge, isTrue);
      expect((await relire(suivi[1])).estTelecharge, isTrue);
      expect((await relire(suivi[2])).estTelecharge, isTrue);
      service.libererChapitre(suivi[2].id!);
    });

    test('une demande manuelle d’un titre non favori ne supprime rien : elle '
        'n’est servie que s’il y a la place', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final sansListe = await creerTitre('sansliste', const <String>[]);
      await creerArchive(suivi[0], 40, date: DateTime(2026));
      await creerArchive(sansListe[0], 40, date: DateTime(2025));

      await service.telechargerChapitre(sansListe[1].id!);
      await service.lancerTraitement();

      // Décision du client : seule la sortie d'un chapitre de favori fait
      // de la place.
      expect((await relire(sansListe[1])).estTelecharge, isFalse);
      expect((await relire(suivi[0])).estTelecharge, isTrue);
      expect((await relire(sansListe[0])).estTelecharge, isTrue);
      final ligne = await ligneDe(sansListe[1]);
      expect(ligne!.statut, StatutTelechargement.echec);
      expect(ligne.messageErreur, contains('seuls les nouveaux chapitres'));
      expect(chapitresDemandes, isEmpty);
    });

    test('« Réessayer » sur des refus faute de place ne supprime rien et ne '
        'fait pas osciller deux titres suivis', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      final a = await creerTitre('a', <String>[nomListeSuivis]);
      final b = await creerTitre('b', <String>[nomListeSuivis]);
      await creerArchive(a[0], 40, date: DateTime(2025));
      await creerArchive(b[0], 40, date: DateTime(2026));
      await depotTelechargements.ajouterEnFile(a[1].id!);
      await depotTelechargements.ajouterEnFile(b[1].id!);
      await service.lancerTraitement();

      // Plusieurs « Réessayer tous les échecs » de suite (demandes
      // manuelles de chaque ligne refusée ou en attente).
      for (var tour = 0; tour < 3; tour++) {
        for (final chapitre in <Chapitre>[a[1], b[1]]) {
          await service.telechargerChapitre(chapitre.id!);
        }
        await service.lancerTraitement();
      }

      expect((await relire(a[0])).estTelecharge, isTrue);
      expect((await relire(b[0])).estTelecharge, isTrue);
      expect((await relire(a[1])).estTelecharge, isFalse);
      expect((await relire(b[1])).estTelecharge, isFalse);
      expect(chapitresDemandes, isEmpty);
    });

    test('après un refus non prioritaire, les autres chapitres non '
        'prioritaires restent en attente sans être réservés', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      await creerArchive(suivi[0], 50, date: DateTime(2025));
      await creerArchive(suivi[1], 50, date: DateTime(2026));
      for (final chapitre in suivi.skip(2)) {
        await depotTelechargements.ajouterEnFile(chapitre.id!);
      }

      await service.lancerTraitement();

      final statuts = <StatutTelechargement>[
        for (final chapitre in suivi.skip(2)) (await ligneDe(chapitre))!.statut,
      ];
      expect(statuts, <StatutTelechargement>[
        StatutTelechargement.echec,
        StatutTelechargement.enAttente,
        StatutTelechargement.enAttente,
      ]);
      expect(chapitresDemandes, isEmpty);
    });

    test('dans la tâche de fond, la limite ne supprime jamais rien : le '
        'favori attend l’application', () async {
      await service.fermer();
      service = creerService(estTacheDeFond: true);
      await parametres.enregistrerTailleMaximaleChapitresMo(100);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final favori = await creerTitre('favori', <String>[nomListeFavoris]);
      // Chapitre peut-être ouvert dans le lecteur de l'application : la
      // tâche de fond ne le voit pas.
      await creerArchive(suivi[0], 40, date: DateTime(2025));
      await creerArchive(suivi[1], 40, date: DateTime(2026));
      await depotTelechargements.ajouterEnFile(favori[0].id!);

      await service.lancerTraitement();

      expect((await relire(suivi[0])).estTelecharge, isTrue);
      expect((await relire(suivi[1])).estTelecharge, isTrue);
      expect((await relire(favori[0])).estTelecharge, isFalse);
      final ligne = await ligneDe(favori[0]);
      expect(ligne!.statut, StatutTelechargement.echec);
      expect(ligne.messageErreur, contains('prochaine ouverture'));
    });

    test('la limite ne supprime jamais un doublon', () async {
      await parametres.enregistrerTailleMaximaleChapitresMo(150);
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final favori = await creerTitre('favori', <String>[nomListeFavoris]);
      // Deux versions françaises du chapitre 1 (deux groupes), les plus
      // anciennes.
      final idTitre = suivi.first.idTitre!;
      await depotChapitres.enregistrerChapitres(<Chapitre>[
        Chapitre(
          idTitre: idTitre,
          urlChapitre: 'https://exemple.test/suivi/chapitre-1-bis',
          nom: 'Chapitre 1 (autre groupe)',
          numero: 1,
          langue: 'fr',
        ),
      ]);
      final bis = (await depotChapitres.chargerChapitres(idTitre))
          .firstWhere((c) => c.urlChapitre.endsWith('-bis'));
      await creerArchive(suivi[0], 40, date: DateTime(2024));
      await creerArchive(bis, 40, date: DateTime(2024, 2));
      await creerArchive(suivi[2], 40, date: DateTime(2026));
      await depotTelechargements.ajouterEnFile(favori[0].id!);

      await service.lancerTraitement();

      expect((await relire(favori[0])).estTelecharge, isTrue);
      expect((await relire(suivi[0])).estTelecharge, isTrue);
      expect((await relire(bis)).estTelecharge, isTrue);
      expect((await relire(suivi[2])).estTelecharge, isFalse);
    });

    test('les chapitres des favoris passent avant ceux des suivis dans la '
        'file', () async {
      final suivi = await creerTitre('suivi', <String>[nomListeSuivis]);
      final favori = await creerTitre('favori', <String>[nomListeFavoris]);
      await depotTelechargements.ajouterEnFile(suivi[0].id!);
      await depotTelechargements.ajouterEnFile(suivi[1].id!);
      await depotTelechargements.ajouterEnFile(favori[0].id!);

      await service.lancerTraitement();

      expect(chapitresDemandes, <String>[
        '/favori/chapitre-1',
        '/suivi/chapitre-1',
        '/suivi/chapitre-2',
      ]);
    });
  });
}

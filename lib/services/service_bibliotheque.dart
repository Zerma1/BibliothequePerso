/// Opérations sur la bibliothèque qui assemblent les sources et les données
/// (PLAYBOOK.md sections 4 et 7).
library;

// Les paramètres nommés ne peuvent pas être privés en Dart : on garde des
// champs privés initialisés dans la liste d'initialisation.
// ignore_for_file: prefer_initializing_formals

import 'dart:io' show File, FileSystemException;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../donnees/constantes_donnees.dart' show tailleMaxCouverture;
import '../donnees/depot_categories.dart';
import '../donnees/depot_chapitres.dart';
import '../donnees/depot_listes.dart';
import '../donnees/depot_progressions_importees.dart';
import '../donnees/depot_sources.dart';
import '../donnees/depot_titres.dart';
import '../donnees/depot_titres_sources.dart';
import '../donnees/erreur_stockage.dart';
import '../donnees/stockage_telechargements.dart';
import '../modeles/categorie.dart';
import '../modeles/chapitre.dart';
import '../modeles/chapitre_avec_titre.dart';
import '../modeles/constantes.dart';
import '../modeles/erreur_base_de_donnees.dart';
import '../modeles/fiche_titre.dart';
import '../modeles/identifiants_api.dart';
import '../modeles/journal.dart';
import '../modeles/lien_titre_source.dart';
import '../modeles/liste_lecture.dart';
import '../modeles/source.dart';
import '../modeles/titre.dart';
import '../sources/client_http_poli.dart';
import '../sources/couverture_site.dart';
import '../sources/detecteur_type_site.dart';
import '../sources/erreur_source.dart';
import '../sources/fabrique_sources.dart';
import '../sources/lisibilite_site.dart';
import '../sources/protection_anti_robot.dart' show messageProtectionAntiRobot;
import '../sources/source_mangadex.dart';
import '../sources/source_site.dart';
import '../sources/source_webtoons.dart';
import '../sources/titre_depuis_chapitre.dart';
import 'classement_listes.dart';
import 'constantes_services.dart';
import 'erreur_service.dart';
import 'extension_image.dart';
import 'politique_telechargement.dart';
import 'service_ajout_site.dart';
import 'service_parametres.dart';
import 'service_sources_par_defaut.dart';

// Type rendu par [ServiceBibliotheque.diagnostiquerSite] : réexporté pour
// que l'interface n'ait pas à importer `lib/sources` (sens des dépendances).
export '../sources/lisibilite_site.dart' show DiagnosticLisibilite;

/// Résultat de l'ajout (ou de l'actualisation) d'un titre.
class ResultatAjoutTitre {
  /// Crée le résultat.
  const ResultatAjoutTitre(
    this.titre,
    this.nombreNouveauxChapitres, {
    this.estEnAttente = false,
    this.estDejaPresent = false,
    this.erreursParSite = const <int, Object>{},
    this.nombreChapitresPremiereLecture = 0,
    this.urlTitreRetrouvee,
    this.siteAjoute,
  });

  /// Adresse de la page du titre retrouvée quand le client avait collé
  /// l'adresse d'un de ses **chapitres** (ticket #9), ou `null` si
  /// l'adresse collée était déjà celle du titre. L'interface peut alors
  /// dire : « Adresse d'un chapitre : le titre a été retrouvé à
  /// l'adresse … ».
  final String? urlTitreRetrouvee;

  /// `true` si l'adresse collée était celle d'un chapitre, remplacée par
  /// celle du titre ([urlTitreRetrouvee]).
  bool get estDepuisChapitre => urlTitreRetrouvee != null;

  /// Site **ajouté automatiquement** pendant cet ajout (ticket #10 : site
  /// qui n'était pas encore configuré, enregistré dans « Sources » après la
  /// lecture réussie du titre), ou `null` si le site était déjà configuré.
  /// Son type (`Source.typeSource`) est celui qui a permis de lire le titre.
  final Source? siteAjoute;

  /// Copie avec les informations propres à un ajout ([urlTitreRetrouvee],
  /// [siteAjoute]) ; les autres champs sont gardés.
  ResultatAjoutTitre _avecInformationsAjout({
    String? urlTitreRetrouvee,
    Source? siteAjoute,
  }) => ResultatAjoutTitre(
    titre,
    nombreNouveauxChapitres,
    estEnAttente: estEnAttente,
    estDejaPresent: estDejaPresent,
    erreursParSite: erreursParSite,
    nombreChapitresPremiereLecture: nombreChapitresPremiereLecture,
    urlTitreRetrouvee: urlTitreRetrouvee ?? this.urlTitreRetrouvee,
    siteAjoute: siteAjoute ?? this.siteAjoute,
  );

  /// Titre tel qu'enregistré en base.
  final Titre titre;

  /// Nombre de chapitres qui n'étaient pas encore connus (tous sites
  /// confondus), y compris ceux de [nombreChapitresPremiereLecture].
  final int nombreNouveauxChapitres;

  /// Parmi [nombreNouveauxChapitres], chapitres reçus lors de la
  /// **première lecture** d'un site (titre importé jamais vérifié, site
  /// ajouté depuis la dernière vérification : voir
  /// `ServiceBibliotheque._detectionPremiereLecture`). Ce sont les chapitres
  /// déjà parus quand le site a été lié, pas des parutions : U7, ils ne sont
  /// ni dans le bilan ni dans les notifications des mises à jour.
  final int nombreChapitresPremiereLecture;

  /// Nouveaux chapitres à annoncer au client (bilan, notifications) :
  /// [nombreNouveauxChapitres] sans ceux de la première lecture d'un site.
  int get nombreNouveautesAAnnoncer =>
      nombreNouveauxChapitres - nombreChapitresPremiereLecture;

  /// `true` si le titre a été placé (ou laissé) dans « En attente » : il
  /// n'a encore aucun chapitre dans les langues du client. L'interface peut
  /// le signaler à l'ajout.
  final bool estEnAttente;

  /// `true` quand l'adresse ajoutée était déjà celle d'un site secondaire
  /// d'un titre de la bibliothèque : ce titre est renvoyé tel quel (sans
  /// requête au site), au lieu d'être créé une seconde fois.
  final bool estDejaPresent;

  /// Erreurs des sites qui n'ont pas pu être lus pendant une actualisation,
  /// par identifiant de source (étape 8 : un site en panne n'empêche pas les
  /// autres). Vide si tous les sites ont répondu.
  final Map<int, Object> erreursParSite;

  /// `true` si au moins un site du titre n'a pas pu être lu.
  bool get aDesErreursDeSite => erreursParSite.isNotEmpty;
}

/// Un site d'un titre, pour la section « Sites » de la fiche (étape 8).
class SiteDuTitre {
  /// Crée la ligne.
  const SiteDuTitre({
    required this.lien,
    required this.nomSite,
    this.source,
    this.nombreChapitres = 0,
  });

  /// Lien enregistré (adresse du titre sur ce site, principal ou non).
  final LienTitreSource lien;

  /// Site configuré, ou `null` s'il n'existe plus (ne devrait pas arriver :
  /// la base refuse de supprimer un site encore lié à un titre).
  final Source? source;

  /// Nom affichable du site (nom de la source, sinon nom de domaine).
  final String nomSite;

  /// Nombre de chapitres connus venant de ce site.
  final int nombreChapitres;

  /// Identifiant de la source.
  int get idSource => lien.idSource;

  /// Adresse du titre sur ce site.
  String get urlTitre => lien.urlTitre;

  /// `true` pour le site principal (fiche, couverture, résumé).
  bool get estPrincipal => lien.estPrincipale;

  /// `true` pour un **lien seul** (tâche T4) : site seulement ouvert dans le
  /// navigateur, l'application n'y lit aucun chapitre.
  bool get estLienSeul => lien.estLienSeul;
}

/// Ligne de l'onglet « Mises à jour » : un titre et sa dernière parution
/// dans ses langues.
class ParutionTitre {
  /// Crée la ligne.
  const ParutionTitre({
    required this.titre,
    required this.langues,
    this.derniereParution,
    this.dernierChapitre,
    this.estEnAttente = false,
    this.dateAjoutSite,
  });

  /// Titre concerné.
  final Titre titre;

  /// Langues retenues pour ce titre (`ServiceBibliotheque.languesPourTitre`).
  final List<String> langues;

  /// Date (UTC) de la dernière parution dans [langues] (publication, sinon
  /// détection), ou `null` si aucun chapitre n'y est encore paru.
  final DateTime? derniereParution;

  /// Dernier chapitre paru dans [langues], ou `null`.
  final Chapitre? dernierChapitre;

  /// `true` si le titre est dans la liste « En attente ».
  final bool estEnAttente;

  /// Date (UTC) à laquelle le site d'où vient [dernierChapitre] a été lié
  /// au titre (`LienTitreSource.dateAjout` ; site principal si le site du
  /// chapitre n'est plus lié), ou `null` si elle est inconnue (service sans
  /// dépôt des sites, aucun chapitre).
  final DateTime? dateAjoutSite;

  /// `true` si [dernierChapitre] a été découvert par une vérification
  /// **après** l'ajout de son site au titre (plus de
  /// [margeDecouverteApresAjout] après [dateAjoutSite]), `false` s'il a été
  /// reçu lors de cet ajout (retour du client sur la 0.2.0-test : les
  /// chapitres déjà parus au moment de l'ajout ne sont pas des nouveautés).
  ///
  /// `true` si l'une des deux dates est inconnue : dans le doute, on ne
  /// masque pas une nouveauté. La marge couvre la durée de l'ajout (le site
  /// est lié, puis ses chapitres sont lus et enregistrés).
  bool get estDecouvertApresAjout {
    final detection = dernierChapitre?.dateDetection;
    final ajout = dateAjoutSite;
    if (detection == null || ajout == null) return true;
    return detection.isAfter(ajout.add(margeDecouverteApresAjout));
  }

  /// Critère du badge « Nouveau » à l'instant [maintenant]. Fonction pure.
  ///
  /// Le dernier chapitre paru doit être non lu, et récent :
  /// - avec une date de publication : publié depuis moins de
  ///   [dureeNouveaute], même s'il a été reçu à l'ajout du titre ou du site
  ///   (décision de l'orchestrateur : une vraie parution récente reste une
  ///   nouveauté). Un chapitre publié il y a des années n'est donc jamais
  ///   « Nouveau », même découvert aujourd'hui ;
  /// - sans date de publication (sites sans date) : découvert après l'ajout
  ///   de son site ([estDecouvertApresAjout]) et depuis moins de
  ///   [dureeNouveaute] ; sinon tous les chapitres reçus à l'ajout
  ///   paraîtraient nouveaux pendant [dureeNouveaute].
  bool estNouveaute(DateTime maintenant) {
    final chapitre = dernierChapitre;
    if (chapitre == null || chapitre.estLu) return false;
    final publication = chapitre.datePublication;
    if (publication != null) {
      return maintenant.difference(publication) < dureeNouveaute;
    }
    if (!estDecouvertApresAjout) return false;
    final date = chapitre.dateDetection ?? derniereParution;
    if (date == null) return false;
    return maintenant.difference(date) < dureeNouveaute;
  }

  /// [estNouveaute] à l'heure actuelle.
  ///
  /// Gardé pour les appelants existants ; préférer [estNouveaute] avec une
  /// heure fixée (testable, et la même pour toutes les lignes d'un écran).
  bool get aNouveaute => estNouveaute(DateTime.now());
}

/// Point d'entrée de l'interface pour la bibliothèque : titres, listes,
/// catégories, chapitres et couvertures.
class ServiceBibliotheque {
  /// Crée le service.
  ///
  /// [stockage] (facultatif pour ne pas casser les appelants existants) sert
  /// aux couvertures enregistrées sur l'appareil ; sans lui, les couvertures
  /// ne sont que téléchargées pour la session.
  ServiceBibliotheque({
    required DepotSources depotSources,
    required DepotTitres depotTitres,
    required DepotChapitres depotChapitres,
    required DepotListes depotListes,
    required DepotCategories depotCategories,
    required FabriqueSources fabriqueSources,
    required ServiceAjoutSite serviceAjoutSite,
    required ClientHttpPoli client,
    ServiceParametres? serviceParametres,
    StockageTelechargements? stockage,
    DepotTitresSources? depotTitresSources,
    DepotProgressionsImportees? depotProgressionsImportees,
    DateTime Function()? horloge,
  }) : _horloge = horloge ?? DateTime.now,
       _depotTitresSources = depotTitresSources,
       _depotProgressionsImportees = depotProgressionsImportees,
       _depotSources = depotSources,
       _depotTitres = depotTitres,
       _depotChapitres = depotChapitres,
       _depotListes = depotListes,
       _depotCategories = depotCategories,
       _fabriqueSources = fabriqueSources,
       _serviceAjoutSite = serviceAjoutSite,
       _client = client,
       _serviceParametres = serviceParametres,
       _stockage = stockage;

  final DepotSources _depotSources;
  final DepotTitres _depotTitres;
  final DepotChapitres _depotChapitres;
  final DepotListes _depotListes;
  final DepotCategories _depotCategories;
  final FabriqueSources _fabriqueSources;
  final ServiceAjoutSite _serviceAjoutSite;
  final ClientHttpPoli _client;

  /// Heure courante (les tests la fixent) : date d'ouverture d'un chapitre
  /// (« Lus récemment », [enregistrerOuvertureChapitre]).
  final DateTime Function() _horloge;

  /// Adresse d'un titre retrouvée depuis celle d'un de ses chapitres
  /// (ticket #9) ; même client que le reste du service (délais par domaine
  /// partagés).
  late final TitreDepuisChapitre _titreDepuisChapitre = TitreDepuisChapitre(
    _client,
  );

  /// Détection du type d'un site non configuré (ticket #10), sur le même
  /// client que le reste du service. Un détecteur propre plutôt que celui de
  /// `ServiceAjoutSite` : celui-ci ne l'expose pas, et lui ajouter une
  /// méthode d'instance casserait les faux services des tests de
  /// l'interface.
  late final DetecteurTypeSite _detecteur = DetecteurTypeSite(_client);

  /// Réglages du client (langues de lecture, niveaux de contenu).
  /// Facultatif pour ne pas casser les appelants existants : sans lui, les
  /// valeurs par défaut s'appliquent.
  final ServiceParametres? _serviceParametres;

  /// Stockage des couvertures sur l'appareil (voir le constructeur).
  final StockageTelechargements? _stockage;

  /// Sites de chaque titre (étape 8). Facultatif pour ne pas casser les
  /// appelants existants : sans lui, un titre n'a que son site principal et
  /// l'ajout ou le retrait d'un site est refusé.
  final DepotTitresSources? _depotTitresSources;

  /// Progressions de lecture importées en attente (ticket #2), appliquées
  /// après chaque enregistrement des chapitres lus sur un site. Facultatif
  /// pour ne pas casser les appelants existants : sans lui, une progression
  /// importée en attente n'est jamais appliquée par ce service.
  final DepotProgressionsImportees? _depotProgressionsImportees;

  /// Langues de lecture par défaut (« fr,en »), tant que le client n'a rien
  /// choisi dans les réglages.
  ///
  /// Gardée pour l'interface existante ; le repli réel est désormais le
  /// réglage général (`ServiceParametres.chargerLangues`).
  static final String languesParDefaut = languesParDefautClient.join(',');

  /// Nom donné à la source MangaDex quand elle est ajoutée automatiquement.
  static const String nomSourceMangaDex = 'MangaDex';

  /// Couvertures déjà téléchargées pendant cette session, par URL, de la
  /// moins récemment demandée à la plus récente (l'ordre d'insertion d'une
  /// `Map` Dart sert de liste « LRU »).
  ///
  /// Évite de redemander la même image au site à chaque affichage de la
  /// grille (règle de charge des sites, PLAYBOOK.md section 10). Bornée par
  /// [tailleMaximaleCacheCouvertures] et [nombreMaximalCouverturesEnCache].
  // Sans borne, chaque originale ouverte (~1,5 Mo) et chaque image de
  // l'écran de choix resteraient en mémoire jusqu'à la fermeture.
  final Map<String, Future<Uint8List>> _cacheCouvertures =
      <String, Future<Uint8List>>{};

  /// Taille des couvertures arrivées de [_cacheCouvertures] (les demandes
  /// en cours n'y figurent pas encore).
  final Map<String, int> _taillesCouvertures = <String, int>{};

  /// Somme des valeurs de [_taillesCouvertures].
  int _tailleCacheCouvertures = 0;

  /// Couvertures dont le téléchargement a échoué pendant cette session : la
  /// grille ne les redemande pas à chaque affichage (charge des sites). Une
  /// actualisation du titre ou un choix explicite du client réessaie.
  final Set<String> _couverturesEnEchec = <String>{};

  // ---------------------------------------------------------------- Lecture

  /// Titres de la bibliothèque, avec les filtres de `DepotTitres.chargerTitres`.
  ///
  /// [niveauxContenu] : niveaux affichés (en général
  /// `ServiceParametres.chargerNiveauxContenu`) ; `null` = pas de filtre. Les
  /// titres sans niveau connu (sites autres que MangaDex) restent affichés si
  /// [inclureNiveauInconnu] vaut `true`.
  ///
  /// Un filtre sur [idCategorie] porte sur le **groupe** de la catégorie
  /// (regroupements de `ServiceCategories`). Pour plusieurs catégories
  /// incluses ou exclues : `ServiceCategories.chargerTitresFiltres` (une
  /// nouvelle méthode ici casserait `FauxServiceBibliotheque`, qui
  /// implémente toute cette classe dans les tests de l'interface).
  Future<List<Titre>> chargerTitres({
    String? recherche,
    int? idListe,
    int? idCategorie,
    List<String>? niveauxContenu,
    bool inclureNiveauInconnu = true,
  }) => _depotTitres.chargerTitres(
    recherche: recherche,
    idListe: idListe,
    idCategorie: idCategorie,
    niveauxContenu: niveauxContenu,
    inclureNiveauInconnu: inclureNiveauInconnu,
  );

  /// Un titre par son identifiant, ou `null`.
  Future<Titre?> chargerTitre(int idTitre) =>
      _depotTitres.chargerTitre(idTitre);

  /// Toutes les listes, dans l'ordre d'affichage choisi par le client
  /// ([reordonnerListes] ; système d'abord tant qu'il ne l'a pas changé).
  Future<List<ListeLecture>> chargerListes() => _depotListes.chargerListes();

  /// Listes qui contiennent le titre.
  Future<List<ListeLecture>> chargerListesDuTitre(int idTitre) =>
      _depotListes.chargerListesDuTitre(idTitre);

  /// Toutes les catégories connues.
  Future<List<Categorie>> chargerCategories() =>
      _depotCategories.chargerCategories();

  /// Catégories d'un titre.
  Future<List<Categorie>> chargerCategoriesDuTitre(int idTitre) =>
      _depotCategories.chargerCategoriesDuTitre(idTitre);

  /// Chapitres d'un titre, triés par numéro ; si [idSource] est donné,
  /// seulement ceux venant de ce site (filtre « site » de la fiche, étape 8).
  /// Chaque chapitre porte son site d'origine (`Chapitre.idSource`).
  Future<List<Chapitre>> chargerChapitres(int idTitre, {int? idSource}) =>
      _depotChapitres.chargerChapitres(idTitre, idSource: idSource);

  /// Un chapitre par son identifiant, ou `null` s'il n'existe plus (titre
  /// supprimé entre-temps, par exemple).
  Future<Chapitre?> chargerChapitre(int idChapitre) =>
      _depotChapitres.chargerChapitre(idChapitre);

  /// Plusieurs chapitres avec le nom de leur titre : idChapitre → chapitre
  /// et titre, dans l'ordre de [idsChapitres] (doublons ignorés). Les
  /// chapitres disparus (titre supprimé entre-temps) sont absents.
  ///
  /// Ticket #21 : l'onglet Téléchargements lisait chaque chapitre puis son
  /// titre un par un ([chargerChapitre], [chargerTitre]) ; une lecture
  /// groupée par lots fait le même travail en quelques requêtes.
  Future<Map<int, ChapitreAvecTitre>> chargerChapitresAvecTitre(
    Iterable<int> idsChapitres,
  ) => _depotChapitres.chargerChapitresAvecTitre(idsChapitres);

  /// Identifiants des titres qui ont au moins un chapitre lisible hors
  /// ligne (archive téléchargée ou fichier importé), pour le filtre
  /// « Téléchargés » de la bibliothèque (0.8.0). Une seule requête, sans
  /// réseau ; comme les autres lectures, une erreur de la base remonte à
  /// l'appelant (l'état de l'interface l'affiche).
  Future<Set<int>> chargerIdsTitresAvecChapitresTelecharges() =>
      _depotChapitres.chargerIdsTitresAvecChapitresTelecharges();

  /// Langues préférées d'un site (codes ISO 639-1, par ordre de préférence) :
  /// celles réglées pour [source], sinon [general] (le réglage général du
  /// client, `ServiceParametres.chargerLangues`), sinon [languesParDefaut].
  ///
  /// Même règle que les téléchargements automatiques : l'interface s'en sert
  /// pour mettre en avant la version d'un chapitre que le service télécharge.
  /// Fonction pure (pas de base ni de réseau), d'où le `static`.
  ///
  /// Avec [titre], ses langues propres (choisies par le client pour ce
  /// titre) passent avant tout le reste.
  ///
  /// [plusieursSites] : le titre a plusieurs sites (étape 8). Les langues
  /// propres de [source] sont alors ignorées : ordre = langues du titre,
  /// sinon [general].
  static List<String> languesPreferees(
    Source? source, {
    List<String>? general,
    Titre? titre,
    bool plusieursSites = false,
  }) {
    final propresAuTitre = ServiceParametres.nettoyerLangues(
      titre?.listeLanguesPreferees ?? const <String>[],
    );
    if (propresAuTitre.isNotEmpty) return propresAuTitre;
    // Relecture B1 : les langues d'un site ne décrivent que ce site. Pour un
    // titre à plusieurs sites, prendre celles du site principal ferait
    // dépendre ses langues de ce choix : passer de MangaDex à un site
    // français effacerait (24 h plus tard) toutes ses archives anglaises,
    // et un titre ajouté depuis un site français ne téléchargerait jamais
    // l'anglais de MangaDex.
    final langues = plusieursSites
        ? const <String>[]
        : SourceMangaDex.languesIsoDepuisPreference(
            source?.langueParDefaut ?? '',
          );
    if (langues.isNotEmpty) return langues;
    final propres = ServiceParametres.nettoyerLangues(general ?? const []);
    return propres.isNotEmpty
        ? propres
        : List<String>.of(languesParDefautClient);
  }

  /// Codes de langue à chercher en base pour les [langues] du client (tâche
  /// P3) : chaque langue, puis sa langue de base si c'est une variante
  /// régionale (`pt-br` → `pt`), puis ses variantes régionales connues
  /// (`pt` → `pt-br`, celles que demande MangaDex). Sans doublon, dans
  /// l'ordre. Fonction pure.
  ///
  /// Sert aux requêtes de l'onglet « Mises à jour », qui comparent les
  /// codes exactement : sans cela, un chapitre `pt-br` accepté par les
  /// règles (`PolitiqueTelechargement.rangLangue`) n'y apparaîtrait pas.
  ///
  /// LIMITE : une variante absente de la liste de MangaDex (`fr-ca`, par
  /// exemple) n'est trouvée que si le client l'a choisie exactement ; la
  /// comparaison par préfixe demanderait une évolution de
  /// `DepotChapitres.chargerDernieresParutions`.
  static List<String> languesEtVariantes(List<String> langues) {
    final codes = <String>[];
    void ajouter(String code) {
      final propre = code.trim().toLowerCase();
      if (propre.isNotEmpty && !codes.contains(propre)) codes.add(propre);
    }

    for (final langue in langues) {
      ajouter(langue);
      final base = PolitiqueTelechargement.langueDeBase(langue);
      ajouter(base);
      SourceMangaDex.languesApiDepuisIso(base).forEach(ajouter);
    }
    return codes;
  }

  /// Langues du réglage général du client.
  Future<List<String>> chargerLanguesGenerales() async =>
      await _serviceParametres?.chargerLangues() ??
      List<String>.of(languesParDefautClient);

  /// Langues à appliquer à [titre] (règles de téléchargement, version mise en
  /// avant), par ordre de préférence : langues propres au titre, sinon
  /// langues de sa source si elles sont réglées (ancien réglage par site,
  /// gardé pour compatibilité, et seulement pour un titre à un seul site),
  /// sinon réglage général.
  Future<List<String>> languesPourTitre(Titre titre) async {
    final idSource = titre.idSource;
    final source = idSource == null
        ? null
        : await _depotSources.chargerSource(idSource);
    return languesPreferees(
      source,
      general: await chargerLanguesGenerales(),
      titre: titre,
      plusieursSites: await _aPlusieursSites(titre.id),
    );
  }

  /// `true` si le titre [idTitre] a plus d'un site **lu** (sans dépôt des
  /// sites : un seul).
  Future<bool> _aPlusieursSites(int? idTitre) async {
    final depot = _depotTitresSources;
    if (depot == null || idTitre == null) return false;
    // Un lien seul ne fournit aucun chapitre : il ne change pas les langues
    // retenues pour le titre (tâche T4).
    final liens = await depot.chargerLiensTitre(idTitre);
    return liens.where((lien) => !lien.estLienSeul).length > 1;
  }

  /// Enregistre les langues propres à un titre ([langues] `null` ou vide :
  /// retour au réglage général). Les codes invalides sont ignorés. Le
  /// classement « En attente » du titre est ensuite recalculé.
  ///
  /// N'applique pas les règles de téléchargement : utiliser
  /// `ServiceTelechargement.modifierLanguesTitre`, qui enregistre de la même
  /// façon puis applique les règles (ce service ne dépend pas du service de
  /// téléchargement, qui lui dépend de celui-ci). Les chapitres d'une
  /// nouvelle langue n'apparaissent qu'à la prochaine actualisation du titre
  /// ([actualiserTitre]). Lève une [ErreurService] si le titre n'existe plus.
  Future<void> modifierLanguesTitre(int idTitre, List<String>? langues) async {
    await enregistrerLanguesTitre(_depotTitres, idTitre, langues);
    await _classerEnAttenteSansErreur(idTitre);
  }

  /// Écriture commune à [modifierLanguesTitre] et à
  /// `ServiceTelechargement.modifierLanguesTitre` : codes nettoyés, `null`
  /// ou liste vide = retour au réglage général. Lève une [ErreurService] si
  /// le titre n'existe plus.
  static Future<void> enregistrerLanguesTitre(
    DepotTitres depotTitres,
    int idTitre,
    List<String>? langues,
  ) async {
    final propres = ServiceParametres.nettoyerLangues(
      langues ?? const <String>[],
    );
    final bool modifie;
    try {
      modifie = await depotTitres.enregistrerLanguesPreferees(
        idTitre,
        propres.isEmpty ? null : propres.join(','),
      );
    } on ArgumentError {
      // Ne devrait pas arriver (codes déjà nettoyés), mais un code refusé par
      // le dépôt ne doit pas remonter comme une erreur de programmation.
      throw const ErreurService('Une des langues choisies est invalide.');
    }
    if (!modifie) {
      throw const ErreurService("Ce titre n'existe plus.");
    }
  }

  /// Nom lisible du site d'un chapitre externe (`Chapitre.urlExterne`), pour
  /// le bouton « Lire sur `site` » : « MANGA Plus », « VIZ », sinon le nom
  /// de domaine sans `www.`. Délègue à `SourceMangaDex.nomSiteExterne` :
  /// l'interface n'importe pas `lib/sources`. Fonction pure.
  static String nomSiteExterne(String urlExterne) =>
      SourceMangaDex.nomSiteExterne(urlExterne);

  /// Sites configurés.
  Future<List<Source>> chargerSources() => _depotSources.chargerSources();

  /// Source d'un titre, ou `null`.
  Future<Source?> chargerSource(int idSource) =>
      _depotSources.chargerSource(idSource);

  // ------------------------------------------------------- Ajout de titres

  /// Ajoute (ou actualise) le titre situé à [urlTitre] : fiche, catégories,
  /// chapitres et couverture (enregistrée sur l'appareil).
  ///
  /// **Site pas encore configuré** (ticket #10) : il est ajouté
  /// automatiquement. Son type vient du domaine (MangaDex, Scan-Manga,
  /// WEBTOON, sans requête) ou de la détection de sa page d'accueil (comme
  /// l'écran d'ajout de site, une requête), en essayant au besoin les autres
  /// types plausibles (`ServiceAjoutSite.typesPlausibles`). Le site n'est
  /// enregistré qu'**après** la lecture réussie du titre : un échec ne
  /// laisse jamais de site orphelin dans « Sources ». Le site ajouté est
  /// rendu dans `ResultatAjoutTitre.siteAjoute`.
  ///
  /// **Adresse d'un chapitre** (ticket #9) : l'adresse du titre est
  /// retrouvée (`TitreDepuisChapitre`) avant la lecture de la fiche, et
  /// rendue dans `ResultatAjoutTitre.urlTitreRetrouvee` ; les contrôles
  /// « déjà dans la bibliothèque » portent sur cette adresse.
  ///
  /// Le titre est placé dans les listes [idsListes] (par exemple Favoris et
  /// Suivis), puis dans « En attente » s'il n'a aucun chapitre dans les
  /// langues du client.
  ///
  /// Si [urlTitre] (ou l'adresse du titre retrouvée) est déjà l'adresse d'un
  /// **site secondaire** d'un titre de la bibliothèque (étape 8), ce titre
  /// est renvoyé sans lire sa fiche (`ResultatAjoutTitre.estDejaPresent`),
  /// après l'avoir placé dans [idsListes] : il n'est jamais créé une seconde
  /// fois.
  ///
  /// Lève une [ErreurService] (site non configuré dont le type n'a pas pu
  /// être reconnu, ou titre illisible sur un site détecté : la cause est
  /// l'`ErreurSource` du site, et `ajoutLienSeulPossible` vaut `true`),
  /// sinon laisse passer `ErreurSource` (complétée du type du site, pour le
  /// rapport d'erreur) et `ErreurBaseDeDonnees`.
  Future<ResultatAjoutTitre> ajouterTitreDepuisUrl(
    String urlTitre, {
    List<int> idsListes = const <int>[],
  }) async {
    try {
      final resultat = await _ajouterTitre(urlTitre.trim(), idsListes);
      final retrouvee = resultat.urlTitreRetrouvee;
      final site = resultat.siteAjoute;
      Journal.actuel.info(
        CategorieJournal.bibliotheque,
        '${resultat.estDejaPresent ? 'Titre déjà présent' : 'Titre ajouté'} '
        ': n°${resultat.titre.id} « ${resultat.titre.nom} » '
        '(${resultat.nombreNouveauxChapitres} chapitre(s))'
        '${retrouvee == null ? '' : ', adresse du titre retrouvée depuis un chapitre'}'
        '${site == null ? '' : ', site ${site.urlBase} ajouté automatiquement '
                  '(type ${site.typeSource.name})'}',
      );
      return resultat;
    } catch (erreur) {
      // Refus attendu (site inconnu, page illisible) : la raison suffit ;
      // seule la racine du site est notée (l'adresse peut être personnelle).
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        "Ajout d'un titre de « ${_hoteJournal(urlTitre)} » refusé",
        erreur: erreur,
      );
      rethrow;
    }
  }

  /// Corps de [ajouterTitreDepuisUrl] ([url] déjà nettoyée), sans
  /// journalisation.
  Future<ResultatAjoutTitre> _ajouterTitre(
    String url,
    List<int> idsListes,
  ) async {
    final existant = await _chargerTitreLieEnSecondaire(url);
    if (existant != null) return _renvoyerTitreExistant(existant, idsListes);
    final uri = DetecteurTypeSite.validerUrl(url);
    final plan = await _planifierLecture(url, uri);
    // Réseau d'abord : adresse du titre, fiche et chapitres ; rien n'est
    // écrit (ni site, ni titre) tant que le site n'a pas tout donné.
    final lecture = await _lireTitre(
      plan,
      url,
      controlerAdresse: _chargerTitreLieEnSecondaire,
    );
    final retrouvee = lecture.depuisChapitre ? lecture.urlTitre : null;
    final dejaPresent = lecture.titreExistant;
    if (dejaPresent != null) {
      return (await _renvoyerTitreExistant(
        dejaPresent,
        idsListes,
      ))._avecInformationsAjout(urlTitreRetrouvee: retrouvee);
    }
    // L'adresse canonique donnée par le site peut être celle d'un site
    // secondaire d'un titre existant (adresse collée sous une autre forme) ;
    // le recréer échouerait sur l'unicité des adresses.
    final existantCanonique = await _chargerTitreLieEnSecondaire(
      lecture.fiche.titre.urlTitre.trim(),
    );
    if (existantCanonique != null) {
      return (await _renvoyerTitreExistant(
        existantCanonique,
        idsListes,
      ))._avecInformationsAjout(urlTitreRetrouvee: retrouvee);
    }
    // Base ensuite : le site (s'il est nouveau), puis le titre.
    final (source, creee) = await _enregistrerSourcePreparee(lecture.source);
    final ResultatAjoutTitre resultat;
    try {
      resultat = await _ecrireDepuisSite(
        source,
        lecture.urlTitre,
        lecture.fiche,
        lecture.chapitres,
        idsListes: idsListes,
      );
    } catch (_) {
      // LIMITE : site et titre ne sont pas écrits dans une même transaction
      // (dépôts distincts). Si le titre n'a pas pu être écrit, le site créé
      // à l'instant est retiré pour ne pas laisser de site orphelin (le
      // dépôt refuse de toute façon de supprimer un site qui a des titres).
      if (creee) await _supprimerSourceCreeeSansErreur(source);
      rethrow;
    }
    return resultat._avecInformationsAjout(
      urlTitreRetrouvee: retrouvee,
      siteAjoute: creee ? source : null,
    );
  }

  /// Hôte de [url] pour le journal (`?` si l'adresse est illisible).
  static String _hoteJournal(String url) {
    final hote = Uri.tryParse(url.trim())?.host ?? '';
    return hote.isEmpty ? '?' : hote;
  }

  /// Relit la fiche et les chapitres d'un titre déjà enregistré, sur **tous**
  /// ses sites (étape 8) : la fiche (nom, couverture, résumé, catégories)
  /// vient seulement du site principal, les chapitres de chaque site.
  ///
  /// Les sites sont interrogés l'un après l'autre (une requête par site,
  /// toujours avec le délai par domaine de `ClientHttpPoli`). Un site en
  /// panne n'empêche pas les autres : son erreur est rangée dans
  /// `ResultatAjoutTitre.erreursParSite`. Si **aucun** site n'a répondu, la
  /// première erreur est levée (comme avant l'étape 8). Les sites
  /// secondaires d'une source désactivée sont ignorés ; le site principal
  /// est toujours interrogé (actualisation demandée par le client). Les
  /// liens seuls (tâche T4) ne sont jamais interrogés.
  Future<ResultatAjoutTitre> actualiserTitre(Titre titre) async {
    final idTitre = titre.id;
    if (idTitre == null) {
      throw ErreurService("« ${titre.nom} » n'est pas enregistré.");
    }
    final liens = await chargerLiensDuTitre(titre);
    if (liens.isEmpty) {
      throw ErreurService('Le site de « ${titre.nom} » n\'existe plus.');
    }
    final erreurs = <int, Object>{};
    Object? premiereErreur;
    StackTrace? pileErreur;
    var nouveaux = 0;
    var premiereLecture = 0;
    var reussis = 0;
    for (final lien in liens) {
      // Lien seul : le client l'a enregistré parce que l'application ne sait
      // pas lire ce site ; l'interroger ne ferait qu'une erreur de plus et
      // une requête inutile (PLAYBOOK.md section 10).
      if (lien.estLienSeul) continue;
      try {
        final source = await _depotSources.chargerSource(lien.idSource);
        if (source == null) {
          throw ErreurService(
            'Le site n°${lien.idSource} de « ${titre.nom} » n\'existe plus.',
          );
        }
        if (!lien.estPrincipale && !source.estActive) continue;
        // Fichier importé (source « Fichiers locaux ») : aucun site à
        // interroger, et aucun adaptateur (SourceGenerique) ne doit être
        // créé pour une adresse local:// (PLAYBOOK.md section 10).
        if (source.estFichiersLocaux) continue;
        final resultat = await _actualiserLien(
          titre,
          lien,
          source,
          classer: false,
        );
        nouveaux += resultat.nombreNouveauxChapitres;
        premiereLecture += resultat.nombreChapitresPremiereLecture;
        reussis++;
      } catch (erreur, pile) {
        // Une erreur de programmation ne doit pas passer pour un site en
        // panne : elle remonte telle quelle.
        if (erreur is Error) rethrow;
        erreurs[lien.idSource] = erreur;
        premiereErreur ??= erreur;
        pileErreur ??= pile;
      }
    }
    if (reussis == 0 && premiereErreur != null) {
      Error.throwWithStackTrace(premiereErreur, pileErreur!);
    }
    // Classement une seule fois, après les chapitres de tous les sites.
    final estEnAttente = await _classerEnAttenteSansErreur(idTitre);
    final relu = await _depotTitres.chargerTitre(idTitre) ?? titre;
    return ResultatAjoutTitre(
      relu,
      nouveaux,
      estEnAttente: estEnAttente,
      erreursParSite: erreurs,
      nombreChapitresPremiereLecture: premiereLecture,
    );
  }

  /// Actualise un seul site du titre : le principal (fiche et chapitres,
  /// comme [actualiserTitre] avant l'étape 8) ou un secondaire (chapitres
  /// seulement).
  ///
  /// Sert à `ServiceMisesAJour`, qui regroupe les requêtes par site pour
  /// n'interroger qu'un titre à la fois par site. Lève une [ErreurService] si
  /// ce site n'est pas lié au titre, et laisse passer `ErreurSource` (site
  /// injoignable) et `ErreurBaseDeDonnees`. Pour un lien seul (tâche T4),
  /// renvoie le titre tel quel, sans requête.
  Future<ResultatAjoutTitre> actualiserSiteDuTitre(
    Titre titre,
    int idSource,
  ) async {
    LienTitreSource? lien;
    for (final candidat in await chargerLiensDuTitre(titre)) {
      if (candidat.idSource == idSource) lien = candidat;
    }
    if (lien == null) {
      throw ErreurService("Ce site n'est plus lié à « ${titre.nom} ».");
    }
    if (lien.estLienSeul) return ResultatAjoutTitre(titre, 0);
    final source = await _depotSources.chargerSource(idSource);
    if (source == null) {
      throw ErreurService('Le site de « ${titre.nom} » n\'existe plus.');
    }
    // Fichier importé : rien à relire, jamais de requête (voir
    // actualiserTitre).
    if (source.estFichiersLocaux) return ResultatAjoutTitre(titre, 0);
    return _actualiserLien(titre, lien, source);
  }

  /// Actualise le site [lien] du titre (voir [actualiserSiteDuTitre]) ;
  /// [classer] : recalculer « En attente » à la fin.
  Future<ResultatAjoutTitre> _actualiserLien(
    Titre titre,
    LienTitreSource lien,
    Source source, {
    bool classer = true,
  }) async {
    // Lu avant la requête réseau : « aucun chapitre connu » décrit la base
    // telle qu'elle était avant cette lecture du site.
    final detection = await _detectionPremiereLecture(titre, lien);
    final resultat = lien.estPrincipale
        ? await _enregistrerDepuisSource(
            source,
            lien.urlTitre,
            titre: titre,
            classer: classer,
            dateDetection: detection,
          )
        : await _enregistrerChapitresDuSite(
            titre,
            source,
            lien.urlTitre,
            classer: classer,
            dateDetection: detection,
          );
    if (detection == null) return resultat;
    // Première lecture du site (U7) : tous ses chapitres reçus sont ceux
    // déjà parus à l'ajout, à ne pas annoncer comme des parutions.
    return ResultatAjoutTitre(
      resultat.titre,
      resultat.nombreNouveauxChapitres,
      estEnAttente: resultat.estEnAttente,
      estDejaPresent: resultat.estDejaPresent,
      erreursParSite: resultat.erreursParSite,
      nombreChapitresPremiereLecture: resultat.nombreNouveauxChapitres,
    );
  }

  /// Date de découverte à donner aux chapitres de la **première lecture**
  /// du site [lien] : sa date d'ajout au titre, ou `null` (maintenant) pour
  /// une lecture ordinaire.
  ///
  /// Retour de relecture (badge « Nouveau ») : un titre importé, ou un site
  /// importé sur un titre existant, n'a encore aucun chapitre ; sa première
  /// vérification a souvent lieu plus d'une heure après l'import. Sans
  /// cette règle, tous ses chapitres seraient « découverts après l'ajout »
  /// (`ParutionTitre.estDecouvertApresAjout`) et, sur un site sans date de
  /// publication, tous « Nouveau » pendant [dureeNouveaute]. Ils sont donc datés
  /// de l'ajout du site : ce sont les chapitres déjà parus à ce moment-là.
  ///
  /// Première lecture = le site a été lié après la dernière vérification
  /// du titre (ou le titre n'a jamais été vérifié) **et** aucun chapitre de
  /// ce site n'est connu. Un titre « En attente », déjà vérifié sans
  /// chapitre, n'est pas concerné : son premier chapitre reste une
  /// nouveauté.
  Future<DateTime?> _detectionPremiereLecture(
    Titre titre,
    LienTitreSource lien,
  ) async {
    final ajout = lien.dateAjout;
    final idTitre = titre.id;
    if (ajout == null || idTitre == null) return null;
    final derniere = titre.dateDerniereVerification;
    if (derniere != null && !ajout.isAfter(derniere)) return null;
    final connus = await _depotChapitres.chargerChapitres(
      idTitre,
      idSource: lien.idSource,
    );
    return connus.isEmpty ? ajout : null;
  }

  /// Récupère les chapitres d'un site **secondaire** du titre et enregistre
  /// les nouveaux avec leur site d'origine. La fiche n'est jamais lue sur
  /// un site secondaire (elle vient du principal).
  Future<ResultatAjoutTitre> _enregistrerChapitresDuSite(
    Titre titre,
    Source source,
    String urlTitre, {
    bool classer = true,
    DateTime? dateDetection,
  }) async {
    // Réseau d'abord : un site qui ne répond pas n'écrit rien.
    final chapitres = await _recupererChapitresDuSite(titre, source, urlTitre);
    return _enregistrerChapitresRecus(
      titre,
      source.id!,
      chapitres,
      classer: classer,
      dateDetection: dateDetection,
    );
  }

  /// Chapitres de [urlTitre] sur le site secondaire [source] (réseau
  /// seulement, rien n'est écrit).
  Future<List<Chapitre>> _recupererChapitresDuSite(
    Titre titre,
    Source source,
    String urlTitre,
  ) async {
    try {
      final adaptateur = await _creerAdaptateur(source, titre: titre);
      return await adaptateur.recupererChapitres(urlTitre);
    } on ErreurSource catch (erreur) {
      throw erreur.avecContexte(typeDetecte: source.typeSource);
    }
  }

  /// Enregistre les [chapitres] déjà récupérés du site [idSource] (base
  /// seulement) ; [classer] : recalculer « En attente » à la fin.
  Future<ResultatAjoutTitre> _enregistrerChapitresRecus(
    Titre titre,
    int idSource,
    List<Chapitre> chapitres, {
    bool classer = true,
    DateTime? dateDetection,
  }) async {
    final idTitre = titre.id!;
    final nouveaux = await _depotChapitres.enregistrerChapitres(
      <Chapitre>[
        for (final chapitre in chapitres) chapitre.copierAvec(idTitre: idTitre),
      ],
      idSource: idSource,
      dateDetection: dateDetection,
    );
    await _appliquerProgressionImporteeSansErreur(idTitre);
    await _depotTitres.enregistrerDateVerification(
      idTitre,
      DateTime.now().toUtc(),
    );
    final estEnAttente = classer
        ? await _classerEnAttenteSansErreur(idTitre)
        : false;
    final relu = await _depotTitres.chargerTitre(idTitre) ?? titre;
    return ResultatAjoutTitre(relu, nouveaux, estEnAttente: estEnAttente);
  }

  /// Applique la progression de lecture importée en attente du titre
  /// [idTitre] (ticket #2), juste après l'enregistrement de chapitres lus
  /// sur un site : un titre importé sans chapitre reçoit ainsi ses
  /// chapitres déjà lus dès sa première vérification. Sans progression en
  /// attente, rien n'est écrit (une lecture et une transaction vide).
  ///
  /// Ne lève jamais : un échec est journalisé et la progression reste en
  /// attente, réessayée à la lecture suivante du site ; l'actualisation du
  /// titre, déjà enregistrée, ne doit pas échouer pour autant.
  ///
  /// Pas appelée pour les chapitres enregistrés depuis le navigateur
  /// intégré (`ServiceLectureWeb`) : ils arrivent un par un, et la
  /// progression serait consommée dès le premier, avant que les autres
  /// chapitres soient connus.
  Future<void> _appliquerProgressionImporteeSansErreur(int idTitre) async {
    final depot = _depotProgressionsImportees;
    if (depot == null) return;
    try {
      final marques = await depot.marquerLusSelonProgressionImportee(idTitre);
      if (marques != null && marques > 0) {
        Journal.actuel.info(
          CategorieJournal.bibliotheque,
          'Progression importée appliquée au titre n°$idTitre : $marques '
          'chapitre(s) marqué(s) lu(s)',
        );
      }
    } on ErreurBaseDeDonnees catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        'Progression importée du titre n°$idTitre non appliquée',
        erreur: erreur,
      );
    }
  }

  // ------------------------------------------- Sites d'un titre (étape 8)

  /// Sites du titre : le principal d'abord, puis les secondaires dans
  /// l'ordre d'ajout.
  ///
  /// Sans dépôt des sites (ancien assemblage), ou si la table ne connaît pas
  /// le titre, seul le site principal est renvoyé (reconstruit depuis
  /// `Titre.idSource` / `Titre.urlTitre`). Liste vide si le titre n'a aucun
  /// site connu.
  Future<List<LienTitreSource>> chargerLiensDuTitre(Titre titre) async {
    final idTitre = titre.id;
    final depot = _depotTitresSources;
    if (depot != null && idTitre != null) {
      final liens = await depot.chargerLiensTitre(idTitre);
      if (liens.isNotEmpty) return liens;
    }
    final idSource = titre.idSource;
    if (idTitre == null || idSource == null) return const <LienTitreSource>[];
    return <LienTitreSource>[
      LienTitreSource(
        idTitre: idTitre,
        idSource: idSource,
        urlTitre: titre.urlTitre,
        estPrincipale: true,
      ),
    ];
  }

  /// Sites du titre [idTitre] pour la section « Sites » de la fiche : nom du
  /// site et nombre de chapitres connus de chacun, principal d'abord. Liste
  /// vide si le titre n'existe plus. Base seulement.
  Future<List<SiteDuTitre>> chargerSitesDuTitre(int idTitre) async {
    final titre = await _depotTitres.chargerTitre(idTitre);
    if (titre == null) return const <SiteDuTitre>[];
    final liens = await chargerLiensDuTitre(titre);
    // Une seule lecture des chapitres, comptés par site (un chapitre sans
    // site connu vient du site principal).
    final parSite = <int, int>{};
    for (final chapitre in await _depotChapitres.chargerChapitres(idTitre)) {
      final idSource = chapitre.idSource ?? titre.idSource;
      if (idSource != null) parSite[idSource] = (parSite[idSource] ?? 0) + 1;
    }
    final sites = <SiteDuTitre>[];
    for (final lien in liens) {
      final source = await _depotSources.chargerSource(lien.idSource);
      sites.add(
        SiteDuTitre(
          lien: lien,
          source: source,
          nomSite: source?.nom ?? _nomDomaine(lien.urlTitre),
          nombreChapitres: parSite[lien.idSource] ?? 0,
        ),
      );
    }
    return sites;
  }

  /// Ajoute un autre site au titre [idTitre] : [urlTitre] est l'adresse du
  /// même titre sur ce site (bouton « Ajouter un autre site » de la fiche).
  /// Renvoie le titre relu et le nombre de chapitres ajoutés depuis ce site.
  ///
  /// Le site est retrouvé parmi les sites configurés par le domaine de
  /// l'adresse. S'il n'est pas configuré, il est **ajouté automatiquement**
  /// (ticket #10) : type reconnu par le domaine (MangaDex, Scan-Manga,
  /// WEBTOON) ou détecté sur sa page d'accueil, avec essai des autres types
  /// plausibles, comme pour [ajouterTitreDepuisUrl]. Il n'est enregistré
  /// qu'après la lecture réussie du titre (`ResultatAjoutTitre.siteAjoute`).
  ///
  /// **Adresse d'un chapitre** (ticket #9) : l'adresse du titre sur ce site
  /// est d'abord retrouvée (`ResultatAjoutTitre.urlTitreRetrouvee`), et
  /// refusée si elle est déjà liée à un titre.
  ///
  /// Réseau d'abord : la fiche est demandée au site pour vérifier que
  /// l'adresse est bien celle d'un titre (une page d'accueil échoue), puis
  /// ses chapitres. Rien n'est écrit si le site ne répond pas.
  /// L'adresse retenue est celle que le site donne pour ce titre (forme
  /// canonique), comme pour le site principal.
  ///
  /// [lienSeul] à `true` (tâche T4, « Ajouter quand même comme simple
  /// lien ») : **aucune requête** au site. L'adresse est enregistrée telle
  /// quelle comme lien seul (ouverte dans le navigateur, aucun chapitre lu).
  /// Le site est retrouvé parmi les sites configurés, sinon créé d'après le
  /// domaine (type reconnu par le domaine, à défaut générique). Renvoie le
  /// titre relu et 0 chapitre.
  ///
  /// Lève une [ErreurService] (adresse déjà liée à ce titre ou à un autre,
  /// site déjà lié, site non configuré ou réglages illisibles, titre
  /// disparu) ou une `ErreurSource` (adresse invalide, site injoignable,
  /// protection anti-robot, page qui n'est pas un titre ou sans chapitre).
  /// [peutAjouterCommeLienSeul] dit si l'interface peut alors proposer de
  /// réessayer avec [lienSeul].
  ///
  /// L'interface applique ensuite les règles de téléchargement du titre
  /// (`ServiceTelechargement.appliquerRegles`).
  Future<ResultatAjoutTitre> ajouterSiteAuTitre(
    int idTitre,
    String urlTitre, {
    bool lienSeul = false,
  }) async {
    try {
      final resultat = await _ajouterSiteAuTitre(
        idTitre,
        urlTitre,
        lienSeul: lienSeul,
      );
      Journal.actuel.info(
        CategorieJournal.bibliotheque,
        'Site « ${_hoteJournal(urlTitre)} » ajouté au titre n°$idTitre'
        '${lienSeul ? ' (lien seul)' : ''} : '
        '${resultat.nombreNouveauxChapitres} chapitre(s)',
      );
      return resultat;
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        'Ajout du site « ${_hoteJournal(urlTitre)} » au titre n°$idTitre '
        'refusé',
        erreur: erreur,
      );
      rethrow;
    }
  }

  /// Corps de [ajouterSiteAuTitre], sans journalisation.
  Future<ResultatAjoutTitre> _ajouterSiteAuTitre(
    int idTitre,
    String urlTitre, {
    required bool lienSeul,
  }) async {
    final depot = _exigerDepotTitresSources();
    final uri = DetecteurTypeSite.validerUrl(urlTitre);
    final url = urlTitre.trim();
    final titre = await _exigerTitre(idTitre);
    await _refuserAdresseDejaLiee(depot, url, titre);
    if (lienSeul) {
      final source = await _trouverOuPreparerSourceLienSeul(url, uri);
      await _refuserSiteDejaLie(depot, source, titre);
      return _enregistrerLienSeul(depot, titre, source, url);
    }
    final plan = await _planifierLecture(url, uri);
    final existante = plan.sourceExistante;
    // Refusé avant toute requête : le site configuré est déjà lié.
    if (existante != null) await _refuserSiteDejaLie(depot, existante, titre);

    // Réseau d'abord : adresse du titre (depuis un chapitre, ticket #9),
    // puis la fiche, qui prouve que l'adresse est bien un titre, et les
    // chapitres.
    final lecture = await _lireTitre(
      plan,
      url,
      titre: titre,
      controlerAdresse: (urlTitreRetrouvee) async {
        await _refuserAdresseDejaLiee(depot, urlTitreRetrouvee, titre);
        return null;
      },
    );
    final urlSite = lecture.fiche.titre.urlTitre.trim();
    final urlRetenue = urlSite.isEmpty ? lecture.urlTitre : urlSite;
    if (urlRetenue != url) {
      await _refuserAdresseDejaLiee(depot, urlRetenue, titre);
    }

    // Base ensuite : site (s'il est nouveau), lien, puis chapitres.
    // LIMITE : trois écritures sans transaction commune (chaque dépôt ouvre
    // la sienne) ; si les chapitres échouent, le lien existe sans chapitres
    // et la prochaine actualisation les ajoute. Si le lien échoue, le site
    // créé à l'instant est retiré (pas de site orphelin).
    final (source, creee) = await _enregistrerSourcePreparee(lecture.source);
    try {
      try {
        await depot.ajouterSourceSecondaire(idTitre, source.id!, urlRetenue);
      } catch (_) {
        if (creee) await _supprimerSourceCreeeSansErreur(source);
        rethrow;
      }
      final nouveaux = await _depotChapitres.enregistrerChapitres(<Chapitre>[
        for (final chapitre in lecture.chapitres)
          chapitre.copierAvec(idTitre: idTitre),
      ], idSource: source.id);
      await _appliquerProgressionImporteeSansErreur(idTitre);
      final estEnAttente = await _classerEnAttenteSansErreur(idTitre);
      final relu = await _depotTitres.chargerTitre(idTitre) ?? titre;
      return ResultatAjoutTitre(
        relu,
        nouveaux,
        estEnAttente: estEnAttente,
        urlTitreRetrouvee: lecture.depuisChapitre ? lecture.urlTitre : null,
        siteAjoute: creee ? source : null,
      );
    } on ErreurBaseDeDonnees catch (erreur) {
      // Messages du dépôt déjà clairs (adresse ou site déjà lié, ajouté
      // entre-temps par un autre écran).
      throw ErreurService(erreur.message, cause: erreur);
    }
  }

  /// Lève une [ErreurService] si le site [source] (déjà configuré) est déjà
  /// lié au [titre]. Rien à vérifier pour un site pas encore enregistré.
  Future<void> _refuserSiteDejaLie(
    DepotTitresSources depot,
    Source source,
    Titre titre,
  ) async {
    final id = source.id;
    if (id == null) return;
    final liens = await depot.chargerLiensTitre(titre.id!);
    if (liens.any((lien) => lien.idSource == id)) {
      throw ErreurService(
        "Le site « ${source.nom} » est déjà lié à « ${titre.nom} ». Pour "
        "changer d'adresse, retirez-le d'abord.",
      );
    }
  }

  /// Retire le site secondaire [idSource] du titre [idTitre] et renvoie le
  /// nombre de chapitres supprimés.
  ///
  /// Les chapitres non lus et non téléchargés de ce site disparaissent ; les
  /// chapitres lus restent (l'état de lecture n'est jamais perdu). Les
  /// archives déjà téléchargées depuis ce site suivent la suppression
  /// différée : leur suppression est prévue après la durée de conservation
  /// réglée (`ServiceParametres.chargerDelaiSuppression`, 24 h par défaut ;
  /// sauf chapitre gardé par le client), et le client peut les garder
  /// entre-temps.
  ///
  /// Lève une [ErreurService] pour le site principal (en choisir d'abord un
  /// autre avec [definirSitePrincipal]) ou un site qui n'est pas lié au
  /// titre. L'interface applique ensuite les règles de téléchargement du
  /// titre (`ServiceTelechargement.appliquerRegles`).
  Future<int> retirerSiteDuTitre(int idTitre, int idSource) async {
    final depot = _exigerDepotTitresSources();
    final titre = await _exigerTitre(idTitre);
    if (titre.idSource == idSource) {
      throw const ErreurService(
        "Le site principal d'un titre ne peut pas être retiré : choisissez "
        "d'abord un autre site principal.",
      );
    }
    final int supprimes;
    try {
      supprimes = await depot.retirerSourceSecondaire(idTitre, idSource);
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message, cause: erreur);
    }
    // Après le retrait (un retrait refusé ne doit rien programmer).
    await _planifierSuppressionArchivesDuSite(idTitre, idSource);
    await _classerEnAttenteSansErreur(idTitre);
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Site n°$idSource retiré du titre n°$idTitre : $supprimes chapitre(s) '
      'supprimé(s)',
    );
    return supprimes;
  }

  /// Fait du site [idSource], déjà lié au titre [idTitre], son site
  /// principal : la fiche (nom, couverture, résumé, catégories) est relue
  /// sur ce site, avec ses chapitres. L'ancien principal devient secondaire
  /// (ses chapitres restent).
  ///
  /// Réseau d'abord : si le nouveau site ne répond pas, rien ne change et
  /// l'`ErreurSource` est levée. Renvoie le titre relu (sans requête si ce
  /// site est déjà le principal). Lève une [ErreurService] si ce site n'est
  /// pas lié au titre.
  Future<ResultatAjoutTitre> definirSitePrincipal(
    int idTitre,
    int idSource,
  ) async {
    final depot = _exigerDepotTitresSources();
    final titre = await _exigerTitre(idTitre);
    LienTitreSource? lien;
    for (final candidat in await depot.chargerLiensTitre(idTitre)) {
      if (candidat.idSource == idSource) lien = candidat;
    }
    if (lien == null) {
      throw ErreurService("Ce site n'est pas lié à « ${titre.nom} ».");
    }
    if (lien.estPrincipale) return ResultatAjoutTitre(titre, 0);
    if (lien.estLienSeul) {
      // Refusé avant toute requête : le dépôt le refuserait aussi, mais
      // seulement après une lecture inutile d'un site qu'on sait illisible.
      throw const ErreurService(
        "Ce site est un simple lien : l'application ne sait pas le lire, il "
        'ne peut donc pas devenir le site principal.',
      );
    }
    final source = await _depotSources.chargerSource(idSource);
    if (source == null) {
      throw const ErreurService("Ce site n'existe plus.");
    }
    final (fiche, chapitres) = await _recupererDepuisSite(
      source,
      lien.urlTitre,
      titre: titre,
    );
    try {
      await depot.definirSourcePrincipale(idTitre, idSource);
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message, cause: erreur);
    }
    final apres = await _depotTitres.chargerTitre(idTitre) ?? titre;
    // LIMITE : la fiche du nouveau site principal peut changer le nom ou le
    // type du titre. Les nouvelles archives iront alors dans un autre
    // dossier que les anciennes ; celles d'avant la migration 4 (sans
    // `nom_archive` en base) seraient recherchées dans le nouveau dossier
    // et deviendraient introuvables.
    return _ecrireDepuisSite(
      source,
      lien.urlTitre,
      fiche,
      chapitres,
      titre: apres,
      ancien: titre,
    );
  }

  /// Dépôt des sites, ou [ErreurService] s'il n'a pas été fourni.
  DepotTitresSources _exigerDepotTitresSources() {
    final depot = _depotTitresSources;
    if (depot == null) {
      throw const ErreurService(
        "Les sites multiples ne sont pas disponibles dans cette version.",
      );
    }
    return depot;
  }

  /// Lève une [ErreurService] si [url] est déjà l'adresse d'un site d'un
  /// titre (celui-ci ou un autre).
  Future<void> _refuserAdresseDejaLiee(
    DepotTitresSources depot,
    String url,
    Titre titre,
  ) async {
    final lien = await depot.chargerLienParUrl(url);
    if (lien == null) return;
    if (lien.idTitre == titre.id) {
      throw ErreurService(
        "Cette adresse est déjà un site de « ${titre.nom} ».",
      );
    }
    final autre = await _depotTitres.chargerTitre(lien.idTitre);
    throw ErreurService(
      "Cette adresse est déjà celle du titre « ${autre?.nom ?? '?'} » dans "
      'votre bibliothèque.',
    );
  }

  /// Sites à essayer pour lire le titre de [url] (sans rien écrire) :
  /// - le site configuré qui correspond à [url] ;
  /// - sinon, pour un site reconnu par son domaine (MangaDex, Scan-Manga,
  ///   WEBTOON), une source **non enregistrée** (sans `id`), sans requête ;
  /// - sinon (ticket #10), une source non enregistrée par type plausible,
  ///   d'après la détection de la page d'accueil (une requête,
  ///   `ServiceAjoutSite.detecterTypesPlausibles`).
  ///
  /// Une source non enregistrée n'est écrite qu'après la lecture réussie du
  /// titre. Lève une [ErreurService] (cause : l'`ErreurSource`,
  /// `ajoutLienSeulPossible`) si la page d'accueil d'un site inconnu ne peut
  /// pas être lue.
  Future<_PlanLecture> _planifierLecture(String url, Uri uri) async {
    final existante = await _serviceAjoutSite.trouverSourcePourUrl(url);
    if (existante != null) {
      return _PlanLecture(<Source>[existante], sourceExistante: existante);
    }
    final parDomaine = DetecteurTypeSite.verifierDomaine(uri);
    if (parDomaine != null) {
      return _PlanLecture(<Source>[_preparerSourceParDomaine(uri, parDomaine)]);
    }
    final List<TypeSource> types;
    try {
      types = await ServiceAjoutSite.detecterTypesPlausibles(_detecteur, url);
    } on ErreurSource catch (erreur) {
      throw ErreurService(
        "Ce site n'est pas encore configuré et son type n'a pas pu être "
        "reconnu automatiquement (${erreur.message}). Ajoutez-le dans "
        '« Sources » en choisissant son type, puis réessayez.',
        cause: erreur,
        ajoutLienSeulPossible: true,
      );
    }
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Site « ${uri.host} » non configuré : ajout automatique, type(s) à '
      'essayer : ${types.map((type) => type.name).join(', ')}',
    );
    return _PlanLecture(<Source>[
      for (final type in types)
        Source(
          nom: ServiceAjoutSite.proposerNom(uri),
          urlBase: ServiceAjoutSite.calculerUrlBase(uri),
          typeSource: type,
        ),
    ], estDetecte: true);
  }

  /// Lit sur le site le titre de [url] en suivant le [plan] (réseau
  /// seulement, rien n'est écrit) : adresse du titre si [url] est celle d'un
  /// chapitre (ticket #9), puis fiche et chapitres.
  ///
  /// [controlerAdresse] est appelée avec l'adresse du titre **retrouvée**
  /// depuis un chapitre, avant de lire la fiche : elle lève une erreur pour
  /// refuser l'ajout, ou renvoie un titre déjà présent (la lecture s'arrête
  /// alors, voir `_LectureTitre.titreExistant`).
  ///
  /// Site détecté (ticket #10) : si un type ne lit pas le titre et que
  /// l'erreur peut venir du type ([peutEssayerTypeSuivant]), le type suivant du
  /// plan est essayé ; au plus trois types (requêtes bornées), sans refaire
  /// une remontée du chapitre vers le titre qui a déjà échoué
  /// ([remonteeDejaEchouee]). Un échec
  /// final lève une [ErreurService] (cause : l'erreur du type détecté,
  /// `ajoutLienSeulPossible`) : aucun site n'a été ajouté. Pour un site déjà
  /// configuré ou reconnu par son domaine, l'`ErreurSource` est levée telle
  /// quelle (complétée du type du site).
  Future<_LectureTitre> _lireTitre(
    _PlanLecture plan,
    String url, {
    Titre? titre,
    required Future<Titre?> Function(String urlTitreRetrouvee) controlerAdresse,
  }) async {
    // Adresse du titre retrouvée par un type précédent : gardée pour les
    // types suivants, sans redemander la page du chapitre.
    String? urlResolue;
    var depuisChapitre = false;
    ErreurSource? premiereErreur;
    // Type dont la remontée du chapitre vers le titre a échoué : les types
    // qui font la même remontée (même page, même analyse) échoueraient
    // pareil et sont sautés, pour ne pas redemander la page du chapitre
    // (PLAYBOOK.md section 10).
    TypeSource? typeEchecRemontee;
    final essayes = <TypeSource>[];
    for (var i = 0; i < plan.candidats.length; i++) {
      final source = plan.candidats[i];
      if (remonteeDejaEchouee(typeEchecRemontee, source.typeSource)) {
        continue;
      }
      final SourceSite adaptateur;
      try {
        adaptateur = await _creerAdaptateur(source, titre: titre);
      } on ErreurSource catch (erreur) {
        // Depuis l'adaptateur générique (T2), tous les types ont un
        // adaptateur : seule une configuration illisible (sélecteurs JSON
        // d'un site générique déjà configuré) peut encore échouer ici.
        throw ErreurService(
          "Les réglages du site « ${source.nom} » sont illisibles : "
          "corrigez-les dans « Sources ». (${erreur.message})",
          cause: erreur,
          ajoutLienSeulPossible: true,
        );
      }
      essayes.add(source.typeSource);
      var pendantRemontee = false;
      try {
        if (urlResolue == null) {
          pendantRemontee = true;
          final adresse = await _titreDepuisChapitre.recupererUrlTitre(
            url,
            type: source.typeSource,
            urlBase: source.urlBase,
            configurationSelecteurs: source.configurationSelecteurs,
            // Seul un site déjà enregistré (configuré par le client) peut
            // avoir son accueil pour page de titre (site d'un seul titre) :
            // pour un site détecté ou reconnu par son domaine, pas encore
            // enregistré, l'accueil d'un agrégateur serait pris à tort.
            sourceConfiguree: source.id != null,
          );
          pendantRemontee = false;
          urlResolue = adresse.urlTitre;
          depuisChapitre = adresse.depuisChapitre;
          if (depuisChapitre) {
            final existant = await controlerAdresse(adresse.urlTitre);
            if (existant != null) {
              return _LectureTitre.existant(source, adresse.urlTitre, existant);
            }
          }
        }
        final fiche = await adaptateur.recupererFiche(urlResolue);
        final chapitres = await adaptateur.recupererChapitres(urlResolue);
        if (essayes.length > 1) {
          Journal.actuel.info(
            CategorieJournal.bibliotheque,
            'Site « ${Uri.tryParse(source.urlBase)?.host ?? '?'} » lu avec '
            'le type ${source.typeSource.name} (après '
            '${essayes.take(essayes.length - 1).map((type) => type.name).join(', ')})',
          );
        }
        return _LectureTitre(
          source,
          urlResolue,
          fiche,
          chapitres,
          depuisChapitre: depuisChapitre,
        );
      } on ErreurSource catch (brute) {
        // Le type du site sert au rapport d'erreur exportable (étape 6).
        final erreur = brute.avecContexte(typeDetecte: source.typeSource);
        if (!plan.estDetecte) throw erreur;
        premiereErreur ??= erreur;
        if (pendantRemontee) typeEchecRemontee ??= source.typeSource;
        if (!peutEssayerTypeSuivant(erreur)) break;
        final suivant = plan.candidats
            .skip(i + 1)
            .map((candidat) => candidat.typeSource)
            .where((type) => !remonteeDejaEchouee(typeEchecRemontee, type))
            .firstOrNull;
        if (suivant == null) break;
        Journal.actuel.info(
          CategorieJournal.bibliotheque,
          'Titre illisible avec le type ${source.typeSource.name}'
          '${pendantRemontee ? ' (adresse du titre non retrouvée)' : ''} : '
          'essai du type ${suivant.name}',
        );
      }
    }
    final erreur = premiereErreur!;
    final noms = essayes.map(nomTypeSource).join(', ');
    throw ErreurService(
      "Ce site n'est pas encore configuré et ce titre n'a pas pu y être lu "
      '(type${essayes.length > 1 ? 's essayés' : ' reconnu'} : $noms) : '
      "${erreur.message}. Aucun site n'a été ajouté. Ajoutez-le dans "
      '« Sources » en choisissant son type, puis réessayez.',
      cause: erreur,
      ajoutLienSeulPossible: true,
    );
  }

  /// `true` si l'échec [erreur] de la lecture d'un titre peut venir d'un
  /// type de site mal détecté, et qu'essayer le type suivant a donc un sens
  /// (ticket #10). Fonction pure.
  ///
  /// `false` quand un autre type échouerait pareil, pour ne pas multiplier
  /// les requêtes inutiles (PLAYBOOK.md section 10) : protection anti-robot,
  /// site injoignable (aucun octet reçu), trop de requêtes (429) ou panne
  /// du serveur (5xx). Une page reçue mais incomprise, ou une adresse
  /// propre à un thème qui n'existe pas (404 d'une liste de chapitres
  /// Madara), est un signe de type mal détecté.
  @visibleForTesting
  static bool peutEssayerTypeSuivant(ErreurSource erreur) {
    if (erreur.protectionAntiRobot) return false;
    final code = erreur.codeStatut;
    if (code == null) return erreur.octetsRecus != 0;
    return code != 429 && code < 500;
  }

  /// `true` si le [type] retrouverait l'adresse du titre depuis le chapitre
  /// exactement comme [typeEchecRemontee], dont la remontée a déjà échoué :
  /// il échouerait pareil, inutile de redemander la page. Fonction pure.
  ///
  /// MangaThemesia lit la page du chapitre avec la même analyse que Madara
  /// (`TitreDepuisChapitre.recupererUrlTitre`) : après un échec de l'un des
  /// deux, MangaThemesia échouerait pareil. Madara reste essayé après
  /// MangaThemesia (il peut déduire l'adresse de sa seule forme, sans
  /// requête) ; le générique a sa propre remontée (pages candidates) et
  /// reste toujours essayé.
  ///
  /// LIMITE : suppose que `recupererUrlTitre` traite Madara et MangaThemesia
  /// de la même façon quand une requête est nécessaire (vrai le 2026-12-02) ;
  /// à revoir si leur remontée diverge.
  @visibleForTesting
  static bool remonteeDejaEchouee(
    TypeSource? typeEchecRemontee,
    TypeSource type,
  ) {
    return type == TypeSource.mangaThemesia &&
        (typeEchecRemontee == TypeSource.madara ||
            typeEchecRemontee == TypeSource.mangaThemesia);
  }

  /// Enregistre la source préparée [source] si elle ne l'est pas encore et
  /// renvoie la source enregistrée, avec `true` si elle vient d'être créée.
  ///
  /// Si le même site a été configuré entre-temps (autre écran, ajout en
  /// parallèle), celui-ci est réutilisé au lieu de créer un doublon.
  Future<(Source, bool)> _enregistrerSourcePreparee(Source source) async {
    if (source.id != null) return (source, false);
    final existante = await _serviceAjoutSite.trouverSourcePourUrl(
      source.urlBase,
    );
    if (existante != null) return (existante, false);
    final enregistree = await _depotSources.enregistrerSource(source);
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Site ajouté automatiquement : ${enregistree.urlBase} '
      '(n°${enregistree.id}, type ${enregistree.typeSource.name})',
    );
    return (enregistree, true);
  }

  /// Retire le site [source] créé pendant un ajout qui a échoué ensuite
  /// (pas de site orphelin). Ne lève jamais : l'erreur d'origine compte
  /// plus ; un échec est journalisé (le client peut supprimer le site dans
  /// « Sources »).
  Future<void> _supprimerSourceCreeeSansErreur(Source source) async {
    final id = source.id;
    if (id == null) return;
    try {
      await _depotSources.supprimerSource(id);
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        'Site n°$id ajouté automatiquement non retiré après un échec',
        erreur: erreur,
      );
    }
  }

  /// Source **non enregistrée** pour le domaine de [uri] et le [type] : la
  /// source par défaut de ce type si elle existe (nom et adresse
  /// officiels), sinon une source nommée d'après le domaine.
  static Source _preparerSourceParDomaine(Uri uri, TypeSource type) {
    for (final parDefaut in sourcesParDefaut) {
      if (parDefaut.typeSource == type) return parDefaut.versSource();
    }
    return Source(
      nom: ServiceAjoutSite.proposerNom(uri),
      urlBase: ServiceAjoutSite.calculerUrlBase(uri),
      typeSource: type,
    );
  }

  /// Comme [_trouverOuPreparerSource], mais pour un lien seul (tâche T4) :
  /// un site inconnu n'est pas refusé. Son type ne peut pas être détecté
  /// sans requête (rien n'est demandé au site) : il est créé **générique**,
  /// type que le client peut corriger dans « Sources » le jour où il veut
  /// le lire.
  Future<Source> _trouverOuPreparerSourceLienSeul(String url, Uri uri) async {
    final existante = await _serviceAjoutSite.trouverSourcePourUrl(url);
    if (existante != null) return existante;
    return _preparerSourceParDomaine(
      uri,
      DetecteurTypeSite.verifierDomaine(uri) ?? TypeSource.generique,
    );
  }

  /// Écritures d'un lien seul (voir [ajouterSiteAuTitre]) : le site s'il est
  /// nouveau, puis le lien. Aucun chapitre, donc ni classement « En
  /// attente » à refaire ni règle de téléchargement concernée.
  Future<ResultatAjoutTitre> _enregistrerLienSeul(
    DepotTitresSources depot,
    Titre titre,
    Source source,
    String url,
  ) async {
    final idTitre = titre.id!;
    // LIMITE : deux écritures sans transaction commune (chaque dépôt ouvre
    // la sienne) : si le lien ne peut pas être écrit, le site créé à
    // l'instant est retiré (pas de site orphelin dans « Sources »).
    Source? creee;
    try {
      var idSource = source.id;
      if (idSource == null) {
        creee = await _depotSources.enregistrerSource(source);
        idSource = creee.id!;
      }
      try {
        await depot.ajouterSourceSecondaire(
          idTitre,
          idSource,
          url,
          lienSeul: true,
        );
      } catch (_) {
        if (creee != null) await _supprimerSourceCreeeSansErreur(creee);
        rethrow;
      }
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message, cause: erreur);
    }
    final relu = await _depotTitres.chargerTitre(idTitre) ?? titre;
    return ResultatAjoutTitre(relu, 0);
  }

  /// `true` si l'échec [erreur] de [ajouterSiteAuTitre] permet de proposer
  /// au client « Ajouter quand même comme simple lien » (tâche T4) : site
  /// illisible (protection anti-robot, page sans chapitre, site injoignable,
  /// erreur HTTP), non configuré, ou aux réglages illisibles. `false` pour
  /// une adresse invalide ou un refus qui resterait vrai pour un lien seul
  /// (adresse ou site déjà lié, titre disparu). Fonction pure.
  static bool peutAjouterCommeLienSeul(Object erreur) {
    if (erreur is ErreurService) return erreur.ajoutLienSeulPossible;
    if (erreur is ErreurSource) {
      // Une adresse invalide lève aussi une ErreurSource : un lien seul ne
      // la rendrait pas plus valide. Toute autre ErreurSource vient de la
      // lecture du site, après validation de l'adresse.
      final uri = Uri.tryParse(erreur.url.trim());
      return uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty;
    }
    return false;
  }

  /// Passe le site secondaire [idSource] du titre [idTitre] en lien seul
  /// ([lienSeul] à `true`) ou de nouveau en site lu (`false`, par exemple
  /// quand un site redevient lisible). Renvoie le nombre de chapitres
  /// supprimés. Base seulement (aucune requête).
  ///
  /// Passage en lien seul : comme un retrait du site
  /// ([retirerSiteDuTitre]), ses chapitres non lus, non téléchargés et non
  /// gardés disparaissent, les lus restent, et ses archives suivent la règle
  /// des 24 h. Passage en site lu : aucun chapitre n'est touché ; ils
  /// arrivent à la prochaine actualisation ([actualiserTitre]).
  ///
  /// Lève une [ErreurService] pour le site principal (un lien seul ne peut
  /// pas l'être) ou un site qui n'est pas lié au titre. L'interface applique
  /// ensuite les règles de téléchargement du titre
  /// (`ServiceTelechargement.appliquerRegles`).
  Future<int> marquerLienSeul(int idTitre, int idSource, bool lienSeul) async {
    final depot = _exigerDepotTitresSources();
    await _exigerTitre(idTitre);
    final int supprimes;
    try {
      supprimes = await depot.marquerLienSeul(idTitre, idSource, lienSeul);
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message, cause: erreur);
    }
    if (lienSeul) {
      await _planifierSuppressionArchivesDuSite(idTitre, idSource);
      await _classerEnAttenteSansErreur(idTitre);
    }
    return supprimes;
  }

  /// Essaie de lire le lien seul [idSource] du titre [idTitre] (bouton
  /// « Essayer de le lire », tâche T4) et renvoie le résultat de la lecture
  /// (nombre de nouveaux chapitres).
  ///
  /// **Réseau d'abord** : les chapitres de ce site seulement sont demandés
  /// (une lecture, pas tout le titre) pendant qu'il est encore lien seul.
  /// Seulement si elle réussit, le site redevient un site lu, ses chapitres
  /// sont enregistrés et « En attente » est recalculé. En cas d'échec, rien
  /// n'est écrit : le site reste lien seul et l'erreur est relancée
  /// (`ErreurSource` du site, complétée de son type).
  ///
  /// Lève une [ErreurService] si le titre n'existe plus ou si ce site ne lui
  /// est pas lié. Un site déjà lu est simplement relu, comme
  /// [actualiserSiteDuTitre]. Comme après [marquerLienSeul], l'interface
  /// applique ensuite les règles de téléchargement du titre
  /// (`ServiceTelechargement.appliquerRegles`) : ce service ne dépend pas du
  /// service de téléchargement.
  Future<ResultatAjoutTitre> essayerDeLireLienSeul(
    int idTitre,
    int idSource,
  ) async {
    final depot = _exigerDepotTitresSources();
    final titre = await _exigerTitre(idTitre);
    LienTitreSource? lien;
    for (final candidat in await depot.chargerLiensTitre(idTitre)) {
      if (candidat.idSource == idSource) lien = candidat;
    }
    if (lien == null) {
      throw ErreurService("Ce site n'est plus lié à « ${titre.nom} ».");
    }
    final source = await _depotSources.chargerSource(idSource);
    if (source == null) {
      throw ErreurService('Le site de « ${titre.nom} » n\'existe plus.');
    }
    if (!lien.estLienSeul) return _actualiserLien(titre, lien, source);
    // Le site reste lien seul pendant la requête : un échec (réseau, site
    // illisible, type sans adaptateur) remonte sans rien avoir écrit, et
    // l'actualisation d'une autre tâche ne l'interroge pas entre-temps.
    final chapitres = await _recupererChapitresDuSite(
      titre,
      source,
      lien.urlTitre,
    );
    // LIMITE : le passage en site lu et l'enregistrement des chapitres sont
    // deux transactions (dépôts distincts). Si l'enregistrement échoue après
    // le passage, le site reste lu sans ses chapitres : ils arrivent à la
    // prochaine actualisation (comme après `marquerLienSeul(false)`).
    try {
      await depot.marquerLienSeul(idTitre, idSource, false);
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message, cause: erreur);
    }
    return _enregistrerChapitresRecus(titre, idSource, chapitres);
  }

  /// Programme la suppression des archives du site [idSource] du titre (site
  /// retiré ou devenu lien seul) après la durée de conservation réglée
  /// (`ServiceParametres.chargerDelaiSuppression` ; [delaiSuppressionDifferee]
  /// sans service des paramètres), sauf chapitre gardé par le client,
  /// suppression déjà prévue ou « Archive complète » activée.
  Future<void> _planifierSuppressionArchivesDuSite(
    int idTitre,
    int idSource,
  ) async {
    // « Archive complète » (X7) : aucune suppression automatique, même pour
    // les archives d'un site retiré ; seul le client les supprime.
    final parametres = _serviceParametres;
    if (await parametres?.chargerArchiveComplete() ?? false) return;
    // LIMITE : hors de la transaction du dépôt ; si ces écritures échouent,
    // la prochaine application des règles de téléchargement les programme
    // (les chapitres d'un site retiré ou d'un lien seul y sont à supprimer).
    final delai =
        await parametres?.chargerDelaiSuppression() ?? delaiSuppressionDifferee;
    final echeance = DateTime.now().toUtc().add(delai);
    var prevues = 0;
    for (final chapitre in await _depotChapitres.chargerChapitres(
      idTitre,
      idSource: idSource,
    )) {
      final id = chapitre.id;
      if (id == null ||
          !chapitre.estTelecharge ||
          chapitre.estGarde ||
          chapitre.dateSuppressionPrevue != null) {
        continue;
      }
      await _depotChapitres.planifierSuppression(id, echeance);
      prevues++;
    }
    if (prevues > 0) {
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Suppression prévue de $prevues archive(s) du site n°$idSource '
        '(titre n°$idTitre)',
      );
    }
  }

  /// Diagnostic de lisibilité de la page [url] (tâche T3, aide « critères
  /// de lecture ») : protection anti-robot, raisons pour lesquelles la page
  /// ne serait pas lue, remarques.
  ///
  /// **Une requête au plus** (via `ClientHttpPoli`, délai par domaine
  /// compris) ; aucune pour une adresse invalide ou un site reconnu par son
  /// domaine (MangaDex, Scan-Manga, WEBTOON : adaptateur dédié). Les
  /// critères appliqués sont ceux de l'adaptateur générique ; pour un site
  /// Madara ou MangaThemesia (configuré ou reconnu dans la page), seules la
  /// protection et les erreurs HTTP comptent. Ne lève jamais : un site
  /// injoignable donne un diagnostic avec la raison « injoignable ».
  Future<DiagnosticLisibilite> diagnostiquerSite(String url) async {
    final Uri uri;
    try {
      uri = DetecteurTypeSite.validerUrl(url);
    } on ErreurSource catch (erreur) {
      return DiagnosticLisibilite(raisons: <String>[erreur.message]);
    }
    Source? source;
    try {
      source = await _serviceAjoutSite.trouverSourcePourUrl(url);
    } catch (erreur) {
      // Base illisible : le diagnostic se fait sans les réglages du site.
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        'Diagnostic de « ${uri.host} » : site configuré illisible',
        erreur: erreur,
      );
    }
    final type = source?.typeSource ?? DetecteurTypeSite.verifierDomaine(uri);
    if (type != null && estTypeAAdaptateurParDomaine(type)) {
      return DiagnosticLisibilite(
        raisons: const <String>[],
        remarques: <String>[
          'Site reconnu (${nomTypeSource(type)}) : il est lu par un '
              'adaptateur dédié, les critères des sites génériques ne '
              "s'appliquent pas.",
        ],
      );
    }
    final String html;
    try {
      html = await _client.recupererTexte(uri);
    } on ErreurSource catch (erreur) {
      return diagnosticDepuisErreur(erreur, uri);
    } catch (erreur) {
      if (erreur is Error) rethrow;
      return DiagnosticLisibilite(
        raisons: <String>['Le site est injoignable : $erreur'],
      );
    }
    final typeLu = type ?? DetecteurTypeSite.detecterDepuisHtml(html);
    if (typeLu != TypeSource.generique) {
      // Madara / MangaThemesia : leurs listes de chapitres ne suivent pas
      // les critères génériques (chargées à part chez Madara) ; la page a
      // été reçue sans défi ni erreur, c'est tout ce qu'on peut vérifier.
      return DiagnosticLisibilite(
        raisons: const <String>[],
        remarques: <String>[
          'Site de type ${nomTypeSource(typeLu)} : il est lu par un '
              'adaptateur dédié, les critères des sites génériques ne '
              "s'appliquent pas.",
        ],
      );
    }
    return verifierLisibilite(
      html,
      uri,
      configurationSelecteurs: source?.configurationSelecteurs,
    );
  }

  /// Diagnostic d'une page qui n'a pas pu être récupérée ([erreur] du
  /// client HTTP) : protection anti-robot, erreur HTTP ou site injoignable.
  /// Fonction pure, exposée pour les tests.
  @visibleForTesting
  static DiagnosticLisibilite diagnosticDepuisErreur(
    ErreurSource erreur,
    Uri uri,
  ) {
    if (erreur.protectionAntiRobot) {
      return DiagnosticLisibilite(
        raisons: <String>[
          "${messageProtectionAntiRobot(uri.host)}. L'application ne "
              'contourne pas ces protections : lisez ce site dans le '
              'navigateur.',
        ],
        protectionAntiRobot: true,
      );
    }
    final code = erreur.codeStatut;
    // Réponse 2xx refusée par le client (page trop lourde, illisible…) :
    // l'analyser comme une page vide afficherait « aucun chapitre trouvé »,
    // trompeur ; la vraie raison est dans le message de l'erreur.
    if (code != null && code >= 200 && code < 300) {
      return DiagnosticLisibilite(raisons: <String>[erreur.message]);
    }
    if (code != null) {
      // Même formulation que le diagnostic d'une page reçue.
      return verifierLisibilite('', uri, codeStatut: code);
    }
    return DiagnosticLisibilite(
      raisons: <String>['Le site est injoignable : ${erreur.message}.'],
    );
  }

  /// `true` si le [type] désigne un site reconnu par son domaine, lu par un
  /// adaptateur dédié sans analyse de sa page (MangaDex, Scan-Manga,
  /// WEBTOON). Fonction pure.
  static bool estTypeAAdaptateurParDomaine(TypeSource type) =>
      type == TypeSource.mangaDex ||
      type == TypeSource.scanManga ||
      type == TypeSource.webtoons;

  /// Nom lisible d'un type de site (messages du diagnostic). Fonction pure.
  static String nomTypeSource(TypeSource type) => switch (type) {
    TypeSource.mangaDex => 'MangaDex',
    TypeSource.scanManga => 'Scan-Manga',
    TypeSource.webtoons => 'WEBTOON',
    TypeSource.madara => 'WordPress Madara',
    TypeSource.mangaThemesia => 'WordPress MangaThemesia',
    TypeSource.generique => 'générique',
  };

  /// Nom de domaine d'une adresse, sans `www.` (repli d'affichage).
  static String _nomDomaine(String url) {
    final uri = Uri.tryParse(url);
    return uri == null || uri.host.isEmpty
        ? url
        : ServiceAjoutSite.proposerNom(uri);
  }

  /// Titre dont [url] est l'adresse d'un site **secondaire**, ou `null`
  /// (adresse inconnue, site principal, ou dépôt des sites absent).
  Future<Titre?> _chargerTitreLieEnSecondaire(String url) async {
    final lien = await _depotTitresSources?.chargerLienParUrl(url);
    if (lien == null || lien.estPrincipale) return null;
    return _depotTitres.chargerTitre(lien.idTitre);
  }

  /// Ajout d'un titre déjà présent par l'un de ses sites secondaires : il
  /// est placé dans [idsListes] et renvoyé tel quel, sans requête au site.
  Future<ResultatAjoutTitre> _renvoyerTitreExistant(
    Titre titre,
    List<int> idsListes,
  ) async {
    final idTitre = titre.id!;
    for (final idListe in idsListes) {
      await _depotListes.ajouterTitre(idListe, idTitre);
    }
    final estEnAttente = await _classerEnAttenteSansErreur(idTitre);
    final relu = await _depotTitres.chargerTitre(idTitre) ?? titre;
    return ResultatAjoutTitre(
      relu,
      0,
      estEnAttente: estEnAttente,
      estDejaPresent: true,
    );
  }

  /// Recherche des titres sur un site configuré (résultats non enregistrés).
  ///
  /// Les niveaux de contenu demandés au site sont ceux du réglage du client
  /// (`ServiceParametres.chargerNiveauxContenu`, par défaut tout sauf
  /// `pornographic`).
  Future<List<Titre>> rechercherSurSource(Source source, String requete) async {
    final niveaux = await _serviceParametres?.chargerNiveauxContenu();
    final identifiants = await _identifiantsApiDe(source);
    try {
      return await _fabriqueSources
          .creer(
            source,
            niveauxContenuRecherche: niveaux,
            identifiantsApi: identifiants,
          )
          .rechercher(requete);
    } on ErreurSource catch (erreur) {
      throw erreur.avecContexte(typeDetecte: source.typeSource);
    }
  }

  /// Adaptateur du site [source], réglé sur les langues utiles.
  ///
  /// Langues demandées au site : celles propres au titre (actualisation),
  /// celles de la source (si réglées) puis celles du réglage général. Un
  /// site sans langues recevrait sinon les chapitres de toutes les langues
  /// (russe, japonais…). FabriqueSources lit les langues dans
  /// `Source.langueParDefaut` : on lui passe une copie. Lève une
  /// `ErreurSource` si le type du site n'a pas encore d'adaptateur.
  Future<SourceSite> _creerAdaptateur(Source source, {Titre? titre}) async {
    // Garde-fou : la source « Fichiers locaux » n'a pas de site ; la
    // fabrique créerait sinon une SourceGenerique sur une adresse local://.
    if (source.estFichiersLocaux) {
      throw const ErreurService(
        "Un fichier importé n'a pas de site à interroger.",
      );
    }
    final general = await chargerLanguesGenerales();
    final langues = <String>{
      ...languesPreferees(source, general: general, titre: titre),
      ...languesPreferees(source, general: general),
      ...general,
    }.join(',');
    return _fabriqueSources.creer(
      source.copierAvec(langueParDefaut: langues),
      identifiantsApi: await _identifiantsApiDe(source),
    );
  }

  /// Identifiants d'API du site [source] (fournis par le client), ou `null`
  /// s'il n'en a pas ou n'est pas encore enregistré (site détecté pendant
  /// un ajout automatique).
  ///
  /// Lecture groupée de tous les sites, gardée un court moment par
  /// `ServiceAjoutSite.chargerTousIdentifiantsApi` : une vérification des
  /// mises à jour crée un adaptateur par titre et par site, sans relire la
  /// table des sources à chaque fois.
  Future<IdentifiantsApi?> _identifiantsApiDe(Source source) async {
    final id = source.id;
    if (id == null) return null;
    return (await _serviceAjoutSite.chargerTousIdentifiantsApi())[id];
  }

  /// Fiche et chapitres de [urlTitre] sur [source] (réseau seulement).
  Future<(FicheTitre, List<Chapitre>)> _recupererDepuisSite(
    Source source,
    String urlTitre, {
    Titre? titre,
  }) async {
    try {
      final adaptateur = await _creerAdaptateur(source, titre: titre);
      final fiche = await adaptateur.recupererFiche(urlTitre);
      final chapitres = await adaptateur.recupererChapitres(urlTitre);
      return (fiche, chapitres);
    } on ErreurSource catch (erreur) {
      // Le type du site sert au rapport d'erreur exportable (étape 6).
      throw erreur.avecContexte(typeDetecte: source.typeSource);
    }
  }

  /// Ajout ou actualisation depuis le site **principal** : fiche et
  /// chapitres. [classer] : recalculer « En attente » à la fin.
  Future<ResultatAjoutTitre> _enregistrerDepuisSource(
    Source source,
    String urlTitre, {
    List<int> idsListes = const <int>[],
    Titre? titre,
    bool classer = true,
    DateTime? dateDetection,
  }) async {
    if (source.id == null) {
      throw ErreurService('Le site « ${source.nom} » n\'est pas enregistré.');
    }
    // Réseau d'abord, base ensuite : si le site ne répond pas, rien n'est
    // écrit.
    final (fiche, chapitres) = await _recupererDepuisSite(
      source,
      urlTitre,
      titre: titre,
    );
    if (titre == null) {
      // Ajout : l'adresse canonique donnée par le site peut être celle d'un
      // site secondaire d'un titre existant (adresse collée sous une autre
      // forme) ; le recréer échouerait sur l'unicité des adresses.
      final existant = await _chargerTitreLieEnSecondaire(
        fiche.titre.urlTitre.trim(),
      );
      if (existant != null) return _renvoyerTitreExistant(existant, idsListes);
    }
    return _ecrireDepuisSite(
      source,
      urlTitre,
      fiche,
      chapitres,
      idsListes: idsListes,
      titre: titre,
      classer: classer,
      dateDetection: dateDetection,
    );
  }

  /// Écrit en base ce qui a été lu sur le site principal [source].
  ///
  /// [titre] : titre déjà enregistré (actualisation, changement de site
  /// principal), mis à jour par son identifiant sans changer son adresse ;
  /// `null` pour un ajout. [ancien] : état d'avant, pour savoir si la
  /// couverture du site a changé (par défaut [titre]). [dateDetection] :
  /// date de découverte donnée aux nouveaux chapitres (par défaut
  /// maintenant ; voir [_detectionPremiereLecture]).
  Future<ResultatAjoutTitre> _ecrireDepuisSite(
    Source source,
    String urlTitre,
    FicheTitre fiche,
    List<Chapitre> chapitres, {
    List<int> idsListes = const <int>[],
    Titre? titre,
    Titre? ancien,
    bool classer = true,
    DateTime? dateDetection,
  }) async {
    final idSource = source.id!;
    // Côté base, les écritures se font dans l'ordre d'importance pour le
    // client : le titre, puis ses listes (pour qu'un titre ajouté soit
    // toujours visible dans Favoris / Suivis), puis les chapitres. La date de
    // vérification n'est écrite qu'en dernier : si une étape échoue, la
    // prochaine actualisation reprendra les chapitres manquants.
    // LIMITE : ces écritures ne forment pas une seule transaction (les dépôts
    // ouvrent chacun la leur) ; un échec au milieu laisse un titre sans
    // chapitres, rattrapé à l'actualisation suivante.

    // État avant l'écriture : sert à savoir si la couverture du site a
    // changé (pour ne pas la retélécharger à chaque actualisation).
    final avant =
        ancien ?? titre ?? await _depotTitres.chargerTitreParUrl(urlTitre);

    // Le niveau de contenu vient de la fiche (MangaDex : `contentRating`) ;
    // `enregistrerTitre` l'écrit avec le reste de la fiche. Pour un titre
    // connu, l'identifiant et l'adresse enregistrés sont imposés : une
    // adresse donnée sous une autre forme par le site ne doit ni créer un
    // second titre, ni déplacer le site principal.
    final enregistre = await _depotTitres.enregistrerTitre(
      titre == null
          ? fiche.titre.copierAvec(idSource: idSource)
          : fiche.titre.copierAvec(
              id: titre.id,
              idSource: idSource,
              urlTitre: urlTitre,
            ),
      categories: fiche.categories,
    );
    final idTitre = enregistre.id!;
    for (final idListe in idsListes) {
      await _depotListes.ajouterTitre(idListe, idTitre);
    }
    final nouveaux = await _depotChapitres.enregistrerChapitres(
      chapitres
          .map((chapitre) => chapitre.copierAvec(idTitre: idTitre))
          .toList(),
      idSource: idSource,
      dateDetection: dateDetection,
    );
    await _appliquerProgressionImporteeSansErreur(idTitre);
    await _depotTitres.enregistrerDateVerification(
      idTitre,
      DateTime.now().toUtc(),
    );
    // Classement et couverture après les écritures essentielles, sans
    // jamais faire échouer l'ajout : le classement est refait à chaque
    // vérification, et la couverture à l'affichage suivant.
    final estEnAttente = classer
        ? await _classerEnAttenteSansErreur(idTitre)
        : false;
    final relu = await _depotTitres.chargerTitre(idTitre) ?? enregistre;
    await _mettreAJourCouvertureLocale(avant, relu, source);
    return ResultatAjoutTitre(relu, nouveaux, estEnAttente: estEnAttente);
  }

  // ------------------------------------------------------ Listes, lecture

  /// Ajoute le titre à la liste, puis recalcule son classement « En
  /// attente ».
  ///
  /// Lève une [ErreurService] pour « En attente », tenue automatiquement
  /// par l'application.
  Future<void> ajouterTitreALaListe(int idListe, int idTitre) async {
    await _refuserListeAutomatique(idListe);
    await _depotListes.ajouterTitre(idListe, idTitre);
    await _classerEnAttenteSansErreur(idTitre);
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Titre n°$idTitre ajouté à la liste n°$idListe',
    );
  }

  /// Retire le titre de la liste (le titre reste dans la bibliothèque), puis
  /// recalcule son classement « En attente » (un titre qui n'est plus ni
  /// favori, ni suivi, ni planifié en sort).
  ///
  /// Lève une [ErreurService] pour « En attente », tenue automatiquement
  /// par l'application.
  Future<void> retirerTitreDeLaListe(int idListe, int idTitre) async {
    await _refuserListeAutomatique(idListe);
    await _depotListes.retirerTitre(idListe, idTitre);
    await _classerEnAttenteSansErreur(idTitre);
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Titre n°$idTitre retiré de la liste n°$idListe',
    );
  }

  Future<void> _refuserListeAutomatique(int idListe) async {
    final liste = await _depotListes.chargerListe(idListe);
    if (liste != null &&
        ClassementListes.listesAutomatiques.contains(liste.nom)) {
      throw ErreurService(
        "La liste « ${liste.nom} » est tenue automatiquement : un titre y "
        "entre quand il n'a aucun chapitre dans vos langues, et en sort dès "
        "qu'un chapitre paraît.",
      );
    }
  }

  /// Nom de liste nettoyé : espaces autour retirés, suites d'espaces
  /// (tabulations, retours à la ligne collés) ramenées à une espace.
  /// Fonction pure.
  static String nettoyerNomListe(String nom) =>
      nom.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Nettoie [nom] ([nettoyerNomListe]) et lève une [ErreurService] s'il
  /// est vide ou plus long que [longueurMaxNomListe].
  static String _validerNomListe(String nom) {
    final propre = nettoyerNomListe(nom);
    if (propre.isEmpty) {
      throw const ErreurService('Donnez un nom à la liste.');
    }
    if (propre.length > longueurMaxNomListe) {
      throw const ErreurService(
        'Le nom de la liste est trop long ($longueurMaxNomListe caractères '
        'au plus).',
      );
    }
    return propre;
  }

  /// Lève une [ErreurService] si une autre liste que [idListe] porte déjà
  /// [nom], sans tenir compte de la casse, accents compris (« À relire » et
  /// « à relire ») : la base ne compare sans casse que les lettres ASCII.
  Future<void> _refuserNomListePris(String nom, {int? idListe}) async {
    final cherche = nom.toLowerCase();
    for (final liste in await _depotListes.chargerListes()) {
      if (liste.id != idListe && liste.nom.toLowerCase() == cherche) {
        throw ErreurService('Une liste nommée « ${liste.nom} » existe déjà.');
      }
    }
  }

  /// Crée une liste personnelle (placée après les autres) et la renvoie.
  ///
  /// Le nom est nettoyé ([nettoyerNomListe]). Lève une [ErreurService] si
  /// le nom est vide, trop long ou déjà pris (sans tenir compte de la
  /// casse : « favoris » est refusé).
  Future<ListeLecture> creerListe(String nom) async {
    final propre = _validerNomListe(nom);
    await _refuserNomListePris(propre);
    try {
      final liste = await _depotListes.creerListe(propre);
      Journal.actuel.info(
        CategorieJournal.bibliotheque,
        'Liste créée : n°${liste.id} « ${liste.nom} »',
      );
      return liste;
    } on ErreurBaseDeDonnees catch (erreur) {
      // Messages du dépôt déjà clairs (« Une liste nommée … existe déjà »).
      throw ErreurService(erreur.message, cause: erreur);
    }
  }

  /// Renomme une liste personnelle (dont « En attente (perso) ») et la
  /// renvoie à jour.
  ///
  /// Le nom est nettoyé ([nettoyerNomListe]). Lève une [ErreurService] pour
  /// une liste système (Favoris, Suivis, Planifié, En attente, Terminés),
  /// une liste disparue, un nom vide, trop long ou déjà pris. Changer
  /// seulement la casse du nom est accepté.
  Future<ListeLecture> renommerListe(int idListe, String nom) async {
    final propre = _validerNomListe(nom);
    await _refuserNomListePris(propre, idListe: idListe);
    try {
      final liste = await _depotListes.renommerListe(idListe, propre);
      Journal.actuel.info(
        CategorieJournal.bibliotheque,
        'Liste n°$idListe renommée en « ${liste.nom} »',
      );
      return liste;
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message, cause: erreur);
    }
  }

  /// Supprime une liste personnelle. Ses titres restent dans la
  /// bibliothèque (seule leur appartenance à la liste disparaît) ; les
  /// règles de téléchargement ne dépendent que de Favoris et Suivis, elles
  /// ne changent donc pas.
  ///
  /// Lève une [ErreurService] pour une liste système ou une liste disparue.
  Future<void> supprimerListe(int idListe) async {
    try {
      await _depotListes.supprimerListe(idListe);
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message, cause: erreur);
    }
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Liste n°$idListe supprimée',
    );
  }

  /// Enregistre l'ordre d'affichage des listes ([idsDansLOrdre] : de la
  /// première à la dernière) et renvoie toutes les listes dans ce nouvel
  /// ordre. Les listes système peuvent être déplacées comme les autres ;
  /// une liste absente de [idsDansLOrdre] (créée entre-temps) est placée
  /// après, sans rien perdre.
  ///
  /// Lève une [ErreurService], sans rien écrire, si une liste apparaît deux
  /// fois ou n'existe plus.
  Future<List<ListeLecture>> reordonnerListes(List<int> idsDansLOrdre) async {
    try {
      final listes = await _depotListes.enregistrerOrdre(idsDansLOrdre);
      Journal.actuel.info(
        CategorieJournal.bibliotheque,
        'Ordre des listes enregistré (${listes.length} liste(s))',
      );
      return listes;
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(
        "L'ordre des listes n'a pas pu être enregistré : ${erreur.message}",
        cause: erreur,
      );
    }
  }

  // ------------------------------------------ Description personnelle

  /// Enregistre la description personnelle du client pour le titre
  /// [idTitre] et renvoie le titre relu.
  ///
  /// Décision du client : la fiche venant du site (nom, résumé, auteur…)
  /// n'est pas modifiable ; seule cette description, distincte du résumé du
  /// site, lui appartient. Elle n'est jamais remplacée par l'actualisation
  /// depuis le site.
  ///
  /// Les espaces et retours à la ligne au début et à la fin sont retirés
  /// (ceux de l'intérieur sont gardés : paragraphes) ; `null` ou un texte
  /// vide efface la description. Aucune requête réseau.
  ///
  /// Lève une [ErreurService], sans rien écrire, si le titre n'existe plus
  /// ou si le texte dépasse [longueurMaxDescriptionPerso] caractères.
  Future<Titre> enregistrerDescriptionPerso(int idTitre, String? texte) async {
    final propre = DepotTitres.normaliserDescriptionPerso(texte);
    if (propre != null && propre.length > longueurMaxDescriptionPerso) {
      throw const ErreurService(
        'La description est trop longue '
        '($longueurMaxDescriptionPerso caractères au plus).',
      );
    }
    try {
      return await _depotTitres.enregistrerDescriptionPerso(idTitre, propre);
    } on ErreurBaseDeDonnees catch (erreur) {
      // Le dépôt ne lève ici que pour un titre absent ou une base en échec :
      // le message du client reste simple dans le premier cas.
      final existe = await _depotTitres.chargerTitre(idTitre) != null;
      throw ErreurService(
        existe
            ? "La description n'a pas pu être enregistrée : ${erreur.message}"
            : "Ce titre n'existe plus.",
        cause: erreur,
      );
    }
  }

  /// Supprime un titre, ses chapitres et sa couverture enregistrée.
  ///
  /// Les archives des chapitres ne sont pas effacées : utiliser
  /// `ServiceTelechargement.supprimerTitre`.
  Future<void> supprimerTitre(int idTitre) async {
    final titre = await _depotTitres.chargerTitre(idTitre);
    if (titre != null) {
      try {
        await _stockage?.supprimerCouverture(titre);
      } on ErreurStockage catch (erreur) {
        // Une image restée sur le disque ne doit pas empêcher la suppression
        // demandée par le client.
        Journal.actuel.avertissement(
          CategorieJournal.stockage,
          'Couverture de « ${titre.nom} » non supprimée',
          erreur: erreur,
        );
      }
    }
    await _depotTitres.supprimerTitre(idTitre);
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Titre n°$idTitre${titre == null ? '' : ' « ${titre.nom} »'} supprimé',
    );
  }

  /// Marque un chapitre lu ou non lu.
  Future<void> marquerLu(int idChapitre, {bool estLu = true}) =>
      _depotChapitres.marquerLu(idChapitre, estLu: estLu);

  // ------------------------------------------------------ Lus récemment

  /// Note que le client vient d'ouvrir le chapitre [idChapitre] (historique
  /// « Lus récemment », ticket #19), à l'heure de l'appareil. À appeler à
  /// **chaque** ouverture, lu jusqu'au bout ou non : lecteur de
  /// l'application, navigateur intégré (déjà fait par
  /// `ServiceLectureWeb.noterChapitreAffiche`), ouverture sur le site dans
  /// le navigateur du système.
  ///
  /// Seule la date d'ouverture change (ni l'état lu, ni le téléchargement).
  /// Renvoie `false` si le chapitre n'existe plus ou si l'écriture a
  /// échoué. **Ne lève aucune exception** : l'historique est un confort,
  /// une erreur de base ne doit pas empêcher la lecture ; elle est
  /// journalisée.
  Future<bool> enregistrerOuvertureChapitre(int idChapitre) =>
      enregistrerOuvertureSansErreur(
        _depotChapitres,
        idChapitre,
        _horloge(),
        origine: 'ouverture',
      );

  /// Écriture commune à [enregistrerOuvertureChapitre] et au navigateur
  /// intégré (`ServiceLectureWeb`) : date d'ouverture [date] (en UTC) du
  /// chapitre [idChapitre] ; `false` si le chapitre n'existe plus ou si
  /// l'écriture échoue (journalisée avec [origine]). Ne lève aucune
  /// exception.
  ///
  /// Statique (dépôt en paramètre) : partagée sans ajouter de méthode
  /// d'instance que les faux services des tests de l'interface devraient
  /// recopier.
  static Future<bool> enregistrerOuvertureSansErreur(
    DepotChapitres depot,
    int idChapitre,
    DateTime date, {
    required String origine,
  }) async {
    try {
      return await depot.enregistrerOuvertureChapitre(idChapitre, date.toUtc());
    } on Exception catch (erreur) {
      // Seules les exceptions (base illisible, verrou…) sont rattrapées :
      // un défaut de programmation (`Error`) doit rester visible.
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        'Lus récemment : $origine du chapitre n°$idChapitre non enregistrée',
        erreur: erreur,
      );
      return false;
    }
  }

  /// Historique « Lus récemment » : pour chaque titre, son dernier chapitre
  /// ouvert (date dans `ChapitreAvecTitre.chapitre.dateOuverture`, en UTC),
  /// du plus récent au plus ancien, au plus [limite] titres.
  ///
  /// [limite] est ramenée entre 0 et [limiteMaxLusRecemment] (une limite
  /// nulle ou négative donne une liste vide). Base seulement : une seule
  /// requête, quelle que soit la taille de la bibliothèque.
  Future<List<ChapitreAvecTitre>> chargerLusRecemment({
    int limite = limiteLusRecemmentParDefaut,
  }) {
    final bornee = limite.clamp(0, limiteMaxLusRecemment);
    if (bornee == 0) return Future.value(const <ChapitreAvecTitre>[]);
    return _depotChapitres.chargerLusRecemment(limite: bornee);
  }

  /// Efface l'historique « Lus récemment » : tout, ou seulement le titre
  /// [idTitre] (il disparaît alors de [chargerLusRecemment]). Renvoie le
  /// nombre de chapitres dont la date d'ouverture a été effacée. Rien
  /// d'autre ne change (état lu, positions de lecture, téléchargements).
  ///
  /// Laisse passer l'erreur de la base si l'écriture échoue (l'interface
  /// l'affiche : le client a demandé l'effacement et doit savoir s'il a
  /// échoué).
  Future<int> effacerLusRecemment({int? idTitre}) async {
    final effaces = await _depotChapitres.effacerOuvertures(idTitre: idTitre);
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Lus récemment : historique effacé '
      '(${idTitre == null ? 'tous les titres' : 'titre n°$idTitre'}, '
      '$effaces chapitre(s))',
    );
    return effaces;
  }

  /// Marque tous les chapitres d'un titre lus ou non lus.
  Future<void> marquerTousLus(int idTitre, {bool estLu = true}) =>
      _depotChapitres.marquerTousLus(idTitre, estLu: estLu);

  /// Marque lus (ou non lus si [lu] vaut `false`) les chapitres
  /// [idsChapitres] du titre [idTitre], en une transaction, et renvoie le
  /// nombre de chapitres dont l'état a changé (ceux déjà dans l'état
  /// demandé ne comptent pas).
  ///
  /// Les identifiants qui n'appartiennent pas à [idTitre] (sélection
  /// périmée, autre titre) sont ignorés : une sélection ne doit jamais
  /// toucher un autre titre. Base seulement (aucun réseau).
  ///
  /// L'état de lecture ne change pas le classement « En attente » (qui ne
  /// dépend que des chapitres parus dans les langues du client) : il n'est
  /// pas recalculé. Il change en revanche le plan de téléchargement :
  /// l'interface appelle ensuite `ServiceTelechargement.appliquerRegles`
  /// (comme après [marquerLu]). Lève une `ErreurBaseDeDonnees` si
  /// l'écriture échoue (rien n'est alors écrit).
  Future<int> marquerChapitresLus(
    int idTitre,
    Iterable<int> idsChapitres, {
    bool lu = true,
  }) async {
    final demandes = idsChapitres.toSet();
    if (demandes.isEmpty) return 0;
    final duTitre = <int>{
      for (final chapitre in await _depotChapitres.chargerChapitres(idTitre))
        ?chapitre.id,
    };
    return _depotChapitres.marquerLus(demandes.intersection(duTitre), lu: lu);
  }

  /// Marque lus (ou non lus si [lu] vaut `false`) tous les chapitres du
  /// titre [idTitre] de numéro inférieur ou égal à [numero], toutes langues
  /// et tous sites confondus, et renvoie le nombre de chapitres dont l'état
  /// a changé.
  ///
  /// Sert à « lu jusqu'ici » : le client qui reprend un titre au chapitre
  /// 40 n'a pas à cocher les 39 premiers. Mêmes suites que
  /// [marquerChapitresLus] (« En attente » inchangé, l'interface appelle
  /// ensuite `ServiceTelechargement.appliquerRegles`). Lève une
  /// [ErreurService] si [numero] n'est pas un nombre fini, une
  /// `ErreurBaseDeDonnees` si l'écriture échoue.
  Future<int> marquerLusJusqua(
    int idTitre,
    double numero, {
    bool lu = true,
  }) async {
    // Vérifié ici pour donner au client un message plutôt que
    // l'`ArgumentError` du dépôt (erreur de programmation).
    if (!numero.isFinite) {
      throw const ErreurService('Numéro de chapitre invalide.');
    }
    return _depotChapitres.marquerLusJusqua(idTitre, numero, lu: lu);
  }

  // -------------------------------------------------- Liste « En attente »

  /// Place le titre dans « En attente » ou l'en retire, selon la règle de
  /// l'étape 6 ([ClassementListes.doitEtreEnAttente]) : favori, suivi ou
  /// planifié sans aucun chapitre dans ses langues ([languesPourTitre]).
  /// Renvoie `true` si le titre est dans « En attente » après l'appel.
  ///
  /// Base seulement (aucun réseau). Sans effet si la liste n'existe pas
  /// (base antérieure à la migration 5) ou si le titre n'existe plus.
  Future<bool> classerEnAttente(int idTitre) async {
    final enAttente = await _depotListes.chargerListeParNom(nomListeEnAttente);
    final idEnAttente = enAttente?.id;
    final titre = await _depotTitres.chargerTitre(idTitre);
    if (idEnAttente == null || titre == null) return false;
    final noms = (await _depotListes.chargerListesDuTitre(idTitre))
        .map((liste) => liste.nom)
        .toSet();
    final langues = await languesPourTitre(titre);
    final doit = ClassementListes.doitEtreEnAttente(
      nomsListes: noms,
      aChapitreDansLesLangues: ClassementListes.aChapitreDansLesLangues(
        await _depotChapitres.chargerChapitres(idTitre),
        langues,
      ),
    );
    final estDedans = noms.contains(nomListeEnAttente);
    if (doit && !estDedans) {
      await _depotListes.ajouterTitre(idEnAttente, idTitre);
    } else if (!doit && estDedans) {
      await _depotListes.retirerTitre(idEnAttente, idTitre);
    }
    return doit;
  }

  /// Recalcule le classement « En attente » de tous les titres favoris,
  /// suivis, planifiés ou déjà en attente, et renvoie le nombre de titres en
  /// attente.
  ///
  /// À appeler après un changement des langues générales du client
  /// (`ServiceParametres.enregistrerLangues`) ; `ServiceMisesAJour` l'appelle
  /// aussi avant chaque vérification. Un titre en erreur est journalisé et
  /// n'empêche pas les autres.
  Future<int> classerTousEnAttente() async {
    final ids = <int>{};
    for (final nom in <String>{
      ...ClassementListes.listesSurveillees,
      nomListeEnAttente,
    }) {
      final liste = await _depotListes.chargerListeParNom(nom);
      if (liste?.id == null) continue;
      final titres = await _depotTitres.chargerTitres(idListe: liste!.id);
      ids.addAll(titres.map((titre) => titre.id).whereType<int>());
    }
    var nombre = 0;
    for (final idTitre in ids) {
      if (await _classerEnAttenteSansErreur(idTitre)) nombre++;
    }
    return nombre;
  }

  /// Comme [classerEnAttente], sans jamais lever (appel en fin d'ajout ou
  /// de changement de liste, qui ne doivent pas échouer pour si peu).
  Future<bool> _classerEnAttenteSansErreur(int idTitre) async {
    try {
      return await classerEnAttente(idTitre);
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        'Classement « En attente » du titre n°$idTitre impossible',
        erreur: erreur,
        pile: pile,
      );
      return false;
    }
  }

  // ------------------------------------------------- Onglet Mises à jour

  /// Titres suivis, favoris et en attente, triés par dernière parution dans
  /// leurs langues ([languesPourTitre]), la plus récente d'abord, avec le
  /// dernier chapitre paru. Les titres sans parution dans leurs langues
  /// viennent ensuite, par nom.
  ///
  /// Base seulement (aucun réseau). Ticket #21 (plus de 700 titres chez le
  /// client) : lectures groupées, dont le nombre ne dépend plus du nombre de
  /// titres (une par jeu de langues distinct et par lot de titres), au lieu
  /// de deux ou trois requêtes par titre. Résultat identique à l'ancien
  /// calcul titre par titre (vérifié par `lectures_groupees_services_test`).
  Future<List<ParutionTitre>> chargerDernieresParutions() async {
    final titres = <int, Titre>{};
    final enAttente = <int>{};
    for (final nom in <String>[
      nomListeSuivis,
      nomListeFavoris,
      nomListeEnAttente,
    ]) {
      final liste = await _depotListes.chargerListeParNom(nom);
      if (liste?.id == null) continue;
      for (final titre in await _depotTitres.chargerTitres(
        idListe: liste!.id,
      )) {
        final id = titre.id;
        if (id == null) continue;
        titres[id] = titre;
        if (nom == nomListeEnAttente) enAttente.add(id);
      }
    }
    if (titres.isEmpty) return const <ParutionTitre>[];

    // Sources et réglage général lus une fois pour tous les titres.
    final sources = <int, Source>{
      for (final source in await _depotSources.chargerSources())
        if (source.id != null) source.id!: source,
    };
    final general = await chargerLanguesGenerales();
    final depotSites = _depotTitresSources;
    // Même test que [_aPlusieursSites] (plus d'un site hors liens seuls),
    // en une lecture groupée ; sans dépôt des sites : un seul site.
    final nombresSites = depotSites == null
        ? const <int, int>{}
        : await depotSites.compterSitesLisibles(titres.keys);
    final languesParTitre = <int, List<String>>{
      for (final MapEntry(key: id, value: titre) in titres.entries)
        id: languesPreferees(
          sources[titre.idSource],
          general: general,
          titre: titre,
          plusieursSites: (nombresSites[id] ?? 0) > 1,
        ),
    };
    // Dernier chapitre paru de chaque titre dans ses langues (et leurs
    // variantes régionales), même choix que `chargerDernierChapitreParu`.
    final derniers = await _depotChapitres.chargerDerniersChapitresParus(
      <int, List<String>>{
        for (final MapEntry(key: id, value: langues) in languesParTitre.entries)
          id: languesEtVariantes(langues),
      },
    );
    // Sites des seuls titres qui ont un dernier chapitre (date d'ajout du
    // site de ce chapitre, pour le badge « Nouveau »).
    final liensParTitre = depotSites == null || derniers.isEmpty
        ? const <int, List<LienTitreSource>>{}
        : await depotSites.chargerLiensTitres(derniers.keys);

    final lignes = <ParutionTitre>[];
    for (final MapEntry(key: id, value: titre) in titres.entries) {
      final dernier = derniers[id];
      lignes.add(
        ParutionTitre(
          titre: titre,
          langues: languesParTitre[id]!,
          // Date de parution = celle du dernier chapitre (publication, sinon
          // détection) : c'est la même valeur que l'ancien
          // `MAX(COALESCE(date_publication, date_detection))`, puisque ce
          // chapitre est choisi par ce même ordre.
          derniereParution: dernier?.datePublication ?? dernier?.dateDetection,
          dernierChapitre: dernier,
          estEnAttente: enAttente.contains(id),
          dateAjoutSite: dernier == null || depotSites == null
              ? null
              : _dateAjoutSite(
                  liensParTitre[id] ?? const <LienTitreSource>[],
                  dernier.idSource ?? titre.idSource,
                ),
        ),
      );
    }
    lignes.sort(comparerParutions);
    return lignes;
  }

  /// Date d'ajout du site [idSource] parmi les [liens] d'un titre (sinon de
  /// son site principal, si ce site a été retiré depuis), ou `null`.
  /// Fonction pure : les liens sont lus par lot par l'appelant.
  static DateTime? _dateAjoutSite(List<LienTitreSource> liens, int? idSource) {
    for (final lien in liens) {
      if (lien.idSource == idSource) return lien.dateAjout;
    }
    for (final lien in liens) {
      if (lien.estPrincipale) return lien.dateAjout;
    }
    return null;
  }

  /// Ordre de l'onglet Mises à jour : dernière parution la plus récente
  /// d'abord, titres sans parution à la fin ; à égalité, par nom (sans
  /// tenir compte de la casse). Fonction pure, exposée pour les tests.
  static int comparerParutions(ParutionTitre a, ParutionTitre b) {
    final dateA = a.derniereParution;
    final dateB = b.derniereParution;
    if (dateA != null && dateB != null && dateA != dateB) {
      return dateB.compareTo(dateA);
    }
    if ((dateA == null) != (dateB == null)) return dateA == null ? 1 : -1;
    return a.titre.nom.toLowerCase().compareTo(b.titre.nom.toLowerCase());
  }

  // ------------------------------------------------------------ Couvertures

  /// Octets de la couverture du titre, téléchargés une fois par session.
  ///
  /// Passe par `ClientHttpPoli` (seul accès réseau autorisé) plutôt que par
  /// `Image.network`, pour respecter le délai par domaine. Tous les serveurs
  /// de MangaDex (`uploads.mangadex.org` compris) exigent un User-Agent
  /// honnête. [referer] (en général l'URL de base de la source) est envoyé
  /// car beaucoup de sites refusent les images demandées sans lui
  /// (PLAYBOOK.md section 6).
  ///
  /// Lève une `ErreurSource` si le site ne répond pas ou si la réponse n'est
  /// pas une image (`Content-Type` autre que `image/*`) ; un échec n'est pas
  /// gardé en cache. Si [referer] est WEBTOON, aucune requête n'est faite et
  /// une `ErreurSource` est levée (voir [estSiteSansCouverture]).
  Future<Uint8List> recupererCouverture(
    String urlCouverture, {
    String? referer,
  }) {
    // Appel sans titre (miniatures avec seulement l'adresse et le référent) :
    // seul le référent dit de quel site vient l'image. Erreur plutôt que
    // `null` pour garder le type de retour ; le widget affiche alors un
    // espace réservé, comme pour un échec réseau.
    final uriReferent = referer == null ? null : Uri.tryParse(referer);
    if (uriReferent != null &&
        SourceWebtoons.estHoteWebtoons(uriReferent.host)) {
      return Future<Uint8List>.error(
        ErreurSource(
          urlCouverture,
          "Les couvertures de WEBTOON ne sont pas téléchargées : choisissez "
          "une image de l'appareil.",
          typeDetecte: TypeSource.webtoons,
        ),
      );
    }
    // Retirée puis remise : passe en dernière position (la plus récente).
    final dejaDemandee = _cacheCouvertures.remove(urlCouverture);
    if (dejaDemandee != null) {
      _cacheCouvertures[urlCouverture] = dejaDemandee;
      return dejaDemandee;
    }
    final demande = _telechargerCouverture(urlCouverture, referer);
    _cacheCouvertures[urlCouverture] = demande;
    _limiterCacheCouvertures();
    // Un échec (réseau, adresse invalide ou réponse qui n'est pas une image)
    // ne doit pas rester en cache : on pourra réessayer. Retiré après coup
    // (et non dans la fonction de téléchargement) pour couvrir aussi une
    // erreur levée avant que la demande ne soit mise en cache. Le futur
    // dérivé ignore l'erreur : c'est l'appelant qui la reçoit. Le test
    // `identical` écarte une demande déjà oubliée (ou remplacée) entre-temps.
    demande.then<void>(
      (octets) {
        if (!identical(_cacheCouvertures[urlCouverture], demande)) return;
        _taillesCouvertures[urlCouverture] = octets.length;
        _tailleCacheCouvertures += octets.length;
        _limiterCacheCouvertures();
      },
      onError: (Object _) {
        if (identical(_cacheCouvertures[urlCouverture], demande)) {
          _oublierCouverture(urlCouverture);
        }
      },
    );
    return demande;
  }

  /// `true` si la couverture [urlCouverture] est gardée en mémoire pour la
  /// session (téléchargée ou en cours). Exposé pour les tests.
  @visibleForTesting
  bool estCouvertureEnCache(String urlCouverture) =>
      _cacheCouvertures.containsKey(urlCouverture);

  /// Oublie les couvertures les moins récemment demandées tant que le cache
  /// dépasse ses bornes (la plus récente peut elle-même être oubliée si elle
  /// dépasse à elle seule la taille maximale : l'appelant la reçoit quand
  /// même).
  void _limiterCacheCouvertures() {
    while (_cacheCouvertures.isNotEmpty &&
        (_tailleCacheCouvertures > tailleMaximaleCacheCouvertures ||
            _cacheCouvertures.length > nombreMaximalCouverturesEnCache)) {
      _oublierCouverture(_cacheCouvertures.keys.first);
    }
  }

  void _oublierCouverture(String urlCouverture) {
    _cacheCouvertures.remove(urlCouverture);
    final taille = _taillesCouvertures.remove(urlCouverture);
    if (taille != null) _tailleCacheCouvertures -= taille;
  }

  /// Téléchargement réel d'une couverture (voir [recupererCouverture]).
  Future<Uint8List> _telechargerCouverture(
    String urlCouverture,
    String? referer,
  ) async {
    final uri = Uri.parse(urlCouverture);
    // Pas de User-Agent précisé : `ClientHttpPoli` envoie celui de
    // l'application à tous les sites (tâche T1), ce qu'exige notamment
    // `uploads.mangadex.org` (page anti-robot HTML en 200 sinon, E10).
    return _client.recupererOctets(
      uri,
      referer: referer,
      // Une page HTML (défi anti-robot, erreur) servie en 200 ne doit pas
      // passer pour une image ni être enregistrée sur l'appareil.
      exigerImage: true,
    );
  }

  /// Adresse de la vignette d'une couverture : pour une couverture MangaDex
  /// (`https://uploads.mangadex.org/covers/<id>/<fichier>`), la version de
  /// 512 px obtenue en ajoutant [suffixeVignetteMangaDex] (documentation
  /// MangaDex, « covers » ; environ 160 Ko au lieu de 1,5 Mo). Toute autre
  /// adresse (autre site, déjà une vignette, adresse illisible) est renvoyée
  /// telle quelle. Fonction pure.
  static String adresseVignette(String urlCouverture) {
    final texte = urlCouverture.trim();
    final uri = Uri.tryParse(texte);
    if (uri == null ||
        !SourceMangaDex.estServeurMangaDex(uri.host) ||
        !uri.path.startsWith('/covers/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      return texte;
    }
    final chemin = uri.path.toLowerCase();
    // Déjà une vignette (512 ou 256 px) : ne pas empiler les suffixes.
    if (chemin.endsWith(suffixeVignetteMangaDex) ||
        chemin.endsWith(suffixePetiteVignetteMangaDex)) {
      return texte;
    }
    return uri.replace(path: '${uri.path}$suffixeVignetteMangaDex').toString();
  }

  /// Comme [recupererCouverture], mais pour la vignette de la couverture
  /// ([adresseVignette]) : grille de la bibliothèque, cartes, onglet Mises
  /// à jour. Hors MangaDex, c'est l'image d'origine.
  ///
  /// Si le site n'a pas de vignette pour cette couverture (404), l'image
  /// d'origine est demandée à la place. Lève une `ErreurSource` sinon.
  Future<Uint8List> recupererVignette(
    String urlCouverture, {
    String? referer,
  }) async =>
      (await _recupererVignetteAvecAdresse(urlCouverture, referer: referer)).$1;

  /// Vignette et adresse réellement téléchargée (pour l'extension du
  /// fichier enregistré : la vignette MangaDex est toujours un JPEG).
  Future<(Uint8List, String)> _recupererVignetteAvecAdresse(
    String urlCouverture, {
    String? referer,
  }) async {
    final vignette = adresseVignette(urlCouverture);
    if (vignette == urlCouverture.trim()) {
      return (
        await recupererCouverture(urlCouverture, referer: referer),
        urlCouverture,
      );
    }
    try {
      return (await recupererCouverture(vignette, referer: referer), vignette);
    } on ErreurSource catch (erreur) {
      // Seule une vignette absente justifie une seconde requête : un site en
      // panne ne doit pas être sollicité deux fois (PLAYBOOK.md section 10).
      if (erreur.codeStatut != 404) rethrow;
      return (
        await recupererCouverture(urlCouverture, referer: referer),
        urlCouverture,
      );
    }
  }

  /// `true` si [octets] ressemblent à une page web (HTML, XML) plutôt qu'à
  /// une image : premier caractère visible `<`. Sert à écarter une
  /// couverture enregistrée avant le contrôle du type de contenu (E10).
  ///
  /// Volontairement étroit : aucun format d'image ne commence par `<`, alors
  /// qu'une liste de signatures d'images refuserait un format rare mais
  /// valide. Fonction pure.
  static bool ressembleAUnePageWeb(List<int> octets) {
    // BOM UTF-8 éventuel, puis blancs (espace, tabulation, retours).
    var index = 0;
    if (octets.length >= 3 &&
        octets[0] == 0xEF &&
        octets[1] == 0xBB &&
        octets[2] == 0xBF) {
      index = 3;
    }
    while (index < octets.length &&
        (octets[index] == 0x20 ||
            octets[index] == 0x09 ||
            octets[index] == 0x0A ||
            octets[index] == 0x0D)) {
      index++;
    }
    return index < octets.length && octets[index] == 0x3C;
  }

  /// `true` si [couverture] (valeur de `Titre.couvertureChoisie`) désigne une
  /// image de l'appareil plutôt qu'une adresse du site.
  static bool estCouvertureLocale(String couverture) {
    final uri = Uri.tryParse(couverture.trim());
    return uri == null || (uri.scheme != 'http' && uri.scheme != 'https');
  }

  /// `true` si les couvertures du site [source] ne sont jamais téléchargées
  /// (PLAYBOOK.md section 10) : WEBTOON, dont le serveur d'images
  /// (`pstatic.net`) refuse les demandes sans `Referer` du site. Le titre
  /// s'affiche alors sans couverture, sauf image choisie sur l'appareil.
  /// Fonction pure.
  static bool estSiteSansCouverture(Source? source) =>
      source?.typeSource == TypeSource.webtoons;

  /// Chemin de la couverture enregistrée sur l'appareil (pour `Image.file`),
  /// ou `null` si aucune n'est enregistrée. Ne lève jamais.
  Future<String?> cheminCouvertureLocale(Titre titre) async {
    try {
      return await _stockage?.cheminCouverture(titre);
    } on ErreurStockage catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Couverture de « ${titre.nom} » introuvable',
        erreur: erreur,
      );
      return null;
    }
  }

  /// Couverture du titre pour la grille, les cartes et l'onglet Mises à
  /// jour : celle enregistrée sur l'appareil (lisible hors-ligne), sinon la
  /// **vignette** de la couverture voulue (`Titre.couvertureAffichee`,
  /// [adresseVignette]) téléchargée puis enregistrée sur l'appareil. Renvoie
  /// `null` si aucune n'est disponible.
  ///
  /// Ne lève jamais : un échec est journalisé, et la même adresse n'est plus
  /// redemandée au site pendant cette session (la grille peut appeler cette
  /// méthode à chaque affichage sans solliciter le site).
  ///
  /// Pour la fiche d'un titre, utiliser [chargerCouvertureOriginale].
  Future<Uint8List?> chargerCouverture(Titre titre) async {
    try {
      final locale = await _stockage?.chargerCouverture(titre);
      if (locale != null) {
        if (!ressembleAUnePageWeb(locale)) return locale;
        // Page anti-robot enregistrée par une version précédente (journal
        // des erreurs, E10) : elle ne s'afficherait jamais. On l'efface pour
        // retélécharger la vraie image ci-dessous.
        await _stockage?.supprimerCouverture(titre);
      }
    } on ErreurStockage catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Couverture locale de « ${titre.nom} » illisible',
        erreur: erreur,
      );
    }
    final voulue = titre.couvertureAffichee;
    if (voulue == null || _couverturesEnEchec.contains(voulue)) return null;
    try {
      final source = titre.idSource == null
          ? null
          : await _depotSources.chargerSource(titre.idSource!);
      // WEBTOON : aucune requête, couverture vide (sauf image de l'appareil,
      // qui ne sollicite pas le site).
      if (!estCouvertureLocale(voulue) && estSiteSansCouverture(source)) {
        return null;
      }
      final (octets, adresse) = await _octetsVignette(voulue, source);
      await _enregistrerCouvertureSurAppareil(titre, octets, adresse);
      return octets;
    } catch (erreur) {
      _couverturesEnEchec.add(voulue);
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Couverture de « ${titre.nom} » indisponible',
        erreur: erreur,
      );
      return null;
    }
  }

  /// Originales MangaDex dont le téléchargement a échoué pendant cette
  /// session (voir [chargerCouvertureOriginale]).
  final Set<String> _originalesEnEchec = <String>{};

  /// Couverture du titre en pleine taille, pour la fiche d'un titre
  /// (chargée à son ouverture).
  ///
  /// Seules les couvertures MangaDex ont une vignette distincte : leur image
  /// d'origine est téléchargée (gardée pour la session, pas enregistrée sur
  /// l'appareil, qui ne garde que la vignette). Pour les autres sites et les
  /// images de l'appareil, c'est la même image que [chargerCouverture]. En
  /// cas d'échec (hors-ligne…), la vignette est renvoyée à la place.
  ///
  /// Ne lève jamais ; renvoie `null` si aucune image n'est disponible.
  Future<Uint8List?> chargerCouvertureOriginale(Titre titre) async {
    final voulue = titre.couvertureAffichee;
    if (voulue == null ||
        estCouvertureLocale(voulue) ||
        adresseVignette(voulue) == voulue.trim() ||
        _originalesEnEchec.contains(voulue)) {
      return chargerCouverture(titre);
    }
    try {
      final source = titre.idSource == null
          ? null
          : await _depotSources.chargerSource(titre.idSource!);
      if (estSiteSansCouverture(source)) return await chargerCouverture(titre);
      return await recupererCouverture(voulue, referer: source?.urlBase);
    } catch (erreur) {
      // Une seule tentative par session : la fiche rouverte affiche
      // directement la vignette, sans solliciter le site.
      _originalesEnEchec.add(voulue);
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Couverture originale de « ${titre.nom} » indisponible',
        erreur: erreur,
      );
      return chargerCouverture(titre);
    }
  }

  /// Couvertures proposées par le site du titre (MangaDex : une par volume),
  /// pour le choix du client. Liste vide si le site n'en propose qu'une (ses
  /// adaptateurs n'implémentent pas `SourceAvecCouvertures`).
  ///
  /// Lève une `ErreurSource` si le site ne répond pas, une [ErreurService]
  /// si le titre ou son site n'existe plus.
  Future<List<CouvertureSite>> recupererCouverturesDuSite(Titre titre) async {
    final source = await _exigerSource(titre);
    // Fichier importé : pas de site, donc pas de couverture à proposer.
    if (source.estFichiersLocaux) return const <CouvertureSite>[];
    final adaptateur = _fabriqueSources.creer(
      source,
      identifiantsApi: await _identifiantsApiDe(source),
    );
    if (adaptateur is! SourceAvecCouvertures) {
      return const <CouvertureSite>[];
    }
    final avecCouvertures = adaptateur as SourceAvecCouvertures;
    try {
      return await avecCouvertures.recupererCouvertures(titre.urlTitre);
    } on ErreurSource catch (erreur) {
      throw erreur.avecContexte(typeDetecte: source.typeSource);
    }
  }

  /// Choisit une autre couverture du site ([urlCouverture], en général
  /// `CouvertureSite.url`) : téléchargée, enregistrée sur l'appareil, puis
  /// retenue pour le titre. Renvoie le titre à jour.
  ///
  /// Réseau d'abord : si l'image ne peut pas être téléchargée, rien ne
  /// change. Lève une `ErreurSource` (site injoignable) ou une
  /// [ErreurService].
  Future<Titre> choisirCouverture(int idTitre, String urlCouverture) async {
    final url = urlCouverture.trim();
    if (estCouvertureLocale(url)) {
      throw const ErreurService("L'adresse de la couverture est invalide.");
    }
    final titre = await _exigerTitre(idTitre);
    final source = await _exigerSource(titre);
    if (estSiteSansCouverture(source)) {
      throw const ErreurService(
        "Les couvertures de WEBTOON ne peuvent pas être téléchargées : "
        "choisissez une image de l'appareil.",
      );
    }
    _couverturesEnEchec.remove(url);
    _originalesEnEchec.remove(url);
    // L'appareil garde la vignette ; l'originale reste en cache de session
    // si l'écran de choix l'a déjà affichée.
    final (octets, adresse) = await _octetsVignette(url, source);
    return _retenirCouverture(titre, octets, adresse, choix: url);
  }

  /// Choisit une image de l'appareil ([cheminImage]) comme couverture : une
  /// copie est enregistrée avec le titre (elle reste lisible si l'original
  /// est déplacé), et le chemin d'origine est retenu. Renvoie le titre à
  /// jour.
  ///
  /// Lève une [ErreurService] si le fichier est illisible, vide, trop
  /// volumineux ou d'un format sans extension reconnue.
  Future<Titre> choisirCouvertureLocale(int idTitre, String cheminImage) async {
    final chemin = cheminImage.trim();
    if (chemin.isEmpty || !estCouvertureLocale(chemin)) {
      throw const ErreurService("Le chemin de l'image est invalide.");
    }
    final titre = await _exigerTitre(idTitre);
    final octets = await _lireImageLocale(chemin);
    return _retenirCouverture(titre, octets, chemin, choix: chemin);
  }

  /// Revient à la couverture fournie par le site (`Titre.urlCouverture`) :
  /// elle est retéléchargée et enregistrée sur l'appareil, puis le choix du
  /// client est effacé. Renvoie le titre à jour.
  ///
  /// Si le site ne donne aucune couverture, seul le choix est effacé (et
  /// l'image enregistrée supprimée). Lève une `ErreurSource` si le site ne
  /// répond pas (rien n'est alors modifié). Pour WEBTOON (couvertures jamais
  /// téléchargées, [estSiteSansCouverture]), c'est comme si le site n'en
  /// donnait aucune.
  Future<Titre> retablirCouvertureDuSite(int idTitre) async {
    final titre = await _exigerTitre(idTitre);
    final url = titre.urlCouverture;
    final source = url == null ? null : await _exigerSource(titre);
    if (url == null || estSiteSansCouverture(source)) {
      // LIMITE : fichier puis base, sans transaction commune (comme
      // [_retenirCouverture]).
      await _stockage?.supprimerCouverture(titre);
      await _depotTitres.enregistrerCouvertureChoisie(idTitre, null);
      return await _depotTitres.chargerTitre(idTitre) ?? titre;
    }
    _couverturesEnEchec.remove(url);
    _originalesEnEchec.remove(url);
    final (octets, adresse) = await _octetsVignette(url, source);
    return _retenirCouverture(titre, octets, adresse, choix: null);
  }

  /// Enregistre [octets] comme couverture sur l'appareil puis le [choix] en
  /// base, et relit le titre.
  Future<Titre> _retenirCouverture(
    Titre titre,
    Uint8List octets,
    String origine, {
    required String? choix,
  }) async {
    await _enregistrerCouvertureSurAppareil(titre, octets, origine);
    // LIMITE : fichier puis base, sans transaction commune ; si l'écriture
    // en base échoue, l'image affichée est déjà la nouvelle mais le choix
    // n'est pas retenu : la prochaine actualisation la remplacera par la
    // couverture précédemment choisie.
    await _depotTitres.enregistrerCouvertureChoisie(titre.id!, choix);
    return await _depotTitres.chargerTitre(titre.id!) ?? titre;
  }

  /// Après un ajout ou une actualisation : enregistre la couverture sur
  /// l'appareil si aucune ne l'est encore, ou si la couverture du site a
  /// changé (et que le client n'en a pas choisi une autre). Ne lève jamais.
  ///
  /// Une couverture déjà enregistrée et inchangée n'est pas retéléchargée :
  /// une actualisation par jour de chaque titre ne coûte ainsi aucune image
  /// au site (PLAYBOOK.md section 10).
  Future<void> _mettreAJourCouvertureLocale(
    Titre? ancien,
    Titre titre,
    Source source,
  ) async {
    final stockage = _stockage;
    if (stockage == null) return;
    final voulue = titre.couvertureAffichee;
    try {
      // Titre renommé ou changé de type par le site : son dossier change ;
      // l'ancienne image est retirée de l'ancien dossier.
      if (ancien != null &&
          (ancien.nom != titre.nom || ancien.typeTitre != titre.typeTitre)) {
        await stockage.supprimerCouverture(ancien);
      }
      if (voulue == null) return;
      // WEBTOON : aucune requête d'image (une image de l'appareil reste
      // enregistrée normalement).
      if (!estCouvertureLocale(voulue) && estSiteSansCouverture(source)) {
        return;
      }
      final dejaEnregistree = await stockage.cheminCouverture(titre) != null;
      final siteAChange =
          titre.couvertureChoisie == null &&
          ancien != null &&
          ancien.urlCouverture != titre.urlCouverture;
      if (dejaEnregistree && !siteAChange) return;
      _couverturesEnEchec.remove(voulue);
      final (octets, adresse) = await _octetsVignette(voulue, source);
      await _enregistrerCouvertureSurAppareil(titre, octets, adresse);
    } catch (erreur) {
      // La couverture n'est qu'un confort : le titre est bien ajouté, et
      // l'affichage réessaiera ([chargerCouverture]).
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Couverture de « ${titre.nom} » non enregistrée',
        erreur: erreur,
      );
    }
  }

  /// Octets à enregistrer sur l'appareil pour une couverture, avec leur
  /// origine (pour l'extension du fichier) : image de l'appareil telle
  /// quelle, sinon la vignette téléchargée par [recupererVignette] (référent :
  /// le site du titre). L'appareil ne garde que la vignette : 10 fois plus
  /// légère pour la grille (décision du client).
  Future<(Uint8List, String)> _octetsVignette(
    String couverture,
    Source? source,
  ) async {
    if (estCouvertureLocale(couverture)) {
      return (await _lireImageLocale(couverture), couverture);
    }
    // Garde-fou : les appelants écartent déjà WEBTOON ; aucune requête même
    // si l'un d'eux l'oubliait.
    if (estSiteSansCouverture(source)) {
      throw const ErreurService(
        "Les couvertures de WEBTOON ne peuvent pas être téléchargées.",
      );
    }
    return _recupererVignetteAvecAdresse(couverture, referer: source?.urlBase);
  }

  /// Écrit la couverture dans le dossier du titre (sans stockage : rien).
  /// L'extension vient des octets (format reconnu), sinon de [origine]
  /// (adresse ou chemin), `jpg` à défaut : voir [extensionImage].
  Future<void> _enregistrerCouvertureSurAppareil(
    Titre titre,
    Uint8List octets,
    String origine,
  ) async {
    final stockage = _stockage;
    if (stockage == null) return;
    final extension = extensionImage(
      octets,
      estCouvertureLocale(origine) ? Uri.file(origine).toString() : origine,
    );
    try {
      await stockage.enregistrerCouverture(titre, octets, extension);
    } on ErreurStockage catch (erreur) {
      throw ErreurService(
        "La couverture n'a pas pu être enregistrée sur l'appareil.",
        cause: erreur,
      );
    }
  }

  /// Lit une image de l'appareil choisie par le client, en refusant les
  /// fichiers vides ou plus gros que la limite du stockage (avant de les
  /// charger en mémoire).
  Future<Uint8List> _lireImageLocale(String chemin) async {
    final fichier = File(chemin);
    try {
      final taille = await fichier.length();
      if (taille == 0) {
        throw const ErreurService("L'image choisie est vide.");
      }
      if (taille > tailleMaxCouverture) {
        throw const ErreurService("L'image choisie est trop volumineuse.");
      }
      return await fichier.readAsBytes();
    } on FileSystemException catch (erreur) {
      throw ErreurService("L'image choisie est illisible.", cause: erreur);
    }
  }

  Future<Titre> _exigerTitre(int idTitre) async {
    final titre = await _depotTitres.chargerTitre(idTitre);
    if (titre == null) throw const ErreurService("Ce titre n'existe plus.");
    return titre;
  }

  Future<Source> _exigerSource(Titre titre) async {
    final idSource = titre.idSource;
    final source = idSource == null
        ? null
        : await _depotSources.chargerSource(idSource);
    if (source == null) {
      throw ErreurService('Le site de « ${titre.nom} » n\'existe plus.');
    }
    return source;
  }
}

/// Sites à essayer, dans l'ordre, pour lire un titre à ajouter (voir
/// `ServiceBibliotheque._planifierLecture`).
class _PlanLecture {
  const _PlanLecture(
    this.candidats, {
    this.sourceExistante,
    this.estDetecte = false,
  });

  /// Sources à essayer : une seule pour un site configuré ou reconnu par
  /// son domaine ; une par type plausible pour un site détecté.
  final List<Source> candidats;

  /// Site déjà configuré pour l'adresse, ou `null`.
  final Source? sourceExistante;

  /// `true` si le site n'était pas configuré et que son type vient de la
  /// détection de sa page d'accueil (ticket #10).
  final bool estDetecte;
}

/// Ce qui a été lu sur le site pour un titre à ajouter (réseau seulement,
/// rien n'est encore écrit).
class _LectureTitre {
  const _LectureTitre(
    this.source,
    this.urlTitre,
    FicheTitre this._fiche,
    List<Chapitre> this._chapitres, {
    required this.depuisChapitre,
  }) : titreExistant = null;

  /// L'adresse du titre retrouvée depuis un chapitre est celle d'un titre
  /// déjà présent : rien n'a été lu de plus.
  const _LectureTitre.existant(
    this.source,
    this.urlTitre,
    Titre this.titreExistant,
  ) : _fiche = null,
      _chapitres = null,
      depuisChapitre = true;

  /// Source qui a lu le titre (non enregistrée si `id` est `null`).
  final Source source;

  /// Adresse du titre lue (retrouvée si [depuisChapitre]).
  final String urlTitre;

  /// `true` si l'adresse donnée était celle d'un chapitre.
  final bool depuisChapitre;

  /// Titre déjà présent dans la bibliothèque à [urlTitre], ou `null`.
  final Titre? titreExistant;

  final FicheTitre? _fiche;
  final List<Chapitre>? _chapitres;

  /// Fiche lue (seulement si [titreExistant] est `null`).
  FicheTitre get fiche => _fiche!;

  /// Chapitres lus (seulement si [titreExistant] est `null`).
  List<Chapitre> get chapitres => _chapitres!;
}

/// Export des liens de la bibliothèque (tâche R7, demande du client du
/// 2026-11-16) : sites configurés et titres suivis, dans un fichier JSON
/// complet (réimportable plus tard, R8) et un fichier Markdown lisible.
library;

// Les paramètres nommés ne peuvent pas être privés en Dart : on garde des
// champs privés initialisés dans la liste d'initialisation.
// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as chemins;

import '../donnees/depot_categories.dart';
import '../donnees/depot_chapitres.dart';
import '../donnees/depot_equivalences_categories.dart';
import '../donnees/depot_listes.dart';
import '../donnees/depot_sources.dart';
import '../donnees/depot_titres.dart';
import '../donnees/depot_titres_sources.dart';
import '../donnees/stockage_telechargements.dart';
import '../modeles/chapitre.dart';
import '../modeles/groupe_categories.dart';
import '../modeles/identifiants_api.dart';
import '../modeles/journal.dart';
import '../modeles/lien_titre_source.dart';
import '../modeles/liste_lecture.dart';
import '../modeles/source.dart';
import '../modeles/titre.dart';
import '../sources/source_mangadex.dart';
import 'constantes_services.dart';
import 'erreur_service.dart';
import 'service_bibliotheque.dart';
import 'service_parametres.dart';

/// Résultat d'un export : les deux fichiers écrits et ce qu'ils contiennent.
class ResultatExport {
  /// Crée le résultat.
  const ResultatExport({
    required this.cheminJson,
    required this.cheminMarkdown,
    required this.nombreTitres,
    required this.nombreSites,
    this.nombreIdentifiantsApi = 0,
  });

  /// Nombre de sites dont les identifiants d'API (secrets) sont écrits dans
  /// le fichier JSON : 0 sans l'option `inclureIdentifiantsApi` de
  /// [ServiceExport.exporter]. L'interface peut rappeler au client de ne
  /// pas partager ce fichier quand il n'est pas nul.
  final int nombreIdentifiantsApi;

  /// Chemin complet du fichier JSON (complet, réimportable).
  final String cheminJson;

  /// Chemin complet du fichier Markdown (lisible, liens cliquables).
  final String cheminMarkdown;

  /// Nombre de titres exportés.
  final int nombreTitres;

  /// Nombre de sites exportés.
  final int nombreSites;
}

/// Un titre tel qu'il est exporté : le titre et ce qui vient d'autres tables.
class TitreExporte {
  /// Crée la ligne d'export.
  const TitreExporte({
    required this.titre,
    this.source,
    this.listes = const <String>[],
    this.categories = const <String>[],
    this.dernierChapitreLu,
    this.nombreChapitres = 0,
    this.sitesSecondaires = const <SiteExporte>[],
  });

  /// Titre enregistré.
  final Titre titre;

  /// Site principal du titre, ou `null` s'il n'existe plus.
  final Source? source;

  /// Autres sites du titre (étape 8), dans l'ordre d'ajout.
  final List<SiteExporte> sitesSecondaires;

  /// Noms des listes qui contiennent le titre (ordre d'affichage).
  final List<String> listes;

  /// Noms des catégories du titre.
  final List<String> categories;

  /// Chapitre lu de plus grand numéro, ou `null` si aucun n'est lu.
  final Chapitre? dernierChapitreLu;

  /// Nombre de chapitres connus du titre.
  final int nombreChapitres;
}

/// Un site secondaire d'un titre exporté : l'adresse du titre sur ce site.
class SiteExporte {
  /// Crée la ligne.
  const SiteExporte({required this.url, this.source, this.estLienSeul = false});

  /// Adresse du titre sur ce site.
  final String url;

  /// `true` pour un lien seul (tâche T4) : site seulement ouvert dans le
  /// navigateur, aucun chapitre lu.
  final bool estLienSeul;

  /// Site configuré, ou `null` s'il n'existe plus.
  final Source? source;
}

/// Un regroupement de catégories tel qu'il est exporté (format 3) : les
/// catégories sont désignées par leur **nom** (unique), seul repère commun à
/// deux appareils.
class EquivalenceExportee {
  /// Crée la ligne.
  const EquivalenceExportee({required this.categorie, required this.reference});

  /// Nom de la catégorie rattachée (« survival »).
  final String categorie;

  /// Nom de sa catégorie de référence (« survie »).
  final String reference;
}

/// Tout ce qu'un export contient, lu dans la base. Séparé de l'écriture des
/// fichiers pour que la mise en forme ([ServiceExport.produireJson],
/// [ServiceExport.produireMarkdown]) soit testable sans base ni disque.
class ContenuExport {
  /// Crée le contenu.
  const ContenuExport({
    required this.date,
    this.versionApplication,
    this.sources = const <Source>[],
    this.titres = const <TitreExporte>[],
    this.listes = const <ListeLecture>[],
    this.languesGenerales = const <String>[],
    this.niveauxContenu = const <String>[],
    this.equivalences = const <EquivalenceExportee>[],
    this.archiveComplete = false,
    this.progressionIncluse = true,
    this.identifiantsApi = const <String, IdentifiantsApi>{},
  });

  /// Identifiants d'API à écrire avec leur site, par adresse de base du site
  /// (`Source.urlBase`, unique) ; vide sauf si le client a choisi de les
  /// exporter (`inclureIdentifiantsApi` de [ServiceExport.exporter]). Ils ne
  /// vont que dans le JSON, jamais dans le Markdown.
  final Map<String, IdentifiantsApi> identifiantsApi;

  /// `false` si le client a choisi d'exporter **sans** sa progression de
  /// lecture (ticket #2) : `TitreExporte.dernierChapitreLu` est alors `null`
  /// pour tous les titres, et le JSON l'indique (`progressionIncluse`) pour
  /// que l'import ne confonde pas « non exportée » et « aucun chapitre lu ».
  final bool progressionIncluse;

  /// Réglage « Archive complète » du client (format 4).
  final bool archiveComplete;

  /// Regroupements de catégories (format 3), triés par référence puis par
  /// catégorie.
  final List<EquivalenceExportee> equivalences;

  /// Date de l'export (heure locale pour le Markdown, UTC dans le JSON).
  final DateTime date;

  /// Version de l'application qui a produit l'export, si connue.
  final String? versionApplication;

  /// Sites configurés.
  final List<Source> sources;

  /// Titres de la bibliothèque, triés par nom.
  final List<TitreExporte> titres;

  /// Listes, dans l'ordre d'affichage.
  final List<ListeLecture> listes;

  /// Langues de lecture générales du client.
  final List<String> languesGenerales;

  /// Niveaux de contenu affichés par le client.
  final List<String> niveauxContenu;
}

/// Écrit l'export de la bibliothèque dans `<dossier racine>/exports/`.
///
/// Le dossier est passé au constructeur (comme pour `ServiceRapportsErreur`)
/// plutôt que demandé à `StockageTelechargements`, qui ne gère que les
/// archives et les couvertures : voir [cheminDossierExports].
///
/// Aucun chemin local n'est exporté (il contiendrait le nom d'utilisateur de
/// l'appareil) : une couverture choisie sur l'appareil est réduite à son nom
/// de fichier.
class ServiceExport {
  /// Crée le service. [dossierExports] : dossier où les fichiers sont écrits
  /// (dossier temporaire dans les tests). [horloge] donne la date par
  /// défaut d'un export.
  ServiceExport({
    required DepotSources depotSources,
    required DepotTitres depotTitres,
    required DepotChapitres depotChapitres,
    required DepotListes depotListes,
    required DepotCategories depotCategories,
    required this.dossierExports,
    ServiceParametres? serviceParametres,
    String? versionApplication,
    DateTime Function()? horloge,
    DepotTitresSources? depotTitresSources,
    DepotEquivalencesCategories? depotEquivalences,
  }) : _depotTitresSources = depotTitresSources,
       _depotEquivalences = depotEquivalences,
       _depotSources = depotSources,
       _depotTitres = depotTitres,
       _depotChapitres = depotChapitres,
       _depotListes = depotListes,
       _depotCategories = depotCategories,
       _serviceParametres = serviceParametres,
       _versionApplication = versionApplication,
       _horloge = horloge ?? DateTime.now;

  /// Dossier des exports pour un dossier racine des téléchargements
  /// (`StockageTelechargements.dossierRacine`) : `<racine>/exports`.
  // LIMITE : sur Android, le dossier racine vient de
  // `getApplicationDocumentsDirectory()`, c'est-à-dire le dossier **privé**
  // de l'application (`/data/data/<paquet>/app_flutter`) : le fichier exporté
  // y est bien écrit, mais le client ne peut ni l'ouvrir ni le copier depuis
  // un gestionnaire de fichiers. Le rendre accessible demande un partage de
  // fichier (paquet du type `share_plus`) ou un dossier public choisi par le
  // client (`file_picker`) : paquet à proposer au client avant ajout.
  // Windows et Linux ne sont pas concernés (dossier « Documents » visible).
  static String cheminDossierExports(String dossierRacine) =>
      chemins.join(dossierRacine, nomDossierExports);

  /// Dossier où les fichiers sont écrits.
  final String dossierExports;

  final DepotSources _depotSources;
  final DepotTitres _depotTitres;
  final DepotChapitres _depotChapitres;
  final DepotListes _depotListes;
  final DepotCategories _depotCategories;

  /// Sites de chaque titre (étape 8) ; sans lui, seul le site principal est
  /// exporté.
  final DepotTitresSources? _depotTitresSources;

  /// Regroupements de catégories (migration 9) ; sans lui, aucun
  /// regroupement n'est exporté.
  final DepotEquivalencesCategories? _depotEquivalences;

  /// Réglages du client (langues, niveaux de contenu) ; sans lui, les
  /// valeurs par défaut sont exportées.
  final ServiceParametres? _serviceParametres;
  final String? _versionApplication;
  final DateTime Function() _horloge;

  /// Export en cours : un second appel pendant l'écriture reçoit le même
  /// résultat au lieu d'écrire une seconde paire de fichiers (double clic).
  Future<ResultatExport>? _enCours;

  /// Titre de la section Markdown des titres qui ne sont dans aucune liste.
  static const String titreSectionSansListe = 'Sans liste';

  // ---------------------------------------------------------------- Export

  /// Chemins des exports JSON présents dans [dossierExports], le plus récent
  /// d'abord (pour le dialogue d'import). Liste vide si le dossier n'existe
  /// pas encore ou ne peut pas être parcouru. Ne lève jamais.
  Future<List<String>> listerExportsJson() async {
    final dossier = Directory(dossierExports);
    final dates = <String, DateTime>{};
    try {
      if (!await dossier.exists()) return <String>[];
      await for (final entree in dossier.list(followLinks: false)) {
        if (entree is! File ||
            chemins.extension(entree.path).toLowerCase() != '.json') {
          continue;
        }
        try {
          dates[entree.path] = await entree.lastModified();
        } on FileSystemException {
          // Fichier effacé ou renommé entre la liste et la lecture de sa
          // date : il n'est simplement pas proposé.
        }
      }
    } on FileSystemException {
      // Dossier devenu illisible pendant la lecture : on propose ce qui a
      // déjà été trouvé plutôt que de faire échouer le dialogue d'import.
    }
    return dates.keys.toList()..sort((a, b) => dates[b]!.compareTo(dates[a]!));
  }

  /// Lit la bibliothèque et écrit deux fichiers dans [dossierExports] :
  /// `bibliotheque_perso-export-AAAA-MM-JJ_HHMM.json` et `.md` ([date] :
  /// maintenant par défaut, heure locale). Si ces noms sont déjà pris (deux
  /// exports dans la même minute), `_2`, `_3`… est ajouté aux deux.
  ///
  /// [inclureProgression] (ticket #2, activée par défaut) : `false` exporte
  /// sans la progression de lecture (aucun « dernier chapitre lu », ni dans
  /// le JSON ni dans le Markdown), par exemple pour partager sa liste.
  ///
  /// [inclureIdentifiantsApi] (exigence du client, **désactivée par
  /// défaut**) : `true` écrit dans le JSON les identifiants d'API de chaque
  /// site qui en a (`sources[].identifiantsApi`), pour que l'import les
  /// restaure sur un autre appareil. Ce sont des secrets en clair :
  /// l'interface ne propose l'option qu'avec l'avertissement « l'export
  /// contiendra des identifiants sensibles ». Jamais dans le Markdown (fait
  /// pour être lu, donc montré), qui signale seulement leur présence dans le
  /// JSON. Voir [ResultatExport.nombreIdentifiantsApi].
  ///
  /// Un appel pendant un export en cours reçoit le résultat de celui-ci
  /// (même s'il demandait une autre option : c'est un double clic).
  /// Lève une [ErreurService] si un fichier ne peut pas être écrit (aucun
  /// fichier n'est alors laissé à moitié), et laisse passer
  /// `ErreurBaseDeDonnees` si la base est illisible.
  Future<ResultatExport> exporter({
    DateTime? date,
    bool inclureProgression = true,
    bool inclureIdentifiantsApi = false,
  }) {
    final enCours = _enCours;
    if (enCours != null) return enCours;
    final nouveau =
        _exporter(
          date ?? _horloge(),
          inclureProgression: inclureProgression,
          inclureIdentifiantsApi: inclureIdentifiantsApi,
        ).then(
          (resultat) {
            // Le nombre seulement, jamais les noms ni les valeurs.
            Journal.actuel.info(
              CategorieJournal.export,
              'Export terminé : ${resultat.nombreTitres} titre(s), '
              '${resultat.nombreSites} site(s)'
              '${resultat.nombreIdentifiantsApi == 0 ? '' : ", identifiants d'API de ${resultat.nombreIdentifiantsApi} site(s) inclus"}'
              ' dans ${chemins.basename(resultat.cheminJson)}',
            );
            return resultat;
          },
          onError: (Object erreur, StackTrace pile) {
            // Export avec identifiants : message seul, jamais la cause brute
            // (une erreur de base ou d'écriture pourrait citer le secret).
            Journal.actuel.erreur(
              CategorieJournal.export,
              'Export impossible',
              erreur: inclureIdentifiantsApi
                  ? switch (erreur) {
                      ErreurService(:final message) =>
                        'ErreurService : $message',
                      _ => '${erreur.runtimeType}',
                    }
                  : erreur,
              pile: inclureIdentifiantsApi ? null : pile,
            );
            Error.throwWithStackTrace(erreur, pile);
          },
        );
    _enCours = nouveau;
    // Libéré après coup, réussite ou échec : un nouvel export reste possible.
    nouveau.then<void>(
      (_) => _enCours = null,
      onError: (Object _) => _enCours = null,
    );
    return nouveau;
  }

  Future<ResultatExport> _exporter(
    DateTime date, {
    required bool inclureProgression,
    required bool inclureIdentifiantsApi,
  }) async {
    final lu = await chargerContenu(date: date);
    // Options appliquées après la lecture plutôt que dans `chargerContenu` :
    // sa signature reste celle que l'interface (et ses faux services de
    // test) connaît déjà.
    final avecProgression = inclureProgression ? lu : sansProgression(lu);
    final contenu = inclureIdentifiantsApi
        ? avecIdentifiantsApi(
            avecProgression,
            await _depotSources.chargerTousIdentifiantsApi(),
          )
        : avecProgression;
    final json = produireJson(contenu);
    final markdown = produireMarkdown(contenu);
    try {
      final dossier = Directory(dossierExports);
      await dossier.create(recursive: true);
      final base = await _reserverNomDeBase(dossier, date);
      final cheminJson = '$base.json';
      final cheminMarkdown = '$base.md';
      await _ecrireLesDeux(<String, String>{
        cheminJson: json,
        cheminMarkdown: markdown,
      });
      return ResultatExport(
        cheminJson: cheminJson,
        cheminMarkdown: cheminMarkdown,
        nombreTitres: contenu.titres.length,
        nombreSites: contenu.sources.length,
        nombreIdentifiantsApi: contenu.identifiantsApi.length,
      );
    } on FileSystemException catch (erreur) {
      throw ErreurService(
        "L'export n'a pas pu être enregistré.",
        cause: erreur,
      );
    }
  }

  /// Écrit chaque texte dans un `.part`, puis renomme : un export interrompu
  /// ne laisse jamais un fichier tronqué qui passerait pour complet (l'import
  /// R8 le lirait). En cas d'erreur, les `.part` sont effacés.
  ///
  /// LIMITE : les deux renommages ne sont pas atomiques ensemble ; si le
  /// second échoue, le JSON (déjà renommé) reste seul. Il est complet et
  /// lisible : on le garde plutôt que de perdre l'export.
  Future<void> _ecrireLesDeux(Map<String, String> fichiers) async {
    final partiels = <String>[];
    try {
      for (final MapEntry(key: chemin, value: texte) in fichiers.entries) {
        final partiel = '$chemin.part';
        partiels.add(partiel);
        // UTF-8 explicite : accents, apostrophes typographiques et titres
        // japonais doivent se relire à l'identique sur toutes les plateformes.
        await File(partiel).writeAsString(texte, encoding: utf8, flush: true);
      }
      for (final chemin in fichiers.keys) {
        await File('$chemin.part').rename(chemin);
      }
    } on FileSystemException {
      for (final partiel in partiels) {
        try {
          final fichier = File(partiel);
          if (await fichier.exists()) await fichier.delete();
        } on FileSystemException {
          // Un .part restant n'est qu'un fichier en trop, sans conséquence.
        }
      }
      rethrow;
    }
  }

  /// Chemin sans extension d'un nouvel export de [date], libre pour le
  /// `.json` comme pour le `.md`.
  Future<String> _reserverNomDeBase(Directory dossier, DateTime date) async {
    final horodatage = horodatageFichier(date);
    // Borné : plusieurs dizaines d'exports dans la même minute n'ont pas de
    // sens ; la borne évite toute boucle sans fin.
    for (var numero = 1; numero <= nombreMaximalExportsMemeMinute; numero++) {
      final suffixe = numero == 1 ? '' : '_$numero';
      final base = chemins.join(
        dossier.path,
        '$prefixeFichierExport$horodatage$suffixe',
      );
      if (!await File('$base.json').exists() &&
          !await File('$base.md').exists()) {
        return base;
      }
    }
    throw FileSystemException(
      'Trop d\'exports dans la même minute',
      dossier.path,
    );
  }

  /// Horodatage du nom de fichier : `AAAA-MM-JJ_HHMM` ([date] telle quelle,
  /// en général l'heure locale, celle que le client lit). Fonction pure.
  static String horodatageFichier(DateTime date) {
    String deux(int n) => n.toString().padLeft(2, '0');
    return '${date.year.toString().padLeft(4, '0')}-${deux(date.month)}-'
        '${deux(date.day)}_${deux(date.hour)}${deux(date.minute)}';
  }

  // ------------------------------------------------------- Lecture en base

  /// Lit tout ce qu'un export contient (base seulement, aucun réseau).
  ///
  /// Une requête par titre pour ses listes, ses catégories et ses
  /// chapitres : suffisant pour une bibliothèque personnelle de quelques
  /// centaines de titres.
  Future<ContenuExport> chargerContenu({DateTime? date}) async {
    // Source système « Fichiers locaux » et titres importés écartés : un
    // fichier importé n'existe que sur cet appareil (adresse local://), il
    // ne se recrée pas depuis un JSON sur un autre appareil.
    final toutes = await _depotSources.chargerSources();
    final sources = <Source>[
      for (final source in toutes)
        if (!source.estFichiersLocaux) source,
    ];
    final sourcesParId = <int, Source>{
      for (final source in sources)
        if (source.id != null) source.id!: source,
    };
    final idsSourcesLocales = <int>{
      for (final source in toutes)
        if (source.estFichiersLocaux && source.id != null) source.id!,
    };
    final titres = <TitreExporte>[];
    // Pas d'autre filtre : l'export contient toute la bibliothèque, y compris
    // les titres masqués par le filtre de niveau de contenu.
    for (final titre in await _depotTitres.chargerTitres()) {
      final id = titre.id;
      if (id == null || idsSourcesLocales.contains(titre.idSource)) continue;
      final chapitres = await _depotChapitres.chargerChapitres(id);
      titres.add(
        TitreExporte(
          titre: titre,
          source: sourcesParId[titre.idSource],
          listes: <String>[
            for (final liste in await _depotListes.chargerListesDuTitre(id))
              liste.nom,
          ],
          categories: <String>[
            for (final categorie
                in await _depotCategories.chargerCategoriesDuTitre(id))
              categorie.nom,
          ],
          dernierChapitreLu: dernierChapitreLu(chapitres),
          nombreChapitres: chapitres.length,
          sitesSecondaires: <SiteExporte>[
            for (final lien
                in await _depotTitresSources?.chargerLiensTitre(id) ??
                    const <LienTitreSource>[])
              if (!lien.estPrincipale)
                SiteExporte(
                  url: lien.urlTitre,
                  source: sourcesParId[lien.idSource],
                  estLienSeul: lien.estLienSeul,
                ),
          ],
        ),
      );
    }
    titres.sort(
      (a, b) => a.titre.nom.toLowerCase().compareTo(b.titre.nom.toLowerCase()),
    );
    final parametres = _serviceParametres;
    return ContenuExport(
      date: date ?? _horloge(),
      versionApplication: _versionApplication,
      sources: sources,
      titres: titres,
      listes: await _depotListes.chargerListes(),
      languesGenerales: parametres == null
          ? List<String>.of(languesParDefautClient)
          : await parametres.chargerLangues(),
      niveauxContenu: parametres == null
          ? const <String>[]
          : await parametres.chargerNiveauxContenu(),
      archiveComplete:
          await parametres?.chargerArchiveComplete() ??
          ServiceParametres.archiveCompleteParDefaut,
      equivalences: <EquivalenceExportee>[
        // Groupes déjà triés par référence, rattachées triées par nom.
        for (final groupe
            in await _depotEquivalences?.chargerGroupes() ??
                const <GroupeCategories>[])
          for (final rattachee in groupe.rattachees)
            EquivalenceExportee(
              categorie: rattachee.nom,
              reference: groupe.reference.nom,
            ),
      ],
    );
  }

  /// Copie de [contenu] sans progression de lecture (ticket #2) : aucun
  /// dernier chapitre lu, et [ContenuExport.progressionIncluse] à `false`.
  /// Le reste (titres, nombres de chapitres, réglages…) est inchangé.
  /// Fonction pure.
  static ContenuExport sansProgression(ContenuExport contenu) => ContenuExport(
    date: contenu.date,
    versionApplication: contenu.versionApplication,
    sources: contenu.sources,
    titres: <TitreExporte>[
      for (final exporte in contenu.titres)
        TitreExporte(
          titre: exporte.titre,
          source: exporte.source,
          listes: exporte.listes,
          categories: exporte.categories,
          nombreChapitres: exporte.nombreChapitres,
          sitesSecondaires: exporte.sitesSecondaires,
        ),
    ],
    listes: contenu.listes,
    languesGenerales: contenu.languesGenerales,
    niveauxContenu: contenu.niveauxContenu,
    equivalences: contenu.equivalences,
    archiveComplete: contenu.archiveComplete,
    progressionIncluse: false,
    identifiantsApi: contenu.identifiantsApi,
  );

  /// Copie de [contenu] avec les identifiants d'API des sites exportés :
  /// [parIdSource] (lecture groupée `DepotSources.chargerTousIdentifiantsApi`)
  /// est ramené aux sites de [contenu] et indexé par leur `urlBase`. Les
  /// identifiants d'un site absent de l'export (« Fichiers locaux ») sont
  /// écartés. Fonction pure.
  static ContenuExport avecIdentifiantsApi(
    ContenuExport contenu,
    Map<int, IdentifiantsApi> parIdSource,
  ) => ContenuExport(
    date: contenu.date,
    versionApplication: contenu.versionApplication,
    sources: contenu.sources,
    titres: contenu.titres,
    listes: contenu.listes,
    languesGenerales: contenu.languesGenerales,
    niveauxContenu: contenu.niveauxContenu,
    equivalences: contenu.equivalences,
    archiveComplete: contenu.archiveComplete,
    progressionIncluse: contenu.progressionIncluse,
    identifiantsApi: <String, IdentifiantsApi>{
      for (final source in contenu.sources)
        source.urlBase: ?parIdSource[source.id],
    },
  );

  /// Chapitre lu de plus grand numéro (à égalité, le plus récemment publié),
  /// ou `null` si aucun n'est lu. Fonction pure.
  ///
  /// Le plus grand numéro plutôt que le dernier ouvert : la base ne garde pas
  /// la date de lecture, et c'est ce numéro que le client cherche pour
  /// reprendre sa lecture ailleurs.
  static Chapitre? dernierChapitreLu(Iterable<Chapitre> chapitres) {
    Chapitre? meilleur;
    for (final chapitre in chapitres) {
      if (!chapitre.estLu) continue;
      final actuel = meilleur;
      if (actuel == null ||
          chapitre.numero > actuel.numero ||
          (chapitre.numero == actuel.numero &&
              _plusRecent(chapitre.datePublication, actuel.datePublication))) {
        meilleur = chapitre;
      }
    }
    return meilleur;
  }

  static bool _plusRecent(DateTime? a, DateTime? b) =>
      a != null && (b == null || a.isAfter(b));

  // ------------------------------------------------------------------ JSON

  /// Couverture choisie telle qu'exportée : une adresse du site est gardée,
  /// un chemin de l'appareil est réduit à son nom de fichier (le chemin
  /// complet contiendrait le nom d'utilisateur). Fonction pure.
  static String? couvertureExportee(String? couvertureChoisie) {
    final valeur = couvertureChoisie?.trim();
    if (valeur == null || valeur.isEmpty) return null;
    if (!ServiceBibliotheque.estCouvertureLocale(valeur)) return valeur;
    // Séparateurs Windows et Unix (et `file:///…`) : le fichier a pu être
    // choisi sur un autre système que celui qui exporte.
    final morceaux = valeur
        .split(RegExp(r'[\\/]'))
        .where((morceau) => morceau.isNotEmpty)
        .toList();
    return morceaux.isEmpty ? null : morceaux.last;
  }

  /// Contenu du fichier JSON (indenté, UTF-8 sans échappement des accents).
  /// Fonction pure.
  ///
  /// Format `versionFormatExport` (5) : `format`, `version`, `dateExport`
  /// (UTC, ISO 8601), `versionApplication`, `reglages` (`langues`,
  /// `niveauxContenu`, `archiveComplete`), `listes`, `sources`, `titres`,
  /// `equivalences`. Les titres désignent
  /// leur site par son nom **et** son `urlBase` (unique), pour que l'import
  /// retrouve le bon site même si deux sites portent le même nom. Champ
  /// `sites` (étape 8, ajout compatible) : tous les sites du titre (`url`,
  /// `source`, `urlSource`, `principal`, `lienSeul`), le principal d'abord.
  ///
  /// Format 2 (import R8, compatible) : `sources[].configurationSelecteurs`
  /// (sélecteurs CSS d'un site générique) et `titres[].resume`. Un fichier
  /// de format 1 reste lisible par l'import : ces champs y sont seulement
  /// absents.
  ///
  /// Format 3 (compatible) : `equivalences`, regroupements de catégories
  /// (`categorie`, `reference`, par nom). Toujours écrit, même vide, pour
  /// que l'import distingue « aucun regroupement » d'un ancien fichier.
  ///
  /// Format 4 (compatible) : `titres[].champsManuels` (noms de `ChampTitre`
  /// des champs modifiés à la main, liste vide si aucun) et
  /// `reglages.archiveComplete` (booléen).
  ///
  /// Format 5 (compatible) : `titres[].descriptionPerso` (description
  /// personnelle du client, `null` si aucune).
  ///
  /// Ticket #2 (ajout compatible, **sans changer de version**) :
  /// `progressionIncluse` (booléen, à la racine). `false` : le client a
  /// exporté sans sa progression, et `titres[].dernierChapitreLu` vaut
  /// `null` partout ; `true` : un `null` veut dire « aucun chapitre lu ».
  /// Absent (fichiers plus anciens) : la progression y est toujours
  /// incluse. La version reste 5 parce qu'un lecteur qui ignore ce champ
  /// n'interprète rien de travers (il ne reprend pas la progression) ;
  /// passer à 6 ferait refuser ces fichiers par l'application 0.4.1.
  ///
  /// Version 0.7.1 (ajout compatible, **sans changer de version**, même
  /// raison) : `sources[].identifiantsApi` (`nomEnTete`, `valeur`), présent
  /// seulement pour les sites de [ContenuExport.identifiantsApi] (option
  /// de l'export). Un lecteur plus ancien l'ignore : le site est importé
  /// sans ses identifiants, comme avant.
  ///
  /// LIMITE : l'historique « Lus récemment » (date d'ouverture des
  /// chapitres, ticket #19) n'est pas exporté : il décrit l'usage d'un
  /// appareil, et l'export ne contient de toute façon pas les chapitres
  /// (seulement le dernier lu de chaque titre).
  static String produireJson(ContenuExport contenu) {
    Map<String, Object?> versSource(Source source) => <String, Object?>{
      'nom': source.nom,
      'urlBase': source.urlBase,
      'type': source.typeSource.name,
      'langues': SourceMangaDex.languesIsoDepuisPreference(
        source.langueParDefaut,
      ),
      'active': source.estActive,
      // Format 2 (import R8) : sans ses sélecteurs CSS, un site générique
      // recréé par l'import serait illisible.
      'configurationSelecteurs': source.configurationSelecteurs,
      // Identifiants d'API (option de l'export, désactivée par défaut) :
      // champ absent plutôt que `null` quand ils ne sont pas exportés, pour
      // que le fichier ne laisse même pas deviner quels sites en ont.
      if (contenu.identifiantsApi[source.urlBase] case final identifiants?)
        'identifiantsApi': <String, Object?>{
          'nomEnTete': identifiants.nomEnTete,
          'valeur': identifiants.valeur,
        },
    };

    Map<String, Object?>? versChapitre(Chapitre? chapitre) => chapitre == null
        ? null
        : <String, Object?>{
            'numero': chapitre.numero,
            'nom': chapitre.nom,
            'langue': chapitre.langue,
            // LIMITE : la base ne garde pas la date de lecture ; seule la
            // date de publication du chapitre est connue.
            'datePublication': chapitre.datePublication
                ?.toUtc()
                .toIso8601String(),
          };

    Map<String, Object?> versTitre(TitreExporte exporte) {
      final titre = exporte.titre;
      return <String, Object?>{
        'nom': titre.nom,
        'titresAlternatifs': <Map<String, Object?>>[
          for (final alternatif in titre.titresAlternatifs)
            <String, Object?>{
              'nom': alternatif.nom,
              'langue': alternatif.langue,
            },
        ],
        'type': titre.typeTitre.name,
        'url': titre.urlTitre,
        'source': exporte.source?.nom,
        'urlSource': exporte.source?.urlBase,
        // Étape 8 : tous les sites du titre, le principal d'abord (repris
        // aussi dans `url` / `source` / `urlSource` pour les lecteurs du
        // format 1 qui ne connaissent pas ce champ).
        'sites': <Map<String, Object?>>[
          <String, Object?>{
            'url': titre.urlTitre,
            'source': exporte.source?.nom,
            'urlSource': exporte.source?.urlBase,
            'principal': true,
            // Le site principal n'est jamais un lien seul (migration 8).
            'lienSeul': false,
          },
          for (final site in exporte.sitesSecondaires)
            <String, Object?>{
              'url': site.url,
              'source': site.source?.nom,
              'urlSource': site.source?.urlBase,
              'principal': false,
              'lienSeul': site.estLienSeul,
            },
        ],
        'listes': exporte.listes,
        'categories': exporte.categories,
        'langues': titre.listeLanguesPreferees,
        'niveauContenu': titre.niveauContenu,
        'urlCouverture': titre.urlCouverture,
        'couvertureChoisie': couvertureExportee(titre.couvertureChoisie),
        'auteur': titre.auteur,
        'statut': titre.statut,
        // Format 2 (import R8) : la fiche importée est complète sans
        // relire le site.
        'resume': titre.resume,
        // Format 4 : champs modifiés à la main (noms de `ChampTitre`, dans
        // l'ordre de l'énumération pour un fichier stable). Sans eux, la
        // première actualisation après un import effacerait ces choix.
        'champsManuels': <String>[
          for (final champ in ChampTitre.values)
            if (titre.estManuel(champ)) champ.name,
        ],
        // Format 5 : description personnelle du client (absente du site,
        // elle serait perdue sans l'export).
        'descriptionPerso': titre.descriptionPerso,
        'dernierChapitreLu': versChapitre(exporte.dernierChapitreLu),
        'nombreChapitres': exporte.nombreChapitres,
      };
    }

    final donnees = <String, Object?>{
      'format': identifiantFormatExport,
      'version': versionFormatExport,
      'dateExport': contenu.date.toUtc().toIso8601String(),
      'versionApplication': contenu.versionApplication,
      // Ticket #2 : distingue « progression non exportée » de « aucun
      // chapitre lu » (voir le commentaire de la méthode).
      'progressionIncluse': contenu.progressionIncluse,
      'reglages': <String, Object?>{
        'langues': contenu.languesGenerales,
        'niveauxContenu': contenu.niveauxContenu,
        // Format 4 : réglage « Archive complète ».
        'archiveComplete': contenu.archiveComplete,
      },
      'listes': <Map<String, Object?>>[
        for (final liste in contenu.listes)
          <String, Object?>{
            'nom': liste.nom,
            'systeme': liste.estSysteme,
            'ordre': liste.ordre,
          },
      ],
      'sources': contenu.sources.map(versSource).toList(),
      'titres': contenu.titres.map(versTitre).toList(),
      'equivalences': <Map<String, Object?>>[
        for (final equivalence in contenu.equivalences)
          <String, Object?>{
            'categorie': equivalence.categorie,
            'reference': equivalence.reference,
          },
      ],
    };
    return '${const JsonEncoder.withIndent('  ').convert(donnees)}\n';
  }

  // -------------------------------------------------------------- Markdown

  /// Contenu du fichier Markdown, lisible en français. Fonction pure.
  ///
  /// Une section par liste, dans l'ordre d'affichage (Favoris, Suivis,
  /// Planifié, En attente, puis les listes du client), puis « Sans liste »
  /// si des titres n'appartiennent à aucune liste, puis les catégories
  /// regroupées (s'il y en a), puis les sites. Chaque
  /// titre est un lien `[Nom](url)` suivi de son site, de ses catégories et
  /// du dernier chapitre lu (sauf export sans progression,
  /// [ContenuExport.progressionIncluse]). Un titre présent dans plusieurs listes apparaît
  /// dans chacune.
  static String produireMarkdown(ContenuExport contenu) {
    final tampon = StringBuffer();
    final date = contenu.date;
    String deux(int n) => n.toString().padLeft(2, '0');
    tampon
      ..writeln('# Bibliothèque perso — export')
      ..writeln()
      ..writeln(
        'Export du ${deux(date.day)}/${deux(date.month)}/${date.year} à '
        '${deux(date.hour)}:${deux(date.minute)} : '
        '${_pluriel(contenu.titres.length, 'titre', 'titres')}, '
        '${_pluriel(contenu.sources.length, 'site', 'sites')}.',
      );
    // Les secrets eux-mêmes ne sont jamais écrits ici (fichier fait pour
    // être lu et partagé) ; le client est seulement averti que le JSON les
    // contient.
    if (contenu.identifiantsApi.isNotEmpty) {
      tampon
        ..writeln()
        ..writeln(
          "> Attention : le fichier JSON de cet export contient les "
          "identifiants d'API de "
          '${_pluriel(contenu.identifiantsApi.length, 'site', 'sites')} '
          '(données sensibles) : ne le partagez pas.',
        );
    }

    void section(String nom, List<TitreExporte> titres) {
      tampon
        ..writeln()
        ..writeln('## ${echapperMarkdown(nom)}')
        ..writeln();
      if (titres.isEmpty) {
        tampon.writeln('_Aucun titre._');
        return;
      }
      for (final exporte in titres) {
        tampon.writeln(
          _ligneTitre(exporte, progression: contenu.progressionIncluse),
        );
      }
    }

    for (final liste in contenu.listes) {
      section(liste.nom, <TitreExporte>[
        for (final exporte in contenu.titres)
          if (exporte.listes.contains(liste.nom)) exporte,
      ]);
    }
    final sansListe = <TitreExporte>[
      for (final exporte in contenu.titres)
        if (exporte.listes.isEmpty) exporte,
    ];
    if (sansListe.isNotEmpty) section(titreSectionSansListe, sansListe);

    if (contenu.equivalences.isNotEmpty) {
      // Une ligne par référence : « survie ← survival, supervivencia ».
      final parReference = <String, List<String>>{};
      for (final equivalence in contenu.equivalences) {
        (parReference[equivalence.reference] ??= <String>[]).add(
          equivalence.categorie,
        );
      }
      tampon
        ..writeln()
        ..writeln('## Catégories regroupées')
        ..writeln();
      for (final MapEntry(key: reference, value: rattachees)
          in parReference.entries) {
        tampon.writeln(
          '- ${echapperMarkdown(reference)} ← '
          '${echapperMarkdown(rattachees.join(', '))}',
        );
      }
    }

    tampon
      ..writeln()
      ..writeln('## Sites')
      ..writeln();
    if (contenu.sources.isEmpty) {
      tampon.writeln('_Aucun site configuré._');
    }
    for (final source in contenu.sources) {
      final details = <String>[
        source.typeSource.name,
        if (source.langueParDefaut.trim().isNotEmpty)
          'langues : ${SourceMangaDex.languesIsoDepuisPreference(source.langueParDefaut).join(', ')}',
        if (!source.estActive) 'désactivé',
      ];
      tampon.writeln(
        '- ${_lien(source.nom, source.urlBase)} — ${details.join(' · ')}',
      );
    }
    return tampon.toString();
  }

  /// Ligne Markdown d'un titre ; [progression] à `false` (export sans
  /// progression) : ni « dernier chapitre lu » ni « aucun chapitre lu »,
  /// qui serait faux.
  static String _ligneTitre(TitreExporte exporte, {required bool progression}) {
    final details = <String>[
      exporte.source == null
          ? 'site inconnu'
          : echapperMarkdown(exporte.source!.nom),
      // Étape 8 : autres sites du titre, en liens cliquables.
      if (exporte.sitesSecondaires.isNotEmpty)
        'autres sites : ${<String>[for (final site in exporte.sitesSecondaires) '${_lien(site.source?.nom ?? 'site inconnu', site.url)}${site.estLienSeul ? ' (lien seul)' : ''}'].join(', ')}',
      if (exporte.categories.isNotEmpty)
        'catégories : ${echapperMarkdown(exporte.categories.join(', '))}',
      if (progression)
        if (exporte.dernierChapitreLu case final chapitre?)
          'dernier chapitre lu : '
              '${_numeroLisible(chapitre.numero)}'
              '${chapitre.langue.isEmpty ? '' : ' (${chapitre.langue})'}'
        else
          'aucun chapitre lu',
    ];
    return '- ${_lien(exporte.titre.nom, exporte.titre.urlTitre)} — '
        '${details.join(' · ')}';
  }

  static String _numeroLisible(double numero) {
    try {
      return StockageTelechargements.formaterNumero(numero);
    } on ArgumentError {
      return '?';
    }
  }

  static String _pluriel(int nombre, String singulier, String pluriel) =>
      '$nombre ${nombre > 1 ? pluriel : singulier}';

  /// Lien Markdown `[texte](adresse)` : texte échappé, et caractères qui
  /// couperaient le lien (espaces, parenthèses, chevrons) encodés dans
  /// l'adresse.
  static String _lien(String texte, String adresse) {
    final cible = adresse
        .trim()
        .replaceAll(' ', '%20')
        .replaceAll('(', '%28')
        .replaceAll(')', '%29')
        .replaceAll('<', '%3C')
        .replaceAll('>', '%3E');
    return '[${echapperMarkdown(texte)}]($cible)';
  }

  /// Échappe les caractères qui changeraient la mise en forme Markdown d'un
  /// nom (`[`, `]`, `*`, `_`, `` ` ``, `\`, `#`, `<`, `>`, `|`) ; les
  /// apostrophes et accents restent tels quels. Fonction pure.
  static String echapperMarkdown(String texte) => texte.replaceAllMapped(
    RegExp(r'[\\`*_\[\]#<>|]'),
    (correspondance) => '\\${correspondance[0]}',
  );
}

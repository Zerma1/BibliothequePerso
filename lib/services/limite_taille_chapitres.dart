/// Limite de taille du dossier des chapitres (ticket #22, décision du client
/// du 2026-12-06) : calculs purs, sans base, sans disque ni réseau.
///
/// `ServiceTelechargement` mesure les archives, appelle ces calculs avant
/// chaque chapitre de la file, puis applique le résultat (suppression des
/// archives choisies, ou refus du chapitre).
library;

/// Une archive téléchargée, mesurée sur le disque, que la limite peut
/// supprimer pour faire de la place.
class ArchiveSupprimable {
  /// Crée la description de l'archive.
  const ArchiveSupprimable({
    required this.idChapitre,
    required this.taille,
    this.dateTelechargement,
  });

  /// Chapitre dont c'est l'archive.
  final int idChapitre;

  /// Taille de l'archive, en octets.
  final int taille;

  /// Date d'écriture de l'archive (fin du téléchargement), ou `null` si elle
  /// n'est pas connue.
  final DateTime? dateTelechargement;
}

/// Décision prise avant de télécharger un chapitre.
class DecisionPlace {
  /// Crée la décision.
  const DecisionPlace({
    required this.estAutorise,
    this.idsASupprimer = const <int>[],
    this.octetsLiberes = 0,
  });

  /// Assez de place (éventuellement après suppression de [idsASupprimer]) :
  /// le chapitre peut être téléchargé.
  final bool estAutorise;

  /// Chapitres à supprimer **tout de suite** avant le téléchargement (les
  /// plus anciens d'abord). Toujours vide si [estAutorise] est `false` :
  /// rien n'est supprimé pour un chapitre qui ne sera pas téléchargé.
  final List<int> idsASupprimer;

  /// Octets rendus libres par la suppression de [idsASupprimer].
  final int octetsLiberes;
}

/// Place occupée par les chapitres, pour l'écran Paramètres
/// (`ServiceTelechargement.chargerOccupationDossier`).
class OccupationDossierChapitres {
  /// Crée la mesure.
  const OccupationDossierChapitres({
    required this.octetsOccupes,
    required this.nombreArchives,
    this.octetsMaximum,
    this.estLimiteAppliquee = false,
  });

  /// Taille totale des archives téléchargées et des fichiers importés
  /// connus de la base, en octets.
  final int octetsOccupes;

  /// Nombre d'archives et de fichiers comptés.
  final int nombreArchives;

  /// Limite réglée par le client, en octets, ou `null` sans limite.
  final int? octetsMaximum;

  /// `true` si la limite est réglée **et** s'applique (elle ne s'applique
  /// pas en « Archive complète »).
  final bool estLimiteAppliquee;

  /// Part de la limite occupée (0 à 1, au-delà si elle est dépassée), ou
  /// `null` sans limite.
  double? get proportion {
    final maximum = octetsMaximum;
    if (maximum == null || maximum <= 0) return null;
    return octetsOccupes / maximum;
  }
}

/// Règles de la limite de taille du dossier des chapitres.
///
/// - Limite désactivée (`null`) ou « Archive complète » : aucune
///   vérification, comportement des versions précédentes.
/// - Un chapitre n'est téléchargé que si la place occupée, plus les
///   chapitres déjà en cours, plus lui-même (taille estimée, voir
///   [estimerTailleChapitre]) reste sous la limite.
/// - Sinon, un chapitre **prioritaire** (titre favori, ou demande manuelle
///   du client) libère la place en supprimant tout de suite les archives
///   les plus anciennes des titres seulement suivis ; s'il n'y en a pas
///   assez, rien n'est supprimé et le chapitre n'est pas téléchargé.
/// - Un chapitre non prioritaire (titre seulement suivi) attend que de la
///   place se libère : il ne supprime jamais rien.
abstract final class LimiteTailleChapitres {
  /// Octets dans un mégaoctet (Mo, au sens de l'explorateur de Windows :
  /// 1 Mo = 1024 × 1024 octets).
  static const int octetsParMo = 1024 * 1024;

  /// Mégaoctets dans un gigaoctet (Go).
  static const int moParGo = 1024;

  /// Taille supposée d'un chapitre tant qu'aucune archive n'a été mesurée :
  /// un chapitre de manga pèse en général de 5 à 30 Mo.
  static const int tailleChapitreParDefaut = 20 * octetsParMo;

  /// Plus petite estimation retenue (chapitres texte très légers) : une
  /// estimation nulle laisserait la file dépasser la limite sans fin.
  static const int tailleChapitreMinimale = octetsParMo;

  /// Plus grande estimation retenue : quelques archives énormes (fichier
  /// volumineux d'un site) ne doivent pas bloquer tout téléchargement.
  static const int tailleChapitreMaximale = 200 * octetsParMo;

  /// Taille estimée d'un chapitre à venir : moyenne des [tailles] des
  /// archives déjà téléchargées, ramenée entre [tailleChapitreMinimale] et
  /// [tailleChapitreMaximale] ; [tailleChapitreParDefaut] sans archive.
  ///
  /// La vraie taille n'est connue qu'une fois le chapitre téléchargé : la
  /// limite peut donc être dépassée d'un écart d'estimation, jamais d'un
  /// nombre de chapitres sans fin.
  static int estimerTailleChapitre(Iterable<int> tailles) {
    var total = 0;
    var nombre = 0;
    for (final taille in tailles) {
      if (taille <= 0) continue;
      total += taille;
      nombre++;
    }
    if (nombre == 0) return tailleChapitreParDefaut;
    return (total ~/ nombre).clamp(
      tailleChapitreMinimale,
      tailleChapitreMaximale,
    );
  }

  /// Décide si un chapitre peut être téléchargé.
  ///
  /// [limite] : taille maximale du dossier, en octets. [occupe] : taille des
  /// archives déjà présentes. [besoin] : taille estimée du chapitre et des
  /// chapitres déjà en cours. [estPrioritaire] : chapitre d'un favori (ou
  /// demandé par le client), seul autorisé à faire supprimer des archives.
  /// [supprimables] : archives des titres seulement suivis que la limite
  /// peut supprimer (ni favori, ni « Garder », ni fichier importé, ni
  /// chapitre ouvert : filtrées par l'appelant).
  static DecisionPlace decider({
    required int limite,
    required int occupe,
    required int besoin,
    required bool estPrioritaire,
    required List<ArchiveSupprimable> supprimables,
  }) {
    if (occupe + besoin <= limite) {
      return const DecisionPlace(estAutorise: true);
    }
    if (!estPrioritaire) return const DecisionPlace(estAutorise: false);
    final aLiberer = occupe + besoin - limite;
    final candidates = List<ArchiveSupprimable>.of(supprimables)
      ..sort(_plusAncienneDAbord);
    final ids = <int>[];
    var liberes = 0;
    for (final archive in candidates) {
      if (liberes >= aLiberer) break;
      // Une archive vide ne rend aucune place : la supprimer ferait perdre
      // un chapitre pour rien.
      if (archive.taille <= 0) continue;
      ids.add(archive.idChapitre);
      liberes += archive.taille;
    }
    // Pas assez de place même en supprimant tout ce qui peut l'être : rien
    // n'est supprimé (pas de suppression à moitié utile), le chapitre
    // attend.
    if (liberes < aLiberer) return const DecisionPlace(estAutorise: false);
    return DecisionPlace(
      estAutorise: true,
      idsASupprimer: ids,
      octetsLiberes: liberes,
    );
  }

  /// Ordre de suppression : la plus ancienne date de téléchargement
  /// d'abord ; une date inconnue passe après les dates connues (on ne sait
  /// pas si l'archive est ancienne) ; à égalité, le plus petit identifiant
  /// (chapitre enregistré le plus tôt).
  static int _plusAncienneDAbord(ArchiveSupprimable a, ArchiveSupprimable b) {
    final dateA = a.dateTelechargement;
    final dateB = b.dateTelechargement;
    if (dateA != null && dateB != null && dateA != dateB) {
      return dateA.compareTo(dateB);
    }
    if ((dateA == null) != (dateB == null)) return dateA == null ? 1 : -1;
    return a.idChapitre.compareTo(b.idChapitre);
  }

  /// Taille lisible en français : « 350 Mo », « 1,5 Go » (Go à partir de
  /// 1024 Mo, une décimale au plus).
  static String formaterTaille(int octets) {
    final mo = octets / octetsParMo;
    if (mo < moParGo) return '${mo.round()} Mo';
    final go = mo / moParGo;
    final texte = go == go.roundToDouble()
        ? go.round().toString()
        : go.toStringAsFixed(1).replaceAll('.', ',');
    return '$texte Go';
  }
}

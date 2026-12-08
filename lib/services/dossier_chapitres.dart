/// Valeurs échangées avec l'interface au sujet du dossier des chapitres
/// téléchargés (dossier choisi par le client : disque local, lecteur réseau,
/// NAS) : état d'accès pour le bandeau « dossier inaccessible » et résultat
/// d'un changement de dossier.
library;

import 'package:path/path.dart' as chemins;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectories;

import '../donnees/erreur_stockage.dart';
import '../donnees/stockage_telechargements.dart';
import '../modeles/constantes.dart' show nomDossierRacineTelechargements;
import '../modeles/journal.dart';

/// Genre d'un emplacement proposé sous Android pour le dossier des
/// chapitres (ticket #22), avec son libellé affiché.
enum NatureEmplacementChapitres {
  /// Mémoire interne propre à l'application (dossier par défaut).
  memoireApplication("Mémoire de l'application (par défaut)"),

  /// Dossier propre à l'application dans le stockage partagé de l'appareil
  /// (`Android/data/<application>/files`).
  stockageAppareil("Stockage de l'appareil (dossier de l'application)"),

  /// Dossier propre à l'application sur une carte SD ou un autre support
  /// amovible (`/storage/<volume>/Android/data/<application>/files`).
  carteSd("Carte SD (dossier de l'application)");

  const NatureEmplacementChapitres(this.libelle);

  /// Libellé en français, à afficher dans la liste des emplacements.
  final String libelle;
}

/// Emplacement où l'application a le droit d'écrire sous Android, proposé
/// au client pour le dossier des chapitres
/// (`EmplacementsDossierChapitres.chargerEmplacementsPossibles`).
class EmplacementDossierChapitres {
  /// Crée l'emplacement.
  const EmplacementDossierChapitres({
    required this.chemin,
    required this.nature,
  });

  /// Chemin complet à passer à
  /// `ServiceDossierChapitres.changerDossierChapitres`.
  final String chemin;

  /// Genre de l'emplacement.
  final NatureEmplacementChapitres nature;

  /// Libellé à afficher (voir [NatureEmplacementChapitres.libelle]).
  String get libelle => nature.libelle;

  /// `true` pour le dossier par défaut de l'application : le choisir revient
  /// au dossier par défaut.
  bool get estParDefaut =>
      nature == NatureEmplacementChapitres.memoireApplication;

  @override
  bool operator ==(Object other) =>
      other is EmplacementDossierChapitres &&
      other.chemin == chemin &&
      other.nature == nature;

  @override
  int get hashCode => Object.hash(chemin, nature);

  @override
  String toString() => 'EmplacementDossierChapitres(${nature.name}, $chemin)';
}

/// Avertissement à afficher avec la liste des emplacements Android : tous
/// ces dossiers appartiennent à l'application, et Android les efface quand
/// l'application est désinstallée (comportement documenté de
/// `Context.getExternalFilesDirs`, comme pour la mémoire de l'application).
const String avertissementEmplacementsAndroid =
    "Sous Android, l'application ne peut écrire que dans ses propres "
    "dossiers (mémoire de l'application, ou son dossier sur le stockage de "
    "l'appareil ou sur la carte SD). Ces dossiers sont effacés si "
    "l'application est désinstallée, avec les chapitres qu'ils contiennent.";

/// Construit la liste des emplacements Android à partir de la mémoire de
/// l'application ([memoireApplication], dossier par défaut complet) et des
/// dossiers renvoyés par `getExternalStorageDirectories` ([dossiersExternes],
/// sans le sous-dossier de la bibliothèque). Fonction pure.
///
/// Le premier dossier externe est celui du stockage principal de l'appareil
/// (documentation Android de `getExternalFilesDirs` : le premier est
/// `getExternalFilesDir`) ; les suivants sont sur un support amovible (carte
/// SD). Le sous-dossier `bibliotheque_perso` est ajouté à chacun, comme pour
/// le dossier par défaut. Les chemins vides ou en double sont ignorés.
List<EmplacementDossierChapitres> construireEmplacementsAndroid({
  required String memoireApplication,
  required List<String> dossiersExternes,
}) {
  final emplacements = <EmplacementDossierChapitres>[
    EmplacementDossierChapitres(
      chemin: memoireApplication,
      nature: NatureEmplacementChapitres.memoireApplication,
    ),
  ];
  final vus = <String>{chemins.normalize(memoireApplication)};
  for (var i = 0; i < dossiersExternes.length; i++) {
    final dossier = dossiersExternes[i].trim();
    if (dossier.isEmpty) continue;
    final chemin = chemins.join(dossier, nomDossierRacineTelechargements);
    if (!vus.add(chemins.normalize(chemin))) continue;
    emplacements.add(
      EmplacementDossierChapitres(
        chemin: chemin,
        nature: i == 0
            ? NatureEmplacementChapitres.stockageAppareil
            : NatureEmplacementChapitres.carteSd,
      ),
    );
  }
  return emplacements;
}

/// Emplacements Android réels : dossier par défaut
/// (`cheminParDefautDossierTelechargements`) et dossiers externes propres à
/// l'application (`getExternalStorageDirectories` de `path_provider`, qui
/// inclut la carte SD quand elle est présente).
///
/// Ne lève jamais : si `path_provider` échoue, seule la mémoire de
/// l'application est proposée (et si même elle échoue, la liste est vide).
/// Aucune permission Android n'est nécessaire pour ces dossiers.
Future<List<EmplacementDossierChapitres>>
chargerEmplacementsAndroidParDefaut() async {
  final String memoire;
  try {
    memoire = await cheminParDefautDossierTelechargements();
  } catch (erreur) {
    Journal.actuel.avertissement(
      CategorieJournal.stockage,
      "Dossier par défaut introuvable pour la liste des emplacements",
      erreur: erreur,
    );
    return const <EmplacementDossierChapitres>[];
  }
  var externes = const <String>[];
  try {
    final dossiers = await getExternalStorageDirectories();
    externes = <String>[
      if (dossiers != null)
        for (final dossier in dossiers) dossier.path,
    ];
  } catch (erreur) {
    // Stockage externe démonté ou indisponible : la mémoire de
    // l'application reste un choix valable.
    Journal.actuel.avertissement(
      CategorieJournal.stockage,
      "Stockage externe de l'application indisponible",
      erreur: erreur,
    );
  }
  return construireEmplacementsAndroid(
    memoireApplication: memoire,
    dossiersExternes: externes,
  );
}

/// Message d'un dossier refusé sous Android (ticket #22) : le [motif]
/// d'origine (`ErreurStockage.message`), l'explication du stockage limité
/// et les [emplacements] possibles. Fonction pure.
String messageDossierRefuseAndroid(
  String motif,
  List<EmplacementDossierChapitres> emplacements,
) {
  final liste = emplacements.isEmpty
      ? "la mémoire de l'application (dossier par défaut)"
      : emplacements.map((e) => '${e.libelle} : ${e.chemin}').join(' ; ');
  return '$motif Depuis Android 10 (stockage limité), sans autorisation '
      "spéciale, l'application ne peut enregistrer ses chapitres de façon "
      'fiable que dans ses propres dossiers : un dossier choisi ailleurs '
      '(Téléchargements, Documents, racine de la carte SD…) est en général '
      'refusé. Emplacements possibles : $liste.';
}

/// État d'accès au dossier des chapitres, pour le bandeau d'interface.
///
/// Un dossier inaccessible (NAS éteint, lecteur réseau déconnecté, support
/// débranché) ne veut **pas** dire que les archives sont perdues : la base
/// n'est pas modifiée et la file de téléchargement attend son retour.
class AccesDossierChapitres {
  /// Dossier joignable.
  const AccesDossierChapitres.accessible(
    this.chemin, {
    required this.estPersonnalise,
  }) : estAccessible = true,
       nature = null;

  /// Dossier injoignable, avec la [nature] du problème
  /// ([NatureErreurStockage.dossierInaccessible] si elle est inconnue).
  const AccesDossierChapitres.inaccessible(
    this.chemin, {
    required this.estPersonnalise,
    NatureErreurStockage this.nature = NatureErreurStockage.dossierInaccessible,
  }) : estAccessible = false;

  /// `true` si le dossier est joignable (aucun bandeau à afficher).
  final bool estAccessible;

  /// Chemin du dossier des chapitres utilisé pendant cette session.
  final String chemin;

  /// `true` si le dossier a été choisi par le client (sinon dossier par
  /// défaut de l'application).
  final bool estPersonnalise;

  /// Nature du problème si le dossier est inaccessible, sinon `null`.
  final NatureErreurStockage? nature;

  /// Message à afficher dans le bandeau, ou `null` si le dossier est
  /// accessible.
  String? get message {
    final probleme = nature;
    if (estAccessible || probleme == null) return null;
    // L'explication de la nature commence par une minuscule et finit par un
    // point : elle se lit à la suite de « inaccessible : ».
    final explication = probleme == NatureErreurStockage.autre
        ? NatureErreurStockage.dossierInaccessible.explication
        : probleme.explication;
    return 'Le dossier des chapitres ($chemin) est inaccessible : '
        '$explication Les chapitres déjà téléchargés ne sont pas perdus : '
        'ils redeviendront lisibles, et les téléchargements reprendront, dès '
        "qu'il sera de nouveau accessible.";
  }

  @override
  bool operator ==(Object other) =>
      other is AccesDossierChapitres &&
      other.estAccessible == estAccessible &&
      other.chemin == chemin &&
      other.estPersonnalise == estPersonnalise &&
      other.nature == nature;

  @override
  int get hashCode =>
      Object.hash(estAccessible, chemin, estPersonnalise, nature);

  @override
  String toString() => estAccessible
      ? 'AccesDossierChapitres(accessible, $chemin)'
      : 'AccesDossierChapitres(inaccessible : ${nature?.name}, $chemin)';
}

/// Résultat d'un changement du dossier des chapitres
/// (`ServiceDossierChapitres.changerDossierChapitres`).
///
/// Le nouveau dossier ne s'applique qu'**au prochain démarrage** de
/// l'application : d'ici là, la file de téléchargement reste en pause (les
/// services de cette session écrivent encore dans l'ancien dossier).
class ResultatChangementDossier {
  /// Crée le résultat.
  const ResultatChangementDossier({
    required this.dossierChoisi,
    required this.cheminDossier,
    this.bilan,
    this.avertissement,
  });

  /// Nombre maximal de chemins en conflit cités dans [message] : au-delà,
  /// seul le nombre restant est indiqué (le message reste lisible dans une
  /// boîte de dialogue).
  static const int nombreMaximalConflitsCites = 5;

  /// Dossier enregistré dans les réglages, ou `null` pour le dossier par
  /// défaut de l'application.
  final String? dossierChoisi;

  /// Chemin complet du dossier qui sera utilisé au prochain démarrage.
  final String cheminDossier;

  /// Bilan du déplacement des archives, ou `null` si le client a choisi de
  /// ne pas déplacer les chapitres déjà téléchargés.
  final BilanDeplacement? bilan;

  /// Avertissement à montrer avec le résultat, ou `null` : par exemple un
  /// déplacement inachevé abandonné par un changement sans déplacement
  /// (`ServiceDossierChapitres.avertissementAvantChangement`). Déjà repris
  /// dans [message].
  final String? avertissement;

  /// `true` si les archives ont été déplacées vers le nouveau dossier.
  bool get archivesDeplacees => bilan != null;

  /// Chemins relatifs (`type/titre/fichier`) des fichiers restés dans
  /// l'ancien dossier parce qu'un fichier différent portait déjà ce nom dans
  /// le nouveau : à vérifier par le client. Vide sans déplacement ou sans
  /// conflit. Les chapitres concernés ont été remis à « non téléchargé » :
  /// ils seront retéléchargés dans le nouveau dossier sous un nom libre.
  List<String> get cheminsEnConflit =>
      bilan?.cheminsEnConflit ?? const <String>[];

  /// Toujours `true` : le nouveau dossier ne s'applique qu'au prochain
  /// démarrage de l'application (plus simple et plus sûr que de
  /// reconstruire les services pendant qu'ils tournent).
  bool get redemarrageNecessaire => true;

  /// Message de confirmation à afficher au client.
  String get message {
    final deplacement = bilan;
    final debut = deplacement == null
        ? 'Le dossier des chapitres sera « $cheminDossier ». Les chapitres '
              "déjà téléchargés restent dans l'ancien dossier : ceux que vos "
              'règles demandent seront retéléchargés dans le nouveau.'
        : 'Chapitres déplacés vers « $cheminDossier » '
              '(${deplacement.nombreFichiers} fichier(s)).';
    final morceaux = <String>[
      debut,
      ?avertissement,
      if (deplacement != null && deplacement.aDesConflits)
        _messageConflits(deplacement.cheminsEnConflit),
      "Redémarrez l'application pour utiliser ce dossier ; d'ici là, les "
          'téléchargements sont en pause.',
    ];
    return morceaux.join(' ');
  }

  /// Phrase sur les fichiers en conflit : ils sont restés dans l'ancien
  /// dossier, le client doit les vérifier (aucun n'est écrasé).
  static String _messageConflits(List<String> conflits) {
    final cites = conflits.take(nombreMaximalConflitsCites).join(', ');
    final reste = conflits.length - nombreMaximalConflitsCites;
    final suite = reste > 0 ? ' et $reste autre(s)' : '';
    return '${conflits.length} fichier(s) ne sont pas déplacés, car un '
        'fichier différent du même nom existe déjà dans le nouveau dossier : '
        "ils sont restés dans l'ancien dossier, à vérifier ($cites$suite). "
        'Les chapitres concernés seront retéléchargés dans le nouveau '
        'dossier, sans toucher au fichier déjà présent.';
  }

  @override
  String toString() =>
      'ResultatChangementDossier($cheminDossier, choisi : $dossierChoisi, '
      'bilan : $bilan)';
}

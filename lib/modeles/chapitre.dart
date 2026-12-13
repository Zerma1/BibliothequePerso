/// Modèle `Chapitre` : une unité de lecture d'un titre.
library;

import 'outils_modeles.dart';

/// Façon dont l'application a connu un chapitre (colonne
/// `chapitres.origine`, migration 13).
///
/// Stockée en base sous `Enum.name` (`'site'`, `'web'`) : ne jamais renommer
/// une valeur sans migration (la contrainte CHECK de la colonne la vérifie).
enum OrigineChapitre {
  /// Chapitre lu par l'adaptateur du site (actualisation) : cas normal.
  site,

  /// Chapitre enregistré depuis le navigateur intégré, pendant que le client
  /// le lisait sur le site (utile pour un site en « lien seul », que
  /// l'application ne sait pas lire). Une actualisation depuis le site ne le
  /// supprime ni ne le modifie jamais.
  web,
}

/// Forme normalisée d'une adresse de chapitre, pour comparer deux adresses :
/// espaces autour retirés, fragment (`#…`) retiré, `/` finaux retirés.
///
/// `https://site.example/ch/12/#page-3` et `https://site.example/ch/12`
/// donnent la même valeur. La casse et le reste de l'adresse sont gardés
/// tels quels (un chemin peut être sensible à la casse). Même règle que la
/// comparaison SQL de `DepotChapitres.chargerChapitreParUrl`.
String normaliserUrlChapitre(String url) {
  var resultat = url.trim();
  final diese = resultat.indexOf('#');
  if (diese >= 0) {
    resultat = resultat.substring(0, diese);
  }
  while (resultat.endsWith('/')) {
    resultat = resultat.substring(0, resultat.length - 1);
  }
  return resultat;
}

/// Un chapitre d'un titre.
class Chapitre {
  /// Crée un chapitre. [id] vaut `null` tant qu'il n'est pas enregistré.
  const Chapitre({
    this.id,
    this.idTitre,
    required this.urlChapitre,
    required this.nom,
    required this.numero,
    this.langue = '',
    this.datePublication,
    this.estLu = false,
    this.estTelecharge = false,
    this.dateDetection,
    this.nomArchive,
    this.dateSuppressionPrevue,
    this.estGarde = false,
    this.urlExterne,
    this.idSource,
    this.origine = OrigineChapitre.site,
    this.dateOuverture,
  });

  static const String _entite = 'Chapitre';

  /// Identifiant SQLite, `null` avant le premier enregistrement.
  final int? id;

  /// Identifiant du titre parent.
  ///
  /// `null` tant que le chapitre n'est connu que de l'adaptateur de site ;
  /// `DepotChapitres` exige une valeur pour l'enregistrer.
  final int? idTitre;

  /// URL du chapitre sur le site (unique en base : sert à détecter les doublons).
  final String urlChapitre;

  /// Nom affiché du chapitre.
  final String nom;

  /// Numéro du chapitre (`10.5` pour un chapitre intermédiaire) ; sert au tri.
  final double numero;

  /// Langue du chapitre (code ISO 639-1), vide si inconnue.
  final String langue;

  /// Date de publication (UTC) indiquée par le site, si connue.
  final DateTime? datePublication;

  /// `true` si le client a lu ce chapitre.
  final bool estLu;

  /// `true` si l'archive hors-ligne du chapitre est complète sur le disque.
  final bool estTelecharge;

  /// Date (UTC) à laquelle l'application a découvert ce chapitre.
  ///
  /// Remplie par `DepotChapitres` à l'insertion si elle est absente ; sert à
  /// signaler les nouveaux chapitres.
  final DateTime? dateDetection;

  /// Chemin de l'archive hors-ligne **relatif** au dossier racine des
  /// téléchargements, avec `/` comme séparateur
  /// (`manga/One Punch Man/ch1.en.zip`), ou `null` si le chapitre n'est pas
  /// téléchargé (ou l'a été avant que ce chemin soit enregistré).
  ///
  /// Enregistré à la fin du téléchargement : le chemin reste valable même si
  /// le titre est renommé ou si la langue par défaut de la source change.
  final String? nomArchive;

  /// Date (UTC) à laquelle l'archive hors-ligne doit être supprimée
  /// automatiquement, ou `null` si aucune suppression n'est prévue.
  final DateTime? dateSuppressionPrevue;

  /// `true` si le client a choisi « Garder » ce chapitre téléchargé : les
  /// règles de conservation ne le suppriment jamais automatiquement.
  ///
  /// Remis à `false` quand l'archive est supprimée (un chapitre retéléchargé
  /// suit de nouveau les règles).
  final bool estGarde;

  /// Lien vers le site de l'éditeur quand le chapitre n'est pas hébergé par
  /// le site source (ex. MangaDex renvoie vers le site officiel), ou `null`
  /// pour un chapitre hébergé (cas normal).
  ///
  /// Un chapitre externe se lit sur ce site (« Lire sur `site` ») et n'est
  /// jamais téléchargeable.
  final String? urlExterne;

  /// Identifiant de la source (site) d'où vient ce chapitre (étape 8 : un
  /// titre peut être suivi sur plusieurs sites).
  ///
  /// `null` signifie « site principal du titre » : c'est le cas d'un
  /// chapitre pas encore enregistré, ou d'une ligne lue sans cette colonne.
  /// À l'insertion, `DepotChapitres` remplace `null` par la source
  /// principale du titre ; une ligne lue en base porte donc toujours sa
  /// source réelle.
  final int? idSource;

  /// Façon dont le chapitre a été connu : lu sur le site par l'application
  /// ([OrigineChapitre.site], par défaut) ou enregistré depuis le navigateur
  /// intégré ([OrigineChapitre.web]).
  final OrigineChapitre origine;

  /// Date (UTC) de la dernière ouverture du chapitre dans l'application (lu
  /// jusqu'au bout ou non), ou `null` s'il n'a jamais été ouvert depuis la
  /// migration 17 (historique « Lus récemment », ticket #19).
  ///
  /// Écrite seulement par `DepotChapitres.enregistrerOuvertureChapitre` :
  /// [versMap] ne contient la colonne que si la date est connue.
  final DateTime? dateOuverture;

  /// `true` si le chapitre a été enregistré depuis le navigateur intégré.
  bool get estWeb => origine == OrigineChapitre.web;

  /// `true` si le chapitre est hébergé sur un site externe ([urlExterne]
  /// non vide) : il n'a ni pages à lire dans l'application ni archive.
  bool get estExterne {
    final url = urlExterne;
    return url != null && url.trim().isNotEmpty;
  }

  /// Convertit le chapitre en ligne SQLite (colonnes en `snake_case`).
  ///
  /// `date_ouverture` n'est présente que si [dateOuverture] est connue : une
  /// insertion ordinaire reste ainsi identique à celle d'avant la
  /// migration 17.
  Map<String, Object?> versMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'id_titre': idTitre,
      'url_chapitre': urlChapitre,
      'nom': nom,
      'numero': numero,
      'langue': langue,
      'date_publication': dateVersMillisecondes(datePublication),
      'est_lu': booleenVersEntier(estLu),
      'est_telecharge': booleenVersEntier(estTelecharge),
      'date_detection': dateVersMillisecondes(dateDetection),
      'nom_archive': nomArchive,
      'date_suppression_prevue': dateVersMillisecondes(dateSuppressionPrevue),
      'est_garde': booleenVersEntier(estGarde),
      'url_externe': urlExterne,
      'id_source': idSource,
      'origine': origine.name,
      if (dateOuverture != null)
        'date_ouverture': dateVersMillisecondes(dateOuverture),
    };
  }

  /// Construit un chapitre depuis une ligne SQLite.
  ///
  /// Lève une `ErreurBaseDeDonnees` si une colonne a un type inattendu.
  factory Chapitre.depuisMap(Map<String, Object?> map) {
    return Chapitre(
      id: map.lireEntierOptionnel('id', _entite),
      idTitre: map.lireEntierOptionnel('id_titre', _entite),
      urlChapitre: map.lireTexte('url_chapitre', _entite),
      nom: map.lireTexte('nom', _entite),
      numero: map.lireDouble('numero', _entite),
      langue: map.lireTexteOptionnel('langue', _entite) ?? '',
      datePublication: map.lireDateOptionnelle('date_publication', _entite),
      estLu: map.lireBooleen('est_lu', _entite),
      estTelecharge: map.lireBooleen('est_telecharge', _entite),
      dateDetection: map.lireDateOptionnelle('date_detection', _entite),
      nomArchive: map.lireTexteOptionnel('nom_archive', _entite),
      dateSuppressionPrevue: map.lireDateOptionnelle(
        'date_suppression_prevue',
        _entite,
      ),
      // Colonne absente (ligne construite à la main ou requête partielle) :
      // non gardé, comme la valeur par défaut de la migration 5.
      estGarde: map.containsKey('est_garde')
          ? map.lireBooleen('est_garde', _entite)
          : false,
      // Colonne absente (requête partielle) : chapitre hébergé, comme les
      // lignes antérieures à la migration 6.
      urlExterne: map.lireTexteOptionnel('url_externe', _entite),
      // Colonne absente (requête partielle, base avant la migration 7) :
      // site principal du titre.
      idSource: map.lireEntierOptionnel('id_source', _entite),
      // Colonne absente ou NULL (requête partielle, base avant la
      // migration 13) : chapitre lu sur le site, comme la valeur par défaut
      // de la migration 13.
      origine: map['origine'] == null
          ? OrigineChapitre.site
          : map.lireEnum('origine', _entite, OrigineChapitre.values),
      // Colonne absente (requête partielle, base avant la migration 17) :
      // jamais ouvert.
      dateOuverture: map.lireDateOptionnelle('date_ouverture', _entite),
    );
  }

  /// Renvoie une copie avec les champs donnés remplacés.
  ///
  /// LIMITE : un champ nullable ne peut pas être remis à `null` par cette
  /// méthode (un argument `null` signifie « inchangé »), sauf :
  /// - [nomArchive] : `effacerNomArchive: true` le remet à `null` ;
  /// - [dateSuppressionPrevue] : `effacerDateSuppressionPrevue: true` le
  ///   remet à `null` (suppression annulée) ;
  /// - [urlExterne] : `effacerUrlExterne: true` le remet à `null` (chapitre
  ///   de nouveau hébergé par le site source).
  ///
  /// Un indicateur `effacer…` l'emporte sur la valeur donnée pour le même
  /// champ. En base, l'effacement se fait par `DepotChapitres`
  /// (`enregistrerArchive(id, null)`, `planifierSuppression(id, null)`,
  /// `enregistrerChapitres` pour le lien externe).
  Chapitre copierAvec({
    int? id,
    int? idTitre,
    String? urlChapitre,
    String? nom,
    double? numero,
    String? langue,
    DateTime? datePublication,
    bool? estLu,
    bool? estTelecharge,
    DateTime? dateDetection,
    String? nomArchive,
    DateTime? dateSuppressionPrevue,
    bool? estGarde,
    String? urlExterne,
    int? idSource,
    OrigineChapitre? origine,
    DateTime? dateOuverture,
    bool effacerNomArchive = false,
    bool effacerDateSuppressionPrevue = false,
    bool effacerUrlExterne = false,
  }) {
    return Chapitre(
      id: id ?? this.id,
      idTitre: idTitre ?? this.idTitre,
      urlChapitre: urlChapitre ?? this.urlChapitre,
      nom: nom ?? this.nom,
      numero: numero ?? this.numero,
      langue: langue ?? this.langue,
      datePublication: datePublication ?? this.datePublication,
      estLu: estLu ?? this.estLu,
      estTelecharge: estTelecharge ?? this.estTelecharge,
      dateDetection: dateDetection ?? this.dateDetection,
      nomArchive: effacerNomArchive ? null : nomArchive ?? this.nomArchive,
      dateSuppressionPrevue: effacerDateSuppressionPrevue
          ? null
          : dateSuppressionPrevue ?? this.dateSuppressionPrevue,
      estGarde: estGarde ?? this.estGarde,
      urlExterne: effacerUrlExterne ? null : urlExterne ?? this.urlExterne,
      idSource: idSource ?? this.idSource,
      origine: origine ?? this.origine,
      dateOuverture: dateOuverture ?? this.dateOuverture,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Chapitre &&
            other.id == id &&
            other.idTitre == idTitre &&
            other.urlChapitre == urlChapitre &&
            other.nom == nom &&
            other.numero == numero &&
            other.langue == langue &&
            other.datePublication == datePublication &&
            other.estLu == estLu &&
            other.estTelecharge == estTelecharge &&
            other.dateDetection == dateDetection &&
            other.nomArchive == nomArchive &&
            other.dateSuppressionPrevue == dateSuppressionPrevue &&
            other.estGarde == estGarde &&
            other.urlExterne == urlExterne &&
            other.idSource == idSource &&
            other.origine == origine &&
            other.dateOuverture == dateOuverture;
  }

  @override
  int get hashCode => Object.hash(
    id,
    idTitre,
    urlChapitre,
    nom,
    numero,
    langue,
    datePublication,
    estLu,
    estTelecharge,
    dateDetection,
    nomArchive,
    dateSuppressionPrevue,
    estGarde,
    urlExterne,
    idSource,
    origine,
    dateOuverture,
  );

  @override
  String toString() =>
      'Chapitre(id: $id, idTitre: $idTitre, idSource: $idSource, '
      'numero: $numero, nom: $nom, '
      'langue: $langue, estLu: $estLu, estTelecharge: $estTelecharge, '
      'nomArchive: $nomArchive, estGarde: $estGarde, '
      'urlExterne: $urlExterne, origine: ${origine.name}, '
      'dateOuverture: $dateOuverture)';
}

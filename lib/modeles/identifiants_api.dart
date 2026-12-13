/// Modèle `IdentifiantsApi` : identifiants d'accès (clé API, jeton...) qu'un
/// site lu par une API demande, fournis par le client (migration 17).
library;

import 'erreur_base_de_donnees.dart';
import 'outils_modeles.dart';

/// En-tête HTTP à ajouter aux requêtes d'un site : son nom ([nomEnTete], par
/// exemple « Authorization » ou « X-API-Key ») et sa valeur complète
/// ([valeur], par exemple « Bearer abc » ou la clé seule).
///
/// La valeur est un secret : [toString] ne la montre **jamais** (ni même en
/// partie), et l'affichage passe par [masquee].
///
/// LIMITE : stockée en clair dans la base (colonnes `sources.api_nom_en_tete`
/// et `sources.api_valeur`), qui se trouve dans le dossier privé de
/// l'application ; aucun chiffrement (il demanderait un nouveau paquet, à
/// valider par le client).
class IdentifiantsApi {
  /// Crée des identifiants ; [verifier] contrôle leur forme avant
  /// l'enregistrement.
  const IdentifiantsApi({required this.nomEnTete, required this.valeur});

  static const String _entite = 'IdentifiantsApi';

  /// Colonne de `sources` qui porte [nomEnTete].
  static const String colonneNomEnTete = 'api_nom_en_tete';

  /// Colonne de `sources` qui porte [valeur].
  static const String colonneValeur = 'api_valeur';

  /// Nombre de caractères montrés au début et à la fin par [masquee].
  static const int _caracteresVisibles = 3;

  /// Longueur minimale d'une valeur dont [masquee] montre le début et la
  /// fin : en dessous, plus de la moitié du secret serait visible.
  static const int _longueurMinimaleVisible = 12;

  /// Caractères permis dans un nom d'en-tête HTTP (« token » de la RFC 9110).
  static final RegExp _motifNomEnTete = RegExp(
    r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$",
  );

  /// Nom de l'en-tête HTTP (« Authorization », « X-API-Key »...).
  final String nomEnTete;

  /// Valeur complète de l'en-tête (« Bearer abc », ou la clé seule). Secret.
  final String valeur;

  /// Valeur masquée pour l'affichage : les 3 premiers et les 3 derniers
  /// caractères séparés par « … » (« abc…xyz »), ou « … » seul si la valeur
  /// fait moins de 12 caractères (rien n'en est alors montré).
  String masquee() {
    if (valeur.length < _longueurMinimaleVisible) {
      return '…';
    }
    return '${valeur.substring(0, _caracteresVisibles)}…'
        '${valeur.substring(valeur.length - _caracteresVisibles)}';
  }

  /// Vérifie la forme des identifiants avant leur enregistrement.
  ///
  /// Lève une [ArgumentError] si [nomEnTete] est vide ou contient un
  /// caractère interdit dans un nom d'en-tête HTTP (espace, deux-points,
  /// lettre accentuée...), ou si [valeur] est vide ou contient un caractère
  /// hors de l'ASCII imprimable (0x20 à 0x7E) et de la tabulation : retour à
  /// la ligne (injection d'un autre en-tête), caractère nul, espace
  /// insécable, guillemets typographiques, lettre accentuée... `dart:io`
  /// refuserait ces caractères au moment de la requête, avec un message qui
  /// contient la valeur.
  ///
  /// Les messages ne contiennent **jamais** la valeur, ni un nom d'en-tête
  /// refusé (le client a pu coller la clé dans le mauvais champ).
  void verifier() {
    if (!_motifNomEnTete.hasMatch(nomEnTete)) {
      throw ArgumentError(
        "Le nom d'en-tête n'est pas un nom HTTP valide (lettres sans accent, "
        'chiffres et tirets, sans espace ni deux-points).',
      );
    }
    if (valeur.isEmpty) {
      throw ArgumentError("La valeur de l'en-tête « $nomEnTete » est vide.");
    }
    if (!_estValeurEnTeteValide(valeur)) {
      throw ArgumentError(
        "La valeur de l'en-tête « $nomEnTete » contient un caractère "
        'interdit dans un en-tête HTTP (retour à la ligne, caractère de '
        'contrôle, espace insécable, guillemet typographique, lettre '
        'accentuée...).',
      );
    }
  }

  /// `true` si chaque caractère de [texte] est une tabulation ou un
  /// caractère ASCII imprimable (0x20 à 0x7E), seuls acceptés sans risque
  /// dans la valeur d'un en-tête HTTP par `dart:io`.
  static bool _estValeurEnTeteValide(String texte) {
    for (final code in texte.codeUnits) {
      if (code != _codeTabulation &&
          (code < _premierCodeImprimable || code > _dernierCodeImprimable)) {
        return false;
      }
    }
    return true;
  }

  /// Code de la tabulation horizontale.
  static const int _codeTabulation = 0x09;

  /// Premier caractère ASCII imprimable (espace).
  static const int _premierCodeImprimable = 0x20;

  /// Dernier caractère ASCII imprimable (`~`).
  static const int _dernierCodeImprimable = 0x7E;

  /// Convertit en colonnes de `sources` ([colonneNomEnTete],
  /// [colonneValeur]).
  Map<String, Object?> versMap() {
    return <String, Object?>{
      colonneNomEnTete: nomEnTete,
      colonneValeur: valeur,
    };
  }

  /// Construit depuis une ligne de `sources` dont les deux colonnes sont
  /// remplies.
  ///
  /// Lève une `ErreurBaseDeDonnees` si une colonne manque, est NULL ou n'est
  /// pas un texte. Pour [colonneValeur], le message ne donne que le type
  /// reçu, jamais le contenu (`lireTexte` l'aurait recopié).
  factory IdentifiantsApi.depuisMap(Map<String, Object?> map) {
    final valeur = map[colonneValeur];
    if (valeur is! String) {
      throw ErreurBaseDeDonnees(
        'Donnée invalide pour $_entite : la colonne « $colonneValeur » doit '
        'être un texte, reçu '
        '${valeur == null ? 'NULL ou absente' : valeur.runtimeType}.',
      );
    }
    return IdentifiantsApi(
      nomEnTete: map.lireTexte(colonneNomEnTete, _entite),
      valeur: valeur,
    );
  }

  /// Comme [IdentifiantsApi.depuisMap], mais renvoie `null` si le site n'a
  /// pas d'identifiants ([colonneNomEnTete] absente ou NULL).
  static IdentifiantsApi? depuisMapOptionnel(Map<String, Object?> map) {
    if (map.lireTexteOptionnel(colonneNomEnTete, _entite) == null) {
      return null;
    }
    return IdentifiantsApi.depuisMap(map);
  }

  /// Renvoie une copie avec les champs donnés remplacés.
  IdentifiantsApi copierAvec({String? nomEnTete, String? valeur}) {
    return IdentifiantsApi(
      nomEnTete: nomEnTete ?? this.nomEnTete,
      valeur: valeur ?? this.valeur,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is IdentifiantsApi &&
            other.nomEnTete == nomEnTete &&
            other.valeur == valeur;
  }

  @override
  int get hashCode => Object.hash(nomEnTete, valeur);

  /// Description sans la valeur (ni masquée, ni en partie) : un objet
  /// journalisé ou affiché par erreur ne révèle jamais le secret.
  @override
  String toString() => 'IdentifiantsApi(nomEnTete: $nomEnTete, valeur: ***)';
}

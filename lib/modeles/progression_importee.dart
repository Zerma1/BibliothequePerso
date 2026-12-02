/// Modèle `ProgressionImportee` : dernier chapitre lu donné par un import
/// JSON, en attente d'application (migration 16, ticket #2).
library;

import 'erreur_base_de_donnees.dart';
import 'outils_modeles.dart';

/// Progression de lecture importée pour un titre, gardée jusqu'à ce que ses
/// chapitres soient connus : tous les chapitres de numéro inférieur ou égal
/// à [numero] seront alors marqués lus, si la progression locale est en
/// retard.
class ProgressionImportee {
  /// Crée une progression. Lève une [ArgumentError] si [numero] n'est pas
  /// un nombre fini ou si [langue] est un texte vide (utiliser `null`).
  ProgressionImportee({
    required this.idTitre,
    required this.numero,
    this.langue,
    required this.dateImport,
  }) {
    if (!numero.isFinite) {
      throw ArgumentError.value(numero, 'numero', 'doit être un nombre fini');
    }
    final code = langue;
    if (code != null && code.trim().isEmpty) {
      throw ArgumentError.value(
        code,
        'langue',
        'ne doit pas être vide (null = langue inconnue)',
      );
    }
  }

  static const String _entite = 'ProgressionImportee';

  /// Identifiant du titre concerné.
  final int idTitre;

  /// Numéro du dernier chapitre lu importé (même échelle que
  /// `Chapitre.numero`).
  final double numero;

  /// Code de langue (ISO 639-1) du chapitre importé, ou `null` s'il n'est
  /// pas connu.
  final String? langue;

  /// Date (UTC) de l'import.
  final DateTime dateImport;

  /// Convertit en ligne SQLite (colonnes en `snake_case`).
  Map<String, Object?> versMap() => <String, Object?>{
    'id_titre': idTitre,
    'numero': numero,
    'langue': langue,
    'date_import': dateVersMillisecondes(dateImport),
  };

  /// Construit depuis une ligne SQLite. Lève une [ErreurBaseDeDonnees] si
  /// une colonne a un type inattendu ou une valeur invalide.
  factory ProgressionImportee.depuisMap(Map<String, Object?> map) {
    try {
      return ProgressionImportee(
        idTitre: map.lireEntier('id_titre', _entite),
        numero: map.lireDouble('numero', _entite),
        langue: map.lireTexteOptionnel('langue', _entite),
        dateImport: DateTime.fromMillisecondsSinceEpoch(
          map.lireEntier('date_import', _entite),
          isUtc: true,
        ),
      );
    } on ArgumentError catch (erreur) {
      throw ErreurBaseDeDonnees(
        'Donnée invalide pour $_entite : ${erreur.message}',
      );
    }
  }

  /// Renvoie une copie avec les champs donnés remplacés (`null` =
  /// inchangé). LIMITE : [langue] ne peut pas être remise à `null`.
  ProgressionImportee copierAvec({
    int? idTitre,
    double? numero,
    String? langue,
    DateTime? dateImport,
  }) {
    return ProgressionImportee(
      idTitre: idTitre ?? this.idTitre,
      numero: numero ?? this.numero,
      langue: langue ?? this.langue,
      dateImport: dateImport ?? this.dateImport,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ProgressionImportee &&
            other.idTitre == idTitre &&
            other.numero == numero &&
            other.langue == langue &&
            other.dateImport == dateImport;
  }

  @override
  int get hashCode => Object.hash(idTitre, numero, langue, dateImport);

  @override
  String toString() =>
      'ProgressionImportee(idTitre: $idTitre, numero: $numero, '
      'langue: $langue, dateImport: $dateImport)';
}

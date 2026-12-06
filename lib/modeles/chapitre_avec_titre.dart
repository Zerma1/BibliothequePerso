/// Modèle `ChapitreAvecTitre` : un chapitre accompagné du nom de son titre,
/// résultat d'une lecture groupée (ticket #21).
library;

import 'chapitre.dart';
import 'outils_modeles.dart';

/// Un chapitre et le nom de son titre, lus ensemble par une jointure
/// `chapitres` / `titres` (écran des téléchargements : afficher le nom du
/// titre sans relire chaque titre).
class ChapitreAvecTitre {
  /// Crée l'association d'un [chapitre] et du nom de son titre.
  const ChapitreAvecTitre({required this.chapitre, required this.nomTitre});

  static const String _entite = 'ChapitreAvecTitre';

  /// Colonne (alias SQL) qui porte le nom du titre dans une ligne jointe ;
  /// le nom du chapitre garde la colonne `nom`.
  static const String colonneNomTitre = 'nom_titre';

  /// Le chapitre complet.
  final Chapitre chapitre;

  /// Nom principal du titre du chapitre (`titres.nom`).
  final String nomTitre;

  /// Convertit en ligne jointe : colonnes du chapitre, plus
  /// [colonneNomTitre].
  Map<String, Object?> versMap() {
    return <String, Object?>{...chapitre.versMap(), colonneNomTitre: nomTitre};
  }

  /// Construit depuis une ligne jointe (`SELECT c.*, t.nom AS nom_titre`).
  ///
  /// Lève une `ErreurBaseDeDonnees` si une colonne a un type inattendu ou si
  /// [colonneNomTitre] manque.
  factory ChapitreAvecTitre.depuisMap(Map<String, Object?> map) {
    return ChapitreAvecTitre(
      chapitre: Chapitre.depuisMap(map),
      nomTitre: map.lireTexte(colonneNomTitre, _entite),
    );
  }

  /// Renvoie une copie avec les champs donnés remplacés.
  ChapitreAvecTitre copierAvec({Chapitre? chapitre, String? nomTitre}) {
    return ChapitreAvecTitre(
      chapitre: chapitre ?? this.chapitre,
      nomTitre: nomTitre ?? this.nomTitre,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ChapitreAvecTitre &&
            other.chapitre == chapitre &&
            other.nomTitre == nomTitre;
  }

  @override
  int get hashCode => Object.hash(chapitre, nomTitre);

  @override
  String toString() =>
      'ChapitreAvecTitre(nomTitre: $nomTitre, chapitre: $chapitre)';
}

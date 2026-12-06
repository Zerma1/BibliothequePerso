/// Règles des listes système de l'étape 6 (« Planifié » et « En attente »)
/// et de « Terminés » (migration 11).
///
/// Calcul pur (aucune base, aucun réseau) : `ServiceBibliotheque` et
/// `ServiceMisesAJour` l'appliquent ensuite.
library;

import '../modeles/chapitre.dart';
import '../modeles/constantes.dart';
import 'politique_telechargement.dart';

/// Classement automatique et annonces des mises à jour.
abstract final class ClassementListes {
  /// Listes qui rendent un titre « surveillé » : seuls leurs titres peuvent
  /// passer dans « En attente » (décision de l'étape 6).
  static const Set<String> listesSurveillees = <String>{
    nomListeFavoris,
    nomListeSuivis,
    nomListePlanifie,
  };

  /// Listes dont les nouveautés sont annoncées dans les bilans et
  /// notifications. « Planifié » n'en fait pas partie : le client prévoit de
  /// lire ces titres plus tard et ne veut pas en être averti. Depuis la
  /// 0.6.2, ce sont aussi les seules listes vérifiées ([listesVerifiees]).
  static const Set<String> listesAnnoncees = <String>{
    nomListeFavoris,
    nomListeSuivis,
  };

  /// Listes dont les titres sont vérifiés par la vérification complète
  /// (hors « Archive complète », qui vérifie toute la bibliothèque) :
  /// « Favoris » et « Suivis » seulement.
  ///
  /// Décision du client du 2026-12-06 (version 0.6.2) : « la règle du suivi
  /// de mise à jour ne s'applique qu'aux titres tagués Favoris et/ou
  /// Suivis ». Un titre seulement « Planifié », « Terminés », « En attente »
  /// ou d'une liste du client n'est donc plus jamais interrogé
  /// automatiquement (moins de requêtes vers les sites, PLAYBOOK.md section
  /// 10) ; le client peut toujours l'actualiser depuis sa fiche. Un titre
  /// suivi **et** terminé (ou en attente) reste vérifié : c'est
  /// l'appartenance à Favoris ou Suivis qui compte.
  ///
  /// « Favoris » est indispensable : un titre peut n'être que favori (sans
  /// être aussi suivi) et doit quand même recevoir ses nouveaux chapitres.
  static const List<String> listesVerifiees = <String>[
    nomListeFavoris,
    nomListeSuivis,
  ];

  /// Listes que le client ne peut pas modifier à la main : « En attente »
  /// est entièrement tenue par l'application.
  ///
  /// « Terminés » n'en fait pas partie : le client y range ses titres
  /// lui-même, et y ajouter un titre ne le retire d'aucune autre liste (un
  /// titre à la fois « Suivis » et « Terminés » reste annoncé comme un
  /// suivi). En revanche, depuis le ticket #20, « Terminés » l'emporte pour
  /// les téléchargements : plus aucun chapitre n'est téléchargé et toutes
  /// les archives sont supprimées, sauf en archive complète
  /// (`PolitiqueTelechargement.calculer`).
  static const Set<String> listesAutomatiques = <String>{nomListeEnAttente};

  /// `true` si au moins un des [chapitres] est lisible dans les [langues] du
  /// client (même règle que les téléchargements : variante régionale
  /// acceptée, langue vide d'un site d'une seule langue acceptée).
  ///
  /// Un chapitre hébergé sur un site externe (`Chapitre.estExterne`) compte :
  /// il est paru et le client peut le lire chez l'éditeur, le titre n'est
  /// donc pas « en attente » même s'il n'a rien à télécharger (R4).
  static bool aChapitreDansLesLangues(
    Iterable<Chapitre> chapitres,
    List<String> langues,
  ) {
    final politique = PolitiqueTelechargement(languesPreferees: langues);
    // `estDansLesLangues` et non `estTelechargeable` : voir ci-dessus.
    return chapitres.any(politique.estDansLesLangues);
  }

  /// `true` si un titre des listes [nomsListes] doit être dans « En
  /// attente » : il est favori, suivi ou planifié, et n'a encore aucun
  /// chapitre dans les langues du client ([aChapitreDansLesLangues]).
  static bool doitEtreEnAttente({
    required Set<String> nomsListes,
    required bool aChapitreDansLesLangues,
  }) => !aChapitreDansLesLangues && nomsListes.any(listesSurveillees.contains);

  /// `true` si les nouveautés d'un titre des listes [nomsListes] sont
  /// annoncées (favori ou suivi). Un titre seulement planifié (même « En
  /// attente ») est vérifié en silence.
  static bool estAnnonce(Set<String> nomsListes) =>
      nomsListes.any(listesAnnoncees.contains);
}

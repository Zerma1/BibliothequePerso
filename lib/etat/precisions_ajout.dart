/// Précisions à montrer après l'ajout réussi d'un titre ou d'un site à un
/// titre : adresse du titre retrouvée depuis un chapitre (ticket #9), site
/// ajouté automatiquement (ticket #10).
library;

import '../services/service_bibliotheque.dart';

/// Précisions d'un ajout réussi, prêtes à afficher (l'interface n'a pas à
/// connaître `ResultatAjoutTitre` ni les types de site du service).
class PrecisionsAjout {
  /// Crée les précisions.
  const PrecisionsAjout({
    this.urlTitreRetrouvee,
    this.nomSiteAjoute,
    this.typeSiteAjoute,
  });

  /// Précisions tirées du résultat [ajout] du service.
  factory PrecisionsAjout.depuis(ResultatAjoutTitre ajout) {
    final site = ajout.siteAjoute;
    return PrecisionsAjout(
      urlTitreRetrouvee: ajout.urlTitreRetrouvee,
      nomSiteAjoute: site?.nom,
      typeSiteAjoute: site == null
          ? null
          : ServiceBibliotheque.nomTypeSource(site.typeSource),
    );
  }

  /// Aucune précision (ajout ordinaire).
  static const PrecisionsAjout aucune = PrecisionsAjout();

  /// Adresse de la page du titre, retrouvée quand le client a collé celle
  /// d'un chapitre, sinon `null`.
  final String? urlTitreRetrouvee;

  /// Nom du site ajouté automatiquement dans « Sources », sinon `null`.
  final String? nomSiteAjoute;

  /// Nom lisible du type de ce site (« WordPress Madara »…), sinon `null`.
  final String? typeSiteAjoute;

  /// `true` si un site a été ajouté automatiquement : la liste des sources
  /// est à relire.
  bool get aSiteAjoute => nomSiteAjoute != null;

  /// `true` s'il n'y a rien de plus à dire que le message habituel.
  bool get estVide => urlTitreRetrouvee == null && nomSiteAjoute == null;
}

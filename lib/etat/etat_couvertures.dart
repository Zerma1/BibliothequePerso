/// Accès des widgets aux images de couverture.
library;

import 'dart:async';
import 'dart:typed_data';

import '../modeles/titre.dart';
import '../services/service_bibliotheque.dart';

/// Fournit les octets des couvertures aux widgets.
///
/// Ce n'est pas un ChangeNotifier : chaque image gère son propre chargement.
/// La classe existe pour que les widgets ne dépendent pas directement du
/// service (sens des dépendances, PLAYBOOK.md section 4).
class EtatCouvertures {
  /// Crée l'accès aux couvertures.
  EtatCouvertures(this._service);

  final ServiceBibliotheque _service;

  /// Demandes de vignettes en cours, par couverture : une carte qui sort de
  /// l'écran puis y revient pendant le téléchargement reprend la même
  /// demande au lieu d'en mettre une seconde en file (ticket #21 : avec
  /// des centaines de titres, les doublons retardaient les couvertures
  /// visibles, le client poli n'envoyant qu'une requête par seconde et par
  /// site).
  final Map<Object, Future<Uint8List?>> _vignettesEnCours =
      <Object, Future<Uint8List?>>{};

  /// Nombre de demandes de vignettes en cours (tests).
  int get nombreVignettesEnCours => _vignettesEnCours.length;

  /// Couverture affichée de [titre] en vignette (512 px pour MangaDex) :
  /// celle enregistrée sur l'appareil (lisible hors-ligne), sinon
  /// téléchargée puis enregistrée. Pour la grille, les cartes et l'onglet
  /// Mises à jour. `null` si aucune n'est disponible ; ne lève jamais.
  Future<Uint8List?> chargerCouverture(Titre titre) {
    // Ce qui désigne l'image : le titre, la couverture voulue, et le nom et
    // le type (dossier de l'image sur l'appareil).
    final cle = (
      titre.id,
      titre.couvertureAffichee,
      titre.nom,
      titre.typeTitre,
    );
    final enCours = _vignettesEnCours[cle];
    if (enCours != null) return enCours;
    final demande = _service.chargerCouverture(titre);
    _vignettesEnCours[cle] = demande;
    // Retirée dès sa fin : la suivante relit l'appareil (où la vignette est
    // alors enregistrée), sans garder d'octets en mémoire ici.
    void oublier() {
      if (identical(_vignettesEnCours[cle], demande)) {
        _vignettesEnCours.remove(cle);
      }
    }

    unawaited(
      demande.then<void>((_) => oublier(), onError: (Object _) => oublier()),
    );
    return demande;
  }

  /// Couverture de [titre] en pleine taille, pour la fiche d'un titre (la
  /// vignette en cas d'échec). `null` si aucune image n'est disponible ; ne
  /// lève jamais.
  Future<Uint8List?> chargerCouvertureOriginale(Titre titre) =>
      _service.chargerCouvertureOriginale(titre);

  /// Vignette de l'image à [urlCouverture] (miniatures du choix de la
  /// couverture), mise en cache par le service pour la session.
  ///
  /// [referer] est l'URL de base du site du titre, si elle est connue. Lève
  /// l'erreur du service en cas d'échec : le widget affiche alors un espace
  /// réservé.
  Future<Uint8List> recupererVignette(
    String urlCouverture, {
    String? referer,
  }) => _service.recupererVignette(urlCouverture, referer: referer);
}

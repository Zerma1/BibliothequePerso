/// Espacement des relectures de la file de téléchargement (ticket #21).
library;

import 'dart:async';

/// Espace les relectures demandées à chaque changement de la file.
///
/// Pendant un téléchargement ([estActif] vaut `true`), le service prévient à
/// chaque page : la première demande relit tout de suite, les suivantes sont
/// regroupées en une seule relecture à la fin de [intervalle]. Hors
/// téléchargement (action du client, suppression…), chaque demande relit
/// tout de suite : l'écran suit l'action sans délai.
///
/// Aucune horloge : une fenêtre de [intervalle] s'ouvre après chaque
/// relecture faite pendant un téléchargement (les tests à temps simulé
/// avancent ce minuteur comme les autres).
class LimiteurRelectures {
  /// Crée le limiteur ; [relire] fait la relecture (sans attendre sa fin).
  LimiteurRelectures({
    required this._relire,
    required this._estActif,
    required this.intervalle,
  });

  final void Function() _relire;
  final bool Function() _estActif;

  /// Durée minimale entre deux relectures pendant un téléchargement.
  final Duration intervalle;

  /// Fenêtre ouverte après une relecture faite pendant un téléchargement.
  Timer? _fenetre;

  /// Une demande est arrivée pendant la fenêtre.
  bool _demandeEnAttente = false;

  /// `true` si une relecture attend la fin de la fenêtre.
  bool get aUneDemandeEnAttente => _demandeEnAttente;

  /// Demande une relecture (changement signalé par le service).
  void demander() {
    if (_fenetre != null) {
      _demandeEnAttente = true;
      return;
    }
    if (intervalle <= Duration.zero || !_estActif()) {
      _relire();
      return;
    }
    _relire();
    _ouvrirFenetre();
  }

  void _ouvrirFenetre() {
    _fenetre = Timer(intervalle, () {
      _fenetre = null;
      if (!_demandeEnAttente) return;
      _demandeEnAttente = false;
      _relire();
      // Téléchargement toujours en cours : nouvelle fenêtre ; sinon les
      // demandes suivantes relisent de nouveau tout de suite.
      if (_estActif()) _ouvrirFenetre();
    });
  }

  /// Arrête le minuteur (état libéré) ; une demande en attente est oubliée.
  void annuler() {
    _fenetre?.cancel();
    _fenetre = null;
    _demandeEnAttente = false;
  }
}

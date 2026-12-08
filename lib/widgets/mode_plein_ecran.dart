/// Mode plein écran des lecteurs (ticket #18) : masque les barres du
/// système sous Android pendant la lecture et les rend toujours en quittant
/// l'écran.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../modeles/journal.dart';

/// Rend le mode normal du système : barres d'état et de navigation
/// affichées, contenu entre elles.
///
/// C'est le mode de départ du moteur Flutter sous Android (`manual` avec
/// les deux barres, `DEFAULT_SYSTEM_UI` de `PlatformPlugin`), que
/// l'application ne change nulle part ailleurs. Surtout pas `edgeToEdge` :
/// sous Android 13 et avant, toute l'application passerait sous les barres
/// du système jusqu'au redémarrage (relecture 0.6.1, B1).
Future<void> rendreModeSystemeNormal() => SystemChrome.setEnabledSystemUIMode(
  SystemUiMode.manual,
  overlays: SystemUiOverlay.values,
);

/// Passe le système en mode lecture : barres masquées, un glissement depuis
/// le bord les fait réapparaître un moment.
Future<void> passerEnModeSystemeLecture() =>
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

/// Applique le plein écran du système tant que [pleinEcran] est vrai, sous
/// Android seulement : sous Windows et Linux, seules les barres de
/// l'application sont masquées (la fenêtre garde sa taille).
///
/// Plusieurs écrans peuvent s'empiler (navigateur intégré ouvert depuis le
/// lecteur) : seul le plus récent décide du mode. En quittant un écran
/// (`dispose`), le mode de l'écran redevenu visible est remis, ou le mode
/// normal s'il n'en reste aucun ; ce retour se fait toujours, même si un
/// appel précédent au système a échoué.
class ModePleinEcran extends StatefulWidget {
  /// Crée le gestionnaire de mode autour de [child].
  const ModePleinEcran({
    super.key,
    required this.pleinEcran,
    required this.child,
  });

  /// `true` pour masquer les barres du système.
  final bool pleinEcran;

  /// Contenu de l'écran.
  final Widget child;

  /// Nombre d'écrans qui gèrent le mode en ce moment (pour les tests : 0
  /// une fois tous les lecteurs fermés).
  @visibleForTesting
  static int get nombreEcransOuverts => _EtatModePleinEcran._ouverts.length;

  @override
  State<ModePleinEcran> createState() => _EtatModePleinEcran();
}

class _EtatModePleinEcran extends State<ModePleinEcran> {
  /// Écrans ouverts, du plus ancien au plus récent (celui du dessus).
  static final List<_EtatModePleinEcran> _ouverts = <_EtatModePleinEcran>[];

  /// Seul Android a des barres système à masquer ici ; `defaultTargetPlatform`
  /// (et non `dart:io`) pour que les tests puissent choisir la plateforme.
  static bool get _estAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _ouverts.add(this);
    _appliquer();
  }

  @override
  void didUpdateWidget(ModePleinEcran ancien) {
    super.didUpdateWidget(ancien);
    // Un écran recouvert ne change pas le mode de celui du dessus.
    if (ancien.pleinEcran != widget.pleinEcran && _ouverts.last == this) {
      _appliquer();
    }
  }

  @override
  void dispose() {
    final etaitDessus = _ouverts.isNotEmpty && _ouverts.last == this;
    _ouverts.remove(this);
    if (_ouverts.isEmpty) {
      _changerMode(rendreModeSystemeNormal);
    } else if (etaitDessus) {
      _ouverts.last._appliquer();
    }
    super.dispose();
  }

  void _appliquer() {
    _changerMode(
      widget.pleinEcran ? passerEnModeSystemeLecture : rendreModeSystemeNormal,
    );
  }

  static void _changerMode(Future<void> Function() changement) {
    if (!_estAndroid) return;
    unawaited(_changerModeSansErreur(changement));
  }

  /// Un refus du système ne doit pas faire planter la lecture : la page
  /// reste lisible, et le refus est noté au journal.
  static Future<void> _changerModeSansErreur(
    Future<void> Function() changement,
  ) async {
    try {
      await changement();
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.interface,
        "Mode d'affichage du système (plein écran) non appliqué",
        erreur: erreur,
        pile: pile,
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

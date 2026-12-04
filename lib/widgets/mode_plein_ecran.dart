/// Mode plein écran des lecteurs (ticket #18) : masque les barres du
/// système sous Android pendant la lecture et les rend toujours en quittant
/// l'écran.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Mode du système appliqué quand les barres sont visibles, et rendu en
/// quittant le dernier lecteur.
///
/// LIMITE : Flutter ne donne pas le mode en cours ; l'application n'en
/// choisit aucun ailleurs, donc on rend `edgeToEdge`, le mode imposé par
/// Android 15 et suivants (sur un Android plus ancien, le contenu peut alors
/// passer sous les barres du système, ce que `SafeArea` et les barres
/// Material compensent).
const SystemUiMode modeSystemeNormal = SystemUiMode.edgeToEdge;

/// Mode du système pendant la lecture : barres masquées, un glissement
/// depuis le bord les fait réapparaître un moment.
const SystemUiMode modeSystemeLecture = SystemUiMode.immersiveSticky;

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
      _changerMode(modeSystemeNormal);
    } else if (etaitDessus) {
      _ouverts.last._appliquer();
    }
    super.dispose();
  }

  void _appliquer() {
    _changerMode(widget.pleinEcran ? modeSystemeLecture : modeSystemeNormal);
  }

  static void _changerMode(SystemUiMode mode) {
    if (!_estAndroid) return;
    unawaited(_changerModeSansErreur(mode));
  }

  /// Un refus du système ne doit pas faire planter la lecture : la page
  /// reste lisible avec les barres du système affichées.
  static Future<void> _changerModeSansErreur(SystemUiMode mode) async {
    try {
      await SystemChrome.setEnabledSystemUIMode(mode);
    } catch (_) {
      // LIMITE : erreur ignorée, l'interface n'a rien d'autre à faire.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Champs des identifiants d'API d'un site (nom de l'en-tête et valeur
/// secrète), communs à l'ajout d'un site et à la gestion des sources.
library;

import 'package:material_ui/material_ui.dart';

import '../etat/etat_sources.dart';
import 'constantes_interface.dart';
import 'textes.dart';

/// Deux champs de formulaire : « Nom de l'en-tête » et « Valeur (clé ou
/// jeton) ». La valeur est masquée par défaut ; un bouton œil la montre le
/// temps de la vérifier. Les deux champs sont vérifiés avec les règles du
/// service (`EtatSources.erreurIdentifiantsApi`), dans le `Form` parent.
class ChampsIdentifiantsApi extends StatefulWidget {
  /// Crée les champs sur les contrôleurs [nomEnTete] et [valeur].
  const ChampsIdentifiantsApi({
    super.key,
    required this.nomEnTete,
    required this.valeur,
    this.estActif = true,
    this.valeurFacultative = false,
  });

  /// Contrôleur du nom de l'en-tête.
  final TextEditingController nomEnTete;

  /// Contrôleur de la valeur (secret : jamais préremplie avec la valeur
  /// enregistrée).
  final TextEditingController valeur;

  /// `false` pendant un enregistrement (champs grisés).
  final bool estActif;

  /// `true` si une valeur vide est permise (site qui a déjà une valeur :
  /// elle est alors gardée).
  final bool valeurFacultative;

  @override
  State<ChampsIdentifiantsApi> createState() => _EtatChampsIdentifiantsApi();
}

class _EtatChampsIdentifiantsApi extends State<ChampsIdentifiantsApi> {
  bool _valeurMasquee = true;

  String? _validerNom(String? saisie) {
    final nom = (saisie ?? '').trim();
    if (nom.isEmpty) return Textes.champObligatoire;
    // Valeur fictive : seul le nom de l'en-tête est jugé ici (caractères
    // permis, en-têtes gérés par l'application) ; la valeur a son champ.
    return EtatSources.erreurIdentifiantsApi(nom, 'valeur');
  }

  String? _validerValeur(String? saisie) {
    final valeur = saisie ?? '';
    if (valeur.trim().isEmpty) {
      return widget.valeurFacultative ? null : Textes.erreurValeurApiVide;
    }
    final nom = widget.nomEnTete.text.trim();
    // Nom refusé : l'erreur est déjà affichée sous son propre champ.
    if (_validerNom(nom) != null) return null;
    return EtatSources.erreurIdentifiantsApi(nom, valeur);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextFormField(
          controller: widget.nomEnTete,
          enabled: widget.estActif,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: Textes.champNomEnTete,
            helperText: Textes.aideNomEnTete,
            errorMaxLines: 4,
            border: OutlineInputBorder(),
          ),
          validator: _validerNom,
        ),
        const SizedBox(height: espacementMoyen),
        TextFormField(
          controller: widget.valeur,
          enabled: widget.estActif,
          // Masquée par défaut : la clé ne doit pas se lire par-dessus
          // l'épaule ni apparaître sur une capture d'écran.
          obscureText: _valeurMasquee,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          decoration: InputDecoration(
            labelText: Textes.champValeurApi,
            helperText: widget.valeurFacultative
                ? Textes.aideValeurApiModification
                : Textes.aideValeurApi,
            helperMaxLines: 3,
            errorMaxLines: 4,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _valeurMasquee
                  ? Textes.afficherValeur
                  : Textes.masquerValeur,
              icon: Icon(
                _valeurMasquee
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _valeurMasquee = !_valeurMasquee),
            ),
          ),
          validator: _validerValeur,
        ),
      ],
    );
  }
}

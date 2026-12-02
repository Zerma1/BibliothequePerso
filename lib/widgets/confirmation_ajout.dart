/// Confirmation d'un ajout réussi (titre, ou site d'un titre), avec ses
/// précisions éventuelles : adresse du titre retrouvée depuis un chapitre
/// (ticket #9), site ajouté automatiquement (ticket #10).
library;

import 'package:material_ui/material_ui.dart';

import '../etat/precisions_ajout.dart';
import 'constantes_interface.dart';
import 'messages.dart';
import 'textes.dart';

/// Message de confirmation d'un ajout et ses précisions, rendus par les
/// dialogues d'ajout à l'écran qui les a ouverts.
class ConfirmationAjout {
  /// Crée la confirmation.
  const ConfirmationAjout(
    this.message, {
    this.precisions = PrecisionsAjout.aucune,
  });

  /// Message habituel (« « Titre » ajouté : 3 nouveaux chapitres. »…).
  final String message;

  /// Précisions à montrer en plus du message.
  final PrecisionsAjout precisions;
}

/// Phrases des précisions [precisions], dans l'ordre d'affichage (vide pour
/// un ajout ordinaire).
List<String> textesPrecisionsAjout(PrecisionsAjout precisions) {
  final url = precisions.urlTitreRetrouvee;
  final nomSite = precisions.nomSiteAjoute;
  return <String>[
    if (url != null) Textes.titreRetrouveDepuisChapitre(url),
    if (nomSite != null)
      Textes.siteAjouteAutomatiquement(
        nomSite,
        precisions.typeSiteAjoute ?? '',
      ),
  ];
}

/// Affiche la confirmation [confirmation] : un message temporaire pour un
/// ajout ordinaire, sinon une fenêtre à fermer soi-même.
Future<void> afficherConfirmationAjout(
  BuildContext context,
  ConfirmationAjout confirmation,
) async {
  final precisions = textesPrecisionsAjout(confirmation.precisions);
  if (precisions.isEmpty) {
    afficherMessage(context, confirmation.message);
    return;
  }
  // Fenêtre plutôt que message temporaire : une adresse complète et le
  // conseil sur « Sources » sont trop longs pour une barre de quelques
  // secondes, et le client doit pouvoir les lire (et copier l'adresse).
  await showDialog<void>(
    context: context,
    builder: (_) => FenetreConfirmationAjout(
      message: confirmation.message,
      precisions: precisions,
    ),
  );
}

/// Fenêtre « Ajout terminé » : le message habituel, puis une phrase par
/// précision.
class FenetreConfirmationAjout extends StatelessWidget {
  /// Crée la fenêtre.
  const FenetreConfirmationAjout({
    super.key,
    required this.message,
    required this.precisions,
  });

  /// Message habituel de l'ajout.
  final String message;

  /// Phrases de précision (voir [textesPrecisionsAjout]).
  final List<String> precisions;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(Textes.ajoutTermine),
      // Largeur bornée comme les formulaires d'ajout : une longue adresse
      // passe à la ligne au lieu d'étirer la fenêtre sur grand écran.
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: largeurMaxFormulaire),
        child: SingleChildScrollView(
          // Texte sélectionnable : l'adresse retrouvée peut être copiée.
          child: SelectionArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(message),
                for (final precision in precisions) ...<Widget>[
                  const SizedBox(height: espacementMoyen),
                  Text(precision),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(Textes.fermer),
        ),
      ],
    );
  }
}

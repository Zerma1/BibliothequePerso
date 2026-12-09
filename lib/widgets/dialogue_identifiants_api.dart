/// Dialogue « Identifiants d'API » d'un site (onglet Sources) : voir les
/// identifiants masqués, les modifier ou les effacer.
library;

import 'package:material_ui/material_ui.dart';

import '../etat/etat_sources.dart';
import '../modeles/source.dart';
import 'champs_identifiants_api.dart';
import 'constantes_interface.dart';
import 'messages.dart';
import 'textes.dart';

/// Saisie du dialogue : nouveaux identifiants, ou demande d'effacement.
class IssueDialogueIdentifiantsApi {
  /// Identifiants à enregistrer ([valeur] vide : valeur actuelle gardée).
  const IssueDialogueIdentifiantsApi.enregistrement({
    required String this.nomEnTete,
    required String this.valeur,
  }) : estEffacement = false;

  /// Demande d'effacement (confirmée ensuite).
  const IssueDialogueIdentifiantsApi.effacement()
    : nomEnTete = null,
      valeur = null,
      estEffacement = true;

  /// Nom de l'en-tête saisi.
  final String? nomEnTete;

  /// Valeur saisie (secret, jamais affichée en dehors du champ).
  final String? valeur;

  /// `true` si le client a demandé l'effacement.
  final bool estEffacement;
}

/// Ouvre le dialogue des identifiants de [source], puis enregistre ou
/// efface (après confirmation), et affiche le résultat.
Future<void> gererIdentifiantsApiAvecDialogue(
  BuildContext context,
  EtatSources etat,
  Source source,
) async {
  final issue = await showDialog<IssueDialogueIdentifiantsApi>(
    context: context,
    builder: (_) => DialogueIdentifiantsApi(
      source: source,
      actuels: etat.identifiantsMasques(source.id),
    ),
  );
  if (issue == null || !context.mounted) return;
  if (issue.estEffacement) {
    await _effacerAvecConfirmation(context, etat, source);
    return;
  }
  final resultat = await etat.enregistrerIdentifiantsApi(
    source,
    nomEnTete: issue.nomEnTete!,
    valeur: issue.valeur!,
  );
  if (context.mounted) {
    afficherResultat(
      context,
      resultat,
      succes: Textes.identifiantsApiEnregistres(source.nom),
    );
  }
}

Future<void> _effacerAvecConfirmation(
  BuildContext context,
  EtatSources etat,
  Source source,
) async {
  final confirme = await showDialog<bool>(
    context: context,
    builder: (contexteDialogue) => AlertDialog(
      title: const Text(Textes.effacerIdentifiantsApi),
      content: Text(Textes.confirmationEffacerIdentifiantsApi(source.nom)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(contexteDialogue).pop(false),
          child: const Text(Textes.annuler),
        ),
        FilledButton(
          onPressed: () => Navigator.of(contexteDialogue).pop(true),
          child: const Text(Textes.effacer),
        ),
      ],
    ),
  );
  if (confirme != true || !context.mounted) return;
  final resultat = await etat.effacerIdentifiantsApi(source);
  if (context.mounted) {
    afficherResultat(
      context,
      resultat,
      succes: Textes.identifiantsApiEffaces(source.nom),
    );
  }
}

/// Dialogue des identifiants d'API d'un site : identifiants actuels
/// masqués, champs de modification (la valeur n'est jamais préremplie) et
/// bouton « Effacer les identifiants » s'il y en a.
class DialogueIdentifiantsApi extends StatefulWidget {
  /// Crée le dialogue pour [source], dont les identifiants actuels
  /// (masqués) sont [actuels], ou `null` s'il n'en a pas.
  const DialogueIdentifiantsApi({
    super.key,
    required this.source,
    required this.actuels,
  });

  /// Site concerné.
  final Source source;

  /// Identifiants actuels, valeur masquée.
  final ({String nomEnTete, String valeurMasquee})? actuels;

  @override
  State<DialogueIdentifiantsApi> createState() =>
      _EtatDialogueIdentifiantsApi();
}

class _EtatDialogueIdentifiantsApi extends State<DialogueIdentifiantsApi> {
  final GlobalKey<FormState> _formulaire = GlobalKey<FormState>();

  // Nom prérempli (il n'est pas secret) ; valeur toujours vide : la valeur
  // enregistrée ne quitte pas l'état.
  late final TextEditingController _nomEnTete = TextEditingController(
    text: widget.actuels?.nomEnTete ?? '',
  );
  final TextEditingController _valeur = TextEditingController();

  @override
  void dispose() {
    _nomEnTete.dispose();
    _valeur.dispose();
    super.dispose();
  }

  void _valider() {
    if (!(_formulaire.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      IssueDialogueIdentifiantsApi.enregistrement(
        nomEnTete: _nomEnTete.text,
        valeur: _valeur.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actuels = widget.actuels;
    final couleurs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text(Textes.identifiantsApi),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: largeurMaxFormulaire),
        child: Form(
          key: _formulaire,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(widget.source.nom),
                Text(
                  widget.source.urlBase,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: espacementMoyen),
                Text(
                  actuels == null
                      ? Textes.aucunIdentifiantApi
                      : Textes.identifiantsApiMasques(
                          actuels.nomEnTete,
                          actuels.valeurMasquee,
                        ),
                ),
                const SizedBox(height: espacementMoyen),
                ChampsIdentifiantsApi(
                  nomEnTete: _nomEnTete,
                  valeur: _valeur,
                  valeurFacultative: actuels != null,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        // Effacement en premier, en rouge, loin de « Enregistrer » ; il est
        // de plus confirmé par une seconde question.
        if (actuels != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: couleurs.error),
            onPressed: () =>
                Navigator.of(context)
                    .pop(const IssueDialogueIdentifiantsApi.effacement()),
            child: const Text(Textes.effacerIdentifiantsApi),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(Textes.annuler),
        ),
        FilledButton(
          onPressed: _valider,
          child: const Text(Textes.enregistrer),
        ),
      ],
    );
  }
}

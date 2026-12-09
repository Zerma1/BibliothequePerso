/// Boîte « Export prêt » (ticket #17) : sous Android, après un export, le
/// client choisit où enregistrer une copie de chaque fichier (fenêtre
/// système « Enregistrer sous »).
library;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as chemins;

import '../etat/description_erreur.dart';
import '../etat/etat_export.dart';
import 'constantes_interface.dart';
import 'envoi_fichier_export.dart';
import 'textes.dart';

/// Boîte affichée après un export réussi quand le dossier des exports n'est
/// pas visible par le client (Android) : un bouton « Enregistrer sous… »
/// par fichier, et le résultat de chaque envoi sous son bouton.
class DialogueEnvoiExport extends StatefulWidget {
  /// Crée la boîte pour l'export qui vient d'écrire [cheminJson] et
  /// [cheminMarkdown].
  const DialogueEnvoiExport({
    super.key,
    required this.etat,
    required this.envoi,
    required this.cheminJson,
    required this.cheminMarkdown,
    required this.nombreTitres,
    required this.nombreSites,
    this.nombreIdentifiantsApi = 0,
  });

  /// Nombre de sites dont les identifiants d'API sont dans le fichier JSON
  /// (rappel de l'avertissement s'il y en a).
  final int nombreIdentifiantsApi;

  /// État de l'export (envoi en cours, erreurs).
  final EtatExport etat;

  /// Envoi vers la fenêtre système (faux envoi dans les tests).
  final EnvoiFichierExport envoi;

  /// Fichier JSON écrit par l'export.
  final String cheminJson;

  /// Fichier Markdown écrit par l'export.
  final String cheminMarkdown;

  /// Nombre de titres exportés.
  final int nombreTitres;

  /// Nombre de sites exportés.
  final int nombreSites;

  @override
  State<DialogueEnvoiExport> createState() => _EtatDialogueEnvoiExport();
}

/// Résultat affiché sous le bouton d'un fichier.
class _Statut {
  const _Statut(this.texte, {this.estErreur = false});

  final String texte;
  final bool estErreur;
}

class _EtatDialogueEnvoiExport extends State<DialogueEnvoiExport> {
  /// Dernier résultat d'envoi de chaque fichier (clé : chemin).
  final Map<String, _Statut> _statuts = <String, _Statut>{};

  Future<void> _envoyer(String chemin) async {
    final resultat = await widget.etat.envoyerCopie(
      () => widget.envoi.envoyer(chemin: chemin),
    );
    if (!mounted) return;
    final erreur = resultat.erreur;
    // Erreur imprévue : son détail est technique (souvent en anglais, parfois
    // avec le chemin privé de l'application) ; il reste noté au journal et
    // seul le message français est affiché.
    final detail = erreur == null || erreur.nature == NatureErreur.inattendue
        ? ''
        : erreur.detail.trim();
    setState(() {
      _statuts[chemin] = erreur != null
          ? _Statut(
              detail.isEmpty
                  ? Textes.envoiImpossible
                  : '${Textes.envoiImpossible}\n$detail',
              estErreur: true,
            )
          : _Statut(
              resultat.donnee == true
                  ? Textes.copieEnregistree
                  : Textes.envoiAnnule,
            );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Reconstruit à chaque changement de l'état : les boutons sont
    // désactivés pendant qu'une fenêtre « Enregistrer sous » est ouverte.
    return ListenableBuilder(
      listenable: widget.etat,
      builder: (context, _) => AlertDialog(
        title: const Text(Textes.exportPret),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: largeurMaxFormulaire),
          // Défilable : sur un petit téléphone en paysage, les deux blocs
          // ne tiennent pas toujours dans la hauteur.
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  Textes.resumeExport(widget.nombreTitres, widget.nombreSites),
                ),
                // Rappel avant les boutons d'envoi : le fichier JSON
                // contient des secrets en clair.
                if (widget.nombreIdentifiantsApi > 0) ...<Widget>[
                  const SizedBox(height: espacementPetit),
                  Text(
                    Textes.rappelIdentifiantsApiExport(
                      widget.nombreIdentifiantsApi,
                    ),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: espacementPetit),
                const Text(Textes.explicationEnvoiExport),
                const SizedBox(height: espacementMoyen),
                _blocFichier(context, Textes.fichierJson, widget.cheminJson),
                const SizedBox(height: espacementMoyen),
                _blocFichier(
                  context,
                  Textes.fichierMarkdown,
                  widget.cheminMarkdown,
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(Textes.fermer),
          ),
        ],
      ),
    );
  }

  /// Un fichier : son libellé, son nom (le chemin privé n'apprendrait rien
  /// au client), le bouton d'envoi et le dernier résultat.
  Widget _blocFichier(BuildContext context, String libelle, String chemin) {
    final theme = Theme.of(context);
    final statut = _statuts[chemin];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(libelle, style: theme.textTheme.titleSmall),
        SelectableText(chemins.basename(chemin)),
        const SizedBox(height: espacementPetit),
        // Bouton aligné à gauche, à sa taille naturelle : étiré sur toute la
        // largeur, il se confondrait avec le bouton « Fermer ».
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: widget.etat.estEnEnvoi ? null : () => _envoyer(chemin),
            icon: const Icon(Icons.save_as_outlined),
            label: const Text(Textes.enregistrerSous),
          ),
        ),
        if (statut != null) ...<Widget>[
          const SizedBox(height: espacementPetit),
          Text(
            statut.texte,
            style: statut.estErreur
                ? theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  )
                : theme.textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }
}

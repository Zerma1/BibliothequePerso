/// Écran « Notes de mise à jour » (ouvert depuis « À propos ») : nouveautés
/// et corrections de chaque version, la plus récente en haut.
library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/etat_notes_de_version.dart';
import '../widgets/chargeur_notes_de_version.dart';
import '../widgets/constantes_interface.dart';
import '../widgets/textes.dart';
import '../widgets/vues_etat.dart';

/// Notes de mise à jour de l'application, lues dans l'asset
/// `assets/notes_de_version.md`.
///
/// Le fichier est lu par le [ChargeurNotesDeVersion] fourni par un
/// `Provider` (tests), sinon par [ChargeurNotesDeVersion.application].
class EcranNotesDeVersion extends StatelessWidget {
  /// Crée l'écran.
  const EcranNotesDeVersion({super.key});

  @override
  Widget build(BuildContext context) {
    final chargeur =
        context.read<ChargeurNotesDeVersion?>() ??
        ChargeurNotesDeVersion.application;
    // État propre à l'écran : les notes ne servent qu'ici, et sont relues à
    // chaque ouverture (lecture locale, instantanée).
    return ChangeNotifierProvider<EtatNotesDeVersion>(
      create: (_) => EtatNotesDeVersion(chargeur.charger)..charger(),
      child: Scaffold(
        appBar: AppBar(title: const Text(Textes.notesDeMiseAJour)),
        body: const _ContenuNotes(),
      ),
    );
  }
}

/// Chargement, échec de lecture, fichier vide, ou liste des versions.
class _ContenuNotes extends StatelessWidget {
  const _ContenuNotes();

  @override
  Widget build(BuildContext context) {
    final etat = context.watch<EtatNotesDeVersion>();
    if (etat.aEchoue) {
      return VueErreur(
        message: Textes.notesIndisponibles,
        surReessayer: etat.charger,
      );
    }
    final notes = etat.notes;
    if (notes == null) return const VueChargement();
    if (notes.isEmpty) {
      return const VueVide(
        message: Textes.aucuneNoteDeMiseAJour,
        icone: Icons.article_outlined,
      );
    }
    // Colonne centrée de largeur plafonnée, comme le lecteur de texte : des
    // lignes trop longues se lisent mal sur un grand écran ; sur un
    // téléphone, le texte prend toute la largeur.
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: largeurMaxLecture),
        child: ListView.separated(
          padding: const EdgeInsets.all(espacementMoyen),
          itemCount: notes.length,
          separatorBuilder: (_, _) => const Divider(height: espacementGrand),
          itemBuilder: (_, indice) => _NotesUneVersion(note: notes[indice]),
        ),
      ),
    );
  }
}

/// Titre d'une version (avec « Installée » pour la version en cours), puis
/// ses lignes.
class _NotesUneVersion extends StatelessWidget {
  const _NotesUneVersion({required this.note});

  final NoteDeVersion note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estInstallee = note.version == versionApplication;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Titre et pastille sur une ligne, la pastille passe dessous si la
        // largeur manque.
        Wrap(
          spacing: espacementPetit,
          runSpacing: espacementPetit,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              Textes.titreNoteDeVersion(note.version, note.date),
              style: theme.textTheme.titleMedium,
            ),
            if (estInstallee)
              const Chip(
                label: Text(Textes.versionInstallee),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: espacementPetit),
        for (final ligne in note.lignes)
          Padding(
            padding: const EdgeInsets.only(bottom: espacementPetit),
            child: _LigneNote(ligne: ligne),
          ),
      ],
    );
  }
}

/// Une ligne : puce et texte (gras compris), ou paragraphe simple.
class _LigneNote extends StatelessWidget {
  const _LigneNote({required this.ligne});

  final LigneNote ligne;

  @override
  Widget build(BuildContext context) {
    // Texte sélectionnable : le client peut copier une ligne dans un ticket.
    final texte = SelectableText.rich(
      TextSpan(
        children: <InlineSpan>[
          for (final segment in ligne.segments)
            TextSpan(
              text: segment.texte,
              style: segment.estGras
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
        ],
      ),
    );
    if (!ligne.estPuce) return texte;
    // Puce dans sa propre colonne : les lignes suivantes d'un long élément
    // restent alignées sur le texte, pas sous la puce.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text('•  '),
        Expanded(child: texte),
      ],
    );
  }
}

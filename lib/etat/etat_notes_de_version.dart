/// Notes de mise à jour (« À propos » des paramètres) : lecture du fichier
/// `assets/notes_de_version.md` et petit analyseur Markdown maison.
library;

import 'description_erreur.dart';
import 'journal_interface.dart';

/// Lit le texte brut des notes de mise à jour. L'application lit l'asset
/// (`rootBundle`, côté widgets) ; un test fournit un texte en mémoire.
typedef ChargerTexteNotes = Future<String> Function();

/// Morceau de texte d'une ligne, en gras ou non.
class SegmentNote {
  /// Crée un segment.
  const SegmentNote(this.texte, {this.estGras = false});

  /// Texte affiché.
  final String texte;

  /// `true` pour un passage entre `**`.
  final bool estGras;

  @override
  bool operator ==(Object other) =>
      other is SegmentNote && other.texte == texte && other.estGras == estGras;

  @override
  int get hashCode => Object.hash(texte, estGras);

  @override
  String toString() => estGras ? '**$texte**' : texte;
}

/// Une ligne d'une version : élément de liste (`- `) ou simple paragraphe.
class LigneNote {
  /// Crée une ligne.
  const LigneNote(this.segments, {this.estPuce = true});

  /// Texte de la ligne, découpé selon le gras.
  final List<SegmentNote> segments;

  /// `true` pour un élément de liste.
  final bool estPuce;

  /// Texte sans mise en forme (recherche, accessibilité, tests).
  String get texteBrut => segments.map((s) => s.texte).join();
}

/// Notes d'une version : section `## X.Y.Z (AAAA-MM-JJ)` du fichier.
class NoteDeVersion {
  /// Crée les notes de [version].
  const NoteDeVersion({
    required this.version,
    this.date,
    this.lignes = const <LigneNote>[],
  });

  /// Numéro de version (ou titre de la section s'il n'en contient pas).
  final String version;

  /// Date de publication, si le titre la donne au format AAAA-MM-JJ.
  final DateTime? date;

  /// Lignes de la section, dans l'ordre du fichier.
  final List<LigneNote> lignes;
}

final RegExp _titreVersion = RegExp(r'^(\S+)\s*\((\d{4}-\d{2}-\d{2})\)\s*$');
final RegExp _gras = RegExp(r'\*\*(.+?)\*\*');
final RegExp _puce = RegExp(r'^[-*]\s+');
final RegExp _nombres = RegExp(r'\d+');

/// Analyse le Markdown des notes de mise à jour. Seuls les titres `## `,
/// les listes `- ` et le gras `**…**` sont reconnus ; tout le reste est
/// affiché tel quel. Les lignes placées avant le premier titre `## ` (titre
/// `# ` du fichier par exemple) sont ignorées. Une ligne en retrait qui suit
/// un élément de liste le prolonge.
///
/// Les versions sont rangées de la plus récente à la plus ancienne (numéro
/// de version) ; deux sections sans numéro comparable gardent l'ordre du
/// fichier. Un texte vide donne une liste vide.
List<NoteDeVersion> analyserNotesDeVersion(String texte) {
  final sections = <_SectionEnCours>[];
  for (final ligneBrute in texte.split(RegExp(r'\r?\n'))) {
    final ligne = ligneBrute.trimRight();
    if (ligne.startsWith('## ')) {
      sections.add(_SectionEnCours(ligne.substring(3).trim()));
      continue;
    }
    if (sections.isEmpty || ligne.trim().isEmpty) continue;
    final section = sections.last;
    final sansRetrait = ligne.trimLeft();
    final estEnRetrait = sansRetrait.length != ligne.length;
    final debutPuce = _puce.firstMatch(sansRetrait);
    if (debutPuce != null && !estEnRetrait) {
      section.lignes.add(_LigneEnCours(sansRetrait.substring(debutPuce.end)));
    } else if (estEnRetrait &&
        section.lignes.isNotEmpty &&
        section.lignes.last.estPuce) {
      // Suite d'un élément de liste écrit sur plusieurs lignes.
      section.lignes.last.texte.write(' $sansRetrait');
    } else if (debutPuce != null) {
      // Sous-élément en retrait sans élément parent : traité comme un
      // élément de premier niveau (pas de listes imbriquées).
      section.lignes.add(_LigneEnCours(sansRetrait.substring(debutPuce.end)));
    } else {
      section.lignes.add(_LigneEnCours(sansRetrait, estPuce: false));
    }
  }

  final notes = <NoteDeVersion>[
    for (final section in sections) section.versNote(),
  ];
  final indices = List<int>.generate(notes.length, (i) => i);
  indices.sort((a, b) {
    final comparaison = _comparerVersions(notes[b].version, notes[a].version);
    // Tri stable : à égalité, l'ordre du fichier.
    return comparaison != 0 ? comparaison : a.compareTo(b);
  });
  return <NoteDeVersion>[for (final i in indices) notes[i]];
}

/// Découpe [texte] selon le gras `**…**`. Un `**` sans fermeture reste
/// affiché tel quel.
List<SegmentNote> analyserGras(String texte) {
  final segments = <SegmentNote>[];
  var position = 0;
  for (final passage in _gras.allMatches(texte)) {
    if (passage.start > position) {
      segments.add(SegmentNote(texte.substring(position, passage.start)));
    }
    segments.add(SegmentNote(passage.group(1)!, estGras: true));
    position = passage.end;
  }
  if (position < texte.length) {
    segments.add(SegmentNote(texte.substring(position)));
  }
  return segments;
}

/// Compare deux numéros de version nombre par nombre (« 0.10.0 » après
/// « 0.9.2 »). Une section sans aucun nombre (« Prochaine version ») est
/// plus grande que toute version numérotée, donc affichée en tête ; deux
/// sections sans nombre sont égales. Ordre total, donc tri cohérent.
int _comparerVersions(String a, String b) {
  final nombresA = _nombres.allMatches(a).map((m) => int.parse(m[0]!));
  final nombresB = _nombres.allMatches(b).map((m) => int.parse(m[0]!));
  if (nombresA.isEmpty || nombresB.isEmpty) {
    if (nombresA.isEmpty && nombresB.isEmpty) return 0;
    return nombresA.isEmpty ? 1 : -1;
  }
  final listeA = nombresA.toList();
  final listeB = nombresB.toList();
  for (var i = 0; i < listeA.length && i < listeB.length; i++) {
    final ecart = listeA[i].compareTo(listeB[i]);
    if (ecart != 0) return ecart;
  }
  return listeA.length.compareTo(listeB.length);
}

class _SectionEnCours {
  _SectionEnCours(this.titre);

  final String titre;
  final List<_LigneEnCours> lignes = <_LigneEnCours>[];

  NoteDeVersion versNote() {
    final morceaux = _titreVersion.firstMatch(titre);
    return NoteDeVersion(
      version: morceaux?.group(1) ?? titre,
      date: morceaux == null ? null : DateTime.tryParse(morceaux.group(2)!),
      lignes: <LigneNote>[
        for (final ligne in lignes)
          LigneNote(
            analyserGras(ligne.texte.toString()),
            estPuce: ligne.estPuce,
          ),
      ],
    );
  }
}

class _LigneEnCours {
  _LigneEnCours(String debut, {this.estPuce = true})
    : texte = StringBuffer(debut);

  final StringBuffer texte;
  final bool estPuce;
}

/// État de l'écran « Notes de mise à jour » : chargement, échec de lecture
/// ou notes analysées.
class EtatNotesDeVersion extends EtatNotifiant {
  /// Crée l'état qui lit le texte avec [_chargerTexte].
  EtatNotesDeVersion(this._chargerTexte);

  final ChargerTexteNotes _chargerTexte;

  bool _estEnChargement = false;
  bool _aEchoue = false;
  List<NoteDeVersion>? _notes;

  /// `true` pendant la lecture du fichier.
  bool get estEnChargement => _estEnChargement;

  /// `true` si le fichier n'a pas pu être lu (message et « Réessayer »).
  bool get aEchoue => _aEchoue;

  /// Notes lues, la plus récente d'abord, ou `null` avant la lecture.
  List<NoteDeVersion>? get notes => _notes;

  /// Lit et analyse les notes. Une erreur de lecture ne remonte pas : elle
  /// est journalisée et [aEchoue] passe à `true`.
  Future<void> charger() async {
    if (_estEnChargement) return;
    _estEnChargement = true;
    _aEchoue = false;
    notifier();
    try {
      final texte = await _chargerTexte();
      _notes = analyserNotesDeVersion(texte);
    } catch (exception) {
      noterProblemeInterface(
        'Notes de mise à jour illisibles',
        erreur: exception,
      );
      _aEchoue = true;
    } finally {
      _estEnChargement = false;
      notifier();
    }
  }
}

/// Bloc « Limiter la taille du dossier des chapitres » de la section
/// Téléchargements des Paramètres (ticket #22) : interrupteur, saisie en Mo
/// ou Go, place occupée avec une jauge.
library;

import 'package:material_ui/material_ui.dart';

import '../etat/etat_parametres.dart';
import 'constantes_interface.dart';
import 'messages.dart';
import 'textes.dart';

/// Réglage de la taille maximale du dossier des chapitres et place
/// occupée. La mesure de la place est lancée à l'affichage du bloc (après
/// la première image), jamais pendant une construction.
class BlocLimiteTaille extends StatefulWidget {
  /// Crée le bloc pour [etat].
  const BlocLimiteTaille({super.key, required this.etat});

  /// Réglages du client.
  final EtatParametres etat;

  @override
  State<BlocLimiteTaille> createState() => _EtatBlocLimiteTaille();
}

class _EtatBlocLimiteTaille extends State<BlocLimiteTaille> {
  final TextEditingController _saisie = TextEditingController();

  /// Unité de la saisie : Go (par défaut, plus parlant) ou Mo.
  bool _enGo = true;

  /// Interrupteur activé mais limite pas encore appliquée : le champ est
  /// montré, rien n'est enregistré avant « Appliquer » (une limite peut
  /// supprimer des chapitres).
  bool _saisieOuverte = false;

  /// Saisie refusée (hors bornes ou pas un nombre).
  bool _saisieInvalide = false;

  @override
  void initState() {
    super.initState();
    _remplirDepuisReglage();
    _saisie.addListener(() {
      if (_saisieInvalide) setState(() => _saisieInvalide = false);
    });
    // Mesure longue (taille de chaque archive) : lancée après la première
    // image, pour ne pas notifier pendant la construction.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.etat.mesurerOccupation();
    });
  }

  @override
  void dispose() {
    _saisie.dispose();
    super.dispose();
  }

  /// Préremplit la saisie avec la limite enregistrée : en Go si elle tombe
  /// juste, sinon en Mo.
  void _remplirDepuisReglage() {
    final mo = widget.etat.tailleMaximaleChapitresMo;
    if (mo == null) return;
    _enGo = mo % LimiteTailleChapitres.moParGo == 0;
    _saisie.text = _enGo ? '${mo ~/ LimiteTailleChapitres.moParGo}' : '$mo';
  }

  Future<void> _basculer(bool active) async {
    if (active) {
      setState(() => _saisieOuverte = true);
      return;
    }
    setState(() => _saisieOuverte = false);
    if (widget.etat.tailleMaximaleChapitresMo == null) return;
    final resultat = await widget.etat.modifierTailleMaximaleChapitres(null);
    if (mounted) {
      afficherResultat(
        context,
        resultat,
        succes: Textes.limiteTailleEnregistree(null),
      );
    }
  }

  Future<void> _appliquer() async {
    final mo = EtatParametres.convertirEnMo(_saisie.text, enGo: _enGo);
    if (mo == null) {
      setState(() => _saisieInvalide = true);
      return;
    }
    final resultat = await widget.etat.modifierTailleMaximaleChapitres(mo);
    if (!mounted) return;
    if (resultat.estReussi) setState(() => _saisieOuverte = false);
    afficherResultat(
      context,
      resultat,
      succes: Textes.limiteTailleEnregistree(resultat.donnee),
    );
  }

  @override
  Widget build(BuildContext context) {
    final etat = widget.etat;
    final theme = Theme.of(context);
    final enregistree = etat.tailleMaximaleChapitresMo;
    final active = enregistree != null || _saisieOuverte;
    final occupe = etat.estEnEnregistrementTaille;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.data_usage),
          title: const Text(Textes.limiterTailleChapitres),
          subtitle: const Text(Textes.explicationLimiteTaille),
          value: active,
          onChanged: occupe ? null : _basculer,
        ),
        if (active) ...<Widget>[
          const SizedBox(height: espacementPetit),
          _saisieTaille(occupe),
        ],
        // En archive complète, la limite enregistrée reste visible mais le
        // client sait qu'elle ne fait rien.
        if (active && etat.archiveComplete) ...<Widget>[
          const SizedBox(height: espacementPetit),
          Text(
            Textes.limiteInactiveArchiveComplete,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.tertiary,
            ),
          ),
        ],
        const SizedBox(height: espacementMoyen),
        _occupation(theme),
      ],
    );
  }

  /// Champ numérique et choix Mo / Go, puis « Appliquer ». Les éléments
  /// passent à la ligne sur un écran étroit.
  Widget _saisieTaille(bool occupe) {
    return Wrap(
      spacing: espacementPetit,
      runSpacing: espacementPetit,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        // Largeur bornée par la colonne des Paramètres (pas de taille fixe) :
        // le champ prend la moitié de la place disponible.
        FractionallySizedBox(
          widthFactor: 0.5,
          child: TextField(
            key: const ValueKey<String>('champ.tailleMaximale'),
            controller: _saisie,
            enabled: !occupe,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: Textes.champTailleMaximale,
              border: const OutlineInputBorder(),
              errorText: _saisieInvalide ? Textes.tailleMaximaleInvalide : null,
              errorMaxLines: 2,
            ),
            onSubmitted: occupe ? null : (_) => _appliquer(),
          ),
        ),
        SegmentedButton<bool>(
          segments: const <ButtonSegment<bool>>[
            ButtonSegment<bool>(value: false, label: Text(Textes.uniteMo)),
            ButtonSegment<bool>(value: true, label: Text(Textes.uniteGo)),
          ],
          selected: <bool>{_enGo},
          showSelectedIcon: false,
          onSelectionChanged: occupe
              ? null
              : (choix) => setState(() => _enGo = choix.first),
        ),
        FilledButton(
          onPressed: occupe ? null : _appliquer,
          child: const Text(Textes.appliquerLimite),
        ),
      ],
    );
  }

  /// Place occupée : jauge et « 3,2 Go sur 5 Go », indicateur pendant la
  /// mesure, erreur avec « Réessayer ».
  Widget _occupation(ThemeData theme) {
    final etat = widget.etat;
    final occupation = etat.occupation;
    final erreur = etat.erreurOccupation;
    if (occupation == null) {
      if (erreur != null && !etat.estEnMesureOccupation) {
        return Row(
          children: <Widget>[
            Expanded(
              child: Text(
                Textes.messageErreur(erreur),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
            TextButton(
              onPressed: etat.mesurerOccupation,
              child: const Text(Textes.reessayer),
            ),
          ],
        );
      }
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(Textes.calculOccupation),
          SizedBox(height: espacementPetit),
          LinearProgressIndicator(),
        ],
      );
    }
    final occupe = LimiteTailleChapitres.formaterTaille(
      occupation.octetsOccupes,
    );
    final maximum = occupation.octetsMaximum;
    final proportion = occupation.proportion;
    final depassee = proportion != null && proportion > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                maximum == null
                    ? Textes.occupationSansLimite(
                        occupe,
                        occupation.nombreArchives,
                      )
                    : Textes.occupationSurLimite(
                        occupe,
                        LimiteTailleChapitres.formaterTaille(maximum),
                      ),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            // Mesure relancée à la demande (après un nettoyage manuel…).
            TextButton(
              onPressed: etat.estEnMesureOccupation
                  ? null
                  : etat.mesurerOccupation,
              child: const Text(Textes.recalculer),
            ),
          ],
        ),
        if (proportion != null) ...<Widget>[
          const SizedBox(height: espacementPetit),
          // Jauge rouge au-delà de la limite (bornée à pleine).
          LinearProgressIndicator(
            value: proportion.clamp(0, 1).toDouble(),
            color: depassee ? theme.colorScheme.error : null,
          ),
        ],
        if (etat.estEnMesureOccupation) ...<Widget>[
          const SizedBox(height: espacementPetit),
          const LinearProgressIndicator(),
        ],
        if (depassee && occupation.estLimiteAppliquee) ...<Widget>[
          const SizedBox(height: espacementPetit),
          Text(
            Textes.limiteDepassee,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}

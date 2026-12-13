/// Type du réseau utilisé en ce moment (version 0.7.0, ticket #15
/// « Télécharger seulement en Wi-Fi » ; Windows et Linux en 0.8.0), pour que
/// la file de téléchargement attende un réseau non facturé quand le client
/// l'a demandé.
///
/// - Android et Windows : canal natif `bibliotheque_perso/reseau`
///   ([CanalReseauNatif]). Contrat (code Kotlin de `android/` et C++ de
///   `windows/`, écrits par integrateur-plateformes) : `lireTypeReseau` →
///   `String` : `'non_facture'` (Wi-Fi ou Ethernet non facturé à l'usage),
///   `'facture'` (données mobiles, point d'accès facturé) ou `'aucun'` (pas
///   de réseau).
/// - Linux : NetworkManager lu par la commande `nmcli` ([CanalReseauLinux]),
///   sans aucun accès au réseau.
///
/// Aucun nouveau paquet (choix du client) : un `MethodChannel` et une
/// commande du système suffisent.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Process, ProcessException, ProcessResult;

import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;

import '../modeles/journal.dart';
import 'constantes_services.dart';

/// Type du réseau actif, vu par l'application.
enum TypeReseau {
  /// Wi-Fi ou Ethernet non facturé à l'usage : téléchargement permis.
  nonFacture,

  /// Données mobiles ou point d'accès facturé à l'usage.
  facture,

  /// Aucun réseau.
  aucun,

  /// Canal absent (autre plateforme, tâche de fond Android sans le code
  /// natif) ou réponse inattendue.
  inconnu,
}

/// Accès au type de réseau, remplaçable dans les tests.
abstract interface class CanalReseau {
  /// Type du réseau actif. Ne lève jamais : toute erreur donne
  /// [TypeReseau.inconnu].
  Future<TypeReseau> lireTypeReseau();
}

/// Ancien nom de [CanalReseauNatif] (0.7.0, Android seulement), gardé pour
/// les appelants existants.
typedef CanalReseauAndroid = CanalReseauNatif;

/// Implémentation réelle par `MethodChannel` : Android, et Windows depuis la
/// 0.8.0 (le code natif Windows répond sur le même canal, avec les mêmes
/// valeurs).
class CanalReseauNatif implements CanalReseau {
  /// Crée l'accès au canal.
  const CanalReseauNatif();

  /// Nom du canal, identique à celui déclaré côté natif.
  static const String nomCanal = 'bibliotheque_perso/reseau';

  /// Nom de la méthode native.
  static const String methodeLireTypeReseau = 'lireTypeReseau';

  static const MethodChannel _canal = MethodChannel(nomCanal);

  @override
  Future<TypeReseau> lireTypeReseau() async {
    final Object? reponse;
    try {
      reponse = await _canal.invokeMethod<Object?>(methodeLireTypeReseau);
    } on MissingPluginException {
      // Attendu hors de l'application au premier plan (tâche de fond
      // Android, plateforme sans code natif) : pas d'avertissement, la file
      // décide seule.
      return TypeReseau.inconnu;
    } on PlatformException catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Type de réseau illisible (${erreur.code})',
      );
      return TypeReseau.inconnu;
    } on Object catch (erreur) {
      // Jamais d'exception vers la file : un réseau inconnu laisse
      // télécharger (la contrainte Wi-Fi de la tâche de fond reste en place).
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Type de réseau illisible',
        erreur: erreur,
      );
      return TypeReseau.inconnu;
    }
    return typeDepuisTexte(reponse);
  }

  /// Traduit la réponse du côté natif ; toute autre valeur donne
  /// [TypeReseau.inconnu].
  static TypeReseau typeDepuisTexte(Object? reponse) => switch (reponse) {
    'non_facture' => TypeReseau.nonFacture,
    'facture' => TypeReseau.facture,
    'aucun' => TypeReseau.aucun,
    _ => TypeReseau.inconnu,
  };
}

/// Lance une commande du système et renvoie son résultat, ou lève
/// (`ProcessException` si elle est introuvable, `TimeoutException` si elle
/// dépasse [delai]). Remplaçable dans les tests : aucun processus réel.
typedef ExecuteurCommande = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
  Duration delai,
);

/// Type du réseau sous Linux, lu auprès de NetworkManager par `nmcli`.
///
/// Deux commandes locales (aucune requête réseau) :
/// 1. `nmcli -t -f NAME,TYPE,DEVICE,STATE connection show --active` : les
///    connexions actives ; la première activée (hors interface de bouclage)
///    est retenue ;
/// 2. `nmcli -t -f GENERAL.METERED device show <interface>` : son caractère
///    facturé (`yes`, `no`, `yes (guessed)`, `no (guessed)`, `unknown`).
///
/// `yes`/`yes (guessed)` → [TypeReseau.facture] ; `no`/`no (guessed)` →
/// [TypeReseau.nonFacture] ; aucune connexion active → [TypeReseau.aucun] ;
/// `nmcli` absent, NetworkManager arrêté, délai dépassé ([delai], 2 s par
/// défaut pour l'ensemble) ou sortie illisible → [TypeReseau.inconnu]. Ne
/// lève jamais.
// LIMITE : format de sortie de nmcli écrit d'après sa documentation en
// ligne (mode « terse » `-t` : champs séparés par `:`, `:` et `\` des
// valeurs échappés par `\`), sans page de manuel disponible sur le poste de
// développement. L'analyse est donc tolérante (espaces, casse, champs en
// trop) et tout le reste donne « inconnu », qui laisse télécharger.
// LIMITE : « la première connexion activée » n'est pas forcément celle de
// la route par défaut quand plusieurs sont actives (Ethernet et Wi-Fi en
// même temps) ; nmcli liste en général la connexion principale en tête.
class CanalReseauLinux implements CanalReseau {
  /// Crée l'accès à NetworkManager. [executer] lance les commandes (réel par
  /// défaut) ; [delai] borne la lecture entière.
  const CanalReseauLinux({
    this._executer = executerCommandeSysteme,
    this._delai = delaiLectureReseauLinux,
  });

  final ExecuteurCommande _executer;
  final Duration _delai;

  /// Nom de la commande de NetworkManager.
  static const String commande = 'nmcli';

  /// Arguments de la liste des connexions actives.
  static const List<String> argumentsConnexionsActives = <String>[
    '-t',
    '-f',
    'NAME,TYPE,DEVICE,STATE',
    'connection',
    'show',
    '--active',
  ];

  /// Arguments du caractère facturé de l'interface [interface].
  static List<String> argumentsFacturation(String interface) => <String>[
    '-t',
    '-f',
    'GENERAL.METERED',
    'device',
    'show',
    interface,
  ];

  /// Un seul avertissement par session : le réseau est relu avant chaque
  /// chapitre, une ligne à chaque fois noierait le journal.
  static bool _erreurJournalisee = false;

  @override
  Future<TypeReseau> lireTypeReseau() async {
    try {
      // Délai global : la file attend cette réponse avant chaque chapitre.
      return await _lire().timeout(_delai);
    } on Object catch (erreur) {
      // nmcli absent (`ProcessException`), délai dépassé, sortie inattendue :
      // un réseau inconnu laisse télécharger, la file ne reste pas bloquée.
      _journaliserUneFois(erreur);
      return TypeReseau.inconnu;
    }
  }

  Future<TypeReseau> _lire() async {
    final actives = await _lancer(argumentsConnexionsActives);
    if (actives == null) return TypeReseau.inconnu;
    final interface = interfacePrincipale(actives);
    if (interface == null) {
      // Sortie vide (ou bouclage seul) : aucune connexion active. Une sortie
      // illisible donne « inconnu » (voir `interfacePrincipale`).
      return estSansConnexion(actives) ? TypeReseau.aucun : TypeReseau.inconnu;
    }
    final facturation = await _lancer(argumentsFacturation(interface));
    if (facturation == null) return TypeReseau.inconnu;
    return typeDepuisFacturation(facturation);
  }

  /// Sortie standard de `nmcli` avec [arguments], ou `null` si la commande a
  /// échoué (code de sortie non nul : NetworkManager arrêté, interface
  /// disparue entre les deux commandes).
  Future<String?> _lancer(List<String> arguments) async {
    final resultat = await _executer(commande, arguments, _delai);
    if (resultat.exitCode != 0) {
      _journaliserUneFois('nmcli a renvoyé le code ${resultat.exitCode}');
      return null;
    }
    final sortie = resultat.stdout;
    return sortie is String ? sortie : null;
  }

  static void _journaliserUneFois(Object erreur) {
    if (_erreurJournalisee) return;
    _erreurJournalisee = true;
    Journal.actuel.avertissement(
      CategorieJournal.telechargement,
      'Type de réseau Linux illisible (nmcli) : réseau inconnu, '
      'téléchargement permis',
      erreur: erreur is ProcessException ? erreur.message : erreur,
    );
  }

  /// Interface de la première connexion activée de [sortie] (liste des
  /// connexions actives en mode « terse »), hors bouclage ; `null` s'il n'y
  /// en a aucune ou si la sortie est illisible.
  static String? interfacePrincipale(String sortie) {
    for (final ligne in const LineSplitter().convert(sortie)) {
      if (ligne.trim().isEmpty) continue;
      final champs = decouperChampsTerse(ligne);
      // NAME, TYPE, DEVICE, STATE : un nom de connexion peut contenir `:`
      // (échappé), d'où le découpage qui respecte les échappements.
      if (champs.length < 4) continue;
      final type = champs[1].trim().toLowerCase();
      final interface = champs[2].trim();
      final etat = champs[3].trim().toLowerCase();
      if (interface.isEmpty || interface == '--') continue;
      // NetworkManager 1.42 et suivants listent `lo` comme connexion active.
      if (type == 'loopback' || interface == 'lo') continue;
      if (etat != 'activated') continue;
      return interface;
    }
    return null;
  }

  /// `true` si [sortie] ne contient aucune connexion active hors bouclage,
  /// connexion en cours d'activation comprise (sortie vide ou bouclage
  /// seul). Une ligne qui n'a pas la forme attendue rend la sortie
  /// illisible : `false`.
  static bool estSansConnexion(String sortie) {
    for (final ligne in const LineSplitter().convert(sortie)) {
      if (ligne.trim().isEmpty) continue;
      final champs = decouperChampsTerse(ligne);
      if (champs.length < 4) return false;
      final type = champs[1].trim().toLowerCase();
      final interface = champs[2].trim();
      if (type == 'loopback' || interface == 'lo') continue;
      // Connexion présente mais pas encore activée (ou sans interface) :
      // état transitoire, pas une absence de réseau.
      return false;
    }
    return true;
  }

  /// Type de réseau d'après la sortie de `GENERAL.METERED` (`yes`, `no`,
  /// `yes (guessed)`, `no (guessed)`, `unknown`), avec ou sans le nom du
  /// champ devant (`GENERAL.METERED:no (guessed)`).
  static TypeReseau typeDepuisFacturation(String sortie) {
    for (final ligne in const LineSplitter().convert(sortie)) {
      var valeur = ligne.trim();
      if (valeur.isEmpty) continue;
      final deuxPoints = valeur.indexOf(':');
      if (deuxPoints >= 0) {
        final nom = valeur.substring(0, deuxPoints).trim().toUpperCase();
        if (nom != 'GENERAL.METERED') continue;
        valeur = valeur.substring(deuxPoints + 1).trim();
      }
      // « (guessed) » : NetworkManager l'a déduit (point d'accès d'un
      // téléphone, par exemple) ; la déduction vaut une valeur réglée.
      final mot = valeur.toLowerCase().split(RegExp(r'[\s(]')).first;
      return switch (mot) {
        'yes' => TypeReseau.facture,
        'no' => TypeReseau.nonFacture,
        _ => TypeReseau.inconnu,
      };
    }
    return TypeReseau.inconnu;
  }

  /// Découpe une ligne de nmcli en mode « terse » sur les `:` non échappés,
  /// et retire les échappements (`\:` → `:`, `\\` → `\`).
  static List<String> decouperChampsTerse(String ligne) {
    final champs = <String>[];
    final courant = StringBuffer();
    var echappe = false;
    for (final unite in ligne.runes) {
      final caractere = String.fromCharCode(unite);
      if (echappe) {
        courant.write(caractere);
        echappe = false;
      } else if (caractere == r'\') {
        echappe = true;
      } else if (caractere == ':') {
        champs.add(courant.toString());
        courant.clear();
      } else {
        courant.write(caractere);
      }
    }
    champs.add(courant.toString());
    return champs;
  }
}

/// Exécuteur réel de [CanalReseauLinux] : lance la commande avec la langue
/// neutre (`LC_ALL=C`, sinon nmcli traduit « yes (guessed) »), lit sa sortie
/// et la tue si elle dépasse [delai] (puis lève `TimeoutException`).
Future<ProcessResult> executerCommandeSysteme(
  String executable,
  List<String> arguments,
  Duration delai,
) async {
  final processus = await Process.start(
    executable,
    arguments,
    environment: const <String, String>{'LC_ALL': 'C', 'LANG': 'C'},
  );
  final sortie = lireSortieCommande(processus.stdout);
  final erreurs = lireSortieCommande(processus.stderr);
  try {
    final code = await processus.exitCode.timeout(delai);
    // Les deux lectures sont attendues ensemble : si l'une échoue, l'autre
    // n'est pas laissée sans écouteur (erreur asynchrone orpheline).
    final textes = await Future.wait<String>(<Future<String>>[
      sortie,
      erreurs,
    ], eagerError: false);
    return ProcessResult(processus.pid, code, textes[0], textes[1]);
  } on TimeoutException {
    // Une commande bloquée (D-Bus muet) ne doit pas rester en mémoire.
    processus.kill();
    // Lectures abandonnées : leurs erreurs éventuelles (flux coupé par
    // l'arrêt du processus) sont absorbées au lieu de remonter comme
    // erreurs non attrapées de la zone.
    unawaited(sortie.then((_) {}, onError: (_) {}));
    unawaited(erreurs.then((_) {}, onError: (_) {}));
    rethrow;
  }
}

/// Lit tout le texte d'une sortie de commande. Les octets qui ne sont pas
/// de l'UTF-8 valide sont remplacés par U+FFFD au lieu de faire échouer la
/// lecture : la sortie devient au pire illisible (réseau « inconnu »).
Future<String> lireSortieCommande(Stream<List<int>> flux) =>
    flux.transform(const Utf8Decoder(allowMalformed: true)).join();

/// Outil des tests du plein écran (ticket #18) : observe les changements de
/// mode des barres du système envoyés sur le canal `flutter/platform`.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mode normal rendu : `SystemUiMode.manual` avec les deux barres, que
/// Flutter envoie sous la forme `SystemChrome.setEnabledSystemUIOverlays`.
const String modeNormal = 'normal';

/// Mode lecture : `SystemUiMode.immersiveSticky`.
const String modeLecture = 'lecture';

/// Simule le canal de la plateforme et renvoie la liste (remplie au fil du
/// test) des modes demandés : [modeNormal], [modeLecture], ou
/// `autre:…` pour tout autre appel de mode (edgeToEdge…).
List<String> observerModesSysteme(WidgetTester tester) {
  final modes = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (appel) async {
      switch (appel.method) {
        case 'SystemChrome.setEnabledSystemUIOverlays':
          final barres = '${appel.arguments}';
          modes.add(
            barres.contains('top') && barres.contains('bottom')
                ? modeNormal
                : 'autre:$barres',
          );
        case 'SystemChrome.setEnabledSystemUIMode':
          final mode = '${appel.arguments}';
          modes.add(
            mode.contains(SystemUiMode.immersiveSticky.name)
                ? modeLecture
                : 'autre:$mode',
          );
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return modes;
}

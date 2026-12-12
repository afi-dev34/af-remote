import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:get/get.dart';

import '../common.dart' show SessionID;
import '../consts.dart';
import '../models/platform_model.dart';

// ---------------------------------------------------------------------------------------------------------------
// Écrans du poste : « Séparer » (un écran par fenêtre) et « Réunir » (retour à une seule fenêtre)
//
// Les fenêtres séparées partagent la connexion de la fenêtre principale (même session, aucune nouvelle demande
// d'accord). Chaque fenêtre Flutter a son propre état : l'état « séparé » est donc tenu par fenêtre et par poste.

/// Message envoyé à la fenêtre principale, qui le relaie à toutes les fenêtres de prise en main.
const String kAfEventReunirEcrans = 'af_reunir_ecrans';

/// État « écrans séparés » d'un poste, dans la fenêtre courante.
RxBool afEcransSepares(String id) {
  final tag = 'af-separe-$id';
  if (Get.isRegistered<RxBool>(tag: tag)) return Get.find<RxBool>(tag: tag);
  return Get.put<RxBool>(false.obs, tag: tag, permanent: true);
}

/// Premier affichage de la barre dans une fenêtre. Fenêtre principale : la séance repart toujours sur une seule
/// fenêtre. Fenêtre d'un écran séparé : elle naît forcément en mode séparé.
void afEcransInit(String id, SessionID sessionId, {required bool fenetreSeparee}) {
  if (Get.isRegistered<RxBool>(tag: 'af-separe-$id')) return;
  final separe = afEcransSepares(id);
  if (fenetreSeparee) {
    separe.value = true;
  } else {
    bind.sessionSetDisplaysAsIndividualWindows(sessionId: sessionId, value: 'N');
    separe.value = false;
  }
}

/// Demande la fermeture de toutes les fenêtres d'écran séparé de ce poste (la fenêtre principale reste).
Future<void> afReunirEcrans(String id, SessionID sessionId) async {
  await bind.sessionSetDisplaysAsIndividualWindows(sessionId: sessionId, value: 'N');
  afEcransSepares(id).value = false;
  await DesktopMultiWindow.invokeMethod(kMainWindowId, kAfEventReunirEcrans, jsonEncode({'id': id}));
}

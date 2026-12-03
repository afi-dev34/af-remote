import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Port : où sont gardées les vignettes des postes (dernier écran vu pendant une prise en main).
/// Elles restent sur l'ordinateur du technicien, jamais envoyées à la centrale.
abstract class StockVignettes {
  Future<void> enregistrer(String posteId, Uint8List png);
  /// Octets de la vignette, ou null s'il n'y en a pas (lecture synchrone : appelée pendant l'affichage).
  Uint8List? lire(String posteId);
}

/// Implémentation : un fichier PNG par poste dans le dossier de support de l'application.
class VignettesFichiers implements StockVignettes {
  static Directory? _dossier;
  static final VignettesFichiers instance = VignettesFichiers._();
  VignettesFichiers._();

  /// À appeler une fois au démarrage de l'écran (le chemin se résout de façon asynchrone).
  static Future<void> preparer() async {
    if (_dossier != null) return;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}vignettes');
    if (!d.existsSync()) d.createSync(recursive: true);
    _dossier = d;
  }

  File? _fichier(String id) {
    final d = _dossier;
    if (d == null) return null;
    final propre = id.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '');
    return File('${d.path}${Platform.pathSeparator}$propre.png');
  }

  @override
  Future<void> enregistrer(String posteId, Uint8List png) async {
    await preparer();
    await _fichier(posteId)?.writeAsBytes(png, flush: true);
  }

  @override
  Uint8List? lire(String posteId) {
    final f = _fichier(posteId);
    if (f == null || !f.existsSync()) return null;
    try {
      return f.readAsBytesSync();
    } catch (_) {
      return null;
    }
  }
}

/// Réduit une image de session à 480 px de large (PNG) pour en faire une vignette.
Future<Uint8List?> afReduireVignette(ui.Image image, {int largeur = 480}) async {
  if (image.width <= 0 || image.height <= 0) return null;
  final hauteur = (image.height * largeur / image.width).round();
  final enregistreur = ui.PictureRecorder();
  Canvas(enregistreur).drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Rect.fromLTWH(0, 0, largeur.toDouble(), hauteur.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final petite = await enregistreur.endRecording().toImage(largeur, hauteur);
  final octets = await petite.toByteData(format: ui.ImageByteFormat.png);
  petite.dispose();
  return octets?.buffer.asUint8List();
}

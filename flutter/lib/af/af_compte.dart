import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show getHttpHeaders, buildAvatarWidget, gFFI;
import 'package:flutter_hbb/common/widgets/login.dart' show loginDialog, logOutConfirmDialog;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import '../utils/http_service.dart' as http;
import 'af_style.dart';

// ---------------------------------------------------------------------------------------------------------------
// Port et implémentation

/// Port : le profil du technicien connecté, tenu par la centrale.
abstract class ProfilTechnicien {
  /// Photo au format `data:image/png;base64,…`, ou null pour revenir aux initiales.
  /// Lève une exception avec un message lisible si la centrale refuse.
  Future<void> changerPhoto(String? photo);
}

/// Implémentation : centrale AF-Remote, `PUT /api/v1/moi/avatar` avec le jeton de session de l'application.
class ProfilCentrale implements ProfilTechnicien {
  @override
  Future<void> changerPhoto(String? photo) async {
    final serveur = await bind.mainGetApiServer();
    final reponse = await http.put(Uri.parse('$serveur/api/v1/moi/avatar'),
        headers: {...getHttpHeaders(), 'Content-Type': 'application/json'},
        body: jsonEncode({'avatar': photo}));
    if (reponse.statusCode >= 200 && reponse.statusCode < 300) return;
    var message = 'La centrale a refusé la photo (${reponse.statusCode}).';
    try {
      final corps = jsonDecode(utf8.decode(reponse.bodyBytes));
      if (corps is Map && corps['erreur'] is String) message = corps['erreur'];
    } catch (_) {}
    throw Exception(message);
  }
}

/// Recadre l'image au carré (centre) et la réduit à 256 px : la centrale accepte 200 Ko au maximum.
Future<String> preparerPhoto(Uint8List octets) async {
  final codec = await ui.instantiateImageCodec(octets);
  final source = (await codec.getNextFrame()).image;
  final cote = source.width < source.height ? source.width : source.height;
  for (final taille in [256, 192, 128]) {
    final enregistreur = ui.PictureRecorder();
    final toile = Canvas(enregistreur);
    toile.drawImageRect(
      source,
      Rect.fromLTWH((source.width - cote) / 2, (source.height - cote) / 2, cote.toDouble(), cote.toDouble()),
      Rect.fromLTWH(0, 0, taille.toDouble(), taille.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final image = await enregistreur.endRecording().toImage(taille, taille);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png != null && png.lengthInBytes <= 190 * 1024) {
      return 'data:image/png;base64,${base64Encode(png.buffer.asUint8List())}';
    }
  }
  throw Exception('Image trop lourde, même réduite.');
}

// ---------------------------------------------------------------------------------------------------------------
// Avatar

/// Avatar AF-Remote : la photo si elle existe, sinon les initiales sur un dégradé ardoise.
class AfAvatar extends StatelessWidget {
  final String nom;
  final double taille;
  final bool anneau;
  final String photo;
  const AfAvatar({super.key, required this.nom, required this.taille, this.anneau = false, this.photo = ''});

  @override
  Widget build(BuildContext context) {
    final initiales = afInitiales(nom);
    final image = photo.isEmpty ? null : buildAvatarWidget(avatar: photo, size: taille);
    return Container(
      width: taille,
      height: taille,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF334155), Color(0xFF64748B)],
        ),
        boxShadow: anneau
            ? const [
                BoxShadow(color: AfCouleurs.rail, spreadRadius: 2),
                BoxShadow(color: AfCouleurs.signal, spreadRadius: 4),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: image ??
          (initiales.isEmpty
              ? Icon(Icons.person_rounded, size: taille * 0.5, color: Colors.white70)
              : Text(initiales,
                  style: afTexte(taille * 0.33, poids: FontWeight.w600, couleur: Colors.white, titre: true))),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Page « Compte » des réglages

class AfCarteCompte extends StatefulWidget {
  final ProfilTechnicien profil;
  AfCarteCompte({super.key, ProfilTechnicien? profil}) : profil = profil ?? ProfilCentrale();

  @override
  State<AfCarteCompte> createState() => _AfCarteCompteState();
}

class _AfCarteCompteState extends State<AfCarteCompte> {
  bool _envoi = false;
  String? _erreur;

  Future<void> _choisirPhoto() async {
    final res = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['png', 'jpg', 'jpeg', 'heic'], withData: true);
    final fichier = res?.files.single;
    if (fichier == null) return;
    final octets = fichier.bytes ?? (fichier.path != null ? await File(fichier.path!).readAsBytes() : null);
    if (octets == null) return;
    await _envoyer(() async => preparerPhoto(octets));
  }

  Future<void> _envoyer(Future<String?> Function() photo) async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final p = await photo();
      await widget.profil.changerPhoto(p);
      gFFI.userModel.avatar.value = p ?? '';
    } catch (e) {
      _erreur = e.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _envoi = false);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final u = gFFI.userModel;
      final connecte = u.isLogin;
      final nom = u.displayNameOrUserName;
      return Container(
        width: 680,
        margin: const EdgeInsets.fromLTRB(40, 8, 24, 8),
        padding: const EdgeInsets.all(24),
        decoration: afCarte(rayon: 14),
        child: connecte ? _connecte(nom, u.userName.value, u.avatar.value, u.isAdmin.value) : _deconnecte(),
      );
    });
  }

  Widget _connecte(String nom, String email, String photo, bool admin) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          AfAvatar(nom: nom, taille: 76, photo: photo, anneau: true),
          if (_envoi)
            const Positioned.fill(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(strokeWidth: 2.4, color: AfCouleurs.signal),
              ),
            ),
        ]),
        const SizedBox(width: 22),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(nom, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: afTexte(22, poids: FontWeight.w600, titre: true, espacement: -0.3)),
            const SizedBox(height: 4),
            SelectableText(email, style: afTexte(13.5, couleur: AfCouleurs.discret)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: AfCouleurs.signalFond, borderRadius: BorderRadius.circular(20)),
              child: Text(admin ? 'Super administrateur' : 'Technicien',
                  style: afTexte(11.5, poids: FontWeight.w600, couleur: AfCouleurs.signalClair)),
            ),
          ]),
        ),
      ]),
      const SizedBox(height: 22),
      const Divider(height: 1, color: AfCouleurs.filet),
      const SizedBox(height: 18),
      Text('Photo de profil', style: afTexte(14, poids: FontWeight.w600)),
      const SizedBox(height: 4),
      Text("Affichée dans la bulle sur l'écran du client pendant une prise en main. PNG ou JPEG, recadrée au carré.",
          style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.4)),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        _bouton(photo.isEmpty ? 'Ajouter une photo' : 'Changer la photo', Icons.photo_camera_outlined,
            _envoi ? null : _choisirPhoto, principal: true),
        if (photo.isNotEmpty)
          _bouton('Retirer la photo', Icons.delete_outline_rounded, _envoi ? null : () => _envoyer(() async => null)),
      ]),
      if (_erreur != null) ...[
        const SizedBox(height: 10),
        Text(_erreur!, style: afTexte(13, couleur: AfCouleurs.ambre)),
      ],
      const SizedBox(height: 22),
      const Divider(height: 1, color: AfCouleurs.filet),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(
          child: Text('Se déconnecter de ce poste', style: afTexte(14, poids: FontWeight.w600)),
        ),
        _bouton('Déconnexion', Icons.logout_rounded, logOutConfirmDialog),
      ]),
    ]);
  }

  Widget _deconnecte() {
    return Row(children: [
      const AfAvatar(nom: '', taille: 64),
      const SizedBox(width: 20),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Non connecté', style: afTexte(20, poids: FontWeight.w600, titre: true)),
          const SizedBox(height: 4),
          Text('Connectez-vous avec votre compte technicien pour retrouver vos postes, vos dossiers et votre journal.',
              style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.4)),
        ]),
      ),
      const SizedBox(width: 16),
      _bouton('Se connecter', Icons.login_rounded, () => loginDialog(), principal: true),
    ]);
  }

  Widget _bouton(String libelle, IconData icone, VoidCallback? action, {bool principal = false}) {
    return ElevatedButton.icon(
      onPressed: action,
      icon: Icon(icone, size: 17),
      label: Text(libelle),
      style: ElevatedButton.styleFrom(
        elevation: 0,
        backgroundColor: principal ? AfCouleurs.signal : AfCouleurs.carteSurvol,
        foregroundColor: principal ? AfCouleurs.surSignal : AfCouleurs.texte,
        disabledBackgroundColor: AfCouleurs.carte,
        disabledForegroundColor: AfCouleurs.horsLigne,
        side: principal ? null : const BorderSide(color: AfCouleurs.bordFort),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        textStyle: afTexte(13, poids: FontWeight.w600),
      ),
    );
  }
}

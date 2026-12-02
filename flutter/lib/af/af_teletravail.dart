import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../utils/http_service.dart' as http;
import 'af_style.dart';

/// Télétravail (maquette N) : le collaborateur d'un poste de parc se connecte depuis chez lui avec son mot de passe
/// personnel ou un code reçu par e-mail. AF-Remote demande à AF-Nexus si le code saisi est celui d'un poste ouvert au
/// télétravail ; si oui, il demande le mot de passe ou le code AVANT de contacter le poste (aucune demande d'accord
/// n'apparaît alors au bureau). Le poste vérifie lui-même le secret (empreintes posées par l'agent AF-Nexus).
const _nexus = 'https://nexus.af-informatique.com';

class AfInfosTeletravail {
  final String poste;
  final String cabinet;
  final String collaborateur;
  /// « mot_de_passe », « code » ou null (pas encore mis en place).
  final String? mode;
  const AfInfosTeletravail({required this.poste, required this.cabinet, required this.collaborateur, this.mode});
}

Future<Map<String, dynamic>> _appel(String chemin, Map<String, dynamic> corps) async {
  final r = await http
      .post(Uri.parse('$_nexus/api/teletravail/$chemin'),
          headers: {'Content-Type': 'application/json'}, body: jsonEncode(corps))
      .timeout(const Duration(seconds: 8));
  Map<String, dynamic> j = {};
  try {
    final d = jsonDecode(utf8.decode(r.bodyBytes));
    if (d is Map<String, dynamic>) j = d;
  } catch (_) {}
  if (r.statusCode != 200) {
    throw Exception(j['erreur'] is String ? j['erreur'] as String : 'AF-Nexus ne répond pas (${r.statusCode}).');
  }
  return j;
}

String _texte(dynamic v) => v is String ? v : '';

/// null : poste inconnu, pas en télétravail, ou AF-Nexus injoignable (on se connecte alors comme d'habitude).
Future<AfInfosTeletravail?> afInfosTeletravail(String code) async {
  try {
    final j = await _appel('poste', {'code': code});
    if (j['teletravail'] != true) return null;
    return AfInfosTeletravail(
      poste: _texte(j['poste']),
      cabinet: _texte(j['cabinet']),
      collaborateur: _texte(j['collaborateur']),
      mode: j['mode'] is String ? j['mode'] as String : null,
    );
  } catch (_) {
    return null;
  }
}

/// Résultat de la fenêtre : mot de passe ou code à utiliser, demande d'accord classique, ou abandon (null).
sealed class AfChoixTeletravail {}

class AfEntreeAvecSecret extends AfChoixTeletravail {
  final String secret;
  AfEntreeAvecSecret(this.secret);
}

class AfDemanderAccord extends AfChoixTeletravail {}

Future<AfChoixTeletravail?> afFenetreTeletravail(BuildContext context, String code, AfInfosTeletravail infos) {
  return showDialog<AfChoixTeletravail>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => Dialog(
      backgroundColor: AfCouleurs.carte,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AfCouleurs.bordFort)),
      child: SizedBox(width: 420, child: _FenetreTeletravail(code: code, infos: infos)),
    ),
  );
}

class _FenetreTeletravail extends StatefulWidget {
  final String code;
  final AfInfosTeletravail infos;
  const _FenetreTeletravail({required this.code, required this.infos});

  @override
  State<_FenetreTeletravail> createState() => _FenetreTeletravailState();
}

class _FenetreTeletravailState extends State<_FenetreTeletravail> {
  final _secret = TextEditingController();
  final _focus = FocusNode();
  bool _envoi = false;
  String? _message;
  String? _erreur;
  bool _codeEnvoye = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _secret.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _valider() {
    final s = _secret.text.replaceAll(' ', '').isEmpty ? '' : _secret.text;
    if (s.isEmpty) {
      setState(() => _erreur = 'Tapez votre mot de passe ou le code reçu.');
      return;
    }
    // Code à 8 chiffres tapé avec un espace (« 4829 1735 ») : envoyé sans espace
    final secret = RegExp(r'^\d{4}\s\d{4}$').hasMatch(s.trim()) ? s.replaceAll(' ', '').trim() : s;
    Navigator.of(context).pop(AfEntreeAvecSecret(secret));
  }

  Future<void> _demander(String chemin) async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final j = await _appel(chemin, {'code': widget.code});
      final email = _texte(j['email']);
      setState(() {
        if (chemin == 'code') {
          _codeEnvoye = true;
          _message = 'Code envoyé à $email. Il est valable 10 minutes et ne sert qu\'une fois.';
        } else {
          _message = 'Lien envoyé à $email : il vous permet de changer votre façon de vous connecter.';
        }
      });
      _focus.requestFocus();
    } catch (e) {
      setState(() => _erreur = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.infos;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: AfCouleurs.signalFond, borderRadius: BorderRadius.circular(13)),
            child: Icon(_codeEnvoye ? Icons.mail_outline_rounded : Icons.home_outlined, color: AfCouleurs.signal, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.poste.isEmpty ? 'Votre poste' : i.poste, style: afTexte(19, poids: FontWeight.w700, titre: true)),
              Text(
                  [if (i.cabinet.isNotEmpty) i.cabinet, if (i.collaborateur.isNotEmpty) 'accès personnel de ${i.collaborateur}']
                      .join(' · '),
                  maxLines: 2,
                  style: afTexte(12.5, couleur: AfCouleurs.discret)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Text(
          _message ?? 'Ce poste est géré par AF Informatique. Entrez votre mot de passe personnel, ou demandez un code à usage unique.',
          style: afTexte(13, couleur: _message != null ? AfCouleurs.signalClair : AfCouleurs.discret, interligne: 1.5),
        ),
        const SizedBox(height: 14),
        Text(_codeEnvoye ? 'Code reçu' : 'Mot de passe ou code', style: afTexte(12, poids: FontWeight.w600, couleur: AfCouleurs.texte)),
        const SizedBox(height: 6),
        TextField(
          controller: _secret,
          focusNode: _focus,
          obscureText: !_codeEnvoye,
          autocorrect: false,
          enableSuggestions: false,
          style: afTexte(15, poids: FontWeight.w600),
          onSubmitted: (_) => _valider(),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AfCouleurs.fond,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AfCouleurs.bordFort)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AfCouleurs.signal, width: 1.5)),
          ),
        ),
        if (_erreur != null) ...[
          const SizedBox(height: 8),
          Text(_erreur!, style: afTexte(12.5, couleur: const Color(0xFFFCA5A5))),
        ],
        const SizedBox(height: 14),
        _bouton('Se connecter', _envoi ? null : _valider, plein: true),
        const SizedBox(height: 10),
        Row(children: [
          const Expanded(child: Divider(color: AfCouleurs.bord)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('ou', style: afTexte(11, couleur: AfCouleurs.horsLigne))),
          const Expanded(child: Divider(color: AfCouleurs.bord)),
        ]),
        const SizedBox(height: 10),
        _bouton(_codeEnvoye ? 'Renvoyer un code' : 'Recevoir un code par e-mail', _envoi ? null : () => _demander('code'),
            plein: false, icone: Icons.mail_outline_rounded),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.lock_outline_rounded, size: 13, color: AfCouleurs.discret),
          const SizedBox(width: 8),
          Expanded(
            child: Text('L\'écran de votre poste au bureau reste masqué pendant que vous travaillez dessus.',
                style: afTexte(11.5, couleur: AfCouleurs.discret, interligne: 1.4)),
          ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 4, runSpacing: 0, alignment: WrapAlignment.spaceBetween, children: [
          TextButton(
            onPressed: _envoi ? null : () => _demander('changement'),
            child: Text('Changer ma façon de me connecter', style: afTexte(12, poids: FontWeight.w600, couleur: AfCouleurs.signalClair)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(AfDemanderAccord()),
            child: Text('Demander l\'accord à la personne devant le poste', style: afTexte(12, couleur: AfCouleurs.discret)),
          ),
        ]),
      ]),
    );
  }

  Widget _bouton(String texte, VoidCallback? action, {required bool plein, IconData? icone}) {
    return SizedBox(
      height: 44,
      child: TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
          backgroundColor: plein ? AfCouleurs.signal : Colors.transparent,
          foregroundColor: plein ? AfCouleurs.surSignal : AfCouleurs.texte,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12), side: plein ? BorderSide.none : const BorderSide(color: AfCouleurs.bordFort)),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icone != null) ...[Icon(icone, size: 16), const SizedBox(width: 8)],
          Text(texte, style: afTexte(14, poids: plein ? FontWeight.w700 : FontWeight.w600, couleur: plein ? AfCouleurs.surSignal : AfCouleurs.texte)),
        ]),
      ),
    );
  }
}

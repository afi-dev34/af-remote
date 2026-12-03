import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';

import '../utils/http_service.dart' as http;
import 'af_poste_gere.dart';
import 'af_secours.dart';
import 'af_style.dart';

/// Entraide entre collègues (maquettes M et O) : un poste de parc qui a l'option « Aider ses collègues » (réglages
/// `af-entraide` et `af-entraide-jeton`, posés par l'agent AF-Nexus) liste les postes de son cabinet et peut demander
/// à prendre la main sur l'un d'eux. Le collègue doit accepter ; son poste reconnaît la demande auprès d'AF-Nexus et
/// affiche « Demande d'un collègue ». Les codes AF-Remote ne s'affichent jamais.
const _nexus = 'https://nexus.af-informatique.com';

Future<Map<String, dynamic>> _appel(String chemin, Map<String, dynamic> corps) async {
  final r = await http
      .post(Uri.parse('$_nexus/api/entraide/$chemin'), headers: {'Content-Type': 'application/json'}, body: jsonEncode(corps))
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

String? _texte(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// Collègue qui demande à prendre la main (vu par le poste qui reçoit la demande).
class AfCollegue {
  final String nom;
  final String? fonction;
  final String? poste;
  final String? numero;
  const AfCollegue({required this.nom, this.fonction, this.poste, this.numero});

  /// « Comptabilité · poste Compta 1 »
  String get detail => [fonction, if (poste != null) 'poste $poste'].whereType<String>().join(' · ');
}

/// Admin du parc informatique (compte AF-Nexus à qui le contrôle de poste a été accordé) : nom et avatar qu'il a
/// choisis dans AF-Nexus, donnés par la centrale (jamais ce que son application dit d'elle-même).
class AfAdmin {
  final String nom;
  final String? cabinet;
  /// Adresse de l'avatar (photo ou logo de son entreprise), servie par AF-Nexus.
  final String? avatar;
  const AfAdmin({required this.nom, this.cabinet, this.avatar});
}

/// Qui demande à prendre la main : un collègue du cabinet (entraide), un admin du parc, ou ni l'un ni l'autre
/// (technicien AF Informatique, ou AF-Nexus injoignable : fenêtre habituelle).
Future<(AfCollegue?, AfAdmin?)> afReconnaitreDemandeur(String codePoste, String codeDemandeur) async {
  if (codePoste.isEmpty || codeDemandeur.isEmpty) return (null, null);
  try {
    final j = await _appel('demandeur', {'code': codePoste, 'demandeur': codeDemandeur});
    final nom = _texte(j['nom']);
    if (nom == null) return (null, null);
    if (j['collegue'] == true) {
      return (AfCollegue(nom: nom, fonction: _texte(j['fonction']), poste: _texte(j['poste']), numero: _texte(j['numero'])), null);
    }
    if (j['admin'] == true) {
      final avatar = _texte(j['avatar']);
      return (null, AfAdmin(nom: nom, cabinet: _texte(j['cabinet']), avatar: avatar != null && avatar.startsWith('https://') ? avatar : null));
    }
    return (null, null);
  } catch (_) {
    return (null, null);
  }
}

/// AF-Remote d'un admin du parc, lancé par AF-Nexus (`?nexus=<jeton>`) : annonce son code à la centrale avant de se
/// connecter, pour que le poste affiche son nom et son avatar. Un échec n'empêche jamais la connexion.
Future<void> afAnnoncerAdmin(String jeton) async {
  try {
    if (!RegExp(r'^pma_[A-Za-z0-9_-]{16,72}$').hasMatch(jeton)) return;
    await _appel('admin', {'jeton': jeton, 'demandeur': await bind.mainGetMyId()}).timeout(const Duration(seconds: 4));
  } catch (_) {}
}

/// Journal des accès d'AF-Nexus : le poste signale le début et la fin d'un accès personnel (télétravail) et ce que
/// devient une demande d'entraide (acceptée, refusée ou sans réponse, terminée). Jeton du poste posé par l'agent
/// (`af-journal-jeton`) ; sans lui (poste hors parc), rien n'est envoyé. Un échec n'empêche jamais la session.
Future<void> afSignalerJournal(String signal, {String? demandeur, String? moyen, bool? delai}) async {
  try {
    final jeton = await bind.mainGetOption(key: 'af-journal-jeton');
    if (jeton.isEmpty) return;
    await _appel('journal', {
      'jeton': jeton,
      'signal': signal,
      if (demandeur != null) 'demandeur': demandeur,
      if (moyen != null) 'moyen': moyen,
      if (delai != null) 'delai': delai,
    });
  } catch (_) {}
}

/// Un poste du cabinet dans la vitrine.
class _Poste {
  final String id;
  final String? numero;
  final String poste;
  final String? collaborateur;
  final String? fonction;
  final bool enLigne;
  const _Poste(this.id, this.numero, this.poste, this.collaborateur, this.fonction, this.enLigne);

  static _Poste? depuis(dynamic j) {
    if (j is! Map<String, dynamic>) return null;
    final id = _texte(j['id']);
    final poste = _texte(j['poste']);
    if (id == null || poste == null) return null;
    return _Poste(id, _texte(j['numero']), poste, _texte(j['collaborateur']), _texte(j['fonction']), j['enLigne'] == true);
  }

  /// « 02 · Accueil 1 · Secrétariat »
  String get detail => [numero, poste, fonction].whereType<String>().join(' · ');
}

/// Bloc « Aider un collègue » de la vitrine (maquette M). Liste relue chaque minute.
class AfBlocEntraide extends StatefulWidget {
  const AfBlocEntraide({super.key});

  @override
  State<AfBlocEntraide> createState() => _AfBlocEntraideState();
}

class _AfBlocEntraideState extends State<AfBlocEntraide> {
  List<_Poste>? _postes;
  String _cabinet = '';
  String? _erreur;
  String? _enCours;
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    _relire();
    _minuteur = Timer.periodic(const Duration(seconds: 60), (_) => _relire());
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  Future<void> _relire() async {
    final jeton = AfPosteGere.entraideJeton.value;
    if (jeton.isEmpty) return;
    try {
      final j = await _appel('collegues', {'jeton': jeton});
      final l = (j['collegues'] is List ? j['collegues'] as List : const []).map(_Poste.depuis).whereType<_Poste>().toList();
      if (mounted) setState(() {
        _postes = l;
        _cabinet = _texte(j['cabinet']) ?? '';
        _erreur = null;
      });
    } catch (e) {
      if (mounted) setState(() => _erreur = _postes == null ? 'Liste indisponible pour le moment.' : null);
    }
  }

  Future<void> _aider(_Poste p) async {
    setState(() {
      _enCours = p.id;
      _erreur = null;
    });
    try {
      final j = await _appel('connexion', {'jeton': AfPosteGere.entraideJeton.value, 'posteId': p.id});
      final code = _texte(j['code']);
      if (code == null) throw Exception('Poste injoignable.');
      final presentation = AfPresentation(
        poste: _texte(j['poste']) ?? p.poste,
        cabinet: _texte(j['cabinet']) ?? _cabinet,
        collaborateur: _texte(j['collaborateur']),
        entraide: true,
      );
      // Pas de mot de passe : seule la demande d'accord part, le collègue l'accepte ou la refuse
      await rustDeskWinManager.newRemoteDesktop(code, afPresentation: jsonEncode(presentation.versParametres()));
    } catch (e) {
      if (mounted) setState(() => _erreur = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _enCours = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final postes = _postes;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xD9151922),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AfCouleurs.bordFort),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text('Aider un collègue', style: afTexte(13, poids: FontWeight.w700)),
          const Spacer(),
          Text('il doit accepter', style: afTexte(11, couleur: AfCouleurs.discret)),
        ]),
        const SizedBox(height: 8),
        if (postes == null && _erreur == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('Chargement des postes du cabinet…', style: afTexte(12, couleur: AfCouleurs.discret)),
          )
        else if (postes != null && postes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('Aucun autre poste dans le cabinet.', style: afTexte(12, couleur: AfCouleurs.discret)),
          )
        else if (postes != null)
          ConstrainedBox(
            // Trois lignes visibles, les autres en faisant défiler
            constraints: const BoxConstraints(maxHeight: 150),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: postes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) => _ligne(postes[i]),
            ),
          ),
        if (_erreur != null) ...[
          const SizedBox(height: 6),
          Text(_erreur!, style: afTexte(12, couleur: const Color(0xFFFCA5A5))),
        ],
      ]),
    );
  }

  Widget _ligne(_Poste p) {
    final enCours = _enCours == p.id;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 6, 6, 6),
      decoration: BoxDecoration(color: const Color(0x8C0A0C10), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: p.enLigne ? AfCouleurs.signal : AfCouleurs.horsLigne, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.collaborateur ?? p.poste, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(13, poids: FontWeight.w600)),
            Text(p.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(11.5, couleur: AfCouleurs.discret)),
          ]),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 30,
          child: TextButton(
            onPressed: p.enLigne && _enCours == null ? () => _aider(p) : null,
            style: TextButton.styleFrom(
              backgroundColor: p.enLigne ? AfCouleurs.signal : const Color(0xFF1A1F2A),
              disabledBackgroundColor: p.enLigne ? AfCouleurs.signal.withOpacity(0.6) : const Color(0xFF1A1F2A),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
            child: Text(
              enCours ? 'Connexion…' : (p.enLigne ? 'Prendre la main' : 'Éteint'),
              style: afTexte(12, poids: FontWeight.w700, couleur: p.enLigne ? AfCouleurs.surSignal : AfCouleurs.horsLigne),
            ),
          ),
        ),
      ]),
    );
  }
}

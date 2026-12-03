import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show getHttpHeaders, closeConnection;
import 'package:flutter_hbb/models/user_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';
import 'package:flutter_hbb/common/shared_state.dart' show PrivacyModeState;

import '../utils/http_service.dart' as http;
import 'af_secours.dart' show AfPresentation;
import 'af_compte.dart';
import 'af_style.dart';
import 'af_vignettes.dart';

// ---------------------------------------------------------------------------------------------------------------
// Domaine : chronomètre d'une prise en main

/// Chronomètre du technicien : part quand la barre de session apparaît (poste accepté), se met en pause à la main.
/// La durée de référence reste celle de la centrale ; ce chrono sert à l'affichage et au calcul de la pause.
class ChronoSession {
  final DateTime debut;
  Duration _pauses = Duration.zero;
  DateTime? _pauseDepuis;
  final RxInt secondes = 0.obs;
  final RxBool enPause = false.obs;
  Timer? _minuterie;

  ChronoSession(this.debut) {
    _minuterie = Timer.periodic(const Duration(seconds: 1), (_) => secondes.value = compteeSecondes(DateTime.now()));
  }

  /// Chrono propre à chaque poste ouvert (une fenêtre peut contenir plusieurs onglets).
  static ChronoSession pour(String id) {
    final tag = 'af-chrono-$id';
    if (Get.isRegistered<ChronoSession>(tag: tag)) return Get.find<ChronoSession>(tag: tag);
    return Get.put<ChronoSession>(ChronoSession(DateTime.now()), tag: tag, permanent: true);
  }

  Timer? _capture;

  /// Vignette du poste (dernier écran vu) : 5 s après l'accord, puis toutes les 30 s.
  void suivreVignette(String id, FFI ffi) {
    if (_capture != null) return;
    _capture = Timer(const Duration(seconds: 5), () {
      afCapturerVignette(id, ffi);
      _capture = Timer.periodic(const Duration(seconds: 30), (_) => afCapturerVignette(id, ffi));
    });
  }

  static void oublier(String id) {
    final tag = 'af-chrono-$id';
    if (Get.isRegistered<ChronoSession>(tag: tag)) {
      Get.find<ChronoSession>(tag: tag)._capture?.cancel();
      Get.find<ChronoSession>(tag: tag)._minuterie?.cancel();
      Get.delete<ChronoSession>(tag: tag, force: true);
    }
  }

  int pauseSecondes(DateTime maintenant) {
    final enCours = _pauseDepuis == null ? Duration.zero : maintenant.difference(_pauseDepuis!);
    return (_pauses + enCours).inSeconds;
  }

  int compteeSecondes(DateTime maintenant) =>
      (maintenant.difference(debut).inSeconds - pauseSecondes(maintenant)).clamp(0, 1 << 31);

  void basculerPause() {
    final maintenant = DateTime.now();
    if (_pauseDepuis == null) {
      _pauseDepuis = maintenant;
    } else {
      _pauses += maintenant.difference(_pauseDepuis!);
      _pauseDepuis = null;
    }
    enPause.value = _pauseDepuis != null;
    secondes.value = compteeSecondes(maintenant);
  }
}

/// Enregistre la vignette du poste à partir de l'image affichée (sans effet si l'image n'est pas disponible,
/// par exemple avec le rendu par texture).
Future<void> afCapturerVignette(String id, FFI ffi, {StockVignettes? stock}) async {
  try {
    final image = ffi.imageModel.image;
    if (image == null) return;
    final png = await afReduireVignette(image);
    if (png != null) await (stock ?? VignettesFichiers.instance).enregistrer(id.replaceAll(' ', ''), png);
  } catch (_) {}
}

/// « 00:24:37 ».
String afChrono(int s) =>
    [s ~/ 3600, (s % 3600) ~/ 60, s % 60].map((n) => n.toString().padLeft(2, '0')).join(':');

/// « 24 min 37 », « 1 h 02 min 05 », « 45 s ».
String afDureeLongue(int s) {
  if (s < 60) return '$s s';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, r = s % 60;
  final sec = r.toString().padLeft(2, '0');
  return h == 0 ? '$m min $sec' : '$h h ${m.toString().padLeft(2, '0')} min $sec';
}

String _heure(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

// ---------------------------------------------------------------------------------------------------------------
// Port et implémentation : envoi de la fin d'intervention

class FinIntervention {
  final String posteId;
  final int pauseSecondes;
  final String? ticket;
  final String? note;
  const FinIntervention({required this.posteId, required this.pauseSecondes, this.ticket, this.note});
}

/// Port : où part la fin d'intervention (pause, ticket, ce qui a été fait).
abstract class SortieIntervention {
  Future<void> envoyer(FinIntervention fin);
}

/// Implémentation : centrale AF-Remote, `POST /api/af/intervention/fin` avec le jeton de l'application.
class SortieInterventionCentrale implements SortieIntervention {
  @override
  Future<void> envoyer(FinIntervention fin) async {
    if (bind.mainGetLocalOption(key: 'access_token').isEmpty) return; // pas de compte : rien à rattacher
    final serveur = await bind.mainGetApiServer();
    final reponse = await http.post(Uri.parse('$serveur/api/af/intervention/fin'),
        headers: {...getHttpHeaders(), 'Content-Type': 'application/json'},
        body: jsonEncode({
          'poste': fin.posteId.replaceAll(' ', ''),
          'pauseSecondes': fin.pauseSecondes,
          if (fin.ticket != null && fin.ticket!.trim().isNotEmpty) 'ticket': fin.ticket!.trim(),
          if (fin.note != null && fin.note!.trim().isNotEmpty) 'note': fin.note!.trim(),
        }));
    if (reponse.statusCode == 200) return;
    var message = 'La centrale n\'a pas enregistré la fin (${reponse.statusCode}).';
    try {
      final corps = jsonDecode(utf8.decode(reponse.bodyBytes));
      if (corps is Map && corps['error'] is String) message = corps['error'];
    } catch (_) {}
    throw Exception(message);
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Présentation : bloc chrono et bouton « Terminer » de la barre de session

/// Avatar, voyant, chronomètre et pause : le début de la barre en pastille.
class AfBlocChrono extends StatelessWidget {
  final String id;
  final FFI ffi;
  const AfBlocChrono({super.key, required this.id, required this.ffi});

  @override
  Widget build(BuildContext context) {
    // Le chrono ne part qu'une fois le poste accepté (informations du poste reçues)
    return Obx(() {
      if (ffi.ffiModel.pi.isSet.isFalse) return _attente();
      final chrono = ChronoSession.pour(id)..suivreVignette(id, ffi);
      return _bloc(chrono);
    });
  }

  Widget _attente() => Container(
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: AfCouleurs.filet, borderRadius: BorderRadius.circular(999)),
        child: Text('En attente du poste…', style: afTexte(12.5, poids: FontWeight.w600, couleur: AfCouleurs.discret)),
      );

  Widget _bloc(ChronoSession chrono) {
    final info = UserModel.getLocalUserInfo() ?? const {};
    final nom = (info['display_name'] ?? info['name'] ?? '').toString();
    final photo = (info['avatar'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
      decoration: BoxDecoration(color: AfCouleurs.signalFond, borderRadius: BorderRadius.circular(999)),
      child: Obx(() {
        final pause = chrono.enPause.value;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(2),
            child: AfAvatar(nom: nom, taille: 28, photo: photo, anneau: true),
          ),
          const SizedBox(width: 10),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: pause ? AfCouleurs.ambre : const Color(0xFFF43F5E),
              boxShadow: [BoxShadow(color: pause ? AfCouleurs.ambre : const Color(0xFFF43F5E), blurRadius: 8)],
            ),
          ),
          const SizedBox(width: 8),
          Text(afChrono(chrono.secondes.value),
              style: afTexte(17,
                  poids: FontWeight.w700,
                  titre: true,
                  espacement: 0.6,
                  couleur: pause ? AfCouleurs.ambre : AfCouleurs.signal)),
          const SizedBox(width: 8),
          Tooltip(
            message: pause ? 'Reprendre le chronomètre' : 'Mettre le chronomètre en pause (attente, redémarrage…)',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: chrono.basculerPause,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AfCouleurs.bordFort)),
                child: Icon(pause ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 15, color: AfCouleurs.texte),
              ),
            ),
          ),
          AfPastilleEcranMasque(id: id, compacte: true),
        ]);
      }),
    );
  }
}

/// Bouton rouge « Terminer » : ouvre la fenêtre de fin, puis coupe la prise en main.
class AfBoutonTerminer extends StatelessWidget {
  final String id;
  final FFI ffi;
  const AfBoutonTerminer({super.key, required this.id, required this.ffi});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 2),
      child: ElevatedButton(
        onPressed: () => afTerminerSession(context, id: id, ffi: ffi),
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: const Color(0xFFF43F5E),
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: const StadiumBorder(),
          textStyle: afTexte(13, poids: FontWeight.w600),
        ),
        child: const Text('Terminer'),
      ),
    );
  }
}

/// Fenêtre « Intervention terminée » (maquette D). Le temps passé dans la fenêtre compte comme une pause :
/// la durée comptée reste celle affichée au clic sur « Terminer ».
Future<void> afTerminerSession(BuildContext context,
    {required String id, required FFI ffi, SortieIntervention? sortie}) async {
  final chrono = ChronoSession.pour(id);
  final clic = DateTime.now();
  afCapturerVignette(id, ffi);
  // Tickets et journal : seulement pour un technicien connecté à son compte AF-Remote. Sinon (télétravail, entraide,
  // admin du parc lancé par AF-Nexus même s'il a un compte, utilisateur sans compte), « Terminer » ferme la session.
  if (bind.mainGetLocalOption(key: 'access_token').isEmpty || AfPresentation.pour(id)?.admin == true) {
    ChronoSession.oublier(id);
    closeConnection(id: id);
    return;
  }
  final fermer = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withOpacity(0.6),
    builder: (_) => _FenetreFin(
      id: id,
      nomPoste: ffi.ffiModel.pi.hostname,
      chrono: chrono,
      clic: clic,
      sortie: sortie ?? SortieInterventionCentrale(),
    ),
  );
  if (fermer == true) {
    ChronoSession.oublier(id);
    closeConnection(id: id);
  }
}

class _FenetreFin extends StatefulWidget {
  final String id;
  final String nomPoste;
  final ChronoSession chrono;
  final DateTime clic;
  final SortieIntervention sortie;
  const _FenetreFin(
      {required this.id, required this.nomPoste, required this.chrono, required this.clic, required this.sortie});

  @override
  State<_FenetreFin> createState() => _FenetreFinState();
}

class _FenetreFinState extends State<_FenetreFin> {
  final _titre = TextEditingController();
  final _description = TextEditingController();
  /// 0 : choix (ticket ou pas) ; 1 : saisie du ticket.
  int _etape = 0;
  bool _envoi = false;
  String? _erreur;

  @override
  void dispose() {
    _titre.dispose();
    _description.dispose();
    super.dispose();
  }

  /// Envoie la fin à la centrale puis ferme la session. Sans ticket : seulement la pause.
  /// Avec ticket : titre (champ « ticket ») et description du problème (champ « note »).
  Future<void> _terminer({required bool avecTicket}) async {
    if (avecTicket && _titre.text.trim().isEmpty) {
      setState(() => _erreur = 'Donnez un titre au ticket.');
      return;
    }
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final maintenant = DateTime.now();
    final pause = widget.chrono.pauseSecondes(widget.clic) + maintenant.difference(widget.clic).inSeconds;
    try {
      await widget.sortie.envoyer(FinIntervention(
        posteId: widget.id,
        pauseSecondes: pause,
        ticket: avecTicket ? _titre.text : null,
        note: avecTicket ? _description.text : null,
      ));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _envoi = false;
          _erreur = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final comptee = widget.chrono.compteeSecondes(widget.clic);
    final pause = widget.chrono.pauseSecondes(widget.clic);
    final titrePoste = widget.nomPoste.isNotEmpty ? '${widget.nomPoste} · ${afCode(widget.id)}' : afCode(widget.id);
    return Dialog(
      backgroundColor: AfCouleurs.carte,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AfCouleurs.bordFort)),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        child: SizedBox(
          width: 580,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 24, 18, 18),
              child: Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: AfCouleurs.signalFond, borderRadius: BorderRadius.circular(14)),
                  child: Icon(_etape == 0 ? Icons.check_rounded : Icons.confirmation_number_outlined,
                      color: AfCouleurs.signal, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_etape == 0 ? 'Intervention terminée' : 'Nouveau ticket',
                        style: afTexte(22, poids: FontWeight.w700, titre: true)),
                    const SizedBox(height: 2),
                    Text(titrePoste, style: afTexte(13, couleur: AfCouleurs.discret)),
                  ]),
                ),
                TextButton(
                  onPressed: _envoi
                      ? null
                      : () => _etape == 0
                          ? Navigator.of(context).pop(false)
                          : setState(() {
                              _etape = 0;
                              _erreur = null;
                            }),
                  style: TextButton.styleFrom(foregroundColor: AfCouleurs.discret),
                  child: Text(_etape == 0 ? 'Reprendre la session' : 'Retour',
                      style: afTexte(12.5, poids: FontWeight.w600, couleur: AfCouleurs.discret)),
                ),
              ]),
            ),
            const Divider(height: 1, color: AfCouleurs.bord),
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 20, 26, 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: _tuile('Durée comptée',
                        Text(afDureeLongue(comptee),
                            style: afTexte(24, poids: FontWeight.w700, titre: true, couleur: AfCouleurs.signal))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _tuile(
                        'Plage',
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${_heure(widget.chrono.debut)} → ${_heure(widget.clic)}',
                              style: afTexte(16, poids: FontWeight.w600, titre: true)),
                          if (pause > 0)
                            Text('dont ${afDuree(pause)} en pause', style: afTexte(11.5, couleur: AfCouleurs.discret)),
                        ])),
                  ),
                ]),
                const SizedBox(height: 18),
                if (_etape == 0) ..._choix() else ..._saisie(),
                if (_erreur != null) ...[
                  const SizedBox(height: 12),
                  Text(_erreur!, style: afTexte(12.5, couleur: AfCouleurs.ambre)),
                  if (_etape == 0 || _envoi == false) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        child: Text('Fermer la session sans envoyer',
                            style: afTexte(12.5, poids: FontWeight.w600, couleur: AfCouleurs.discret)),
                      ),
                    ),
                  ],
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// Étape 1 : deux cartes, avec ou sans ticket.
  List<Widget> _choix() => [
        Text('Cette intervention demande-t-elle un ticket ?',
            style: afTexte(14, poids: FontWeight.w600, couleur: const Color(0xFFC7CEDA))),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: _CarteChoix(
                icone: Icons.confirmation_number_outlined,
                titre: 'Créer un ticket',
                texte: 'Titre et description du problème, rattachés à cette intervention et à sa durée.',
                principal: true,
                action: _envoi
                    ? null
                    : () => setState(() {
                          _etape = 1;
                          _erreur = null;
                        }),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _CarteChoix(
                icone: Icons.check_circle_outline_rounded,
                titre: _envoi ? 'Fermeture…' : 'Pas de ticket',
                texte: 'On ferme la session. La durée est quand même enregistrée dans le journal.',
                action: _envoi ? null : () => _terminer(avecTicket: false),
              ),
            ),
          ]),
        ),
      ];

  /// Étape 2 : titre et description du ticket.
  List<Widget> _saisie() => [
        _libelle('Titre du ticket'),
        _champ(_titre, 'Imprimante de l\'accueil hors ligne', lignes: 1),
        const SizedBox(height: 12),
        _libelle('Description du problème'),
        _champ(_description, 'Ce que le client a signalé, ce qui a été constaté et fait…', lignes: 4),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: _bouton('Retour',
                principal: false,
                action: _envoi
                    ? null
                    : () => setState(() {
                          _etape = 0;
                          _erreur = null;
                        })),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _bouton(_envoi ? 'Envoi…' : 'Créer le ticket et fermer',
                principal: true, action: _envoi ? null : () => _terminer(avecTicket: true)),
          ),
        ]),
      ];

  Widget _tuile(String titre, Widget valeur) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AfCouleurs.fond, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titre, style: afTexte(12, couleur: AfCouleurs.discret)),
          const SizedBox(height: 4),
          valeur,
        ]),
      );

  Widget _libelle(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: afTexte(12, poids: FontWeight.w600, couleur: const Color(0xFFC7CEDA))),
      );

  Widget _champ(TextEditingController c, String indice, {required int lignes}) => TextField(
        controller: c,
        minLines: lignes,
        maxLines: lignes,
        style: afTexte(14),
        cursorColor: AfCouleurs.signal,
        decoration: InputDecoration(
          hintText: indice,
          hintStyle: afTexte(14, couleur: AfCouleurs.horsLigne),
          filled: true,
          fillColor: AfCouleurs.fond,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AfCouleurs.bordFort)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AfCouleurs.signal)),
        ),
      );

  Widget _bouton(String libelle, {required bool principal, VoidCallback? action}) => SizedBox(
        height: 44,
        child: ElevatedButton(
          onPressed: action,
          style: ElevatedButton.styleFrom(
            elevation: 0,
            backgroundColor: principal ? AfCouleurs.signal : Colors.transparent,
            foregroundColor: principal ? AfCouleurs.surSignal : AfCouleurs.texte,
            disabledBackgroundColor: principal ? AfCouleurs.signalFond : Colors.transparent,
            side: principal ? null : const BorderSide(color: AfCouleurs.bordFort),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: afTexte(14, poids: principal ? FontWeight.w700 : FontWeight.w600),
          ),
          child: Text(libelle),
        ),
      );
}

/// Grande carte de choix de la fin d'intervention (avec ou sans ticket).
class _CarteChoix extends StatefulWidget {
  final IconData icone;
  final String titre;
  final String texte;
  final bool principal;
  final VoidCallback? action;
  const _CarteChoix(
      {required this.icone, required this.titre, required this.texte, this.principal = false, required this.action});
  @override
  State<_CarteChoix> createState() => _CarteChoixState();
}

class _CarteChoixState extends State<_CarteChoix> {
  bool _survol = false;
  @override
  Widget build(BuildContext context) {
    final accent = widget.principal ? AfCouleurs.signal : AfCouleurs.discret;
    return MouseRegion(
      cursor: widget.action == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _survol = true),
      onExit: (_) => setState(() => _survol = false),
      child: GestureDetector(
        onTap: widget.action,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _survol ? AfCouleurs.carteSurvol : AfCouleurs.fond,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _survol ? accent.withOpacity(0.7) : AfCouleurs.bordFort, width: 1.2),
            gradient: widget.principal
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AfCouleurs.signal.withOpacity(_survol ? 0.16 : 0.10), AfCouleurs.fond],
                    stops: const [0, 0.7],
                  )
                : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: accent.withOpacity(0.14), borderRadius: BorderRadius.circular(12)),
              child: Icon(widget.icone, color: accent, size: 21),
            ),
            const SizedBox(height: 14),
            Text(widget.titre, style: afTexte(16, poids: FontWeight.w700, titre: true)),
            const SizedBox(height: 6),
            Text(widget.texte, style: afTexte(12.5, couleur: AfCouleurs.discret, interligne: 1.45)),
          ]),
        ),
      ),
    );
  }
}

/// Côté technicien : l'écran du poste est masqué (mode confidentialité actif). Dans la barre de session (compacte) et
/// en bas à gauche de l'écran du poste (toujours visible, même barre repliée). Rien quand le mode est coupé.
class AfPastilleEcranMasque extends StatelessWidget {
  final String id;
  final bool compacte;
  const AfPastilleEcranMasque({super.key, required this.id, this.compacte = false});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<RxString>(tag: PrivacyModeState.tag(id))) return const SizedBox.shrink();
    return Obx(() {
      if (PrivacyModeState.find(id).value.isEmpty) return const SizedBox.shrink();
      final pastille = Tooltip(
        message: 'Mode confidentialité : la personne devant le poste ne voit pas ce que vous faites.',
        child: Container(
          margin: EdgeInsets.only(left: compacte ? 8 : 0),
          padding: EdgeInsets.symmetric(horizontal: compacte ? 9 : 12, vertical: compacte ? 5 : 8),
          decoration: BoxDecoration(
            color: const Color(0xE6151922),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AfCouleurs.signal.withOpacity(0.55)),
            boxShadow: compacte ? null : const [BoxShadow(color: Color(0x66000000), blurRadius: 12)],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.visibility_off_rounded, size: compacte ? 14 : 16, color: AfCouleurs.signal),
            const SizedBox(width: 6),
            Text(compacte ? 'Écran masqué' : 'Écran du poste masqué',
                style: afTexte(compacte ? 11.5 : 12.5, poids: FontWeight.w700, couleur: AfCouleurs.signalClair)),
          ]),
        ),
      );
      return compacte ? pastille : Positioned(left: 14, bottom: 14, child: pastille);
    });
  }
}


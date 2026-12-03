import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show SessionID, CustomAlertDialog, OverlayDialogManager, closeConnection;
import 'package:flutter_hbb/common/widgets/dialog.dart' show enterPasswordDialog;

import 'package:flutter_hbb/models/platform_model.dart' show bind;

import 'af_poste.dart' show AfPoste;
import 'af_secours.dart';
import 'af_style.dart';

/// Côté technicien : pendant que le poste affiche la demande (accord par clic ou mot de passe), RustDesk ouvrait
/// directement « Mot de passe requis ». AF-Remote montre plutôt l'attente de l'accord avec le même compte à rebours
/// que le poste (60 s). Si le poste refuse (clic ou délai écoulé), il coupe la connexion : on affiche alors
/// « Demande refusée » ou « Pas de réponse », avec « Redemander » et « Sans surveillance » (mot de passe du poste).
DateTime? _debutAttente;
bool _sansSurveillanceDemande = false;

/// Entrée sans surveillance : avec le mot de passe remis par AF-Nexus s'il y en a un (rien à taper), sinon saisie.
void _sansSurveillance(SessionID sessionId, OverlayDialogManager dialogManager, String peerId) {
  _debutAttente = null;
  final secours = AfSecours.pour(peerId);
  if (secours == null) {
    enterPasswordDialog(sessionId, dialogManager);
    return;
  }
  dialogManager.dismissAll();
  dialogManager.showLoading('Connexion sans surveillance…', onCancel: closeConnection);
  bind.sessionLogin(sessionId: sessionId, osUsername: '', osPassword: '', password: secours, remember: false);
}

/// Appelé à la place de la fenêtre « Mot de passe requis ».
void afAttenteAccord(SessionID sessionId, OverlayDialogManager dialogManager,
    {required VoidCallback redemander, required String peerId}) {
  final entraide = AfPresentation.pour(peerId)?.entraide == true;
  if (_sansSurveillanceDemande && !entraide) {
    // « Sans surveillance » après un refus : reconnexion, puis entrée directe avec le mot de passe du poste.
    _sansSurveillanceDemande = false;
    _sansSurveillance(sessionId, dialogManager, peerId);
    return;
  }
  _debutAttente = DateTime.now();
  dialogManager.dismissAll();
  dialogManager.show((setState, close, context) {
    void annuler() {
      _debutAttente = null;
      close();
      closeConnection();
    }

    return CustomAlertDialog(
      title: null,
      contentBoxConstraints: const BoxConstraints(minWidth: 400, maxWidth: 400),
      content: _AttenteAccord(
        annuler: annuler,
        motDePasse: () => _sansSurveillance(sessionId, dialogManager, peerId),
        redemander: redemander,
        // Avec le mot de passe d'AF-Nexus, l'accord d'abord : « Sans surveillance » seulement après 60 s.
        entreeImmediate: AfSecours.pour(peerId) == null && !entraide,
        presentation: AfPresentation.pour(peerId),
      ),
      onCancel: annuler,
    );
  }, tag: '$sessionId-af-attente-accord');
}

/// Message d'erreur reçu pendant l'attente : si c'est le poste qui a refusé, on l'explique à la charte.
/// true si le message est pris en charge (ne pas afficher celui de RustDesk).
bool afRefusPendantAttente(SessionID sessionId, OverlayDialogManager dialogManager, String text,
    {required VoidCallback redemander, String peerId = ''}) {
  final debut = _debutAttente;
  // Seulement si la fenêtre d'attente est encore ouverte (après l'accord, une coupure est une fin normale).
  if (debut == null ||
      !dialogManager.existing('$sessionId-af-attente-accord') ||
      !text.contains('Closed manually by the peer')) {
    return false;
  }
  _debutAttente = null;
  final delai = DateTime.now().difference(debut).inSeconds >= AfPoste.delaiAccord - 2;
  dialogManager.dismissAll();
  dialogManager.show((setState, close, context) {
    void fermer() {
      close();
      closeConnection();
    }

    return CustomAlertDialog(
      title: null,
      contentBoxConstraints: const BoxConstraints(minWidth: 400, maxWidth: 400),
      content: _Refus(
        delaiEcoule: delai,
        entraide: AfPresentation.pour(peerId)?.entraide == true,
        fermer: fermer,
        redemander: () {
          close();
          redemander();
        },
        sansSurveillance: () {
          close();
          _sansSurveillanceDemande = true;
          redemander();
        },
      ),
      onCancel: fermer,
    );
  }, tag: '$sessionId-af-refus');
  return true;
}

class _Refus extends StatelessWidget {
  final bool delaiEcoule;
  /// Aide d'un collègue : pas d'entrée sans surveillance.
  final bool entraide;
  final VoidCallback fermer;
  final VoidCallback redemander;
  final VoidCallback sansSurveillance;
  const _Refus(
      {required this.delaiEcoule, this.entraide = false, required this.fermer, required this.redemander, required this.sansSurveillance});

  @override
  Widget build(BuildContext context) {
    final couleur = delaiEcoule ? AfCouleurs.ambre : const Color(0xFFF43F5E);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(height: 6),
      Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: couleur, width: 3)),
        child: Icon(delaiEcoule ? Icons.person_off_outlined : Icons.block_rounded, size: 28, color: couleur),
      ),
      const SizedBox(height: 16),
      Text(delaiEcoule ? 'Pas de réponse en 60 s' : 'Demande refusée',
          style: afTexte(19, poids: FontWeight.w700, titre: true)),
      const SizedBox(height: 6),
      Text(
        delaiEcoule
            ? (entraide
                ? 'Votre collègue n\'a pas répondu. Vous pouvez redemander.'
                : 'Personne n\'a répondu sur le poste. Vous pouvez redemander, ou entrer sans surveillance avec le mot de passe du poste.')
            : (entraide ? 'Votre collègue a cliqué « Refuser ».' : 'La personne devant le poste a cliqué « Refuser ».'),
        textAlign: TextAlign.center,
        style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.5),
      ),
      const SizedBox(height: 20),
      Row(children: [
        Expanded(child: _boutonAf('Redemander', redemander, plein: !delaiEcoule || entraide)),
        if (delaiEcoule && !entraide) ...[
          const SizedBox(width: 10),
          Expanded(child: _boutonAf('Sans surveillance', sansSurveillance, plein: true)),
        ],
      ]),
      const SizedBox(height: 10),
      TextButton(
        onPressed: fermer,
        child: Text('Fermer', style: afTexte(12.5, poids: FontWeight.w600, couleur: AfCouleurs.discret)),
      ),
    ]);
  }
}

Widget _boutonAf(String texte, VoidCallback action, {required bool plein}) => SizedBox(
      width: double.infinity,
      height: 44,
      child: TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
          backgroundColor: plein ? AfCouleurs.signal : Colors.transparent,
          foregroundColor: plein ? AfCouleurs.surSignal : AfCouleurs.texte,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: plein ? BorderSide.none : const BorderSide(color: AfCouleurs.bordFort)),
        ),
        child: Text(texte,
            style: afTexte(14,
                poids: plein ? FontWeight.w700 : FontWeight.w600,
                couleur: plein ? AfCouleurs.surSignal : AfCouleurs.texte)),
      ),
    );

class _AttenteAccord extends StatefulWidget {
  final VoidCallback annuler;
  final VoidCallback motDePasse;
  final VoidCallback redemander;
  final bool entreeImmediate;
  /// Poste, cabinet et collaborateur remis par AF-Nexus (null : connexion par code saisi).
  final AfPresentation? presentation;
  const _AttenteAccord(
      {required this.annuler, required this.motDePasse, required this.redemander, required this.entreeImmediate, this.presentation});

  @override
  State<_AttenteAccord> createState() => _AttenteAccordState();
}

class _AttenteAccordState extends State<_AttenteAccord> {
  Timer? _minuteur;
  int _restant = AfPoste.delaiAccord;

  @override
  void initState() {
    super.initState();
    _minuteur = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _restant -= 1);
      if (_restant <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expire = _restant <= 0;
    final couleur = expire ? AfCouleurs.ambre : AfCouleurs.signal;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(height: 6),
      SizedBox(
        width: 84,
        height: 84,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox(
            width: 80,
            height: 80,
            child: CircularProgressIndicator(
              value: expire ? 1 : _restant / AfPoste.delaiAccord,
              strokeWidth: 4,
              backgroundColor: AfCouleurs.bord,
              valueColor: AlwaysStoppedAnimation(couleur),
            ),
          ),
          expire
              ? Icon(Icons.person_off_outlined, size: 30, color: couleur)
              : Text('$_restant', style: afTexte(26, poids: FontWeight.w700, titre: true, couleur: couleur)),
        ]),
      ),
      const SizedBox(height: 16),
      Text(expire ? 'Pas de réponse en 60 s' : 'En attente de l\'accord',
          textAlign: TextAlign.center, style: afTexte(19, poids: FontWeight.w700, titre: true)),
      const SizedBox(height: 6),
      Text(
        expire
            ? 'Personne devant l\'écran ? La demande a été refusée sur le poste.'
            : 'La personne devant le poste voit votre demande et doit l\'accepter.\nSans réponse, elle est refusée dans $_restant s.',
        textAlign: TextAlign.center,
        style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.5),
      ),
      if (widget.presentation != null) ...[
        const SizedBox(height: 16),
        _CartePresentation(widget.presentation!),
      ],
      const SizedBox(height: 20),
      if (expire && widget.presentation?.entraide == true)
        _boutonAf('Redemander', widget.redemander, plein: true)
      else if (expire)
        Row(children: [
          Expanded(child: _boutonAf('Redemander', widget.redemander, plein: false)),
          const SizedBox(width: 10),
          Expanded(child: _boutonAf('Sans surveillance', widget.motDePasse, plein: true)),
        ])
      else
        _boutonAf('Annuler la demande', widget.annuler, plein: false),
      const SizedBox(height: 10),
      if (!expire && !widget.entreeImmediate)
        const SizedBox(height: 4)
      else if (!expire)
        TextButton(
          onPressed: widget.motDePasse,
          child: Text('Entrer avec le mot de passe du poste',
              style: afTexte(12.5, poids: FontWeight.w600, couleur: AfCouleurs.signalClair)),
        )
      else
        TextButton(
          onPressed: widget.annuler,
          child: Text('Fermer', style: afTexte(12.5, poids: FontWeight.w600, couleur: AfCouleurs.discret)),
        ),
    ]);
  }
}

/// « À qui je m'adresse » : collaborateur du poste (AF-Nexus), cabinet, nom du poste et téléphone.
class _CartePresentation extends StatelessWidget {
  final AfPresentation p;
  const _CartePresentation(this.p);

  @override
  Widget build(BuildContext context) {
    final titre = p.titre ?? [p.cabinet, p.poste].whereType<String>().join(' · ');
    final detail = p.titre == null ? (p.telephone ?? '') : p.detail;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AfCouleurs.carte,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AfCouleurs.bord),
      ),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: AfCouleurs.signalFond, shape: BoxShape.circle),
          child: p.collaborateur == null
              ? const Icon(Icons.desktop_windows_outlined, size: 18, color: AfCouleurs.signal)
              : Text(p.initiales, style: afTexte(14, poids: FontWeight.w800, couleur: AfCouleurs.signal)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(14, poids: FontWeight.w700)),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(12, couleur: AfCouleurs.discret)),
            ],
          ]),
        ),
      ]),
    );
  }
}


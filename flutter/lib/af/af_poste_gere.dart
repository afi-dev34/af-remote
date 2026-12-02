import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' show gFFI, showToast, translate;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

import 'af_style.dart';

/// Poste d'un cabinet sous contrat (maquettes I et J) : réglages posés par l'agent AF-Nexus (`af-poste-gere`,
/// `af-mode-acces`, `af-reglages-verrouilles`, `af-cabinet`, `af-poste`, `af-contact-telephone`, `af-contact-email`).
/// Relus toutes les 5 s : l'agent peut les changer pendant que la fenêtre est ouverte.
class AfPosteGere {
  static final gere = false.obs;
  static final verrouille = false.obs;
  static final mode = ''.obs;
  static final cabinet = ''.obs;
  static final poste = ''.obs;
  static final telephone = ''.obs;
  static final email = ''.obs;
  static final droits = <String, bool>{}.obs;
  static Timer? _minuteur;

  static void demarrer() {
    if (_minuteur != null) return;
    _lire();
    _minuteur = Timer.periodic(const Duration(seconds: 5), (_) => _lire());
  }

  static Future<void> _lire() async {
    Future<String> o(String k) => bind.mainGetOption(key: k);
    gere.value = await o('af-poste-gere') == 'Y';
    if (!gere.value) {
      verrouille.value = false;
      return;
    }
    verrouille.value = await o('af-reglages-verrouilles') == 'Y';
    mode.value = await o('af-mode-acces');
    cabinet.value = await o('af-cabinet');
    poste.value = await o('af-poste');
    telephone.value = await o('af-contact-telephone');
    email.value = await o('af-contact-email');
    droits.value = {
      'clavier': await o('enable-keyboard') != 'N',
      'fichiers': await o('enable-file-transfer') != 'N',
      'pressePapiers': await o('enable-clipboard') != 'N',
      'redemarrage': await o('enable-remote-restart') != 'N',
    };
  }

  /// La règle du contrat, en clair, selon le mode d'accès du cabinet.
  static String regle(String mode) {
    switch (mode) {
      case 'accord':
        return 'Votre accord est demandé à chaque prise en main. Sans lui, personne ne peut voir cet ordinateur.';
      case 'sans_surveillance':
        return 'AF Informatique peut intervenir sans demande, comme le prévoit votre contrat : vous êtes toujours prévenu.';
      default:
        return 'Votre accord est demandé à chaque prise en main. Si personne ne répond, AF Informatique peut intervenir '
            'comme le prévoit votre contrat : vous êtes toujours prévenu.';
    }
  }

  static String libelleMode(String mode) {
    switch (mode) {
      case 'accord':
        return 'Accord toujours demandé';
      case 'sans_surveillance':
        return 'Sans surveillance';
      default:
        return 'Accord d\'abord, sans surveillance en secours';
    }
  }

  /// Numéro propre à AF-Remote (`af-version.txt` à côté du programme), sinon celui du moteur.
  static Future<String> version() async {
    try {
      final f = File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}af-version.txt');
      if (await f.exists()) {
        final v = (await f.readAsString()).trim();
        if (RegExp(r'^[0-9][0-9A-Za-z.+-]{0,39}$').hasMatch(v)) return v;
      }
    } catch (_) {}
    return bind.mainGetVersion();
  }
}

/// Dernière intervention sur ce poste, notée par la fenêtre de session (bulle) à la fin de chaque prise en main.
/// Fichier de l'utilisateur Windows (la fenêtre de session et la fenêtre principale sont deux programmes).
class AfDerniereIntervention {
  final DateTime le;
  final String nom;
  final int dureeSecondes;
  const AfDerniereIntervention(this.le, this.nom, this.dureeSecondes);

  static File get _fichier {
    final appData = Platform.environment['APPDATA'];
    final dossier = appData != null
        ? '$appData${Platform.pathSeparator}AF-Remote'
        : '${Platform.environment['HOME'] ?? Directory.systemTemp.path}${Platform.pathSeparator}.af-remote';
    return File('$dossier${Platform.pathSeparator}af-derniere-intervention.json');
  }

  static Future<void> noter(String nom, Duration duree) async {
    try {
      final f = _fichier;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({'le': DateTime.now().toIso8601String(), 'nom': nom, 'dureeSecondes': duree.inSeconds}));
    } catch (_) {}
  }

  static Future<AfDerniereIntervention?> lire() async {
    try {
      final j = jsonDecode(await _fichier.readAsString()) as Map<String, dynamic>;
      return AfDerniereIntervention(DateTime.parse(j['le'] as String), (j['nom'] ?? '') as String, (j['dureeSecondes'] ?? 0) as int);
    } catch (_) {
      return null;
    }
  }
}

String _deux(int n) => n.toString().padLeft(2, '0');

Widget _cadenas({double taille = 13, Color couleur = AfCouleurs.discret}) =>
    Icon(Icons.lock_outline_rounded, size: taille, color: couleur);

/// Maquette I : fenêtre d'AF-Remote d'un poste géré. Un seul code à donner, qui appeler, la règle du contrat.
class AfAccueilPoste extends StatefulWidget {
  const AfAccueilPoste({super.key});

  @override
  State<AfAccueilPoste> createState() => _AfAccueilPosteState();
}

class _AfAccueilPosteState extends State<AfAccueilPoste> {
  AfDerniereIntervention? _derniere;
  String _version = '';
  Timer? _minuteur;

  /// Taille de la fenêtre d'un poste géré : compacte (la fenêtre du technicien est bien plus grande).
  static const tailleFenetre = Size(780, 600);
  static bool _fenetreAjustee = false;

  @override
  void initState() {
    super.initState();
    // Une fois par lancement : la personne peut ensuite agrandir si elle le souhaite
    if (!_fenetreAjustee) {
      _fenetreAjustee = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          await windowManager.setSize(tailleFenetre);
          await windowManager.center();
        } catch (_) {}
      });
    }
    _relire();
    _minuteur = Timer.periodic(const Duration(seconds: 15), (_) => _relire());
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  Future<void> _relire() async {
    final d = await AfDerniereIntervention.lire();
    final v = await AfPosteGere.version();
    if (mounted) setState(() {
      _derniere = d;
      _version = v;
    });
  }

  String _codeLisible(String id) {
    final brut = id.replaceAll(' ', '');
    if (!RegExp(r'^\d+$').hasMatch(brut)) return brut;
    final b = StringBuffer();
    for (var i = 0; i < brut.length; i++) {
      if (i > 0 && (brut.length - i) % 3 == 0) b.write(' ');
      b.write(brut[i]);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AfCouleurs.fond,
        gradient: RadialGradient(center: Alignment(-0.6, -1.0), radius: 1.2, colors: [Color(0x2122D3A6), Color(0x0022D3A6)]),
      ),
      child: LayoutBuilder(builder: (context, contraintes) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(34, 24, 34, 18),
        child: ConstrainedBox(
          // Contenu centré verticalement si la fenêtre est plus haute que lui
          constraints: BoxConstraints(minHeight: contraintes.maxHeight - 42),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Obx(() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
                  decoration: BoxDecoration(color: AfCouleurs.signalFond, borderRadius: BorderRadius.circular(999)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.verified_user_outlined, size: 15, color: AfCouleurs.signalClair),
                    const SizedBox(width: 6),
                    Text('Suivi par AF Informatique', style: afTexte(12, poids: FontWeight.w600, couleur: AfCouleurs.signalClair)),
                  ]),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    [AfPosteGere.cabinet.value, AfPosteGere.poste.value].where((s) => s.isNotEmpty).join(' · '),
                    overflow: TextOverflow.ellipsis,
                    style: afTexte(12, couleur: AfCouleurs.discret),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              Text('Besoin d\'aide ? Votre technicien a seulement besoin de ce code.',
                  style: afTexte(30, poids: FontWeight.w700, titre: true, interligne: 1.12, espacement: -0.4)),
              const SizedBox(height: 8),
              Text('Il vous demandera votre accord avant de voir l\'écran, et vous verrez sa photo pendant toute l\'intervention.',
                  style: afTexte(14, couleur: AfCouleurs.discret, interligne: 1.5)),
              const SizedBox(height: 22),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: _carteCode()),
                  const SizedBox(width: 12),
                  _carteContact(),
                ]),
              ),
              const SizedBox(height: 16),
              _etat(),
              const SizedBox(height: 14),
              Row(children: [
                _cadenas(taille: 12),
                const SizedBox(width: 6),
                Text('Réglages gérés par AF Informatique', style: afTexte(12, couleur: AfCouleurs.discret)),
                const Spacer(),
                TextButton(
                  onPressed: () => afMontrerInfosPoste(context, _version),
                  child: Text('Informations · version $_version',
                      style: afTexte(12, couleur: AfCouleurs.discret).copyWith(decoration: TextDecoration.underline)),
                ),
              ]),
            ])),
            ),
          ),
        ),
      )),
    );
  }

  Widget _carteCode() {
    return ListenableBuilder(
      listenable: gFFI.serverModel,
      builder: (context, _) {
        final id = gFFI.serverModel.serverId.text;
        return Container(
          padding: const EdgeInsets.fromLTRB(22, 16, 16, 16),
          decoration: afCarte(rayon: 16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Code de cet ordinateur', style: afTexte(12, couleur: AfCouleurs.discret)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SelectableText(_codeLisible(id),
                      style: afTexte(38, poids: FontWeight.w700, titre: true, espacement: 2)),
                ),
              ]),
            ),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: id.replaceAll(' ', '')));
                showToast(translate('Copied'));
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: AfCouleurs.texte,
                side: const BorderSide(color: AfCouleurs.bordFort),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                minimumSize: const Size(0, 38),
              ),
              icon: const Icon(Icons.copy_rounded, size: 15),
              label: Text('Copier', style: afTexte(13, poids: FontWeight.w600)),
            ),
          ]),
        );
      },
    );
  }

  Widget _carteContact() {
    return Container(
      width: 250,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: afCarte(rayon: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('AF Informatique', style: afTexte(12, couleur: AfCouleurs.discret)),
        const SizedBox(height: 6),
        SelectableText(AfPosteGere.telephone.value.isEmpty ? '—' : AfPosteGere.telephone.value,
            style: afTexte(18, poids: FontWeight.w700, titre: true)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(AfPosteGere.email.value, maxLines: 1, style: afTexte(12, couleur: AfCouleurs.discret)),
        ),
      ]),
    );
  }

  Widget _etat() {
    final d = _derniere;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: afCarte(rayon: 14, fond: Colors.transparent),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(color: AfCouleurs.signal, shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: AfCouleurs.signal, blurRadius: 8)]),
          ),
          const SizedBox(width: 8),
          Text('Prêt · chiffré de bout en bout', style: afTexte(13)),
          const Spacer(),
          const Icon(Icons.schedule_rounded, size: 14, color: AfCouleurs.discret),
          const SizedBox(width: 6),
          Text(
            d == null
                ? 'Aucune intervention sur ce poste pour l\'instant'
                : 'Dernière intervention : ${_deux(d.le.day)}/${_deux(d.le.month)} à ${_deux(d.le.hour)}:${_deux(d.le.minute)}'
                    '${d.nom.isNotEmpty ? ' · ${d.nom}' : ''} · ${afDuree(d.dureeSecondes)}',
            style: afTexte(13, couleur: const Color(0xFFC7CEDA)),
          ),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: _cadenas(taille: 14)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(AfPosteGere.regle(AfPosteGere.mode.value),
                style: afTexte(13, couleur: const Color(0xFFC7CEDA), interligne: 1.45)),
          ),
        ]),
      ]),
    );
  }
}

/// Maquette J : informations en lecture seule (remplacent les réglages sur un poste verrouillé).
void afMontrerInfosPoste(BuildContext context, String version) {
  final d = AfPosteGere.droits;
  final peut = [
    'écran',
    if (d['clavier'] ?? true) 'souris et clavier',
    if (d['fichiers'] ?? true) 'fichiers',
    if (d['pressePapiers'] ?? true) 'copier-coller',
    if (d['redemarrage'] ?? true) 'redémarrer',
  ].join(', ');
  Widget ligne(String titre, String valeur) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AfCouleurs.filet))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 170, child: Text(titre, style: afTexte(13, couleur: AfCouleurs.discret))),
          Expanded(child: Text(valeur, textAlign: TextAlign.right, style: afTexte(13))),
        ]),
      );
  showDialog(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: AfCouleurs.fond,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AfCouleurs.bordFort)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _cadenas(taille: 18, couleur: AfCouleurs.signalClair),
              const SizedBox(width: 10),
              Text('Réglages gérés par AF Informatique', style: afTexte(19, poids: FontWeight.w700, titre: true)),
            ]),
            const SizedBox(height: 10),
            Text('Ils sont fixés par votre contrat et ne se modifient pas sur cet ordinateur. Pour une question, appelez '
                'AF Informatique${AfPosteGere.telephone.value.isNotEmpty ? ' au ${AfPosteGere.telephone.value}' : ''}.',
                style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.5)),
            const SizedBox(height: 14),
            Container(
              decoration: afCarte(rayon: 14, fond: Colors.transparent),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 170, child: Text('Mode d\'accès', style: afTexte(13, couleur: AfCouleurs.discret))),
                    Expanded(child: Text(AfPosteGere.libelleMode(AfPosteGere.mode.value), textAlign: TextAlign.right, style: afTexte(13))),
                  ]),
                ),
                ligne('Le technicien peut', peut),
                ligne('Mot de passe du poste', 'posé par AF-Nexus · jamais affiché'),
                ligne('Version', version),
                ligne('Serveur', 'remote.af-informatique.com'),
              ]),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AfCouleurs.texte,
                  side: const BorderSide(color: AfCouleurs.bordFort),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  minimumSize: const Size(0, 38),
                ),
                child: Text('Fermer', style: afTexte(13, poids: FontWeight.w600)),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

import 'af_entraide.dart';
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
  /// Numéro de poste dans le cabinet (« 12 »), donné au téléphone à la place du code AF-Remote.
  static final numero = ''.obs;
  static final telephone = ''.obs;
  static final email = ''.obs;
  static final droits = <String, bool>{}.obs;
  /// Option « Aider ses collègues » (AF-Nexus) et jeton du poste pour la liste des collègues.
  static final entraide = false.obs;
  static final entraideJeton = ''.obs;
  /// Demande d'ouverture de la fenêtre Informations (menu de la barre des tâches).
  static final infosDemandees = false.obs;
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
      entraide.value = false;
      return;
    }
    verrouille.value = await o('af-reglages-verrouilles') == 'Y';
    mode.value = await o('af-mode-acces');
    cabinet.value = await o('af-cabinet');
    poste.value = await o('af-poste');
    numero.value = await o('af-poste-numero');
    telephone.value = await o('af-contact-telephone');
    email.value = await o('af-contact-email');
    entraideJeton.value = await o('af-entraide-jeton');
    entraide.value = await o('af-entraide') == 'Y' && entraideJeton.value.isNotEmpty;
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
  Worker? _ecouteInfos;

  /// Taille de la fenêtre d'un poste géré : compacte (la fenêtre du technicien est bien plus grande).
  static const tailleFenetre = Size(780, 600);
  static bool _fenetreAjustee = false;

  @override
  void initState() {
    super.initState();
    // Une fois par lancement, après que le moteur a remis la taille enregistrée de la fenêtre
    if (!_fenetreAjustee) {
      _fenetreAjustee = true;
      Future.delayed(const Duration(milliseconds: 1500), () async {
        try {
          if (await windowManager.isMaximized()) await windowManager.unmaximize();
          await windowManager.setSize(tailleFenetre);
          await windowManager.center();
        } catch (_) {}
      });
    }
    _relire();
    _minuteur = Timer.periodic(const Duration(seconds: 15), (_) => _relire());
    // « Informations » du menu de la barre des tâches (aussi au lancement, si la demande a précédé la fenêtre)
    _ecouteInfos = ever<bool>(AfPosteGere.infosDemandees, (v) {
      if (v) _montrerInfos();
    });
    if (AfPosteGere.infosDemandees.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _montrerInfos());
    }
  }

  Future<void> _montrerInfos() async {
    AfPosteGere.infosDemandees.value = false;
    if (!mounted) return;
    final v = _version.isNotEmpty ? _version : await AfPosteGere.version();
    if (mounted) afMontrerInfosPoste(context, v);
  }

  @override
  void dispose() {
    _ecouteInfos?.dispose();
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

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      const Positioned.fill(child: CustomPaint(painter: _FiligraneAfRemote())),
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 34, 18),
                    child: Obx(() => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                          SizedBox(width: 250, child: _vitrine()),
                          const SizedBox(width: 12),
                          Expanded(child: _infos()),
                        ])),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  /// Colonne de gauche : logo en grand avec son halo, nom, « Suivi par AF Informatique », cabinet et poste.
  Widget _vitrine() {
    final lieu = [AfPosteGere.cabinet.value, AfPosteGere.poste.value].where((s) => s.isNotEmpty).join(' · ');
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 140,
        height: 140,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          boxShadow: const [
            BoxShadow(color: Color(0x5922D3A6), blurRadius: 60, offset: Offset(0, 18)),
            BoxShadow(color: Color(0x405EEAC4), spreadRadius: 1),
          ],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(32), child: Image.asset('assets/icon.png', fit: BoxFit.cover)),
      ),
      const SizedBox(height: 18),
      Text('AF-Remote', style: afTexte(26, poids: FontWeight.w700, titre: true, espacement: -0.3)),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.fromLTRB(9, 6, 12, 6),
        decoration: BoxDecoration(
          color: const Color(0xD91A2A26),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x405EEAC4)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.verified_user_outlined, size: 14, color: AfCouleurs.signalClair),
          const SizedBox(width: 6),
          Text('Suivi par AF Informatique', style: afTexte(12, poids: FontWeight.w600, couleur: AfCouleurs.signalClair)),
        ]),
      ),
      if (lieu.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(lieu, textAlign: TextAlign.center, style: afTexte(12, couleur: AfCouleurs.discret)),
      ],
    ]);
  }

  /// Colonne de droite : le code en tuiles, qui appeler, l'état, la règle du contrat.
  Widget _infos() {
    final d = _derniere;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('BESOIN D\'AIDE ?', style: afTexte(12, poids: FontWeight.w600, couleur: AfCouleurs.signalClair, espacement: 0.6)),
      const SizedBox(height: 6),
      // Poste de parc : le code AF-Remote n'est jamais montré, seulement le numéro de poste du cabinet
      Obx(() => Text(AfPosteGere.numero.value.isEmpty ? 'Appelez AF Informatique.' : 'Donnez ce numéro de poste à votre technicien.',
          style: afTexte(26, poids: FontWeight.w700, titre: true, interligne: 1.15))),
      const SizedBox(height: 14),
      Obx(() => AfPosteGere.numero.value.isEmpty
          ? Text('Votre technicien retrouve ce poste dans AF-Nexus : pas de code à lui dicter. Il vous demandera votre accord avant de voir l\'écran.',
              style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.5))
          : Row(children: [
              _tuileNumero(AfPosteGere.numero.value),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                    '« ${AfPosteGere.cabinet.value.isEmpty ? 'Mon cabinet' : AfPosteGere.cabinet.value}, poste ${AfPosteGere.numero.value} » suffit : '
                    'il retrouve l\'ordinateur et vous demande votre accord avant de voir l\'écran.',
                    style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.5)),
              ),
            ])),
      const SizedBox(height: 14),
      _carteContact(),
      // Option « Aider ses collègues » cochée dans AF-Nexus pour ce poste
      Obx(() => AfPosteGere.entraide.value
          ? const Padding(padding: EdgeInsets.only(top: 12), child: AfBlocEntraide())
          : const SizedBox.shrink()),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _pastille(
          Container(width: 7, height: 7, decoration: const BoxDecoration(color: AfCouleurs.signal, shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: AfCouleurs.signal, blurRadius: 8)])),
          'Prêt · chiffré de bout en bout',
        ),
        _pastille(
          const Icon(Icons.schedule_rounded, size: 13, color: AfCouleurs.discret),
          d == null
              ? 'Aucune intervention sur ce poste pour l\'instant'
              : 'Dernière intervention : ${_deux(d.le.day)}/${_deux(d.le.month)} à ${_deux(d.le.hour)}:${_deux(d.le.minute)}'
                  '${d.nom.isNotEmpty ? ' · ${d.nom}' : ''} · ${afDuree(d.dureeSecondes)}',
        ),
      ]),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: _cadenas(taille: 13)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(AfPosteGere.regle(AfPosteGere.mode.value), style: afTexte(12, couleur: AfCouleurs.discret, interligne: 1.45)),
        ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Text('Réglages gérés par AF Informatique', style: afTexte(11, couleur: AfCouleurs.horsLigne)),
        const Spacer(),
        InkWell(
          onTap: () => afMontrerInfosPoste(context, _version),
          child: Text('Informations · $_version',
              style: afTexte(11, couleur: AfCouleurs.horsLigne).copyWith(decoration: TextDecoration.underline)),
        ),
      ]),
    ]);
  }

  /// Numéro de poste en grand (maquette M).
  Widget _tuileNumero(String numero) {
    return Container(
      constraints: const BoxConstraints(minWidth: 118),
      height: 84,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xFF1A1F2A), Color(0xFF12161E)]),
        border: Border.all(color: AfCouleurs.bordFort),
        boxShadow: [BoxShadow(color: AfCouleurs.signal.withOpacity(0.08), spreadRadius: 4)],
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('POSTE N°', style: afTexte(10.5, poids: FontWeight.w700, couleur: AfCouleurs.signalClair, espacement: 0.8)),
        Text(numero, style: afTexte(40, poids: FontWeight.w700, titre: true, interligne: 1)),
      ]),
    );
  }

  Widget _carteContact() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xD9151922),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AfCouleurs.bordFort),
      ),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(color: AfCouleurs.signalFond, shape: BoxShape.circle),
          child: const Icon(Icons.phone_outlined, size: 20, color: AfCouleurs.signal),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AF Informatique', style: afTexte(12, couleur: AfCouleurs.discret)),
            SelectableText(AfPosteGere.telephone.value.isEmpty ? '—' : AfPosteGere.telephone.value,
                style: afTexte(19, poids: FontWeight.w700, titre: true)),
            Text(AfPosteGere.email.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(12, couleur: AfCouleurs.discret)),
          ]),
        ),
      ]),
    );
  }

  Widget _pastille(Widget icone, String texte) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xCC151922),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AfCouleurs.bord),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          icone,
          const SizedBox(width: 6),
          Text(texte, style: afTexte(12, couleur: const Color(0xFFC7CEDA))),
        ]),
      );
}

/// Filigrane de la proposition A : trame de points, halo vert, et la vague du logo AF-Remote qui traverse la fenêtre.
class _FiligraneAfRemote extends CustomPainter {
  const _FiligraneAfRemote();

  @override
  void paint(Canvas canvas, Size t) {
    final rect = Offset.zero & t;
    canvas.drawRect(rect, Paint()..color = AfCouleurs.rail);
    final point = Paint()..color = const Color(0x0FE8ECF3);
    for (double x = 2; x < t.width; x += 22) {
      for (double y = 2; y < t.height; y += 22) {
        canvas.drawCircle(Offset(x, y), 1, point);
      }
    }
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.56, -0.2),
          radius: 0.9,
          colors: const [Color(0x4D22D3A6), Color(0x0022D3A6)],
        ).createShader(rect),
    );
    Path vague(double decalage) => Path()
      ..moveTo(-40, t.height * 0.70 + decalage)
      ..cubicTo(t.width * 0.2, t.height * 0.70 + decalage, t.width * 0.3, t.height * 0.42 + decalage, t.width * 0.51, t.height * 0.42 + decalage)
      ..cubicTo(t.width * 0.72, t.height * 0.42 + decalage, t.width * 0.83, t.height * 0.2 + decalage, t.width + 40, t.height * 0.18 + decalage);
    final degrade = const LinearGradient(colors: [Color(0x0022D3A6), Color(0x8C5EEAC4), Color(0x0022D3A6)], stops: [0, 0.45, 1])
        .createShader(rect);
    // Halo large et doux sous la vague, puis la vague elle-même et une seconde plus fine
    final halo = const LinearGradient(colors: [Color(0x0022D3A6), Color(0x1F5EEAC4), Color(0x0022D3A6)], stops: [0, 0.45, 1])
        .createShader(rect);
    Paint trait(Shader shader, double largeur) => Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = largeur;
    canvas.drawPath(vague(0), trait(halo, 46));
    canvas.drawPath(vague(0), trait(degrade, 3));
    canvas.drawPath(vague(50), trait(degrade, 1.5));
  }

  @override
  bool shouldRepaint(covariant _FiligraneAfRemote oldDelegate) => false;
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

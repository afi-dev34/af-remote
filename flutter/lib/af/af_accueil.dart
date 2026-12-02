import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/models/ab_model.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'af_journal.dart';
import 'af_style.dart';
import 'af_teletravail.dart';
import 'af_compte.dart';
import 'af_postes.dart';
import 'af_vignettes.dart';

/// Écran principal AF-Remote : barre d'icônes + tableau de bord (maquette « graphite et vert signal »).
/// Dessiné de zéro ; seules les données (postes, carnet, compte, connexion) viennent du moteur RustDesk.
class AfAccueil extends StatefulWidget {
  /// Bandeaux d'aide du moteur (autorisations macOS, installation du service…), affichés s'il y en a.
  final Widget bandeau;
  final SourceJournal journal;
  const AfAccueil({Key? key, required this.bandeau, required this.journal}) : super(key: key);

  @override
  State<AfAccueil> createState() => _AfAccueilState();
}

class _AfAccueilState extends State<AfAccueil> {
  /// 0 : tableau de bord ; 1 : postes et dossiers (listes complètes).
  int _vue = 0;
  String? _dossier;

  void _ouvrirPostes({String? dossier}) {
    setState(() {
      _dossier = dossier;
      _vue = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AfRail(
          vue: _vue,
          surVue: (v) => setState(() {
            _vue = v;
            _dossier = null;
          }),
        ),
        Container(width: 1, color: AfCouleurs.filet),
        Expanded(
          child: Container(
            decoration: const BoxDecoration(
              color: AfCouleurs.fond,
              gradient: RadialGradient(
                center: Alignment(-1.0, -1.2),
                radius: 1.4,
                colors: [Color(0x1422D3A6), Color(0x0022D3A6)],
              ),
            ),
            child: Column(
              children: [
                widget.bandeau,
                Expanded(
                  child: _vue == 0
                      ? _AfTableau(journal: widget.journal, ouvrirPostes: _ouvrirPostes)
                      : AfPostes(key: ValueKey(_dossier), dossierInitial: _dossier),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Barre d'icônes
// ---------------------------------------------------------------------------------------------------------------

class _AfRail extends StatelessWidget {
  final int vue;
  final ValueChanged<int> surVue;
  const _AfRail({required this.vue, required this.surVue});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 68,
      color: AfCouleurs.rail,
      child: Column(
        children: [
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset('assets/icon.png', width: 40, height: 40, fit: BoxFit.cover),
          ),
          const SizedBox(height: 22),
          _BoutonRail(
              icone: Icons.space_dashboard_outlined,
              libelle: 'Tableau de bord',
              actif: vue == 0,
              action: () => surVue(0)),
          _BoutonRail(
              icone: Icons.desktop_windows_outlined,
              libelle: 'Postes et dossiers',
              actif: vue == 1,
              action: () => surVue(1)),
          _BoutonRail(
              icone: Icons.tune_rounded,
              libelle: 'Réglages',
              actif: false,
              action: () => DesktopSettingPage.switch2page(SettingsTabKey.general)),
          const Spacer(),
          Obx(() {
            final nom = gFFI.userModel.displayNameOrUserName;
            final connecte = nom.trim().isNotEmpty;
            return Tooltip(
              message: connecte ? nom : 'Se connecter',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => DesktopSettingPage.switch2page(SettingsTabKey.account),
                child: AfAvatar(nom: nom, taille: 40, anneau: connecte, photo: gFFI.userModel.avatar.value),
              ),
            );
          }),
          const SizedBox(height: 18),
        ],
      ),
    );
  }
}

class _BoutonRail extends StatefulWidget {
  final IconData icone;
  final String libelle;
  final bool actif;
  final VoidCallback action;
  const _BoutonRail({required this.icone, required this.libelle, required this.actif, required this.action});

  @override
  State<_BoutonRail> createState() => _BoutonRailState();
}

class _BoutonRailState extends State<_BoutonRail> {
  bool _survol = false;
  @override
  Widget build(BuildContext context) {
    final fond = widget.actif
        ? AfCouleurs.signalFond
        : (_survol ? AfCouleurs.filet : Colors.transparent);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Tooltip(
        message: widget.libelle,
        waitDuration: const Duration(milliseconds: 400),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _survol = true),
          onExit: (_) => setState(() => _survol = false),
          child: GestureDetector(
            onTap: widget.action,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: fond, borderRadius: BorderRadius.circular(12)),
              child: Icon(widget.icone,
                  size: 21, color: widget.actif ? AfCouleurs.signal : AfCouleurs.discret),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Tableau de bord
// ---------------------------------------------------------------------------------------------------------------

class _AfTableau extends StatefulWidget {
  final SourceJournal journal;
  final void Function({String? dossier}) ouvrirPostes;
  const _AfTableau({required this.journal, required this.ouvrirPostes});

  @override
  State<_AfTableau> createState() => _AfTableauState();
}

class _AfTableauState extends State<_AfTableau> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    bind.mainLoadRecentPeers();
    VignettesFichiers.preparer().then((_) {
      if (mounted) setState(() {});
    });
    if (gFFI.userModel.isLogin) {
      gFFI.abModel.pullAb(force: ForcePullAb.listAndCurrent, quiet: true);
    }
    // État en ligne des postes affichés, rafraîchi régulièrement
    _minuteur = Timer.periodic(const Duration(seconds: 20), (_) => _demanderEnLigne());
    Future.delayed(const Duration(seconds: 1), _demanderEnLigne);
    _code.addListener(() => setState(() {}));
  }

  void _demanderEnLigne() {
    final ids = <String>{
      ...gFFI.recentPeersModel.peers.take(12).map((p) => p.id),
      ...gFFI.abModel.currentAbPeers.map((p) => p.id),
    };
    if (ids.isNotEmpty) bind.queryOnlines(ids: ids.toList());
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _prendreLaMain([String? id]) async {
    final code = (id ?? _code.text).replaceAll(' ', '').trim();
    if (code.isEmpty) {
      _focus.requestFocus();
      return;
    }
    // Poste de parc ouvert au télétravail : mot de passe personnel ou code par e-mail, sans demande d'accord
    final infos = await afInfosTeletravail(code);
    if (!mounted) return;
    if (infos != null) {
      final choix = await afFenetreTeletravail(context, code, infos);
      if (!mounted || choix == null) return;
      if (choix is AfEntreeAvecSecret) {
        connect(context, code, password: choix.secret);
        return;
      }
    }
    connect(context, code);
  }

  /// Poste déjà connu (récents ou carnet) correspondant au code saisi.
  Peer? _posteConnu(String saisie) {
    final code = saisie.replaceAll(' ', '');
    if (code.length < 6) return null;
    return gFFI.abModel.currentAbPeers.firstWhereOrNull((p) => p.id == code) ??
        gFFI.recentPeersModel.peers.firstWhereOrNull((p) => p.id == code);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final large = c.maxWidth > 980;
      final colonneGauche = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Recents(prendreLaMain: _prendreLaMain),
          const SizedBox(height: 26),
          _Decouverts(prendreLaMain: _prendreLaMain),
          const SizedBox(height: 26),
          _Dossiers(ouvrir: widget.ouvrirPostes),
        ],
      );
      return Padding(
        padding: const EdgeInsets.fromLTRB(34, 26, 34, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _entete(),
            const SizedBox(height: 22),
            _barreConnexion(),
            const SizedBox(height: 26),
            Expanded(
              child: large
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: SingleChildScrollView(child: colonneGauche)),
                        const SizedBox(width: 20),
                        SizedBox(width: 330, child: _PanneauJournal(source: widget.journal)),
                      ],
                    )
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          colonneGauche,
                          const SizedBox(height: 20),
                          SizedBox(height: 420, child: _PanneauJournal(source: widget.journal)),
                        ],
                      ),
                    ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: OnlineStatusWidget(),
            ),
          ],
        ),
      );
    });
  }

  Widget _entete() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Obx(() {
                final nom = gFFI.userModel.displayNameOrUserName;
                final date = afDateDuJour(DateTime.now());
                return Text(nom.isEmpty ? date : '$date · $nom, technicien',
                    style: afTexte(13, couleur: AfCouleurs.discret));
              }),
              const SizedBox(height: 6),
              Text('À qui donne-t-on un coup de main ?',
                  style: afTexte(30, poids: FontWeight.w700, titre: true, interligne: 1.1, espacement: -0.6)),
            ],
          ),
        ),
        const SizedBox(width: 18),
        const _CeMac(),
      ],
    );
  }

  Widget _barreConnexion() {
    final connu = _posteConnu(_code.text);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
      decoration: BoxDecoration(
        color: AfCouleurs.carte,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _focus.hasFocus ? AfCouleurs.signal.withOpacity(0.55) : AfCouleurs.bordFort),
        boxShadow: const [BoxShadow(color: Color(0x1422D3A6), spreadRadius: 4)],
      ),
      child: Row(
        children: [
          const Icon(Icons.desktop_windows_outlined, color: AfCouleurs.signal, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Focus(
              onFocusChange: (_) => setState(() {}),
              child: TextField(
                controller: _code,
                focusNode: _focus,
                autofocus: true,
                cursorColor: AfCouleurs.signal,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z _-]'))],
                onSubmitted: (_) => _prendreLaMain(),
                style: afTexte(26, poids: FontWeight.w600, titre: true, espacement: 2),
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  hintText: 'Code du poste',
                  hintStyle: afTexte(26, poids: FontWeight.w500, titre: true, couleur: const Color(0xFF4A5366)),
                ),
              ),
            ),
          ),
          if (connu != null)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Row(children: [
                _Point(enLigne: connu.online),
                const SizedBox(width: 8),
                Text(_nomPoste(connu), style: afTexte(12, couleur: AfCouleurs.discret)),
              ]),
            ),
          _BoutonSignal(libelle: 'Prendre la main', action: _prendreLaMain),
        ],
      ),
    );
  }
}

String _nomPoste(Peer p) {
  if (p.alias.trim().isNotEmpty) return p.alias.trim();
  if (p.hostname.trim().isNotEmpty) return p.hostname.trim();
  return afCode(p.id);
}

class _Point extends StatelessWidget {
  final bool enLigne;
  const _Point({required this.enLigne});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: enLigne ? AfCouleurs.signal : AfCouleurs.horsLigne,
        boxShadow: enLigne ? const [BoxShadow(color: Color(0x9922D3A6), blurRadius: 10)] : null,
      ),
    );
  }
}

class _BoutonSignal extends StatefulWidget {
  final String libelle;
  final VoidCallback action;
  const _BoutonSignal({required this.libelle, required this.action});
  @override
  State<_BoutonSignal> createState() => _BoutonSignalState();
}

class _BoutonSignalState extends State<_BoutonSignal> {
  bool _survol = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _survol = true),
      onExit: (_) => setState(() => _survol = false),
      child: GestureDetector(
        onTap: widget.action,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            color: _survol ? AfCouleurs.signalClair : AfCouleurs.signal,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(widget.libelle, style: afTexte(15, poids: FontWeight.w700, couleur: AfCouleurs.surSignal)),
            const SizedBox(width: 8),
            const Icon(Icons.arrow_forward_rounded, size: 18, color: AfCouleurs.surSignal),
          ]),
        ),
      ),
    );
  }
}

/// Encart « Ce Mac » : code et mot de passe de cet ordinateur (pour être dépanné soi-même).
class _CeMac extends StatelessWidget {
  const _CeMac();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: gFFI.serverModel,
      builder: (context, _) {
        final id = gFFI.serverModel.serverId.text;
        final mdp = gFFI.serverModel.serverPasswd.text;
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: afCarte(rayon: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const _Point(enLigne: true),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Ce Mac', style: afTexte(12, couleur: AfCouleurs.discret)),
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: id.replaceAll(' ', '')));
                  showToast(translate('Copied'));
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Text(afCode(id), style: afTexte(15, poids: FontWeight.w600, titre: true, espacement: 0.6)),
                ),
              ),
            ]),
            if (mdp.isNotEmpty && mdp != '-') ...[
              Container(width: 1, height: 30, color: AfCouleurs.bord, margin: const EdgeInsets.symmetric(horizontal: 14)),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Mot de passe', style: afTexte(12, couleur: AfCouleurs.discret)),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: mdp));
                    showToast(translate('Copied'));
                  },
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Text(mdp, style: afTexte(15, poids: FontWeight.w600, titre: true)),
                  ),
                ),
              ]),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Nouveau mot de passe',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.refresh_rounded, size: 18, color: AfCouleurs.discret),
                onPressed: () => bind.mainUpdateTemporaryPassword(),
              ),
            ],
          ]),
        );
      },
    );
  }
}

// --- Titre de section ---------------------------------------------------------------------------------------------

/// Sections pliables du tableau de bord : l'état est gardé dans les options locales (« af-pli-<clé> »).
final Map<String, RxBool> _plis = {};
/// Pliées par défaut tant que le technicien ne les a pas ouvertes.
const _pliesParDefaut = {'decouverts'};

RxBool _pli(String cle) => _plis.putIfAbsent(cle, () {
      final v = bind.mainGetLocalOption(key: 'af-pli-$cle');
      return RxBool(v == 'Y' || (v.isEmpty && _pliesParDefaut.contains(cle)));
    });

void _basculerPli(String cle) {
  final p = _pli(cle);
  p.value = !p.value;
  bind.mainSetLocalOption(key: 'af-pli-$cle', value: p.value ? 'Y' : 'N');
}

/// Contenu d'une section, replié en douceur quand la section est pliée.
Widget _repli(String cle, Widget contenu) => Obx(() => AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: _pli(cle).value ? const SizedBox(width: double.infinity) : contenu,
    ));

Widget _titreSection(String titre,
    {String? cle, String? detail, Widget? action, IconData? icone, Color couleur = AfCouleurs.signal}) {
  final entete = Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
    if (icone != null) ...[
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: couleur.withOpacity(0.14), borderRadius: BorderRadius.circular(8)),
        child: Icon(icone, size: 15, color: couleur),
      ),
      const SizedBox(width: 10),
    ],
    Text(titre, style: afTexte(17, poids: FontWeight.w600, titre: true)),
    if (cle != null) ...[
      const SizedBox(width: 6),
      Obx(() => AnimatedRotation(
            turns: _pli(cle).value ? -0.25 : 0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.expand_more_rounded, size: 20, color: AfCouleurs.discret),
          )),
    ],
  ]);
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      if (cle != null)
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _basculerPli(cle), child: entete),
        )
      else
        entete,
      if (detail != null) ...[
        const SizedBox(width: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(detail, style: afTexte(12, couleur: AfCouleurs.discret)),
        ),
      ],
      const Spacer(),
      if (action != null) action,
    ]),
  );
}

Widget _lien(String texte, VoidCallback action) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: action,
        child: Text(texte, style: afTexte(12, poids: FontWeight.w600, couleur: AfCouleurs.signal)),
      ),
    );

/// Grille à colonnes fixes (cartes de même largeur).
Widget _grille({required int colonnes, required double ecart, required List<Widget> enfants}) {
  return LayoutBuilder(builder: (context, c) {
    final n = c.maxWidth < 520 ? (colonnes > 2 ? 2 : colonnes) : colonnes;
    final largeur = (c.maxWidth - ecart * (n - 1)) / n;
    return Wrap(
      spacing: ecart,
      runSpacing: ecart,
      children: enfants.map((e) => SizedBox(width: largeur, child: e)).toList(),
    );
  });
}

// --- Découverts : postes AF-Remote / RustDesk du même réseau local ------------------------------------------------

class _Decouverts extends StatefulWidget {
  final void Function([String? id]) prendreLaMain;
  const _Decouverts({required this.prendreLaMain});
  @override
  State<_Decouverts> createState() => _DecouvertsState();
}

class _DecouvertsState extends State<_Decouverts> {
  bool _recherche = false;

  @override
  void initState() {
    super.initState();
    bind.mainLoadLanPeers();
    _chercher();
  }

  /// Annonce sur le réseau local ; les réponses arrivent en quelques secondes.
  Future<void> _chercher() async {
    if (_recherche) return;
    setState(() => _recherche = true);
    await bind.mainDiscover();
    await Future.delayed(const Duration(seconds: 3));
    await bind.mainLoadLanPeers();
    if (mounted) setState(() => _recherche = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: gFFI.lanPeersModel,
      builder: (context, _) {
        final postes = gFFI.lanPeersModel.peers.take(6).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titreSection('Découverts',
              cle: 'decouverts',
              icone: Icons.wifi_tethering_rounded,
              couleur: const Color(0xFF7CA3FF),
              detail: postes.isEmpty ? 'sur ce réseau' : 'ordinateurs AF-Remote sur ce réseau',
              action: _recherche
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.6, color: AfCouleurs.signal)),
                      const SizedBox(width: 8),
                      Text('Recherche…', style: afTexte(12, couleur: AfCouleurs.discret)),
                    ])
                  : _lien('Rechercher', _chercher)),
          _repli(
              'decouverts',
              postes.isEmpty
                  ? _Vide(
                      icone: Icons.wifi_find_rounded,
                      titre: _recherche ? 'Recherche des ordinateurs du réseau…' : 'Aucun ordinateur trouvé sur ce réseau',
                      texte: 'Seuls les ordinateurs du même réseau local où AF-Remote est ouvert apparaissent ici.',
                    )
                  : _grille(
                      colonnes: 3,
                      ecart: 12,
                      enfants:
                          postes.map((p) => _CartePoste(poste: p, action: () => widget.prendreLaMain(p.id))).toList(),
                    )),
        ]);
      },
    );
  }
}

// --- Récents ------------------------------------------------------------------------------------------------------

class _Recents extends StatelessWidget {
  final void Function([String? id]) prendreLaMain;
  const _Recents({required this.prendreLaMain});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: gFFI.recentPeersModel,
      builder: (context, _) {
        final postes = gFFI.recentPeersModel.peers.take(6).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titreSection('Récents', cle: 'recents', icone: Icons.history_rounded, detail: postes.isEmpty ? null : 'vos dernières prises en main'),
          _repli(
              'recents',
              postes.isEmpty
                  ? _Vide(
                      icone: Icons.history_rounded,
                      titre: 'Aucune prise en main pour l’instant',
                      texte: 'Saisissez le code d’un poste ci-dessus : il apparaîtra ici la prochaine fois.',
                    )
                  : _grille(
                      colonnes: 3,
                      ecart: 12,
                      enfants: postes.map((p) => _CartePoste(poste: p, action: () => prendreLaMain(p.id))).toList(),
                    )),
        ]);
      },
    );
  }
}

class _CartePoste extends StatefulWidget {
  final Peer poste;
  final VoidCallback action;
  const _CartePoste({required this.poste, required this.action});
  @override
  State<_CartePoste> createState() => _CartePosteState();
}

class _CartePosteState extends State<_CartePoste> {
  bool _survol = false;

  static List<Color> _teinte(String systeme) {
    final s = systeme.toLowerCase();
    if (s.contains('windows')) return const [Color(0xFF0F3D3E), Color(0xFF1F7A6E)];
    if (s.contains('mac')) return const [Color(0xFF3A2A1A), Color(0xFF8A5A2B)];
    if (s.contains('linux')) return const [Color(0xFF2A1E3D), Color(0xFF5B3F8A)];
    return const [Color(0xFF1E293B), Color(0xFF3B4C6B)];
  }

  static IconData _icone(String systeme) {
    final s = systeme.toLowerCase();
    if (s.contains('mac')) return Icons.laptop_mac_rounded;
    if (s.contains('linux')) return Icons.terminal_rounded;
    if (s.contains('android')) return Icons.phone_android_rounded;
    return Icons.desktop_windows_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.poste;
    final systeme = p.platform.isEmpty ? 'Poste' : p.platform;
    final vignette = VignettesFichiers.instance.lire(p.id);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _survol = true),
      onExit: (_) => setState(() => _survol = false),
      child: GestureDetector(
        onTap: widget.action,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          clipBehavior: Clip.antiAlias,
          decoration: afCarte(
            rayon: 14,
            fond: _survol ? AfCouleurs.carteSurvol : AfCouleurs.carte,
            bord: _survol ? AfCouleurs.signal.withOpacity(0.5) : AfCouleurs.bord,
          ).copyWith(boxShadow: [
            if (_survol) BoxShadow(color: AfCouleurs.signal.withOpacity(0.12), blurRadius: 24, spreadRadius: 1),
          ]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 120,
              child: Stack(fit: StackFit.expand, children: [
                if (vignette != null)
                  AnimatedScale(
                    scale: _survol ? 1.04 : 1,
                    duration: const Duration(milliseconds: 220),
                    child: Image.memory(vignette, fit: BoxFit.cover, gaplessPlayback: true),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: _teinte(systeme),
                      ),
                    ),
                    child: CustomPaint(
                      painter: _Trame(),
                      child: Center(child: Icon(_icone(systeme), size: 40, color: Colors.white.withOpacity(0.34))),
                    ),
                  ),
                // Fondu bas pour détacher la vignette du texte
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.55, 1],
                      colors: [Color(0x00000000), Color(0x99000000)],
                    ),
                  ),
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xB30D0F14), borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_icone(systeme), size: 12, color: AfCouleurs.texte),
                      const SizedBox(width: 5),
                      Text(_libelleSysteme(systeme), style: afTexte(10.5, poids: FontWeight.w600)),
                    ]),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: AnimatedOpacity(
                    opacity: _survol ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: AfCouleurs.signal, borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('Prendre la main',
                            style: afTexte(11, poids: FontWeight.w700, couleur: AfCouleurs.surSignal)),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_forward_rounded, size: 13, color: AfCouleurs.surSignal),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
              child: Row(children: [
                _Point(enLigne: p.online),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_nomPoste(p),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: afTexte(13, poids: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('${afCode(p.id)} · ${p.online ? 'en ligne' : 'hors ligne'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: afTexte(12, couleur: AfCouleurs.discret)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  static String _libelleSysteme(String s) {
    final b = s.toLowerCase();
    if (b.contains('windows')) return 'Windows';
    if (b.contains('mac')) return 'macOS';
    if (b.contains('linux')) return 'Linux';
    if (b.contains('android')) return 'Android';
    return 'Poste';
  }
}

/// Trame de points discrète sur les cartes sans vignette.
class _Trame extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withOpacity(0.07);
    for (double x = 8; x < size.width; x += 14) {
      for (double y = 8; y < size.height; y += 14) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// --- Dossiers -----------------------------------------------------------------------------------------------------

class _Dossiers extends StatelessWidget {
  final void Function({String? dossier}) ouvrir;
  const _Dossiers({required this.ouvrir});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!gFFI.userModel.isLogin) return const SizedBox.shrink();
      final postes = gFFI.abModel.currentAbPeers.toList();
      final dossiers = gFFI.abModel.currentAbTags.toList();
      final tuiles = <Widget>[
        for (final d in dossiers)
          _TuileDossier(
            nom: d,
            detail: () {
              final dedans = postes.where((p) => p.tags.contains(d)).toList();
              final enLigne = dedans.where((p) => p.online).length;
              if (dedans.isEmpty) return 'aucun poste';
              return '${dedans.length} poste${dedans.length > 1 ? 's' : ''} · $enLigne en ligne';
            }(),
            couleur: gFFI.abModel.getCurrentAbTagColor(d),
            action: () => ouvrir(dossier: d),
          ),
        _TuileDossier(
          nom: dossiers.isEmpty ? 'Créer un dossier' : 'Nouveau dossier',
          detail: 'ranger des postes',
          couleur: AfCouleurs.discret,
          ajout: true,
          action: () async {
            final nom = await afCreerDossier(context);
            if (nom != null) ouvrir(dossier: nom);
          },
        ),
      ];
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _titreSection('Dossiers',
            cle: 'dossiers',
            icone: Icons.folder_rounded,
            couleur: AfCouleurs.ambre,
            detail: postes.isEmpty ? null : '${postes.length} poste${postes.length > 1 ? 's' : ''} dans votre carnet',
            action: _lien('Tous les postes', () => ouvrir())),
        _repli('dossiers', _grille(colonnes: 4, ecart: 12, enfants: tuiles)),
      ]);
    });
  }
}

class _TuileDossier extends StatefulWidget {
  final String nom;
  final String detail;
  final Color couleur;
  final bool ajout;
  final VoidCallback action;
  const _TuileDossier(
      {required this.nom, required this.detail, required this.couleur, required this.action, this.ajout = false});
  @override
  State<_TuileDossier> createState() => _TuileDossierState();
}

class _TuileDossierState extends State<_TuileDossier> {
  bool _survol = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _survol = true),
      onExit: (_) => setState(() => _survol = false),
      child: GestureDetector(
        onTap: widget.action,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(14),
          decoration: afCarte(
            rayon: 14,
            fond: _survol ? AfCouleurs.carteSurvol : AfCouleurs.carte,
            bord: _survol ? widget.couleur.withOpacity(0.5) : AfCouleurs.bord,
          ).copyWith(
            gradient: widget.ajout
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [widget.couleur.withOpacity(0.10), AfCouleurs.carte],
                    stops: const [0, 0.6],
                  ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: widget.couleur.withOpacity(0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(widget.ajout ? Icons.create_new_folder_outlined : Icons.folder_outlined,
                  size: 18, color: widget.couleur),
            ),
            const SizedBox(height: 10),
            Text(widget.nom, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(13, poids: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(widget.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(12, couleur: AfCouleurs.discret)),
          ]),
        ),
      ),
    );
  }
}

// --- Temps d'intervention et journal ------------------------------------------------------------------------------

class _PanneauJournal extends StatefulWidget {
  final SourceJournal source;
  const _PanneauJournal({required this.source});
  @override
  State<_PanneauJournal> createState() => _PanneauJournalState();
}

class _PanneauJournalState extends State<_PanneauJournal> {
  JournalDuJour? _journal;
  bool _erreur = false;
  Timer? _minuteur;
  Worker? _surCompte;

  @override
  void initState() {
    super.initState();
    _charger();
    _minuteur = Timer.periodic(const Duration(seconds: 60), (_) => _charger());
    _surCompte = ever(gFFI.userModel.userName, (_) => _charger());
  }

  Future<void> _charger() async {
    if (!gFFI.userModel.isLogin) {
      if (mounted) setState(() => _journal = null);
      return;
    }
    try {
      final j = await widget.source.duJour();
      if (mounted) setState(() {
        _journal = j;
        _erreur = false;
      });
    } catch (_) {
      if (mounted) setState(() => _erreur = true);
    }
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    _surCompte?.dispose();
    super.dispose();
  }

  static String _mode(String? m) {
    switch (m) {
      case 'accepte':
        return 'accepté';
      case 'mot_de_passe_temporaire':
        return 'mot de passe';
      case 'sans_surveillance':
        return 'sans surveillance';
      case 'echange':
        return 'échange';
      default:
        return 'prise en main';
    }
  }

  @override
  Widget build(BuildContext context) {
    final connecte = gFFI.userModel.isLogin;
    final j = _journal;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: afCarte(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('Temps d’intervention', style: afTexte(17, poids: FontWeight.w600, titre: true)),
          const Spacer(),
          Text('aujourd’hui', style: afTexte(12, couleur: AfCouleurs.discret)),
        ]),
        const SizedBox(height: 14),
        Text(
          !connecte || (_erreur && j == null) ? '—' : (j == null ? '' : (j.totalSecondes == 0 ? '0 min' : afDuree(j.totalSecondes))),
          style: afTexte(44, poids: FontWeight.w700, titre: true, couleur: AfCouleurs.signal, interligne: 1),
        ),
        const SizedBox(height: 14),
        Container(height: 1, color: AfCouleurs.bord),
        const SizedBox(height: 14),
        Expanded(child: Align(alignment: Alignment.topCenter, child: _contenu(connecte, j))),
      ]),
    );
  }

  Widget _contenu(bool connecte, JournalDuJour? j) {
    if (!connecte) {
      return _Vide(
        icone: Icons.lock_outline_rounded,
        cadre: false,
        titre: 'Connectez-vous',
        texte: 'Votre temps d’intervention et votre journal s’affichent ici.',
        action: _lien('Se connecter', () => DesktopSettingPage.switch2page(SettingsTabKey.account)),
      );
    }
    if (_erreur && j == null) {
      return const _Vide(
        icone: Icons.cloud_off_rounded,
        cadre: false,
        titre: 'Journal indisponible',
        texte: 'La centrale ne répond pas pour le moment. Nouvel essai dans une minute.',
      );
    }
    if (j == null) return const SizedBox.shrink();
    if (j.interventions.isEmpty) {
      return const _Vide(
        icone: Icons.schedule_rounded,
        cadre: false,
        titre: 'Rien pour l’instant',
        texte: 'Chaque prise en main du jour s’ajoute ici, avec sa durée réelle.',
      );
    }
    return ListView.separated(
      itemCount: j.interventions.length,
      separatorBuilder: (_, __) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Divider(height: 1, color: AfCouleurs.filet),
      ),
      itemBuilder: (context, i) {
        final it = j.interventions[i];
        final heure = it.debut == null
            ? null
            : '${it.debut!.hour.toString().padLeft(2, '0')}:${it.debut!.minute.toString().padLeft(2, '0')}';
        final detail = [if (heure != null) heure, _mode(it.mode)].join(' · ');
        final note = (it.note ?? '').trim();
        final ticket = (it.ticket ?? '').trim();
        final vignette = VignettesFichiers.instance.lire(it.posteId);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: vignette != null
                ? Image.memory(vignette, width: 46, height: 32, fit: BoxFit.cover, gaplessPlayback: true)
                : Container(
                    width: 46,
                    height: 32,
                    color: AfCouleurs.filet,
                    child: const Icon(Icons.desktop_windows_rounded, size: 16, color: AfCouleurs.discret),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(it.posteNom ?? afCode(it.posteId),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(13, poids: FontWeight.w600)),
              const SizedBox(height: 1),
              Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(12, couleur: AfCouleurs.discret)),
              if (ticket.isNotEmpty || note.isNotEmpty) ...[
                const SizedBox(height: 5),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (ticket.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: AfCouleurs.signalFond, borderRadius: BorderRadius.circular(6)),
                      child: Text(ticket, style: afTexte(11, poids: FontWeight.w600, couleur: AfCouleurs.signalClair)),
                    ),
                  if (note.isNotEmpty)
                    Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(11.5, couleur: const Color(0xFFC7CEDA))),
                ]),
              ],
            ]),
          ),
          const SizedBox(width: 8),
          Text(
            it.enCours ? 'en cours' : (it.dureeSecondes == null ? '—' : afDuree(it.dureeSecondes!)),
            style: afTexte(13,
                poids: FontWeight.w600, titre: true, couleur: it.enCours ? AfCouleurs.signal : AfCouleurs.texte),
          ),
        ]);
      },
    );
  }
}

// --- État vide ----------------------------------------------------------------------------------------------------

class _Vide extends StatelessWidget {
  final IconData icone;
  final String titre;
  final String texte;
  final Widget? action;
  final bool cadre;
  const _Vide({required this.icone, required this.titre, required this.texte, this.action, this.cadre = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: cadre ? const EdgeInsets.symmetric(horizontal: 18, vertical: 20) : EdgeInsets.zero,
      decoration: cadre
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AfCouleurs.bord),
              color: AfCouleurs.carte.withOpacity(0.5),
            )
          : null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: AfCouleurs.signalFond, borderRadius: BorderRadius.circular(10)),
          child: Icon(icone, size: 19, color: AfCouleurs.signal),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titre, style: afTexte(13, poids: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(texte, style: afTexte(12, couleur: AfCouleurs.discret, interligne: 1.4)),
            if (action != null) ...[const SizedBox(height: 10), action!],
          ]),
        ),
      ]),
    );
  }
}

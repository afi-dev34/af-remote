import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' show gFFI, buildAvatarWidget;
import 'package:flutter_hbb/main.dart' show hideCmWindow;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'af_entraide.dart';
import 'af_poste_gere.dart' show AfDerniereIntervention;
import 'af_style.dart';

/// Côté poste (maquettes F, F bis, G et C) : la fenêtre du gestionnaire de connexions de RustDesk est remplacée par
/// la demande de prise en main, la bulle du technicien pendant la session et l'avis de fin.
///
/// Réglages lus sur le poste (posés par l'agent AF-Nexus, en administrateur) :
/// - `af-poste-gere` = `Y` : poste d'un cabinet sous contrat, droits fixés (cadenas) et phrase « sans surveillance en
///   secours » dans la demande.
class AfPoste extends ChangeNotifier {
  AfPoste._();
  static final AfPoste instance = AfPoste._();

  /// Délai pour répondre à une demande ; sans réponse, refus.
  static const delaiAccord = 60;

  /// Durée d'affichage de l'avis de fin.
  static const dureeAvisFin = Duration(seconds: 10);

  bool gere = false;
  final Map<int, DateTime> _debuts = {};
  final Map<int, DateTime> _demandes = {};
  final Set<int> _sansSurveillance = {};
  final Set<int> _avisVu = {};
  final Set<int> _arretesParPoste = {};
  /// Demandes reconnues par AF-Nexus comme venant d'un collègue du cabinet (entraide).
  final Map<int, AfCollegue> _collegues = {};
  /// Demandes reconnues par AF-Nexus comme venant d'un admin du parc (nom et avatar choisis dans AF-Nexus).
  final Map<int, AfAdmin> _admins = {};

  /// Nom envoyé par le poste pour un accès personnel (télétravail) : « [af-perso:moyen] Nom du collaborateur »
  /// (`AF_MARQUE_ACCES_PERSO` dans `src/server/connection.rs`).
  static final _marqueAccesPerso = RegExp(r'^\[af-perso(?::([a-z_]+))?\] ?');

  /// Accès personnel : (moyen, nom) ; null sinon.
  static (String?, String)? _lireAccesPerso(String nom) {
    final m = _marqueAccesPerso.firstMatch(nom);
    if (m == null) return null;
    return (m.group(1), nom.substring(m.end));
  }

  /// Accès personnels en cours (télétravail) : nom du collaborateur.
  final Map<int, String> _persos = {};

  /// Accès personnel (télétravail) : nom du collaborateur ; null sinon.
  String? accesPerso(Client c) => _persos[c.id];

  /// Nom à afficher : collègue reconnu, collaborateur en télétravail, sinon le nom envoyé par l'application.
  String nomDe(Client c) {
    final n = _collegues[c.id]?.nom ?? _admins[c.id]?.nom ?? _persos[c.id];
    if (n != null) return n;
    return _lireAccesPerso(c.name)?.$2 ?? c.name;
  }
  bool bulleOuverte = false;
  AfFin? fin;
  Timer? _minuteurFin;

  Future<void> chargerReglages() async {
    gere = (await bind.mainGetOption(key: 'af-poste-gere')) == 'Y';
    notifyListeners();
  }

  // Points d'accroche appelés par ServerModel.

  /// Nouvelle connexion. Déjà autorisée à l'arrivée = entrée par le mot de passe du poste (sans surveillance).
  void arrivee(Client c, {required bool nouvelle}) {
    if (!nouvelle) return;
    final perso = _lireAccesPerso(c.name);
    if (perso != null) {
      // Télétravail : le collaborateur travaille sur son propre poste, écran masqué ; ni avis « sans surveillance »,
      // ni intervention d'AF Informatique. Noté dans le journal des accès d'AF-Nexus.
      _persos[c.id] = perso.$2;
      afSignalerJournal('teletravail_debut', moyen: perso.$1);
      _debuts[c.id] = DateTime.now();
      bulleOuverte = false;
      _annulerFin();
      return;
    }
    if (c.authorized) {
      _debuts[c.id] = DateTime.now();
      _sansSurveillance.add(c.id);
      bulleOuverte = true; // l'avis « sans surveillance » doit se voir
      // Un admin du parc peut aussi entrer sans surveillance : l'avis doit dire qui il est
      if (gere) _reconnaitre(c);
    } else {
      _demandes[c.id] = DateTime.now();
      if (gere) _reconnaitre(c);
    }
    _annulerFin();
  }

  /// Poste géré : la demande vient-elle d'un collègue qui a cliqué « Prendre la main » dans sa vitrine, ou d'un admin
  /// du parc depuis AF-Nexus ? Une seconde tentative couvre une annonce arrivée à la centrale juste après la demande.
  Future<void> _reconnaitre(Client c) async {
    final monCode = await bind.mainGetMyId();
    for (final attente in [Duration.zero, const Duration(seconds: 2)]) {
      if (attente > Duration.zero) await Future.delayed(attente);
      if (c.disconnected) return;
      final (collegue, admin) = await afReconnaitreDemandeur(monCode, c.peerId);
      if (c.disconnected) return;
      if (collegue != null) {
        _collegues[c.id] = collegue;
      } else if (admin != null) {
        _admins[c.id] = admin;
      } else {
        continue;
      }
      notifyListeners();
      return;
    }
  }

  AfCollegue? collegue(Client c) => _collegues[c.id];

  /// Admin du parc reconnu par AF-Nexus ; null sinon.
  AfAdmin? admin(Client c) => _admins[c.id];

  void acceptee(Client c) {
    _debuts[c.id] = DateTime.now();
    _demandes.remove(c.id);
    bulleOuverte = false;
    if (_collegues.containsKey(c.id)) afSignalerJournal('aide_acceptee', demandeur: c.peerId);
  }

  /// `delai` : personne n'a répondu dans le temps imparti.
  void refusee(Client c, {bool delai = false}) {
    _demandes.remove(c.id);
    if (_collegues.remove(c.id) != null) afSignalerJournal('aide_refusee', demandeur: c.peerId, delai: delai);
  }

  /// Session terminée (par le technicien ou par le poste) : avis de fin pendant 10 s.
  void depart(Client c) {
    _demandes.remove(c.id);
    final debut = _debuts.remove(c.id);
    final sansSurveillance = _sansSurveillance.remove(c.id);
    _avisVu.remove(c.id);
    final parPoste = _arretesParPoste.remove(c.id);
    final collegue = _collegues.remove(c.id);
    final admin = _admins.remove(c.id);
    final perso = _persos.remove(c.id);
    if (perso != null) afSignalerJournal('teletravail_fin');
    if (collegue != null && c.authorized) afSignalerJournal('aide_fin', demandeur: c.peerId);
    if (!c.authorized || debut == null) return;
    // Dernière intervention affichée dans la fenêtre d'AF-Remote du poste (transparence) : ni l'aide d'un collègue
    // ni un accès personnel (télétravail) n'en sont
    if (collegue == null && perso == null && admin == null) AfDerniereIntervention.noter(_prenom(c.name), DateTime.now().difference(debut));
    fin = AfFin(
        nom: _prenom(collegue?.nom ?? admin?.nom ?? perso ?? c.name),
        entraide: collegue != null,
        accesPerso: perso != null,
        duree: DateTime.now().difference(debut),
        parPoste: parPoste,
        sansSurveillance: sansSurveillance);
    _minuteurFin?.cancel();
    _minuteurFin = Timer(dureeAvisFin, () {
      fin = null;
      notifyListeners();
      final restants = gFFI.serverModel.clients.where((c) => !c.disconnected);
      if (restants.isEmpty) {
        hideCmWindow();
        if (gFFI.serverModel.tabController.state.value.tabs.isEmpty) windowManager.close();
      }
    });
  }

  /// true tant que l'avis de fin s'affiche : la fenêtre ne doit pas se masquer ni se fermer.
  bool get retenirFenetre => fin != null;

  void _annulerFin() {
    _minuteurFin?.cancel();
    _minuteurFin = null;
    fin = null;
  }

  DateTime? debut(Client c) => _debuts[c.id];
  DateTime? demande(Client c) => _demandes[c.id];
  bool estSansSurveillance(Client c) => _sansSurveillance.contains(c.id);
  bool avisAVoir(Client c) => estSansSurveillance(c) && !_avisVu.contains(c.id);

  void avisCompris(Client c) {
    _avisVu.add(c.id);
    bulleOuverte = false;
    notifyListeners();
  }

  void basculerBulle() {
    bulleOuverte = !bulleOuverte;
    notifyListeners();
  }

  void arreter(Client c) {
    _arretesParPoste.add(c.id);
    bind.cmCloseConnection(connId: c.id);
  }

  /// Cadre de la fenêtre selon l'état affiché (taille, position) : aussi utilisé par showCmWindow.
  AfCadre cadre(List<Client> clients) {
    final vivants = clients.where((c) => !c.disconnected).toList();
    if (vivants.any((c) => !c.authorized)) return const AfCadre(Size(460, 640), Alignment.center);
    final actif = vivants.where((c) => c.authorized).premier;
    if (actif != null) {
      if (avisAVoir(actif)) return const AfCadre(Size(340, 236), Alignment.topRight);
      return bulleOuverte
          ? const AfCadre(Size(320, 196), Alignment.topRight)
          : const AfCadre(Size(214, 64), Alignment.topRight);
    }
    return const AfCadre(Size(360, 92), Alignment.topRight);
  }

  AfCadre? _dernierCadre;

  Future<void> appliquerCadre(AfCadre c, {bool force = false}) async {
    if (!force && _dernierCadre == c) return;
    _dernierCadre = c;
    await windowManager.setSizeAlignment(c.taille, c.alignement);
  }
}

class AfFin {
  final String nom;
  final Duration duree;
  final bool parPoste;
  final bool sansSurveillance;
  /// Aide d'un collègue (pas une intervention d'AF Informatique).
  final bool entraide;
  /// Accès personnel du collaborateur (télétravail).
  final bool accesPerso;
  const AfFin(
      {required this.nom,
      required this.duree,
      required this.parPoste,
      required this.sansSurveillance,
      this.entraide = false,
      this.accesPerso = false});
}

class AfCadre {
  final Size taille;
  final Alignment alignement;
  const AfCadre(this.taille, this.alignement);

  @override
  bool operator ==(Object other) => other is AfCadre && other.taille == taille && other.alignement == alignement;

  @override
  int get hashCode => Object.hash(taille, alignement);
}

extension _Premier<T> on Iterable<T> {
  T? get premier => isEmpty ? null : first;
}

/// « Alexandre Villemin » → « Alexandre ».
String _prenom(String nom) {
  final n = nom.trim();
  if (n.isEmpty) return 'Le technicien';
  return n.split(RegExp(r'\s+')).first;
}

/// Ce qu'affiche la fenêtre du gestionnaire de connexions.
class AfFenetrePoste extends StatefulWidget {
  const AfFenetrePoste({super.key});

  @override
  State<AfFenetrePoste> createState() => _AfFenetrePosteState();
}

class _AfFenetrePosteState extends State<AfFenetrePoste> {
  @override
  void initState() {
    super.initState();
    AfPoste.instance.chargerReglages();
  }

  @override
  Widget build(BuildContext context) {
    final serveur = Provider.of<ServerModel>(context);
    return ChangeNotifierProvider.value(
      value: AfPoste.instance,
      child: Consumer<AfPoste>(builder: (context, poste, _) {
        final vivants = serveur.clients.where((c) => !c.disconnected).toList();
        WidgetsBinding.instance.addPostFrameCallback((_) => poste.appliquerCadre(poste.cadre(serveur.clients)));
        final enAttente = vivants.where((c) => !c.authorized).premier;
        final actif = vivants.where((c) => c.authorized).premier;
        final Widget contenu;
        if (enAttente != null) {
          contenu = _Demande(key: ValueKey('demande-${enAttente.id}'), client: enAttente, gere: poste.gere);
        } else if (actif != null) {
          contenu = _Bulle(key: ValueKey('bulle-${actif.id}'), client: actif);
        } else if (poste.fin != null) {
          contenu = _AvisFin(fin: poste.fin!);
        } else {
          contenu = const SizedBox.shrink();
        }
        return Container(color: AfCouleurs.carte, child: contenu);
      }),
    );
  }
}

/// « Admin du parc informatique · Cabinet Exemple »
String _libelleAdmin(AfAdmin a) => a.cabinet == null ? 'Admin de votre parc informatique' : 'Admin du parc informatique · ${a.cabinet}';

/// Photo du technicien (venue de son compte) ou ses initiales.
class _Avatar extends StatelessWidget {
  final Client client;
  final double taille;
  final Color anneau;
  final double epaisseur;
  const _Avatar({required this.client, required this.taille, required this.anneau, this.epaisseur = 2});

  @override
  Widget build(BuildContext context) {
    // Collègue reconnu : ses initiales (pas de photo de compte AF-Remote)
    final collegue = AfPoste.instance.collegue(client);
    final admin = AfPoste.instance.admin(client);
    final perso = AfPoste.instance.accesPerso(client);
    final nom = AfPoste.instance.nomDe(client);
    final initiales = Center(
        child: Text(afInitiales(nom).isEmpty ? 'AF' : afInitiales(nom),
            style: afTexte(taille * 0.33, poids: FontWeight.w600, titre: true, couleur: Colors.white)));
    return Container(
      width: taille,
      height: taille,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(colors: [Color(0xFF334155), Color(0xFF64748B)]),
        boxShadow: [BoxShadow(color: anneau, spreadRadius: epaisseur)],
      ),
      // Photo envoyée par l'application du technicien : image intégrée (data:image/…) ou adresse web.
      child: collegue != null || perso != null
          ? initiales
          : admin != null
              // Admin du parc : photo ou logo choisi dans AF-Nexus, posé sur fond blanc sans être coupé
              ? (admin.avatar == null
                  ? initiales
                  : ClipOval(
                      child: Container(
                          color: Colors.white,
                          padding: EdgeInsets.all(taille * 0.08),
                          child: Image.network(admin.avatar!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => initiales))))
              : (buildAvatarWidget(avatar: client.avatar, size: taille, fallback: initiales) ?? initiales),
    );
  }
}

/// Glisser la fenêtre à la souris.
Widget _deplacable(Widget enfant) =>
    GestureDetector(behavior: HitTestBehavior.translucent, onPanStart: (_) => windowManager.startDragging(), child: enfant);

class _IconeAfRemote extends StatelessWidget {
  static const taille = 22.0;
  const _IconeAfRemote();

  @override
  Widget build(BuildContext context) => Container(
        width: taille,
        height: taille,
        decoration: BoxDecoration(color: AfCouleurs.signal, borderRadius: BorderRadius.circular(taille * 0.32)),
        child: Icon(Icons.arrow_forward_rounded, size: taille * 0.66, color: AfCouleurs.surSignal),
      );
}

ButtonStyle _bouton(Color fond, Color texte, {Color? bord}) => TextButton.styleFrom(
      backgroundColor: fond,
      foregroundColor: texte,
      minimumSize: const Size(0, 44),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: bord == null ? BorderSide.none : BorderSide(color: bord)),
    );

// MARK: Demande (F et F bis)

class _Demande extends StatefulWidget {
  final Client client;
  final bool gere;
  const _Demande({super.key, required this.client, required this.gere});

  @override
  State<_Demande> createState() => _DemandeState();
}

class _DemandeState extends State<_Demande> {
  Timer? _minuteur;
  int _restant = AfPoste.delaiAccord;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    final depuis = AfPoste.instance.demande(widget.client) ?? DateTime.now();
    _restant = AfPoste.delaiAccord - DateTime.now().difference(depuis).inSeconds;
    _minuteur = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _restant -= 1);
      if (_restant <= 0) _repondre(false);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _repondre(bool accord) {
    _minuteur?.cancel();
    final c = widget.client;
    if (!accord) AfPoste.instance.refusee(c, delai: _restant <= 0);
    gFFI.serverModel.sendLoginResponse(c, accord);
  }

  void _droit(String nom, bool valeur) {
    final c = widget.client;
    bind.cmSwitchPermission(connId: c.id, name: nom, enabled: valeur);
    setState(() {
      switch (nom) {
        case 'keyboard':
          c.keyboard = valeur;
        case 'file':
          c.file = valeur;
        case 'clipboard':
          c.clipboard = valeur;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.client;
    final restant = _restant.clamp(0, AfPoste.delaiAccord);
    final collegue = AfPoste.instance.collegue(c);
    final admin = AfPoste.instance.admin(c);
    final prenom = _prenom(collegue?.nom ?? admin?.nom ?? c.name);
    // Collègue : jamais de « sans surveillance », la demande est refusée sans réponse
    final secours = widget.gere && collegue == null;
    return Focus(
      focusNode: _focus,
      onKeyEvent: (_, e) {
        // Aucun bouton par défaut : Entrée ne fait rien, Échap refuse.
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
          _repondre(false);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(children: [
        _deplacable(Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const BoxDecoration(color: AfCouleurs.fond, border: Border(bottom: BorderSide(color: AfCouleurs.bord))),
          child: Row(children: [
            const _IconeAfRemote(),
            const SizedBox(width: 10),
            Text('AF-Remote', style: afTexte(13, poids: FontWeight.w600, titre: true)),
            const Spacer(),
            Text(collegue != null ? 'Demande d\'un collègue' : 'Demande de prise en main', style: afTexte(12, couleur: AfCouleurs.discret)),
          ]),
        )),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
            child: Column(children: [
              SizedBox(
                width: 92,
                height: 92,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox(
                    width: 88,
                    height: 88,
                    child: CircularProgressIndicator(
                      value: restant / AfPoste.delaiAccord,
                      strokeWidth: 4,
                      backgroundColor: AfCouleurs.bord,
                      valueColor: const AlwaysStoppedAnimation(AfCouleurs.signal),
                    ),
                  ),
                  _Avatar(client: c, taille: 72, anneau: Colors.transparent, epaisseur: 0),
                ]),
              ),
              const SizedBox(height: 14),
              Text(
                  collegue != null
                      ? '${collegue.nom} souhaite voir et utiliser votre écran pour vous aider'
                      : admin != null
                          ? '${admin.nom} souhaite prendre la main sur cet ordinateur'
                          : '$prenom souhaite prendre la main sur cet ordinateur',
                  textAlign: TextAlign.center,
                  style: afTexte(21, poids: FontWeight.w700, titre: true, interligne: 1.2)),
              const SizedBox(height: 8),
              Text(
                  collegue != null
                      ? (collegue.detail.isEmpty ? 'Collègue de votre cabinet' : 'Collègue · ${collegue.detail}')
                      : admin != null
                          ? _libelleAdmin(admin)
                          : 'Technicien AF Informatique',
                  textAlign: TextAlign.center,
                  style: afTexte(13, couleur: const Color(0xFFC7CEDA))),
              const SizedBox(height: 16),
              widget.gere ? _droitsFixes() : _droitsModifiables(c),
              const Spacer(),
              Row(children: [
                Expanded(
                  flex: 10,
                  child: TextButton(
                    onPressed: () => _repondre(false),
                    style: _bouton(Colors.transparent, AfCouleurs.texte, bord: AfCouleurs.bordFort),
                    child: Text('Refuser', style: afTexte(14, poids: FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 14,
                  child: TextButton(
                    onPressed: () => _repondre(true),
                    style: _bouton(AfCouleurs.signal, AfCouleurs.surSignal),
                    child: Text('Accepter', style: afTexte(14, poids: FontWeight.w700, couleur: AfCouleurs.surSignal)),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Text.rich(
                TextSpan(children: secours
                    ? [
                        const TextSpan(text: 'Sans réponse dans '),
                        TextSpan(text: '$restant s', style: afTexte(12, poids: FontWeight.w700)),
                        TextSpan(
                            text: admin != null
                                ? ', $prenom pourra intervenir\nsans votre accord, comme l\'a réglé votre cabinet. Vous serez prévenu.'
                                : ', AF Informatique pourra intervenir\nsans votre accord, comme le prévoit votre contrat. '
                                    'Vous serez prévenu.'),
                      ]
                    : [
                        const TextSpan(text: 'Sans réponse, la demande est refusée dans '),
                        TextSpan(text: '$restant s', style: afTexte(12, poids: FontWeight.w700)),
                      ]),
                textAlign: TextAlign.center,
                style: afTexte(12, couleur: AfCouleurs.discret, interligne: 1.5),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _droitsFixes() {
    Widget ligne(String t) => SizedBox(
          height: 28,
          child: Row(children: [
            const Icon(Icons.check_rounded, size: 15, color: AfCouleurs.signal),
            const SizedBox(width: 8),
            Expanded(child: Text(t, style: afTexte(13))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: afCarte(rayon: 14, fond: Colors.transparent),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Il pourra', style: afTexte(12, couleur: AfCouleurs.discret)),
          const Spacer(),
          const Icon(Icons.lock_outline_rounded, size: 13, color: AfCouleurs.discret),
          const SizedBox(width: 5),
          Text('Réglé par votre contrat AF Informatique', style: afTexte(12, couleur: AfCouleurs.discret)),
        ]),
        const SizedBox(height: 4),
        ligne('Voir votre écran, utiliser la souris et le clavier'),
        ligne('Échanger des fichiers et copier-coller'),
        ligne('Redémarrer cet ordinateur si besoin'),
      ]),
    );
  }

  Widget _droitsModifiables(Client c) {
    Widget ligne(String t, {bool? valeur, String? nom}) => SizedBox(
          height: 34,
          child: Row(children: [
            Expanded(child: Text(t, style: afTexte(13))),
            if (valeur == null)
              Text('toujours', style: afTexte(12, couleur: AfCouleurs.discret))
            else
              Checkbox(
                value: valeur,
                activeColor: AfCouleurs.signal,
                checkColor: AfCouleurs.surSignal,
                side: const BorderSide(color: AfCouleurs.bordFort, width: 1.5),
                onChanged: (v) => _droit(nom!, v ?? false),
              ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Il pourra', style: afTexte(12, couleur: AfCouleurs.discret)),
      const SizedBox(height: 2),
      ligne('Voir votre écran'),
      ligne('Utiliser la souris et le clavier', valeur: c.keyboard, nom: 'keyboard'),
      ligne('Échanger des fichiers', valeur: c.file, nom: 'file'),
      ligne('Copier-coller entre vos deux écrans', valeur: c.clipboard, nom: 'clipboard'),
    ]);
  }
}

// MARK: Bulle pendant la session (C, G1)

class _Bulle extends StatefulWidget {
  final Client client;
  const _Bulle({super.key, required this.client});

  @override
  State<_Bulle> createState() => _BulleState();
}

class _BulleState extends State<_Bulle> {
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    _minuteur = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  String get _chrono {
    final d = DateTime.now().difference(AfPoste.instance.debut(widget.client) ?? DateTime.now());
    String deux(int n) => n.toString().padLeft(2, '0');
    return '${deux(d.inHours)}:${deux(d.inMinutes % 60)}:${deux(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final poste = AfPoste.instance;
    final c = widget.client;
    final sansSurveillance = poste.estSansSurveillance(c);
    final couleur = sansSurveillance ? AfCouleurs.ambre : AfCouleurs.signal;
    final collegue = poste.collegue(c);
    final admin = poste.admin(c);
    final perso = poste.accesPerso(c);
    final prenom = _prenom(poste.nomDe(c));

    final reduite = _deplacable(InkWell(
      onTap: poste.basculerBulle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
        child: Row(children: [
          _Avatar(client: c, taille: 40, anneau: couleur),
          const SizedBox(width: 12),
          Text(_chrono, style: afTexte(16, poids: FontWeight.w700, titre: true, couleur: couleur)),
        ]),
      ),
    ));
    if (!poste.bulleOuverte && !poste.avisAVoir(c)) {
      return Tooltip(
          message: perso != null
              ? 'Accès personnel de $perso (télétravail)'
              : collegue != null
                  ? '$prenom, votre collègue, vous aide sur cet ordinateur'
                  : admin != null
                      ? '${admin.nom}, admin de votre parc informatique, intervient sur cet ordinateur'
                      : '$prenom, AF Informatique, intervient sur cet ordinateur',
          child: reduite);
    }

    final avis = poste.avisAVoir(c);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _deplacable(Row(children: [
          _Avatar(client: c, taille: 48, anneau: couleur, epaisseur: 3),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(avis ? '$prenom est connecté à cet ordinateur' : prenom,
                  style: afTexte(14, poids: FontWeight.w700), maxLines: 2),
              Text(
                  perso != null
                      ? 'Accès personnel · télétravail, écran du bureau masqué'
                      : collegue != null
                      ? (collegue.detail.isEmpty ? 'Collègue de votre cabinet' : 'Collègue · ${collegue.detail}')
                      : admin != null
                          ? (sansSurveillance ? 'Admin du parc · accès sans surveillance, sans demande d\'accord' : _libelleAdmin(admin))
                      : sansSurveillance
                          ? 'AF Informatique · accès sans surveillance, sans demande d\'accord'
                          : 'Technicien AF Informatique',
                  style: afTexte(12, couleur: AfCouleurs.discret, interligne: 1.4)),
            ]),
          ),
          if (!avis)
            IconButton(
              onPressed: poste.basculerBulle,
              tooltip: 'Réduire',
              icon: const Icon(Icons.close_fullscreen_rounded, size: 16, color: AfCouleurs.discret),
            ),
        ])),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: AfCouleurs.fond, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Text(perso != null ? 'Accès en cours' : collegue != null ? 'Aide en cours' : 'Intervention en cours',
                style: afTexte(12, couleur: AfCouleurs.discret)),
            const Spacer(),
            Text(_chrono, style: afTexte(18, poids: FontWeight.w700, titre: true, couleur: couleur, espacement: .5)),
          ]),
        ),
        const Spacer(),
        Row(children: [
          if (avis) ...[
            Expanded(
              child: TextButton(
                onPressed: () => poste.avisCompris(c),
                style: _bouton(Colors.transparent, AfCouleurs.texte, bord: AfCouleurs.bordFort),
                child: Text('Compris', style: afTexte(13, poids: FontWeight.w600)),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: TextButton(
              onPressed: () => poste.arreter(c),
              style: _bouton(const Color(0xFFF43F5E), Colors.white),
              child: Text('Arrêter', style: afTexte(13, poids: FontWeight.w600, couleur: Colors.white)),
            ),
          ),
        ]),
      ]),
    );
  }
}

// MARK: Fin (G3)

class _AvisFin extends StatelessWidget {
  final AfFin fin;
  const _AvisFin({required this.fin});

  @override
  Widget build(BuildContext context) {
    final minutes = fin.duree.inMinutes;
    final duree = minutes < 1 ? 'moins d\'une minute' : afDuree(fin.duree.inSeconds);
    return _deplacable(Padding(
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(color: AfCouleurs.signalFond, shape: BoxShape.circle),
          child: const Icon(Icons.check_rounded, color: AfCouleurs.signal, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fin.parPoste ? 'Prise en main arrêtée' : '${fin.nom} a terminé',
                style: afTexte(14, poids: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('${fin.accesPerso ? 'Accès personnel' : fin.entraide ? 'Aide' : 'Prise en main'} de $duree · plus personne n\'a accès à cet ordinateur',
                style: afTexte(12, couleur: AfCouleurs.discret, interligne: 1.35), maxLines: 2),
          ]),
        ),
      ]),
    ));
  }
}

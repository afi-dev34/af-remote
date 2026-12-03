import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/models/ab_model.dart' show ForcePullAb;
import 'package:flutter_hbb/common/widgets/login.dart' show loginDialog;
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'af_style.dart';
import 'af_vignettes.dart';

/// Écran « Postes et dossiers » : les dossiers à gauche, les postes du dossier choisi à droite.
/// Les dossiers sont les étiquettes du carnet d'adresses (rangé sur la centrale, par technicien) ;
/// un poste peut être dans plusieurs dossiers.
class AfPostes extends StatefulWidget {
  final String? dossierInitial;
  const AfPostes({super.key, this.dossierInitial});

  @override
  State<AfPostes> createState() => _AfPostesState();
}

/// Sélection de la colonne de gauche.
const _tous = '\u0000tous';
const _recents = '\u0000recents';
const _sansDossier = '\u0000sans';

const _palette = [
  AfCouleurs.signal,
  AfCouleurs.ambre,
  Color(0xFF7CA3FF),
  Color(0xFFF472B6),
  Color(0xFFA78BFA),
  Color(0xFF38BDF8),
];

class _AfPostesState extends State<AfPostes> {
  late String _choix = widget.dossierInitial ?? _tous;
  final _recherche = TextEditingController();
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    if (gFFI.userModel.isLogin) gFFI.abModel.pullAb(force: ForcePullAb.listAndCurrent, quiet: true);
    bind.mainLoadRecentPeers();
    VignettesFichiers.preparer().then((_) {
      if (mounted) setState(() {});
    });
    _recherche.addListener(() => setState(() {}));
    _minuteur = Timer.periodic(const Duration(seconds: 20), (_) => _demanderEnLigne());
    Future.delayed(const Duration(milliseconds: 800), _demanderEnLigne);
  }

  void _demanderEnLigne() {
    final ids = <String>{
      ...gFFI.abModel.currentAbPeers.map((p) => p.id),
      ...gFFI.recentPeersModel.peers.take(30).map((p) => p.id),
    };
    if (ids.isNotEmpty) bind.queryOnlines(ids: ids.toList());
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    _recherche.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 26, 34, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _entete(),
        const SizedBox(height: 22),
        Expanded(
          child: Obx(() {
            if (!gFFI.userModel.isLogin) return _nonConnecte();
            // Lu ici pour que la liste suive aussi les changements du carnet
            gFFI.abModel.currentAbPeers.length;
            gFFI.abModel.currentAbTags.length;
            return ListenableBuilder(
              listenable: gFFI.recentPeersModel,
              builder: (context, _) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 250, child: _colonneDossiers()),
                const SizedBox(width: 20),
                Expanded(child: _listePostes()),
              ]),
            );
          }),
        ),
      ]),
    );
  }

  // --- En-tête ----------------------------------------------------------------------------------------------------

  Widget _entete() {
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Vos postes, rangés par client', style: afTexte(13, couleur: AfCouleurs.discret)),
          const SizedBox(height: 6),
          Text('Postes et dossiers',
              style: afTexte(30, poids: FontWeight.w700, titre: true, interligne: 1.1, espacement: -0.6)),
        ]),
      ),
      SizedBox(
        width: 280,
        child: TextField(
          controller: _recherche,
          style: afTexte(14),
          cursorColor: AfCouleurs.signal,
          decoration: _champ('Rechercher un poste, un code…', icone: Icons.search_rounded),
        ),
      ),
      const SizedBox(width: 10),
      AfBouton(
          libelle: 'Ajouter un poste',
          icone: Icons.add_rounded,
          principal: true,
          action: () => afAjouterPoste(context, dossier: _dossierReel)),
    ]);
  }

  String? get _dossierReel => _choix.startsWith('\u0000') ? null : _choix;

  Widget _nonConnecte() {
    return Center(
      child: Container(
        width: 460,
        padding: const EdgeInsets.all(28),
        decoration: afCarte(),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.folder_shared_outlined, size: 40, color: AfCouleurs.signal),
          const SizedBox(height: 14),
          Text('Connectez-vous pour retrouver vos postes',
              textAlign: TextAlign.center, style: afTexte(18, poids: FontWeight.w600, titre: true)),
          const SizedBox(height: 6),
          Text('Vos dossiers et vos postes sont gardés sur la centrale AF-Remote, avec votre compte technicien.',
              textAlign: TextAlign.center, style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.45)),
          const SizedBox(height: 18),
          AfBouton(libelle: 'Se connecter', icone: Icons.login_rounded, principal: true, action: () => loginDialog()),
        ]),
      ),
    );
  }

  // --- Colonne des dossiers ---------------------------------------------------------------------------------------

  Widget _colonneDossiers() {
    final ab = gFFI.abModel;
    final postes = ab.currentAbPeers.toList();
    final dossiers = ab.currentAbTags.toList();
    final recents = gFFI.recentPeersModel.peers;
    return Container(
      decoration: afCarte(),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _ligneDossier(_tous, 'Tous les postes', Icons.devices_rounded, AfCouleurs.texte, postes.length),
        _ligneDossier(_recents, 'Récents', Icons.history_rounded, AfCouleurs.texte, recents.length),
        _ligneDossier(_sansDossier, 'Sans dossier', Icons.inbox_outlined, AfCouleurs.discret,
            postes.where((p) => p.tags.isEmpty).length),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 16, 10, 8),
          child: Text('DOSSIERS', style: afTexte(11, poids: FontWeight.w600, couleur: AfCouleurs.horsLigne, espacement: 1)),
        ),
        Expanded(
          child: dossiers.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text('Aucun dossier. Créez-en un par client ou par site.',
                      style: afTexte(12.5, couleur: AfCouleurs.discret, interligne: 1.45)),
                )
              : ListView(children: [
                  for (final d in dossiers)
                    _ligneDossier(d, d, Icons.folder_rounded, ab.getCurrentAbTagColor(d),
                        postes.where((p) => p.tags.contains(d)).length,
                        menu: true),
                ]),
        ),
        const SizedBox(height: 8),
        AfBouton(
          libelle: 'Nouveau dossier',
          icone: Icons.create_new_folder_outlined,
          action: () async {
            final nom = await afCreerDossier(context);
            if (nom != null && mounted) setState(() => _choix = nom);
          },
        ),
      ]),
    );
  }

  Widget _ligneDossier(String cle, String nom, IconData icone, Color couleur, int nombre, {bool menu = false}) {
    final choisi = _choix == cle;
    return _Survol(builder: (survol) {
      return GestureDetector(
        onTap: () => setState(() => _choix = cle),
        child: Container(
          height: 38,
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            color: choisi ? AfCouleurs.signalFond : (survol ? AfCouleurs.filet : Colors.transparent),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(children: [
            Icon(icone, size: 17, color: couleur),
            const SizedBox(width: 10),
            Expanded(
              child: Text(nom,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: afTexte(13.5,
                      poids: choisi ? FontWeight.w600 : FontWeight.w500,
                      couleur: choisi ? AfCouleurs.texte : const Color(0xFFC7CEDA))),
            ),
            if (menu && (survol || choisi))
              _MenuAf(entrees: [
                _EntreeMenu('Renommer', Icons.edit_outlined, () => _renommerDossier(cle)),
                _EntreeMenu('Changer la couleur', Icons.palette_outlined, () => _colorerDossier(cle)),
                _EntreeMenu('Supprimer le dossier', Icons.delete_outline_rounded, () => _supprimerDossier(cle),
                    danger: true),
              ])
            else
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text('$nombre', style: afTexte(12, couleur: AfCouleurs.horsLigne)),
              ),
          ]),
        ),
      );
    });
  }

  Future<void> _renommerDossier(String ancien) async {
    final nouveau = await afDemanderTexte(context,
        titre: 'Renommer le dossier', libelle: 'Nom du dossier', valeur: ancien, bouton: 'Renommer');
    if (nouveau == null || nouveau == ancien) return;
    if (gFFI.abModel.currentAbTags.contains(nouveau)) {
      showToast('Un dossier porte déjà ce nom.');
      return;
    }
    await gFFI.abModel.renameTag(ancien, nouveau);
    if (mounted && _choix == ancien) setState(() => _choix = nouveau);
  }

  Future<void> _colorerDossier(String dossier) async {
    final couleur = await showDialog<Color>(
      context: context,
      builder: (ctx) => AfDialogue(
        titre: 'Couleur du dossier',
        contenu: Wrap(spacing: 12, runSpacing: 12, children: [
          for (final c in _palette)
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(ctx).pop(c),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: gFFI.abModel.getCurrentAbTagColor(dossier).value == c.value
                          ? AfCouleurs.texte
                          : Colors.transparent,
                      width: 2),
                ),
              ),
            ),
        ]),
        actions: [AfBouton(libelle: 'Annuler', action: () => Navigator.of(ctx).pop())],
      ),
    );
    if (couleur != null) await gFFI.abModel.setTagColor(dossier, couleur);
  }

  Future<void> _supprimerDossier(String dossier) async {
    final ok = await afConfirmer(context,
        titre: 'Supprimer « $dossier » ?',
        texte: 'Les postes rangés dedans restent dans votre carnet, dans « Sans dossier » s\'ils n\'en ont pas d\'autre.',
        bouton: 'Supprimer le dossier');
    if (!ok) return;
    await gFFI.abModel.deleteTag(dossier);
    if (mounted && _choix == dossier) setState(() => _choix = _tous);
  }

  // --- Liste des postes -------------------------------------------------------------------------------------------

  Widget _listePostes() {
    final ab = gFFI.abModel;
    final filtre = _recherche.text.trim().toLowerCase().replaceAll(' ', '');
    final List<Peer> source;
    final bool depuisRecents = _choix == _recents;
    if (_choix == _tous) {
      source = ab.currentAbPeers.toList();
    } else if (depuisRecents) {
      source = gFFI.recentPeersModel.peers.toList();
    } else if (_choix == _sansDossier) {
      source = ab.currentAbPeers.where((p) => p.tags.isEmpty).toList();
    } else {
      source = ab.currentAbPeers.where((p) => p.tags.contains(_choix)).toList();
    }
    final postes = source.where((p) {
      if (filtre.isEmpty) return true;
      return '${p.id} ${p.alias} ${p.hostname} ${p.username}'.toLowerCase().replaceAll(' ', '').contains(filtre);
    }).toList()
      ..sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        return _nom(a).toLowerCase().compareTo(_nom(b).toLowerCase());
      });

    final titre = switch (_choix) {
      _tous => 'Tous les postes',
      _recents => 'Récents',
      _sansDossier => 'Sans dossier',
      _ => _choix,
    };
    return Container(
      decoration: afCarte(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 14, 12),
          child: Row(children: [
            if (_dossierReel != null) ...[
              Icon(Icons.folder_rounded, size: 20, color: ab.getCurrentAbTagColor(_choix)),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(titre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: afTexte(18, poids: FontWeight.w600, titre: true)),
            ),
            Text('${postes.length} poste${postes.length > 1 ? 's' : ''} · ${postes.where((p) => p.online).length} en ligne',
                style: afTexte(12.5, couleur: AfCouleurs.discret)),
          ]),
        ),
        const Divider(height: 1, color: AfCouleurs.filet),
        Expanded(
          child: postes.isEmpty
              ? _videListe(depuisRecents)
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: postes.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, indent: 20, endIndent: 20, color: AfCouleurs.filet),
                  itemBuilder: (_, i) => _LignePoste(
                    poste: postes[i],
                    dansCarnet: ab.currentAbPeers.any((p) => p.id == postes[i].id),
                  ),
                ),
        ),
      ]),
    );
  }

  Widget _videListe(bool recents) {
    final recherche = _recherche.text.trim().isNotEmpty;
    final dossier = _dossierReel;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(recherche ? Icons.search_off_rounded : Icons.folder_open_rounded,
              size: 38, color: AfCouleurs.signal.withOpacity(0.6)),
          const SizedBox(height: 12),
          Text(
              recherche
                  ? 'Aucun poste ne correspond'
                  : recents
                      ? 'Aucune prise en main récente'
                      : dossier != null
                          ? 'Ce dossier est vide'
                          : 'Aucun poste pour l\'instant',
              style: afTexte(16, poids: FontWeight.w600, titre: true)),
          const SizedBox(height: 6),
          Text(
              recherche
                  ? 'Essayez avec le code, le nom du poste ou celui de l\'utilisateur.'
                  : dossier != null
                      ? 'Ajoutez un poste par son code, ou rangez-y un poste de « Récents » avec « Ranger dans… ».'
                      : 'Ajoutez un poste par son code pour le retrouver ici.',
              textAlign: TextAlign.center,
              style: afTexte(13, couleur: AfCouleurs.discret, interligne: 1.45)),
          if (!recherche && !recents) ...[
            const SizedBox(height: 16),
            AfBouton(
                libelle: dossier != null ? 'Ajouter un poste à ce dossier' : 'Ajouter un poste',
                icone: Icons.add_rounded,
                principal: true,
                action: () => afAjouterPoste(context, dossier: dossier)),
          ],
        ]),
      ),
    );
  }
}

String _nom(Peer p) {
  if (p.alias.trim().isNotEmpty) return p.alias.trim();
  if (p.hostname.trim().isNotEmpty) return p.hostname.trim();
  return afCode(p.id);
}

/// Une ligne de poste : état, nom, code, dossiers ; « Prendre la main » et menu au survol.
class _LignePoste extends StatelessWidget {
  final Peer poste;
  final bool dansCarnet;
  const _LignePoste({required this.poste, required this.dansCarnet});

  @override
  Widget build(BuildContext context) {
    final p = poste;
    final details = [
      afCode(p.id),
      if (p.hostname.isNotEmpty && p.alias.trim().isNotEmpty) p.hostname,
      if (p.username.isNotEmpty) p.username,
      if (p.platform.isNotEmpty) p.platform,
    ].join(' · ');
    return _Survol(builder: (survol) {
      return GestureDetector(
        onDoubleTap: () => connect(context, p.id),
        child: Container(
          color: survol ? AfCouleurs.carteSurvol : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Row(children: [
            if (VignettesFichiers.instance.lire(p.id) case final vignette?)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(vignette, width: 58, height: 38, fit: BoxFit.cover, gaplessPlayback: true),
              )
            else
            Container(
              width: 58,
              height: 38,
              decoration: BoxDecoration(color: AfCouleurs.filet, borderRadius: BorderRadius.circular(8)),
              child: Icon(
                  p.platform.toLowerCase().contains('mac') ? Icons.laptop_mac_rounded : Icons.desktop_windows_rounded,
                  size: 19,
                  color: p.online ? AfCouleurs.signal : AfCouleurs.horsLigne),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: p.online ? AfCouleurs.signal : AfCouleurs.horsLigne),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(_nom(p),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(14, poids: FontWeight.w600)),
                  ),
                ]),
                const SizedBox(height: 3),
                Text(details,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: afTexte(12, couleur: AfCouleurs.discret)),
              ]),
            ),
            const SizedBox(width: 12),
            if (dansCarnet)
              Wrap(spacing: 6, children: [
                for (final t in p.tags.map((e) => e.toString()).take(3)) _Pastille(t),
              ])
            else
              Text('pas dans le carnet', style: afTexte(11.5, couleur: AfCouleurs.horsLigne)),
            const SizedBox(width: 12),
            AnimatedOpacity(
              opacity: survol ? 1 : 0,
              duration: const Duration(milliseconds: 140),
              child: AfBouton(
                  libelle: 'Prendre la main', principal: true, compact: true, action: () => connect(context, p.id)),
            ),
            const SizedBox(width: 6),
            _MenuAf(entrees: [
              _EntreeMenu('Ranger dans…', Icons.drive_file_move_outline, () => afRangerPoste(context, p)),
              if (dansCarnet) _EntreeMenu('Renommer', Icons.edit_outlined, () => _renommer(context)),
              _EntreeMenu('Copier le code', Icons.copy_rounded, () {
                Clipboard.setData(ClipboardData(text: p.id));
                showToast('Code copié');
              }),
              if (dansCarnet)
                _EntreeMenu('Retirer du carnet', Icons.delete_outline_rounded, () => _retirer(context), danger: true),
            ]),
          ]),
        ),
      );
    });
  }

  Future<void> _renommer(BuildContext context) async {
    final nom = await afDemanderTexte(context,
        titre: 'Renommer le poste',
        libelle: 'Nom affiché (le code ${afCode(poste.id)} ne change pas)',
        valeur: poste.alias.isNotEmpty ? poste.alias : poste.hostname,
        bouton: 'Renommer');
    if (nom != null) await gFFI.abModel.changeAlias(id: poste.id, alias: nom);
  }

  Future<void> _retirer(BuildContext context) async {
    final ok = await afConfirmer(context,
        titre: 'Retirer ${_nom(poste)} ?',
        texte: 'Le poste disparaît de votre carnet et de ses dossiers. Vous pourrez toujours le joindre par son code.',
        bouton: 'Retirer');
    if (ok) await gFFI.abModel.deletePeers([poste.id]);
  }
}

class _Pastille extends StatelessWidget {
  final String dossier;
  const _Pastille(this.dossier);
  @override
  Widget build(BuildContext context) {
    final c = gFFI.abModel.getCurrentAbTagColor(dossier);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
      child: Text(dossier, style: afTexte(11, poids: FontWeight.w600, couleur: c)),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Actions partagées (aussi utilisées par le tableau de bord)

/// Demande un nom puis crée le dossier (couleur choisie dans la palette). Renvoie le nom, ou null si annulé.
Future<String?> afCreerDossier(BuildContext context) async {
  final nom = await afDemanderTexte(context,
      titre: 'Nouveau dossier',
      libelle: 'Nom du dossier (client, site, service…)',
      valeur: '',
      bouton: 'Créer le dossier');
  if (nom == null) return null;
  final ab = gFFI.abModel;
  if (ab.currentAbTags.contains(nom)) return nom;
  final ok = await ab.addTags([nom]);
  if (!ok) {
    showToast('Le dossier n\'a pas pu être créé.');
    return null;
  }
  await ab.setTagColor(nom, _palette[(ab.currentAbTags.length - 1) % _palette.length]);
  return nom;
}

/// Ajoute un poste au carnet par son code, avec un nom et des dossiers.
Future<void> afAjouterPoste(BuildContext context, {String? dossier, String code = '', String nom = ''}) async {
  final champCode = TextEditingController(text: code);
  final champNom = TextEditingController(text: nom);
  final choisis = <String>{if (dossier != null) dossier};
  String? erreur;
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, maj) {
      Future<void> valider() async {
        final id = champCode.text.replaceAll(' ', '').trim();
        if (id.isEmpty) {
          maj(() => erreur = 'Saisissez le code du poste.');
          return;
        }
        final ab = gFFI.abModel;
        final existant = ab.currentAbPeers.firstWhereOrNull((p) => p.id == id);
        if (existant != null) {
          await ab.changeTagForPeers([id], {...existant.tags.map((e) => e.toString()), ...choisis}.toList());
          if (champNom.text.trim().isNotEmpty) await ab.changeAlias(id: id, alias: champNom.text.trim());
        } else {
          final err = await ab.addIdToCurrent(id, champNom.text.trim(), '', choisis.toList(), '');
          if (err != null) {
            maj(() => erreur = err);
            return;
          }
        }
        if (ctx.mounted) Navigator.of(ctx).pop();
      }

      return AfDialogue(
        titre: 'Ajouter un poste',
        contenu: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _libelle('Code AF-Remote du poste'),
          TextField(
            controller: champCode,
            autofocus: code.isEmpty,
            style: afTexte(18, poids: FontWeight.w600, titre: true, espacement: 1.5),
            cursorColor: AfCouleurs.signal,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z _-]'))],
            decoration: _champ('482 615 903'),
          ),
          const SizedBox(height: 14),
          _libelle('Nom affiché (facultatif)'),
          TextField(
            controller: champNom,
            autofocus: code.isNotEmpty,
            style: afTexte(14),
            cursorColor: AfCouleurs.signal,
            decoration: _champ('Accueil-PC2, iMac de Julie…'),
            onSubmitted: (_) => valider(),
          ),
          const SizedBox(height: 14),
          _libelle('Dossiers'),
          _ChoixDossiers(choisis: choisis, maj: () => maj(() {})),
          if (erreur != null) ...[
            const SizedBox(height: 10),
            Text(erreur!, style: afTexte(12.5, couleur: AfCouleurs.ambre)),
          ],
        ]),
        actions: [
          AfBouton(libelle: 'Annuler', action: () => Navigator.of(ctx).pop()),
          AfBouton(libelle: 'Ajouter', principal: true, action: valider),
        ],
      );
    }),
  );
  champCode.dispose();
  champNom.dispose();
}

/// Choisit les dossiers d'un poste (l'ajoute au carnet s'il n'y est pas encore, par exemple depuis « Récents »).
Future<void> afRangerPoste(BuildContext context, Peer poste) async {
  final ab = gFFI.abModel;
  final existant = ab.currentAbPeers.firstWhereOrNull((p) => p.id == poste.id);
  final choisis = <String>{...(existant?.tags ?? const []).map((e) => e.toString())};
  final valide = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, maj) => AfDialogue(
        titre: 'Ranger ${_nom(poste)}',
        sousTitre: 'Un poste peut être dans plusieurs dossiers.',
        contenu: _ChoixDossiers(choisis: choisis, maj: () => maj(() {})),
        actions: [
          AfBouton(libelle: 'Annuler', action: () => Navigator.of(ctx).pop(false)),
          AfBouton(libelle: 'Enregistrer', principal: true, action: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    ),
  );
  if (valide != true) return;
  if (existant != null) {
    await ab.changeTagForPeers([poste.id], choisis.toList());
  } else {
    final err = await ab.addIdToCurrent(poste.id, poste.alias.isNotEmpty ? poste.alias : poste.hostname, '', choisis.toList(), '');
    if (err != null) showToast(err);
  }
}

/// Cases à cocher des dossiers, avec création d'un dossier sur place.
class _ChoixDossiers extends StatelessWidget {
  final Set<String> choisis;
  final VoidCallback maj;
  const _ChoixDossiers({required this.choisis, required this.maj});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final dossiers = gFFI.abModel.currentAbTags.toList();
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final d in dossiers)
          _Survol(builder: (survol) {
            final oui = choisis.contains(d);
            final c = gFFI.abModel.getCurrentAbTagColor(d);
            return GestureDetector(
              onTap: () {
                oui ? choisis.remove(d) : choisis.add(d);
                maj();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: oui ? c.withOpacity(0.16) : (survol ? AfCouleurs.carteSurvol : AfCouleurs.fond),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: oui ? c.withOpacity(0.7) : AfCouleurs.bordFort),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(oui ? Icons.check_rounded : Icons.folder_outlined, size: 15, color: oui ? c : AfCouleurs.discret),
                  const SizedBox(width: 7),
                  Text(d, style: afTexte(13, poids: FontWeight.w600, couleur: oui ? AfCouleurs.texte : const Color(0xFFC7CEDA))),
                ]),
              ),
            );
          }),
        _Survol(builder: (survol) {
          return GestureDetector(
            onTap: () async {
              final nom = await afCreerDossier(context);
              if (nom != null) {
                choisis.add(nom);
                maj();
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: survol ? AfCouleurs.carteSurvol : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AfCouleurs.bordFort),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.add_rounded, size: 15, color: AfCouleurs.signal),
                const SizedBox(width: 6),
                Text('Nouveau dossier', style: afTexte(13, poids: FontWeight.w600, couleur: AfCouleurs.signal)),
              ]),
            ),
          );
        }),
      ]);
    });
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Composants AF-Remote réutilisables : boutons, fenêtres, menus

class AfBouton extends StatelessWidget {
  final String libelle;
  final IconData? icone;
  final bool principal;
  final bool danger;
  final bool compact;
  final VoidCallback? action;
  const AfBouton(
      {super.key,
      required this.libelle,
      this.icone,
      this.principal = false,
      this.danger = false,
      this.compact = false,
      required this.action});

  @override
  Widget build(BuildContext context) {
    final fond = danger ? const Color(0xFFF43F5E) : (principal ? AfCouleurs.signal : AfCouleurs.carteSurvol);
    final texte = danger ? Colors.white : (principal ? AfCouleurs.surSignal : AfCouleurs.texte);
    final style = ElevatedButton.styleFrom(
      elevation: 0,
      backgroundColor: fond,
      foregroundColor: texte,
      disabledBackgroundColor: AfCouleurs.carte,
      side: principal || danger ? null : const BorderSide(color: AfCouleurs.bordFort),
      minimumSize: Size(0, compact ? 32 : 40),
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(compact ? 8 : 10)),
      textStyle: afTexte(compact ? 12 : 13, poids: FontWeight.w600),
    );
    return icone == null
        ? ElevatedButton(onPressed: action, style: style, child: Text(libelle))
        : ElevatedButton.icon(onPressed: action, style: style, icon: Icon(icone, size: 17), label: Text(libelle));
  }
}

/// Fenêtre AF-Remote (graphite, titre Space Grotesk, boutons en bas à droite).
class AfDialogue extends StatelessWidget {
  final String titre;
  final String? sousTitre;
  final Widget contenu;
  final List<Widget> actions;
  const AfDialogue({super.key, required this.titre, this.sousTitre, required this.contenu, required this.actions});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AfCouleurs.carte,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AfCouleurs.bordFort)),
      child: SizedBox(
        width: 460,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(titre, style: afTexte(20, poids: FontWeight.w700, titre: true)),
            if (sousTitre != null) ...[
              const SizedBox(height: 4),
              Text(sousTitre!, style: afTexte(13, couleur: AfCouleurs.discret)),
            ],
            const SizedBox(height: 18),
            contenu,
            const SizedBox(height: 22),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 10), actions[i]],
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Demande un texte (nom de dossier, de poste…). Renvoie null si annulé ou vide.
Future<String?> afDemanderTexte(BuildContext context,
    {required String titre, required String libelle, required String valeur, required String bouton}) async {
  final champ = TextEditingController(text: valeur);
  final res = await showDialog<String>(
    context: context,
    builder: (ctx) {
      void valider() => Navigator.of(ctx).pop(champ.text.trim());
      return AfDialogue(
        titre: titre,
        contenu: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _libelle(libelle),
          TextField(
            controller: champ,
            autofocus: true,
            style: afTexte(15),
            cursorColor: AfCouleurs.signal,
            decoration: _champ(''),
            onSubmitted: (_) => valider(),
          ),
        ]),
        actions: [
          AfBouton(libelle: 'Annuler', action: () => Navigator.of(ctx).pop()),
          AfBouton(libelle: bouton, principal: true, action: valider),
        ],
      );
    },
  );
  champ.dispose();
  return (res == null || res.isEmpty) ? null : res;
}

Future<bool> afConfirmer(BuildContext context,
    {required String titre, required String texte, required String bouton}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AfDialogue(
      titre: titre,
      contenu: Text(texte, style: afTexte(13.5, couleur: const Color(0xFFC7CEDA), interligne: 1.5)),
      actions: [
        AfBouton(libelle: 'Annuler', action: () => Navigator.of(ctx).pop(false)),
        AfBouton(libelle: bouton, danger: true, action: () => Navigator.of(ctx).pop(true)),
      ],
    ),
  );
  return ok == true;
}

Widget _libelle(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(t, style: afTexte(12, poids: FontWeight.w600, couleur: const Color(0xFFC7CEDA))),
    );

InputDecoration _champ(String indice, {IconData? icone}) => InputDecoration(
      hintText: indice,
      hintStyle: afTexte(14, couleur: AfCouleurs.horsLigne),
      prefixIcon: icone == null ? null : Icon(icone, size: 18, color: AfCouleurs.discret),
      filled: true,
      fillColor: AfCouleurs.fond,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AfCouleurs.bordFort)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AfCouleurs.signal)),
    );

class _EntreeMenu {
  final String libelle;
  final IconData icone;
  final VoidCallback action;
  final bool danger;
  _EntreeMenu(this.libelle, this.icone, this.action, {this.danger = false});
}

class _MenuAf extends StatelessWidget {
  final List<_EntreeMenu> entrees;
  const _MenuAf({required this.entrees});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: '',
      color: AfCouleurs.carte,
      elevation: 12,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AfCouleurs.bordFort)),
      icon: const Icon(Icons.more_horiz_rounded, size: 18, color: AfCouleurs.discret),
      splashRadius: 16,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 200),
      onSelected: (i) => entrees[i].action(),
      itemBuilder: (_) => [
        for (var i = 0; i < entrees.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 38,
            child: Row(children: [
              Icon(entrees[i].icone, size: 17, color: entrees[i].danger ? const Color(0xFFF43F5E) : AfCouleurs.discret),
              const SizedBox(width: 10),
              Text(entrees[i].libelle,
                  style: afTexte(13, couleur: entrees[i].danger ? const Color(0xFFF43F5E) : AfCouleurs.texte)),
            ]),
          ),
      ],
    );
  }
}

/// Petit utilitaire : reconstruit son contenu selon le survol de la souris.
class _Survol extends StatefulWidget {
  final Widget Function(bool survol) builder;
  const _Survol({required this.builder});
  @override
  State<_Survol> createState() => _SurvolState();
}

class _SurvolState extends State<_Survol> {
  bool _survol = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _survol = true),
        onExit: (_) => setState(() => _survol = false),
        child: widget.builder(_survol),
      );
}

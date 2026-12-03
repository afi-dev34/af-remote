import 'dart:convert';

/// Mot de passe « sans surveillance » d'un poste remis par AF-Nexus au lancement de la prise en main
/// (`af-remote://connect/<code>?secours=…`). Il ne sert PAS à entrer tout de suite : la demande d'accord part d'abord ;
/// il est gardé en mémoire de la fenêtre de session (jamais enregistré) pour le bouton « Sans surveillance ».
class AfSecours {
  static final Map<String, String> _parPoste = {};

  /// « 257089601@serveur?key=… » → « 257089601 ».
  static String _cle(String id) => id.split(RegExp(r'[@?/]')).first.replaceAll(' ', '');

  static void noter(String? id, String? motDePasse) {
    if (id == null || motDePasse == null || motDePasse.isEmpty) return;
    _parPoste[_cle(id)] = motDePasse;
  }

  /// Note le mot de passe et rend l'identifiant (pratique au moment de construire la page de session).
  static String noterEt(String id, dynamic motDePasse) {
    noter(id, motDePasse is String ? motDePasse : null);
    return id;
  }

  static String? pour(String id) => _parPoste[_cle(id)];
}

/// À qui s'adresse le technicien, remis par AF-Nexus avec la prise en main
/// (`af-remote://connect/<code>?poste=…&cabinet=…&collab=…&fonction=…&tel=…`) : affiché pendant l'attente de l'accord.
/// Gardé en mémoire de la fenêtre de session seulement.
class AfPresentation {
  final String? poste;
  final String? cabinet;
  final String? collaborateur;
  final String? fonction;
  final String? telephone;
  /// Aide d'un collègue (vitrine d'un poste de parc) : pas de mot de passe ni de « sans surveillance », seulement l'accord.
  final bool entraide;
  /// Prise en main par un admin du parc (lancée par AF-Nexus avec `?nexus=`) : comme un collaborateur, jamais de
  /// ticket ni de fenêtre « Intervention terminée » ; seul un technicien AF Informatique crée des tickets.
  final bool admin;

  const AfPresentation(
      {this.poste, this.cabinet, this.collaborateur, this.fonction, this.telephone, this.entraide = false, this.admin = false});

  static final Map<String, AfPresentation> _parPoste = {};

  /// Texte court et sans retour à la ligne (le lien vient d'une autre application).
  static String? _texte(dynamic v) {
    if (v is! String) return null;
    final t = v.replaceAll(RegExp(r'[\u0000-\u001f]'), ' ').trim();
    if (t.isEmpty) return null;
    return t.length > 100 ? t.substring(0, 100) : t;
  }

  /// Depuis les paramètres du lien ; null si rien d'utile.
  static AfPresentation? depuis(Map<String, dynamic> p) {
    final a = AfPresentation(
      poste: _texte(p['poste']),
      cabinet: _texte(p['cabinet']),
      collaborateur: _texte(p['collab']),
      fonction: _texte(p['fonction']),
      telephone: _texte(p['tel']),
      entraide: p['entraide'] == '1',
      admin: p['admin'] == '1' || (p['nexus'] is String && (p['nexus'] as String).isNotEmpty),
    );
    return a.poste == null && a.cabinet == null && a.collaborateur == null && !a.admin ? null : a;
  }

  Map<String, String> versParametres() => {
        if (poste != null) 'poste': poste!,
        if (cabinet != null) 'cabinet': cabinet!,
        if (collaborateur != null) 'collab': collaborateur!,
        if (fonction != null) 'fonction': fonction!,
        if (telephone != null) 'tel': telephone!,
        if (entraide) 'entraide': '1',
        if (admin) 'admin': '1',
      };

  /// « Marie Dupont · Secrétariat »
  String? get titre => collaborateur == null ? null : [collaborateur, fonction].whereType<String>().join(' · ');

  /// « Cabinet Exemple · Accueil 1 · 01 23 45 67 89 »
  String get detail => [cabinet, poste, telephone].whereType<String>().join(' · ');

  String get initiales {
    final mots = (collaborateur ?? poste ?? '').split(' ').where((m) => m.isNotEmpty).take(2);
    return mots.map((m) => m.substring(0, 1).toUpperCase()).join();
  }

  /// Note la présentation (JSON des paramètres) et rend l'identifiant (comme `AfSecours.noterEt`).
  static String noterEt(String id, dynamic json) {
    if (json is String && json.isNotEmpty) {
      try {
        final p = jsonDecode(json);
        if (p is Map<String, dynamic>) {
          final a = depuis(p);
          if (a != null) _parPoste[AfSecours._cle(id)] = a;
        }
      } catch (_) {}
    }
    return id;
  }

  static AfPresentation? pour(String id) => _parPoste[AfSecours._cle(id)];
}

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

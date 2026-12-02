import 'dart:convert';

import 'package:flutter_hbb/common.dart' show getHttpHeaders;
import 'package:flutter_hbb/models/platform_model.dart';

import '../utils/http_service.dart' as http;

/// Une prise en main vue par le technicien (lue sur la centrale AF-Remote).
class InterventionDuJour {
  final String posteId;
  final String? posteNom;
  final String? technicien;
  final String? mode;
  final String? note;
  final String? ticket;
  final DateTime? debut;
  final int? dureeSecondes;
  final bool enCours;

  InterventionDuJour.fromJson(Map<String, dynamic> j)
      : posteId = (j['poste']?['id'] ?? '').toString(),
        posteNom = j['poste']?['nom'] as String?,
        technicien = j['technicien']?['nom'] as String?,
        mode = j['mode'] as String?,
        note = j['note'] as String?,
        ticket = j['ticket'] as String?,
        debut = DateTime.tryParse((j['debut'] ?? '').toString())?.toLocal(),
        dureeSecondes = (j['dureeSecondes'] as num?)?.toInt(),
        enCours = j['enCours'] == true;
}

class JournalDuJour {
  final int totalSecondes;
  final List<InterventionDuJour> interventions;
  const JournalDuJour(this.totalSecondes, this.interventions);
}

/// Port : d'où vient le journal du technicien connecté.
abstract class SourceJournal {
  /// Interventions depuis minuit (heure locale). Lève une exception si la centrale ne répond pas.
  Future<JournalDuJour> duJour();
}

/// Implémentation : centrale AF-Remote, `GET /api/af/journal` avec le jeton de session de l'application.
class SourceJournalCentrale implements SourceJournal {
  @override
  Future<JournalDuJour> duJour() async {
    final maintenant = DateTime.now();
    final minuit = DateTime(maintenant.year, maintenant.month, maintenant.day).toUtc().toIso8601String();
    final serveur = await bind.mainGetApiServer();
    final reponse = await http.get(
        Uri.parse('$serveur/api/af/journal?depuis=${Uri.encodeQueryComponent(minuit)}'),
        headers: getHttpHeaders());
    if (reponse.statusCode != 200) {
      throw Exception('Centrale : réponse ${reponse.statusCode}');
    }
    final corps = jsonDecode(utf8.decode(reponse.bodyBytes)) as Map<String, dynamic>;
    final liste = (corps['interventions'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(InterventionDuJour.fromJson)
        .toList();
    return JournalDuJour((corps['totalSecondes'] as num?)?.toInt() ?? 0, liste);
  }
}

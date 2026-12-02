import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

/// Direction artistique AF-Remote « graphite et vert signal » (maquette proposition 2).
/// Les écrans AF-Remote n'utilisent que ces couleurs et ces styles, jamais les composants visuels de RustDesk.
class AfCouleurs {
  static const fond = Color(0xFF0D0F14);
  static const rail = Color(0xFF0A0C10);
  static const carte = Color(0xFF151922);
  static const carteSurvol = Color(0xFF1A1F2A);
  static const bord = Color(0xFF242A36);
  static const bordFort = Color(0xFF2E3646);
  static const filet = Color(0xFF1C212B);
  static const texte = Color(0xFFE8ECF3);
  static const discret = Color(0xFF8A94A6);
  static const signal = Color(0xFF22D3A6);
  static const signalClair = Color(0xFF5EEAC4);
  static const signalFond = Color(0xFF1A2A26);
  static const ambre = Color(0xFFF5A524);
  static const horsLigne = Color(0xFF5B6474);
  static const surSignal = Color(0xFF0D0F14);
}

/// Polices intégrées : Inter (texte) et Space Grotesk (titres, chiffres).
/// Ce sont des polices variables : le poids passe aussi par l'axe « wght ».
TextStyle afTexte(double taille,
    {FontWeight poids = FontWeight.w400,
    Color couleur = AfCouleurs.texte,
    bool titre = false,
    double? interligne,
    double? espacement}) {
  return TextStyle(
    fontFamily: titre ? 'AfGrotesk' : 'AfInter',
    fontSize: taille,
    fontWeight: poids,
    fontVariations: [FontVariation('wght', poids.value.toDouble())],
    color: couleur,
    height: interligne,
    letterSpacing: espacement,
  );
}

/// Carte graphite bordée, base de tous les blocs.
BoxDecoration afCarte({double rayon = 16, Color? fond, Color? bord}) => BoxDecoration(
      color: fond ?? AfCouleurs.carte,
      borderRadius: BorderRadius.circular(rayon),
      border: Border.all(color: bord ?? AfCouleurs.bord),
    );

/// Initiales d'un nom (« Alexandre Villemin » → « AV »).
String afInitiales(String nom) {
  final mots = nom.trim().split(RegExp(r'[\s.@_-]+')).where((m) => m.isNotEmpty).toList();
  if (mots.isEmpty) return '';
  return mots.take(2).map((m) => m[0].toUpperCase()).join();
}

/// Durée lisible : « 45 s », « 1 min 10 » (moins de 10 min), « 25 min », « 1 h 12 ».
String afDuree(int secondes) {
  if (secondes < 60) return '$secondes s';
  final minutes = secondes ~/ 60;
  final reste = secondes % 60;
  if (minutes < 10 && reste > 0) return '$minutes min ${reste.toString().padLeft(2, '0')}';
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')}';
}

/// Code AF-Remote groupé par 3 chiffres (« 482 615 903 »).
String afCode(String id) {
  final brut = id.replaceAll(' ', '');
  if (!RegExp(r'^\d+$').hasMatch(brut)) return brut;
  final b = StringBuffer();
  for (var i = 0; i < brut.length; i++) {
    if (i > 0 && (brut.length - i) % 3 == 0) b.write(' ');
    b.write(brut[i]);
  }
  return b.toString();
}

const _jours = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
const _mois = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];

/// « Mardi 1 décembre ».
String afDateDuJour(DateTime d) {
  final j = _jours[d.weekday - 1];
  return '${j[0].toUpperCase()}${j.substring(1)} ${d.day} ${_mois[d.month - 1]}';
}

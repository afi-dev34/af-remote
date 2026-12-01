# Journal — AF-Remote

AF-Remote est la prise en main à distance d'AF Informatique, basée sur le client open source
[RustDesk](https://github.com/rustdesk/rustdesk) (licence AGPL-3.0, voir `LICENCE`). Ce dépôt est public, comme
l'exige la licence.

## État actuel

- **Base** : RustDesk 1.5.3 (branche `main` = version d'origine, sans modification).
- **Dépôts** : ce dépôt (client Mac et Windows, public) ; `af-remote-central` (centrale : comptes des techniciens,
  carnet d'adresses, journal des prises en main, privé) ; serveurs de mise en relation et de relais sur le serveur
  AF Informatique.
- **Branches** : `upstream` = RustDesk d'origine ; on travaille sur `dev`, `main` est publiée sur demande.
- **Validé en vrai (2026-12-01)** : prise en main du PC de dev depuis le Mac par les serveurs d'AF Informatique,
  y compris l'écran de connexion Windows après déconnexion et après redémarrage.
- **Compilation Mac** : `af/compiler-mac.sh` (macOS 15.6 minimum, Apple Silicon) → `AF-Remote.app`.
- **Marque et serveurs (étape 1)** : nom AF-Remote, identifiant `com.afinformatique.af-remote`, icône, logo, lien
  `af-remote://`, serveur `remote.af-informatique.com` et sa clé écrits dans l'application (module `hbb_common` :
  copie `afi-dev34/hbb_common`, branche `af-remote`), centrale `https://remote.af-informatique.com` par défaut.
- **Bloquant** : aucun.
- **Prochaines étapes** : maquettes (tableau de bord, connexion, dossiers) ; centrale `af-remote-central` (API
  attendue par le client) ; marque AF-Remote et serveur écrits dans l'application ; essai PC → Mac ; compilation
  Windows ; mode « clé obligatoire » et mise à jour du serveur RustDesk (1.1.16) ; mises à jour par License Vault,
  signature et notarisation.

---

## 2026-12-01 — Étape 1 : un vrai AF-Remote
**Auteur :** Alexandre
**Fait :** `hbb_common` passe sur la copie `afi-dev34/hbb_common` (branche `af-remote`) : `APP_NAME` = AF-Remote,
serveur de mise en relation `remote.af-informatique.com` et sa clé publique, adresse de la centrale. Client : centrale
d'AF Informatique en API par défaut (au lieu du port 21114), nom du produit et identifiant Mac
`com.afinformatique.af-remote`, schéma `af-remote://`, icône Mac tirée du logo officiel, logo horizontal clair / sombre
et icône dans `flutter/assets`, fabrication Mac et image disque au nom d'AF-Remote.
**Décisions :** nom différent de « RustDesk » = mode « client personnalisé » prévu par RustDesk (pas de vérification de
mise à jour chez RustDesk, interface adaptée) ; noms internes (binaire `rustdesk`, préfixe `com.carriez` des services
Mac) laissés tels quels pour garder les mises à jour de RustDesk faciles à reprendre.
**À suivre :** essai sur le Mac, compilation Windows, habillage vert, bulle.

## 2026-12-01 — Première compilation Mac et essai réel
**Auteur :** Alexandre
**Fait :** outils installés sur le Mac (Flutter 3.44.9 à part, Rust 1.81, générateur du pont 1.80.1, vcpkg et ses
bibliothèques, Homebrew llvm / gnu-sed / libsodium / create-dmg). Compilation de RustDesk 1.5.3 sans modification
pour Mac Apple Silicon. Sur le PC de dev : installeur officiel RustDesk 1.5.3 (empreinte SHA-256 vérifiée, service
installé), branché sur `remote.af-informatique.com` avec la clé du serveur. Essai d'Alexandre : prise en main,
puis écran de connexion après fermeture de session et après redémarrage du PC : tout fonctionne.
**Décisions :** minimum **macOS 15.6** (règle pour toutes les applications Mac d'Alexandre) ; libsodium de Homebrew
(la compilation de `libsodium-sys` en parallèle échouait) ; adaptations Flutter 3.44 de RustDesk appliquées
seulement le temps de la compilation (`af/compiler-mac.sh`) ; signature cohérente de tous les modules (sinon macOS
refuse de lancer l'application).
**À suivre :** maquettes, centrale, marque AF-Remote.

## 2026-12-01 — Dépôt AF-Remote créé sur la base de RustDesk 1.5.3
**Auteur :** Alexandre
**Fait :** l'ancien AF-Remote (Mac 3.0.6, PC 3.0.8, serveur `signaling.js`) est abandonné après l'état des lieux
(failles de sécurité, version de production absente de Git) ; anciens dépôts supprimés de GitHub, copies locales
gardées hors ligne. Nouveau dépôt public `afi-dev34/af-remote` à partir de RustDesk 1.5.3 (historique complet gardé
pour récupérer les corrections de RustDesk), dépôt d'origine branché sous le nom `upstream`.
**Décisions :** base RustDesk plutôt que tout refaire : moteur éprouvé (Windows et Mac dans les deux sens, accès sans
surveillance vérifié par le poste, écran de connexion, chiffrement de bout en bout, fichiers) ; nos modifications
restent petites et regroupées pour suivre facilement les versions de RustDesk ; le nom et le logo RustDesk seront
remplacés par ceux d'AF-Remote.
**À suivre :** première compilation et essais.

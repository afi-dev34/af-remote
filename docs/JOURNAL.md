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
- **Bloquant** : aucun.
- **Prochaines étapes** : outils de compilation sur le Mac, première compilation branchée sur les serveurs
  d'AF Informatique, essais Mac ↔ PC et écran de connexion ; puis marque AF-Remote, comptes techniciens, tableau de
  bord, mises à jour par License Vault, signature et notarisation.

---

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

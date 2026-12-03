# Journal — AF-Remote

AF-Remote est la prise en main à distance d'AF Informatique, basée sur le client open source
[RustDesk](https://github.com/rustdesk/rustdesk) (licence AGPL-3.0, voir `LICENCE`). Ce dépôt est public, comme
l'exige la licence.

## État actuel

- **Base** : RustDesk 1.5.3. Dépôts : ce dépôt (client Mac et Windows, public), `af-remote-central` (comptes des
  techniciens, journal des prises en main) ; serveurs de mise en relation et de relais sur le serveur AF Informatique.
- **Branches** : `upstream` = RustDesk d'origine ; on travaille sur `dev`, `main` est publiée sur demande (à jour le
  2026-12-03 au soir).
- **Versions** (`af/version.env`, une par plateforme ; `./af/version.sh suivante mac|windows` avant chaque
  publication, 1.0.9 → 1.1.0) :
  - **Mac 1.0.5 (5)** : publiée dans License Vault le 2026-12-03 au soir, notarisée, mises à jour par Sparkle
    (appcast `af-remote`), note de version faite.
  - **Windows 1.5.8 (5)** publiée dans License Vault le 2026-12-03 au soir.
- **Compilation** :
  - Mac : `./af/compiler-mac.sh --archive` (Developer ID, notarisation avec le compte Apple de Xcode,
    `AF-Remote.app` sur le Bureau ; License Vault fait le DMG, le ZIP et Sparkle) ;
  - Windows : `af/compiler-windows.ps1` sur le PC de dev (publication) ; essais rapides : `af/essai-windows.ps1`
    (mode développement avec rechargement à chaud) et `-Poste` (compilation rapide qui remplace l'AF-Remote installé).
- **Validé en vrai** : prise en main par les serveurs d'AF Informatique (écran de connexion compris), accord avec
  compte à rebours, sans surveillance en secours, vitrine du poste géré (numéro de poste, sans code), menu de l'icône,
  écran masqué en français, installation et mises à jour depuis License Vault, **télétravail de bout en bout**
  (mot de passe personnel, écran masqué, verrouillage à la fin), **entraide entre deux PC du même cabinet**.
- **Publié** : entraide entre collègues (liste filtrée par Nexus : postes visibles, postes protégés ; « Demande
  d'un collègue » sur le poste aidé), journal des accès (signaux du poste), outils de session réduits (caméra, terminal et tunnel refusés par le poste), pas de ticket sans compte technicien,
  nom du collaborateur et « Accès personnel » sur le poste, mode confidentialité jamais repris d'une session à l'autre ;
  **admin du parc** (contrôle de poste accordé dans AF-Nexus) : jeton `?nexus=` annoncé à la centrale, nom et avatar
  de l'admin affichés sur le poste (« Admin du parc informatique · cabinet »), jamais de ticket en fin de session.
- **À essayer en vrai (2026-12-04)** : prise en main par un admin (compte « Technique Unis ») sur le PC de dev :
  demande avec son nom et son logo, bulle, avis de fin, pas de fenêtre de ticket côté Mac ; entrée sans surveillance.
- **Bloquant** : la **signature Windows** (certificat en cours d'obtention). Smart App Control (Windows 11 récent)
  bloque AF-Remote non signé (`window_manager_plugin.dll`) : constaté sur le PC Falcon le 2026-12-03 ; indispensable
  avant d'installer chez des clients.
- **Prochaines étapes** :
  1. Essai de l'admin du parc (voir plus haut).
  2. Signature Windows dès réception du certificat (dans `compiler-windows.ps1`), et vérification de la signature
     par l'agent avant installation.
  3. Mis de côté (sur demande seulement) : échecs de connexion dans le journal, export CSV.

---

## 2026-12-03 — Admin du parc présenté sur le poste
**Auteur :** Alexandre
**Fait :** lien `af-remote://connect/<code>?nexus=<jeton>` (AF-Nexus, admin du parc) : AF-Remote annonce le jeton et
son propre code à la centrale avant de se connecter (`afAnnoncerAdmin`). Sur le poste, `afReconnaitreDemandeur`
remplace `afReconnaitreCollegue` : collègue ou admin, avec une seconde tentative 2 s plus tard ; aussi pour une
entrée sans surveillance. Demande, bulle et avis de fin : nom et avatar choisis par l'admin dans AF-Nexus (logo sur
fond blanc, non coupé), « Admin du parc informatique · <cabinet> », phrase du secours adaptée (« comme l'a réglé
votre cabinet »). Versions passées à Mac 1.0.5 (5) et Windows 1.5.8 (5).
Côté admin : session lancée avec `?nexus=` marquée « admin » (`AfPresentation.admin`, passée à la fenêtre de
session) ; « Terminer » ferme sans fenêtre « Intervention terminée » ni ticket, même si AF-Remote est connecté à un
compte technicien.
**Décisions :** nom et avatar viennent toujours de la centrale ; adresse d'avatar acceptée seulement en https. Seul un technicien AF Informatique crée des tickets.
**À suivre :** compiler et publier les deux versions après la centrale (migrations 22 et 23).

## 2026-12-03 — Journal des accès : le poste signale télétravail et entraide
**Auteur :** Alexandre
**Fait :** `af_poste.dart` envoie à AF-Nexus (`POST /api/entraide/journal`, jeton du poste `af-journal-jeton` posé par
l'agent) : début et fin d'un accès personnel (avec le moyen : mot de passe personnel ou code), aide d'un collègue
acceptée, refusée (ou sans réponse) et terminée. Le moyen arrive par le nom transmis à la fenêtre du poste
(`[af-perso:mot_de_passe]` ou `[af-perso:code]`, `connection.rs`). Rien n'est envoyé hors parc (pas de jeton) ; un
échec n'empêche jamais la session.
**À suivre :** compilation Windows (côté poste) ; il faut la centrale avec la migration 21.

## 2026-12-03 — Mode confidentialité : plus de reprise d'une session à l'autre
**Auteur :** Alexandre
**Fait :** constat : après un accès en télétravail depuis le Mac, la prise en main suivante du technicien sur le même
poste activait l'écran masqué. Cause : le client RustDesk mémorise le mode confidentialité par poste et le redemande à
chaque connexion. `io_loop.rs` : au début de chaque connexion, l'état mémorisé est effacé ; il n'est plus jamais
redemandé tout seul. Seul le poste le déclenche (accès personnel), ou le technicien à la main pendant la session.
**Décisions :** le verrouillage de la session Windows à la fin d'un accès en télétravail reste forcé, quelle que soit la
case « Verrouiller après la déconnexion » (choix d'Alexandre : sinon la session de la collaboratrice reste visible au
bureau quand l'écran se démasque). Une prise en main technicien suit la case, comme avant.
**À suivre :** prochaine version Mac et Windows.

## 2026-12-03 — Essais rapides sous Windows (af/essai-windows.ps1)
**Auteur :** Alexandre
**Fait :** script d'essai pour ne plus attendre une compilation de publication à chaque modification.
`.\af\essai-windows.ps1` : bibliothèque Rust en mode développement (compilation reprise là où elle en était), pont
Rust-Flutter régénéré seulement si `flutter_ffi.rs` a changé, fenêtre de l'AF-Remote installé fermée (service et
connexions intacts), puis `flutter run -d windows` : `r` recharge l'interface en 1 à 2 s. `-Poste` (administrateur) :
compilation rapide (sans LTO, 16 unités, dossier `C:\dev\af-remote-essai-target` à part, jamais celui de la
publication), copie dans `C:\Program Files\AF-Remote` (af-version.txt, WindowInjection.dll et pilote gardés) et
redémarrage du service AF-Remote, pour essayer le côté poste.
**Décisions :** on essaie en mode développement, puis une seule compilation de publication (`compiler-windows.ps1`) et
une seule version License Vault quand tout est validé.
**À suivre :** premier essai réel du script.

## 2026-12-03 — Télétravail : bon nom sur le poste, pas de ticket sans technicien
**Auteur :** Alexandre
**Fait :** constat de l'essai : la fenêtre du poste annonçait « Afi-dev est connecté… accès sans surveillance » (nom de
session du Mac) et le Mac proposait un ticket en fin de session sans compte technicien. Poste (`connection.rs`) : pour un
accès personnel, la fenêtre reçoit `[af-perso] ` + le nom du collaborateur (`af-teletravail-nom`, posé par l'agent).
`af_poste.dart` : bulle « Accès personnel · télétravail, écran du bureau masqué », pas d'avis « sans surveillance », avis
« Accès personnel de … », et pas de « Dernière intervention » (point en suspens réglé). Mac (`af_session.dart`) : sans
compte technicien connecté, « Terminer » ferme la session sans fenêtre de ticket.
**À suivre :** compilation Windows et Mac, essai.

## 2026-12-03 — Outils de session réduits, caméra, terminal et tunnel refusés par le poste
**Auteur :** Alexandre
**Fait :** menu « Outils » de la session (`toolbar.dart`, `_afOutilsAvances = false`) réduit pour tout le monde,
technicien compris, à : transfert de fichiers, Ctrl + Alt + Suppr, rafraîchir l'écran, capture d'écran. Retirés : mot
de passe du système, frappe du presse-papiers, caméra, terminal, tunnel TCP, note, redémarrage, verrouillage, blocage
de la saisie, inversion des rôles. Menus des postes (`peer_card.dart`, `connection_page.dart`) : plus de caméra,
terminal, tunnel TCP ni RDP. Côté poste (`connection.rs`, `permission`) : caméra, terminal et tunnel toujours refusés,
quelle que soit l'application en face.
**Décisions :** retirer les menus ne suffit pas (une application modifiée pourrait les demander) : le poste refuse
lui-même. Redémarrer un poste passe par les actions d'AF-Nexus. « Demander l'élévation » reste (n'apparaît que si le
poste le demande, et la personne devant le poste doit accepter).
**À suivre :** compilation Windows et Mac pour l'avoir sur les postes.

## 2026-12-03 — Versions par plateforme : Mac 1.0.1 (1), Windows 1.5.4
**Auteur :** Alexandre
**Fait :** `af/version.env` : VERSION_MAC / BUILD_MAC (lus par `compiler-mac.sh` pour CFBundleShortVersionString et
CFBundleVersion) et VERSION_WINDOWS / BUILD_WINDOWS (lus par `compiler-windows.ps1` pour `af-version.txt`). Avant chaque
publication : `./af/version.sh suivante mac|windows` (1.0.9 → 1.1.0, build +1, comme License Vault). AF-Remote Mac
1.0.1 (1) compilé et notarisé ; `AF-Remote.app` sur le Bureau, à déposer dans License Vault (« AF-Remote (Mac) »), qui
fabrique lui-même le DMG personnalisé, le ZIP et la signature Sparkle (le script ne fait plus ni DMG ni ZIP).
**Décisions :** fin de « version de RustDesk + nombre de commits » ; Windows continue depuis 1.5.3.11700 (déjà publiée)
avec 1.5.4, ce qui reste plus récent pour les postes installés ; le Mac, jamais publié, démarre à 1.0.1.

## 2026-12-03 — Mac : menu en français, archive Xcode, mises à jour Sparkle
**Auteur :** Alexandre
**Fait :** menu de l'application Mac traduit (`MainMenu.xib`), langue de l'application et du projet en français
(`CFBundleDevelopmentRegion`, `CFBundleLocalizations`, `developmentRegion`). `af/compiler-mac.sh --archive` : signature
Developer ID horodatée, version 1.5.3 et numéro = nombre de commits (comme sous Windows), archive au format Xcode rangée
dans `~/Library/Developer/Xcode/Archives` et ouverte dans l'Organizer (notarisation par « Direct Distribution »).
Sparkle 2 (CocoaPods, `Podfile`) : appcast `af-remote` de License Vault et clé publique dans `Info.plist`, démarré dans
`AppDelegate` seulement pour le lancement simple (pas pour le service ni les fenêtres lancées avec des arguments),
vérification automatique et première vérification 3 s après le lancement ; menu « Rechercher des mises à jour… ». Les
programmes internes de Sparkle sont signés un par un avant le framework.
**Décisions :** archive construite par le script plutôt que « Product → Archive » dans Xcode : la compilation passe par
Rust et par des correctifs Flutter temporaires que Xcode seul ne refait pas. L'Organizer refuse une archive qu'il n'a
pas construite (« failed to locate app ») : la notarisation passe par `xcodebuild -exportArchive` (méthode
`developer-id`, destination `upload`) puis `xcodebuild -exportNotarizedApp`, avec le compte Apple déjà dans Xcode.
**À suivre :** première distribution, puis essai d'une mise à jour par Sparkle avec la version suivante.

## 2026-12-03 — Entraide entre collègues
**Auteur :** Alexandre
**Fait :** vitrine du poste géré (`af_poste_gere.dart`) : bloc « Aider un collègue » quand l'option est cochée dans
AF-Nexus (`af-entraide`, `af-entraide-jeton`) ; `af_entraide.dart` lit la liste des postes du cabinet sur AF-Nexus
chaque minute (point vert ou « Éteint », nom du collaborateur, numéro, poste, fonction ; jamais de code) et, sur
« Prendre la main », reçoit le code du poste visé et ouvre la session sans mot de passe, avec la présentation du poste
(`entraide: 1`). Fenêtre d'attente et refus : pas de « Sans surveillance » ni de mot de passe en entraide. Poste du
collègue (`af_poste.dart`) : la demande est vérifiée auprès d'AF-Nexus (code du poste et code du demandeur) ; si c'est un
collègue, « Demande d'un collègue », son nom, sa fonction et son poste, refus automatique sans réponse (jamais de
secours), bulle « Aide en cours », avis « Aide de … ». L'aide d'un collègue ne compte pas comme « Dernière
intervention ». Pas d'écran masqué (seul le télétravail masque l'écran).
**À suivre :** essai réel ; un accès personnel (télétravail) ne doit pas non plus compter comme « Dernière intervention ».

## 2026-12-02 — Écran masqué : image en français, Ctrl + P bloqué en télétravail, pastille côté technicien
**Auteur :** Alexandre
**Fait :** mode confidentialité essayé en vrai sur le PC de dev (mode 1) : l'écran du poste est couvert, le technicien
voit toujours le bureau. Image affichée sur le poste remplacée par celle d'AF-Remote en français
(`af/ecran-masque.png` : « Poste utilisé à distance », logo, coordonnées), intégrée à `WindowInjection.dll` par
`af/compiler-windows.ps1` (composant reconstruit quand l'image change ; outils Visual Studio 2022). Pendant un accès
personnel, Ctrl + P ne retire plus le masque (`AF_SORTIE_LOCALE_INTERDITE`) ; il reste possible pour une intervention de
technicien. Côté technicien : pastille « Écran masqué » dans la barre de session et en bas à gauche de l'écran du poste
(visible barre repliée). GitHub Actions héritées de RustDesk désactivées sur le dépôt (échecs nocturnes).
**À suivre :** compiler sur le PC et vérifier l'image, la pastille et le télétravail de bout en bout.

## 2026-12-02 — Télétravail : accès personnel sur le poste et fenêtre chez le collaborateur (maquettes N et O)
**Auteur :** Alexandre
**Fait :** sur le poste (`src/server/connection.rs`) : si `af-teletravail` = Y et qu'un mot de passe arrive, il est
d'abord comparé aux empreintes posées par l'agent AF-Nexus : `af-acces-perso` (mot de passe personnel) puis
`af-acces-code` (« empreinte-expiration », code à usage unique, effacé dès qu'il a servi). Réussite : entrée sans demande
d'accord, écran du poste masqué (mode confidentialité déclenché par le poste, refus de le retirer à distance), session
Windows verrouillée à la fin. Échec : compté dans la protection contre les essais de RustDesk (en mode « accord »,
réponse « mot de passe incorrect »). Chez le collaborateur (`af/af_teletravail.dart`) : au clic sur « Prendre la main »,
AF-Remote demande à AF-Nexus (`/api/teletravail/poste`) si le code est celui d'un poste en télétravail ; si oui, fenêtre
« Mot de passe ou code », « Recevoir un code par e-mail », « Changer ma façon de me connecter », « Demander l'accord à
la personne devant le poste ». AF-Nexus injoignable : connexion habituelle.
**Décisions :** le secret est vérifié par le poste lui-même ; la demande à AF-Nexus ne transmet que le code du poste.
**À suivre :** compiler et essayer sur le PC (partie Windows de l'écran masqué non compilée sur le Mac) ; écran masqué
personnalisé (texte de la maquette O) ; ne pas compter un accès personnel comme « dernière intervention ».

## 2026-12-02 — Poste de parc : numéro de poste à la place du code (maquette M)
**Auteur :** Alexandre
**Fait :** sur un poste géré, la vitrine n'affiche plus le code AF-Remote ni « Copier » : à la place, le numéro de poste
du cabinet en grand (« POSTE N° 12 », réglage `af-poste-numero` posé par l'agent) et « Cabinet, poste 12 suffit ». Sans
numéro (centrale antérieure) : « Appelez AF Informatique ». Menu de l'icône : « AF-Remote · poste n° 12 », plus de
« Copier le code de l'ordinateur ». Compilation Rust vérifiée sur le Mac.
**Décisions (Alexandre) :** le technicien retrouve le poste dans AF-Nexus par le numéro ; le code reste visible dans
AF-Nexus seulement.
**À suivre :** télétravail (code par e-mail ou mot de passe personnel, écran masqué) et entraide entre collègues.

## 2026-12-02 — Attente de l'accord : à qui s'adresse le technicien
**Auteur :** Alexandre
**Fait :** quand AF-Nexus ouvre la prise en main, le lien porte aussi le nom du poste, le cabinet et le collaborateur
du poste (`af-remote://connect/<code>?poste=…&cabinet=…&collab=…&fonction=…&tel=…`). AF-Remote les transmet à la
fenêtre de session (`--af-presentation`, `af_presentation`) et les affiche dans l'attente de l'accord : carte avec les
initiales, « Marie Dupont · Secrétariat », puis cabinet, poste et téléphone. Sans collaborateur : cabinet et poste.
Connexion par code saisi : rien de plus. Sur le poste, la fenêtre « vitrine » affiche le nom choisi dans AF-Nexus
(réglage `af-poste`, sans changement côté AF-Remote).
**Décisions :** textes limités à 100 caractères, sans caractère de contrôle ; gardés en mémoire de la fenêtre de session
seulement, comme le mot de passe de secours.
**À suivre :** compiler AF-Remote sur le Mac du technicien pour l'essayer, après publication de la centrale (migration 16).

## 2026-12-02 — Poste géré : menu de la barre des tâches (maquette J)
**Auteur :** Alexandre
**Fait :** sur un poste géré, le menu de l'icône AF-Remote reprend la maquette J : en-tête « AF-Remote · prêt » avec
le code par groupes de trois, « Ouvrir AF-Remote », « Copier le code de l'ordinateur », « Informations », puis
« Géré par AF Informatique » (grisé). Pas d'« Arrêter le service ». « Informations » ouvre AF-Remote par le lien
`af-remote://af-infos`, qui affiche la fenêtre Informations (aussi quand AF-Remote n'était pas lancé). Poste non
géré : menu de RustDesk inchangé.
**Décisions :** réglages lus auprès du service, avec jusqu'à 3 s de nouvelles tentatives à l'ouverture de session
(le service peut ne pas répondre tout de suite) ; code copié sans espaces. Compilation Rust vérifiée sur le Mac.
**À suivre :** compiler sur le PC et vérifier le menu (clic droit sur l'icône) ; un changement de « géré » demande
de relancer l'icône (fait à chaque installation ou mise à jour).

## 2026-12-02 — Poste géré : version « vitrine » (maquette K, validée)
**Auteur :** Alexandre
**Fait :** fenêtre du poste géré redessinée d'après la proposition A choisie par Alexandre : logo AF-Remote en grand
avec halo, « Suivi par AF Informatique », cabinet et poste à gauche ; filigrane (trame de points, halo vert, vague du
logo) dessiné par `_FiligraneAfRemote` ; code en tuiles de trois chiffres avec « Copier », carte téléphone, pastilles
d'état et de dernière intervention, règle du contrat. Taille 780 × 600 appliquée 1,5 s après l'ouverture (le moteur
remettait la taille enregistrée juste après notre premier réglage).

## 2026-12-02 — Fenêtre d'un poste géré (maquettes I et J)
**Auteur :** Alexandre
**Fait :** `af/af_poste_gere.dart` : quand l'agent AF-Nexus a posé `af-poste-gere` = `Y`, la fenêtre principale devient
celle du cabinet : « Suivi par AF Informatique », cabinet et poste, code en grand avec « Copier », téléphone et e-mail
d'AF Informatique, état, dernière intervention (notée par la bulle à chaque fin de session, fichier
`%APPDATA%\AF-Remote\af-derniere-intervention.json`), règle du contrat selon le mode, « Informations » en lecture seule
(mode, droits, mot de passe jamais affiché, version, serveur). Réglages relus toutes les 5 s. Poste verrouillé : bouton
Réglages masqué, « Arrêter le service » retiré du menu de la barre des tâches (`src/tray.rs`).
**Décisions (Alexandre) :** coordonnées modifiables depuis AF-Nexus ; dernière intervention affichée (transparence).
**À suivre :** essai sur le PC de dev après compilation et publication de la centrale (agent 0.9.6).

## 2026-12-02 — Numéro de version propre à AF-Remote
**Auteur :** Alexandre
**Fait :** la compilation Windows écrit `af-version.txt` à côté d'`AF-Remote.exe` : version de RustDesk + nombre de
commits (« 1.5.3.11690 »), recopié à l'installation (XCOPY du dossier). L'agent AF-Nexus 0.9.5 le remonte ; l'archive et
la version à indiquer dans License Vault l'utilisent.
**Décisions :** la version de RustDesk (Cargo.toml, 1.5.3) reste inchangée : elle sert aux échanges entre clients et
serveurs RustDesk. Le nombre de commits augmente tout seul, rien à penser avant de publier.

## 2026-12-02 — Archive pour License Vault déposée depuis la session normale
**Auteur :** Alexandre
**Fait :** le script du bureau prépare `AF-Remote-<version>-<commit>.zip` (34 Mo) ; le dépôt sur le serveur local se
fait ensuite hors administrateur (`af/deposer-archive-windows.ps1`, lancé par le raccourci après la partie
administrateur).
**Décisions :** en administrateur, Windows ne voit ni le lecteur W: ni l'identifiant du partage (accès invité refusé,
à juste titre) : on ne contourne pas, on dépose depuis la session de l'utilisateur.

## 2026-12-02 — Mot de passe de secours remis par AF-Nexus
**Auteur :** Alexandre
**Fait :** lien `af-remote://connect/<code>?secours=…` : le mot de passe du poste (remis par AF-Nexus au clic sur
« Prendre la main ») est transmis à la fenêtre de session (`af_secours`, `af/af_secours.dart`) et gardé en mémoire
seulement ; l'accord est demandé d'abord, et « Sans surveillance » (après 60 s sans réponse ou refus par délai) entre
avec lui sans rien taper. `?password=…` garde son sens (entrée directe, mode « sans surveillance »). Le lien
« Entrer avec le mot de passe du poste » pendant l'attente n'apparaît que sans mot de passe de secours.
**À suivre :** lire `af-reglages-verrouilles` sur le poste (masquer les réglages) ; installation depuis AF-Nexus.

## 2026-12-02 — Attente de l'accord côté technicien, photo sur le poste
**Auteur :** Alexandre
**Fait :** premier essai réel sur le PC de dev concluant (demande, bulle, avis). Corrections : la photo du technicien
arrive en image intégrée (`data:image/…`) et s'affiche maintenant (`buildAvatarWidget`). Côté technicien,
« Mot de passe requis » est remplacé par « En attente de l'accord » (`af/af_attente.dart`) : anneau et compte à
rebours de 60 s comme sur le poste, « Annuler la demande », lien « Entrer avec le mot de passe du poste ». Si le
poste refuse (clic ou délai), « Demande refusée » ou « Pas de réponse en 60 s » avec « Redemander » et
« Sans surveillance » (reconnexion puis mot de passe du poste).
**À suivre :** mot de passe du poste fourni par AF-Nexus (plus de saisie) ; mode géré posé par l'agent.

## 2026-12-02 — Fenêtre d'acceptation et bulle côté poste
**Auteur :** Alexandre
**Fait :** nouveau `af/af_poste.dart` à la place du gestionnaire de connexions de RustDesk (onglets, panneau de
droits) : demande de prise en main (photo et nom venus du compte du technicien, anneau de 60 s autour de la photo,
refus automatique à 0, Échap = Refuser, aucun bouton par défaut), droits cochables ou fixés si le poste est géré par
AF-Nexus, bulle réduite déplaçable (photo + chronomètre) qui s'ouvre au clic (« Arrêter »), avis « connecté sans
surveillance » avec « Compris », avis de fin 10 s. `ServerModel` prévient `AfPoste` (arrivée, accord, départ) ; la
fenêtre ne se réduit plus 3 s après l'accord et ne se ferme qu'après l'avis de fin.
**Décisions :** politique des cabinets décidée avec Alexandre : « accord d'abord, sans surveillance en secours »
(pas de réponse en 60 s ou écran de connexion Windows ; un refus est respecté), réglée dans AF-Nexus et posée par
l'agent (`af-poste-gere`, droits, mot de passe du poste). Pas de mention « compte vérifié » tant que le poste ne
peut pas vérifier lui-même l'identité du technicien (nom envoyé par l'application du technicien).
Sur le PC de dev, raccourci du bureau « AF-Remote - compiler et installer.cmd » : met le dépôt à jour (dev),
lance `af/compiler-et-installer-windows.ps1` en administrateur (compilation, `--silent-install`, attente du service,
lancement), journal `C:\dev\af-outils\compiler-et-installer.log`.
**À suivre :** essai sur le PC de dev ; « Écrire » (discussion) dans la bulle ; vérification de l'identité du
technicien par une signature de la centrale ; politique posée par l'agent AF-Nexus ; bouton « Sans surveillance »
côté technicien après 60 s sans réponse.

## 2026-12-02 — Barre de session, chronomètre et fin d'intervention
**Auteur :** Alexandre
**Fait :** tableau de bord refait de zéro d'après la maquette (`af/af_accueil.dart`, styles `af/af_style.dart`, polices
Inter et Space Grotesk intégrées) ; journal du jour lu sur la centrale (`af/af_journal.dart`). Réglages : colonne et
en-têtes de page, cartes, interrupteurs, boutons graphite ; barre d'onglets de 40 px en pastilles. Compte : carte du
technicien, photo recadrée au carré (256 px) et envoyée à la centrale (`af/af_compte.dart`). Session : la barre de
RustDesk devient une pastille graphite qui commence par l'avatar, le voyant et le chronomètre (pause possible) et finit
par « Terminer » (`af/af_session.dart`) ; la fenêtre « Intervention terminée » montre la durée comptée et la plage,
demande le ticket et ce qui a été fait, puis envoie le tout à la centrale avant de couper.
**Décisions :** le chrono part quand le poste a accepté (informations du poste reçues), pas pendant l'attente ; le
temps passé dans la fenêtre de fin compte comme une pause, pour que la durée comptée reste celle affichée au clic ;
la durée de référence reste celle mesurée par la centrale. Menus de RustDesk gardés (écrans, qualité, clavier,
discussion…) mais habillés à la charte.
**À suivre :** bulle chez le client, écran d'ouverture, postes et dossiers, tri des réglages.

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

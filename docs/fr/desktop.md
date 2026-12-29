# App de bureau

Liveset Manager tourne aussi sur un ordinateur (macOS, Windows, Linux), pour ceux qui n'ont
pas de norns. C'est la même app : le même player (`norns/liveset_manager/lib/player.lua`,
exécuté en Lua 5.3 dans Python) et le même éditeur. Seuls l'écran et les boutons du norns sont
remplacés, par la **page Live**.

> État : jouée sur macOS avec de vraies machines. L'appli Windows a été
> essayée sous Windows 11, sans machine MIDI. Les applis Linux et Mac Intel démarrent et
> chargent un Liveset sur des machines de test, rien de plus pour l'instant. Linux depuis le dépôt tourne sur un
> Raspberry Pi 3 (plus bas), essayé avec des machines virtuelles.

## Installer

- **App empaquetée** : téléchargez le fichier de votre système dans les [releases](https://github.com/knarfsondiers/liveset-manager/releases),
  décompressez-le et ouvrez *Liveset Manager*.
  - macOS : l'app n'est pas validée par Apple, macOS la bloque donc la première fois. Ouvrez-la,
    fermez l'avertissement, puis allez dans **Réglages Système > Confidentialité et sécurité** et
    cliquez sur **Ouvrir quand même**.
  - Windows : si SmartScreen affiche un avertissement, cliquez sur **Informations
    complémentaires**, puis **Exécuter quand même**.
- **Depuis le dépôt** : `cd desktop && python3 -m venv .venv && .venv/bin/pip install -r
  requirements.txt && .venv/bin/python liveset_app.py`.

Une petite fenêtre montre les machines que voit l'app et ouvre la page Live et l'éditeur dans
votre navigateur. **La fermer quitte l'app.**

Branchez vos machines et vos contrôleurs à l'ordinateur en USB. L'app suit l'horloge MIDI du
maître d'horloge et la relaie aux autres, comme le norns.

## Un iPad ou un téléphone comme écran Live

Cochez **Accessible depuis le réseau local (iPad, téléphone)** dans la fenêtre de l'app : elle
affiche l'adresse à ouvrir sur l'autre appareil (par exemple
`http://mon-mac.local:8080/#/live`), sur le même réseau Wi-Fi. La page Live et l'éditeur
marchent alors depuis son navigateur, au doigt ; c'est toujours l'ordinateur qui joue le set
et parle aux machines. Le choix est gardé pour le lancement suivant.

C'est désactivé par défaut : tant que c'est coché, n'importe quel appareil du réseau peut
piloter le set.

L'app répond à une adresse IP, à un nom simple ou à un nom local (`.local`, `.lan`, `.home`…), et
seules ses propres pages peuvent la piloter : un autre site ouvert dans votre navigateur ne le
peut pas. Pour l'ouvrir sous un autre nom (VPN, domaine à vous), indiquez-le dans
`LIVESET_ALLOWED_HOSTS`, séparés par des virgules.

## Un Raspberry Pi sans écran

Un Raspberry Pi 3, 4 ou 5 fait tourner l'app sans écran : les machines sur ses ports USB, la
page Live et l'éditeur sur un iPad, un téléphone ou un ordinateur, à
`http://liveset.local:8080/#/live`.

- **Carte** : Raspberry Pi OS Lite 64 bits. Sur sa partition `bootfs` : un `user-data`
  cloud-init (nom `liveset`, un compte avec une clé SSH) qui déballe `norns/` et `desktop/` du
  dépôt dans `/opt/liveset-manager` et lance `desktop/pi/install-pi.sh [compte]`, et un
  `network-config` pour le Wi-Fi. Au premier démarrage le Pi a besoin du réseau
  (`python-rtmidi`, `lupa`) : 5 minutes environ sur un Pi 3.
- **Service** : `liveset-manager` (systemd), ouvert au réseau (`LIVESET_HOST=0.0.0.0`),
  relancé s'il s'arrête. Journal : `journalctl -u liveset-manager -f`. Données :
  `~/.local/share/liveset-manager/liveset/`, copiées d'un Mac ou du norns telles quelles.
- **Mises à jour** : `./deploy_pi.sh [étiquette]` depuis le dépôt (sauvegarde du code sur le
  Pi, puis les fichiers et une relance). `LIVESET_PI` désigne un autre hôte que
  `liveset.local` (`compte@nom`).

Mesuré sur un Pi 3 à 126 BPM, avec les fausses machines tournant sur le Pi lui-même : 2017 tops
relayés sur 2017, régularité ±0,3 ms (pire 1,2 ms), relais 0,1 ms.

## La page Live

- **Barre du haut** : le Liveset, mesure et temps, *En attente de …* avec **Forcer**, la
  progression d'une montée avec **Arrêter**, **TEMP**, **Annuler**.
- **Morceaux** : cliquez pour en choisir un.
- **Sections** : cliquez pour lancer. Celle qui joue est allumée, celle qui attend clignote.
- **Transition** : les autres morceaux, tonalités compatibles d'abord (`=`), `!` hors tempo ;
  cliquez-en un pour commencer, puis **Étape suivante** (ou **Espace**) pour chaque étape,
  **Abandonner** pour arrêter.
- **Groupes de mix** : allumé = le groupe joue ; cliquez pour couper ou remettre.
- **Macros** : les 16 slots de la section qui joue, un curseur chacun.
- **Snapshots** : 16 pads (pads mémorisés teintés, le dernier allumé, celui qui est en
  progressif clignote ; chacun affiche son nombre de valeurs, un pad vide affiche +). Un **pad
  vide** mémorise les valeurs du moment, un **pad plein** se rappelle ; **Remplacer…** puis un
  pad l'écrase, **Effacer** puis un pad le vide. Boutons de mode **Instantané** /
  **Quantifié** / **Progressif** (avec Progressif : la durée et la courbe), case **Mémoriser
  avec les mutes**. Progression : *Progressif vers le pad N : mesure n/de*. Voir
  [Snapshots](playing.md#snapshots).
- **Pied de page** : les machines (branchées ou non, ⏱ = maître d'horloge, *sans écho*), les
  contrôleurs, et le **rapport d'horloge** : régularité de l'horloge reçue, temps pour la
  relayer, retard du player au réveil.

Touches : **Espace** = étape suivante (ou forcer une étape en attente), **Échap** = annuler.

**Éditer ce morceau** (au-dessus des sections) ouvre le morceau en cours dans l'éditeur ; sur
la page d'un morceau, **Page Live** revient avec ce morceau sélectionné (enregistré d'abord, son
Liveset chargé si un autre joue ; rien ne change pendant une transition). Les modifications
enregistrées dans l'éditeur arrivent sur la page Live en une seconde.

## Données

`~/Library/Application Support/Liveset Manager/liveset/` (macOS),
`%APPDATA%\Liveset Manager\liveset\` (Windows), `~/.local/share/liveset-manager/liveset/`
(Linux). Même organisation que `dust/data/liveset/` sur le norns : un set se copie de l'un à
l'autre tel quel. `LIVESET_HOME` utilise un autre dossier, `LIVESET_PORT` un autre port
(8080). Sans cette variable, l'app prend un autre port quand le 8080 n'est pas disponible ; sa
fenêtre affiche l'adresse.

## Précision

L'horloge est relayée depuis le fil MIDI, sans passer par le player. Mesuré sur un Mac à
126 BPM avec des machines virtuelles : régularité ±0,4 ms, relais 0,05 ms, player en retard
d'environ 1 ms. Avec de vraies machines en USB, le rapport d'horloge de la page Live montre
vos propres chiffres.

## Construire

`desktop/build.sh` construit l'app pour le système sur lequel il tourne (PyInstaller). La
construction *desktop app* sur GitHub produit macOS, Windows et Linux et prépare une
release en brouillon avec un fichier pour chacun (poussez un tag `desktop-v…` ; lancée depuis
l'onglet Actions, elle construit seulement).

## Essayer sans instruments

`desktop/tools/fake_devices.py [secondes] [bpm]` (macOS, Linux) ouvre deux machines
virtuelles : un maître d'horloge qui renvoie l'écho de ses changements de pattern, et une
machine qui suit l'horloge et mesure celle qu'elle reçoit. Dans une copie de vos données
(`LIVESET_HOME`), réglez le port MIDI du profil de votre maître d'horloge sur
`Fake Master`, et celui d'une machine qui suit l'horloge sur `Fake Follower`.

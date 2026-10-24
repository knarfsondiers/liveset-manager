# Jouer en live

## Sur norns

Le script a huit pages. **E1** change de page, **E2** sélectionne, **K3** agit, **K2**
revient ou annule.

| Page | K3 | K2 | E3 |
|---|---|---|---|
| LIVESETS | charger | | |
| MORCEAUX | choisir | retour | |
| SECTIONS | lancer (forcer une étape qui attend une machine) | arrêter une montée, annuler un lancement en attente | |
| TRANSITION | choisir un morceau, puis jouer chaque étape | abandonner | choisir harmonique / rythmique avant la première étape |
| MIX | couper / remettre un groupe | lui apprendre un bouton du contrôleur | |
| MACROS | TEMP actif / inactif | | bouger le slot choisi |
| SNAPSHOTS | pad vide : y mémoriser ; pad plein : le rappeler (après **K2** : l'écraser) | armer Remplacer, encore pour annuler | mode de rappel |
| CONTROLES | apprendre l'action choisie depuis un bouton | annuler l'apprentissage | envoyer son CC à un contrôleur en mode learn |

L'en-tête affiche le morceau, le BPM et un temps qui clignote (ou *arret*) ; `TEMP` apparaît
sur toutes les pages tant que TEMP écoute. Sur la page SECTIONS, le pense-bête de la section
choisie s'affiche sous la liste.

## Sur un ordinateur

La **page Live** de l'app de bureau fait la même chose avec des boutons : voir
[App de bureau](desktop.md). **Espace** joue l'étape suivante d'une transition (ou force une
étape en attente), **Échap** annule.

## Lancer une section

Lancer une section :

1. envoie à chaque machine le **program change** de son pattern, tout de suite ;
2. envoie à chaque piste du morceau son **état de mute** (un mute fait à la main ne survit
   jamais à un changement de section), et les **réglages** de la section, sur la grille
   choisie dans les Réglages ;
3. une machine qui **recharge son kit** au changement de pattern reçoit à nouveau ses mutes et
   ses réglages juste après sa bascule.

### Quand les choses tombent

- Les **changements de pattern** suivent la bascule de chaque machine (la fin de son pattern,
  ou sa longueur de CHANGE). Les machines qui renvoient leur program change en *écho*
  annoncent la bascule un demi-temps à l'avance : le norns se sert de cet écho pour envoyer
  le reste pile sur la bascule.
- Les **mutes** tombent sur la grille : tout de suite, au temps suivant, à la mesure suivante
  (par défaut), ou toutes les 2 ou 4 mesures, toujours un tick d'horloge en avance pour que
  le premier coup soit déjà coupé ou déjà joué.
- **En attente d'une machine** : si une machine censée renvoyer l'écho reste muette, le norns
  attend 4 mesures au plus, puis applique sur la grille et n'attend plus cette machine
  (jusqu'à ce qu'elle renvoie de nouveau l'écho). L'écran dit quelle machine il attend ;
  **K3** (ou *suivante* sur le contrôleur, ou **Forcer** sur la page Live) applique tout de
  suite.

## Transitions

De la section qui joue vers un autre morceau, **une machine et une couche à la fois** : le
beat, puis la basse, puis les instrus, puis le reste. Chaque étape attend K3 (ou le bouton
*suivante* du contrôleur).

- **Tonalités** (Camelot) : la page TRANSITION liste d'abord les morceaux compatibles,
  marqués `=` ; ceux qui se heurtent sont grisés ; `!` veut dire hors de l'écart de tempo.
- **Transition harmonique** (tonalités compatibles) : les parties tonales de A jouent jusqu'à
  ce que leur machine passe à B.
- **Transition rythmique** (tonalités qui se heurtent, ou forcée avec E3) : la première étape
  coupe les parties tonales de A ; seul le beat joue, puis B arrive.
- **Ce que B amène** : le beat de B arrive avec son groove — kick, hats et percs, s'ils jouent
  dans la section d'arrivée de B. Ses accents (snare, clap, cymbales) n'arrivent avec le beat
  que si A jouait cette partie juste avant — pas de snare de B si A n'en avait pas ; sinon ils
  arrivent à la dernière étape, comme toute partie que A ne jouait pas. Quand une partie de B entre, la même partie de A est
  coupée sur les machines qui jouent encore A.
- **Arrivée** : la section marquée *Les transitions arrivent ici*, sinon la première section
  de B où son kick joue (arriver sur une intro sans beat couperait le beat de A sans rien pour
  prendre le relais).
- **Une machine qui porte le beat de A** ne passe à B que si B amène un beat sur elle.

À la fin, l'écran revient sur SECTIONS, sur la section d'arrivée.

## Groupes de mix

Couper un groupe du Liveset (Kick, Basse, Drums, Instru, ou ceux que vous avez créés sur la
page du Liveset) sur toutes les machines d'un coup, par-dessus les mutes de la section. Un
contrôleur les coupe par leur place dans la liste : *Mute groupe 1* (MIDI Map) coupe le premier. Les niveaux ne sont jamais touchés : le mix reste celui fait dans les
machines. Une nouvelle section remet tous les groupes coupés. Sur un contrôleur, un bouton
allumé veut dire que le groupe joue.

## Macros

Une macro bouge plusieurs paramètres à la fois, chacun entre son min et son max, quand vous
tournez son potard (ou E3 sur la page MACROS). Les slots suivent la section qui joue : les
macros du Liveset, surchargées par celles du morceau, surchargées par celles de la section.
Les potards motorisés et les couronnes de LED reçoivent la valeur de chaque slot au
changement de section. Sur la page MACROS du norns, `P` marque une macro du Liveset, `M` une
macro de morceau et `S` une macro de section.

## Snapshots

16 pads de snapshot par morceau (une grille 4x4 ; changer de morceau change de banque). Un
snapshot mémorise toutes les valeurs que le norns connaît à cet instant sur les machines du
setup : celles qu'il a envoyées (réglages de section, macros, montées, rappels précédents) et
celles qu'il a vues venir des machines (potards tournés). Les machines ne rapportent pas
leur état : un paramètre ni envoyé ni touché n'y figure pas. Les valeurs des macros
sont mémorisées aussi. Les **mutes** ne le sont que si *Mémoriser avec les mutes* est actif au
moment de mémoriser (le pad affiche alors `· M`). Une machine qui recharge son kit au
changement de pattern oublie ce qu'on savait d'elle (même règle que TEMP).

**Modes de rappel** (un seul réglage pour tous les pads) :

- **Instantané**.
- **Quantifié** : sur la grille des mutes (le réglage *les mutes tombent* du morceau ou le
  réglage général).
- **Progressif** sur 1, 2, 3, 4, 6, 8, 12 ou 16 mesures, selon une courbe (droite, lente puis
  rapide, rapide puis lente). Le progressif démarre sur la grille ; chaque paramètre va de sa
  valeur actuelle connue à la valeur mémorisée, et un paramètre sans valeur actuelle connue
  arrive à la fin. Les mutes tombent sur la grille et ne sont jamais progressifs. Un paramètre
  que vous tournez à la main pendant le progressif est laissé à votre main. Un nouveau rappel
  arrête un progressif en cours.

Machines arrêtées, Progressif et Quantifié agissent tout de suite. Rappeler des mutes change
l'état de mute de la section ; un groupe de mix coupé reste coupé. [TEMP](#temp) et les
[montées](#montées) retiennent ce qu'un rappel déplace (TEMP désactivé remet ces paramètres).

Sur le norns : **E2** choisit le pad, **E3** le mode de rappel (instantané, quantifié,
progressif 1…16 mesures). **K3** sur un pad vide y mémorise les valeurs du moment, sur un pad
plein le rappelle. Pour écraser un pad plein : **K2** (le pad choisi clignote), puis **K3**
(**K2** encore annule). Un pad rempli est mémorisé, le
plus brillant est le dernier rappelé ou mémorisé. La courbe et les mutes sont dans PARAMS >
Liveset Manager : *snapshot morph* et *snapshots keep mutes*. Sur un ordinateur, voir
[App de bureau](desktop.md#la-page-live) ; sur un contrôleur, [Contrôleurs](controllers.md).

## TEMP

Appuyez sur **TEMP**, puis tournez des potards ou coupez des pistes sur vos machines : le
norns retient la valeur qu'avait chaque paramètre juste avant votre premier geste, et si chaque
piste jouait. Réappuyez sur **TEMP** : tout ce que vous avez touché revient ensemble, sur la
même grille que les mutes (mesure suivante par défaut, voir [Quand les choses tombent](#quand-les-choses-tombent) ; tout de suite quand les machines
sont arrêtées).

- Une valeur que le norns a envoyée (réglages de section, macros, montées) ou vue passer est
  exacte.
- Sinon, la première valeur que voit le norns est déjà à un cran : il déduit le cran de votre
  geste suivant (70 puis 72 → c'était 68). Un seul cran tourné reste faux d'un cran.
- Une piste coupée ou remise sur la machine revient dans l'autre sens (la machine doit
  envoyer ses mutes : destination des mutes INT + EXT).
- Un changement de pattern avec rechargement du kit oublie les paramètres de la machine (son
  kit est revenu de toute façon), pas ses mutes.

Dans l'app de bureau, la page Live liste ce que TEMP retient tant qu'il est actif : machine,
piste, paramètre, la valeur à laquelle il revient et la valeur actuelle, et si cette valeur est
exacte, déduite de votre geste, ou encore une seule valeur vue (tournez encore pour qu'elle
soit juste).

Vos machines doivent envoyer leurs CC quand vous tournez leurs potards (voir
[Profils de machines](devices.md#exemple--une-boîte-à-rythmes-et-un-synthé)).

## Montées

Une section réglée en **montée** (dialogue de section > Montée) :

- **Durée** : 4, 8, 16 ou 32 mesures, à partir du moment où la section tombe.
- **Ce qui monte** : des macros ou des paramètres seuls, chacun d'une valeur à une autre,
  selon une courbe (droite, lente puis rapide, rapide puis lente).
- **Drop sur** : la section qui suit la montée (ou rester ici).
- **Stop à la fin** : aucun, ou 1 à 8 mesures de silence avant le drop.
- **Au drop, remettre ce que la montée a bougé** : chaque paramètre bougé par ses rampes, et
  chaque potard tourné sur les machines pendant la montée, retrouve la valeur qu'il avait juste
  avant la montée (retenue comme le fait TEMP) : le drop retrouve vos instruments tels qu'ils
  étaient. Une rampe sur un paramètre que le norns n'a ni envoyé ni vu revient à sa valeur de
  départ. Les réglages du drop sont envoyés juste après, et une machine dont le pattern change
  avec rechargement du kit revient telle que son kit est sauvegardé.

Sans stop, les patterns du drop partent au 2e temps de la dernière mesure : une machine qui
bascule à chaque mesure bascule pile sur le drop, et mutes et réglages tombent dessus.

Avec un stop, le norns envoie **Stop** au maître d'horloge à la fin (il doit recevoir le
transport sur son port), compte le silence sur sa propre horloge au tempo du morceau,
prépare le drop pendant que tout est silencieux (les machines arrêtées basculent tout de
suite), puis envoie **Start** : le drop repart de son premier pas.

La page SECTIONS affiche `montee 3/8` puis `stop 1/2`. **K2** arrête une montée en cours
(pendant un stop, les machines repartent tout de suite). Lancer une autre section ou un autre
morceau l'arrête aussi.

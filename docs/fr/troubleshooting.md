# Dépannage

**Une section ou une étape de transition reste *en attente* d'une machine.** L'écran affiche
le nom court de la machine attendue. Réglée pour renvoyer l'écho de ses program change, elle
ne l'a pas renvoyé. Au bout de 4 mesures, le norns
applique quand même (sur la grille) et n'attend plus cette machine ; **K3** (ou *suivante* sur
le contrôleur, **Forcer** sur la page Live) applique tout de suite. Vérifiez que la machine
renvoie ses program change (program change send activé, sur le canal des patterns) et
sauvegardez son projet.

**Une machine ignore les mutes ou les patterns.** Vérifiez ses canaux et ses réglages de
réception (voir [Profils de machines](devices.md#exemple-elektron-digitakt-ii-et-digitone)).
Certaines machines perdent les réglages MIDI qui n'ont pas été sauvegardés dans leur projet :
après tout réglage MIDI, sauvegardez le projet sur la machine, et éteignez le norns par SLEEP
plutôt qu'à la multiprise.

**Les sections se lancent tout de suite au lieu de tomber sur la mesure.** Le norns ne sait
que le maître d'horloge joue qu'après avoir reçu *start* : démarrez le maître d'horloge après
avoir chargé le script.

**Les transitions arrivent sur une intro sans beat.** Marquez la section où les transitions
doivent arriver (*Les transitions arrivent ici* dans le dialogue de section). Sans marque, la
première section où joue le kick est utilisée.

**Le stop d'une montée n'arrête pas les machines.** Le maître d'horloge doit recevoir le
transport (start / stop) sur le port qu'utilise le norns.

**Les potards de mes machines n'arrivent pas à TEMP.** La machine doit envoyer ses CC quand
vous tournez ses potards (parameter output = CC, output channel = track channel sur les
machines Elektron).

**L'éditeur web ne s'ouvre pas.** Sur le norns, il tourne quand le script liveset_manager
tourne (ou toujours, voir [Pour démarrer](getting-started.md)). Utilisez
`http://norns.local:8080` depuis le même réseau ; si `norns.local` n'est pas trouvé, utilisez
l'adresse IP du norns.

**Une machine apparaît *absente du setup*.** Elle porte des pistes de ce morceau mais ne fait
pas partie du setup du Liveset. Ajoutez-la, ou déplacez ou supprimez ses pistes.

**Une machine plante au lancement de la lecture, ou reçoit des messages qu'elle ne devrait
pas.** Regardez le **Câblage MIDI** du setup (voir [Profils de machines](devices.md#câblage-midi-dun-setup)) :
une boucle MIDI, ou un câble DIN qui porte les CC et les program changes d'une machine vers
une autre sur les mêmes canaux. Débranchez un câble à la fois pour trouver le coupable.

**Une machine affiche *(port de DT)*.** Son profil reconnaît le même port USB
qu'une autre machine du setup. Donnez-lui son propre port, ou décochez *en USB* dans le
câblage si elle n'est branchée qu'en DIN.

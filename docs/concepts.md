# Concepts

## Devices

A **device** is an instrument described once by a profile: how norns finds its MIDI port,
how many tracks it has and how they are laid out, how it changes pattern, how its tracks
are muted, and which CC drives each parameter. Profiles live in a library shared by every
Liveset. Nothing is tied to one brand: the player only knows what the profiles say.
See [Device profiles](devices.md).

## Setup

A **setup** is a rig: the devices you bring, in the order they appear in the
editor and on norns, and which one is the **clock master** (the others follow). Several
Livesets can share the same setup. A device that is not part of the setup of the
Liveset playing plays no part in the live: its tracks stay in the songs (in case it comes
back), shown as *not in the setup*, but no section, transition, cut, macro or build-up
touches it.

## Liveset

A **Liveset** is one live set: its songs in set order, its macros, and the tempo gap
accepted for transitions (± BPM, 6 by default).

## Songs

A **song** has a BPM, a key (Camelot code, shown with the key name, e.g. `8A — Am`), and
optionally its own timing for mutes (see [Playing live](playing.md#when-things-land)).

## Tracks

A **track** says where a part lives: device + track number. It also carries:

- a **part** (role): kick, snare, hat, cymbal, perc, bass, lead, chords, pad, arp, vocal,
  fx, other. It is guessed from the name (a track called *Sub Kick* is a kick) and can be
  set by hand. Transitions use it: a beat comes with its kick, hats and percs, its accents
  (snare, clap, cymbals) only where the same parts were playing.
- a **mix group**, one of the Liveset's (its colour in the editor). Mix groups can be cut
  live. A new Liveset has Kick, Bass, Drums and Instrument; rename them, add some (up to 8)
  or delete them on the Liveset page.
- a **nature**: auto, rhythmic, tonal or texture. Auto means the Kick and Drums groups are
  rhythmic and Bass and Instrument tonal; in a group of your own, the part decides (kick,
  snare, hats, cymbals and percs are rhythmic). Transitions use it to decide what must stop when keys clash.

## Sections

A **section** (intro, break, drop…) says, for one moment of a song:

- which **pattern** each device plays (empty = the pattern set before it);
- which tracks are **active** (lit pad) or muted;
- **settings**: CC values sent when the section starts (a snapshot);
- a short **reminder** (shown on the norns screen);
- its own **macros** and slot overrides;
- whether it is a **build-up**, and into which section it drops;
- whether transitions **arrive** here or **leave** from here.

## Macros and slots

A **macro** moves several parameters at once, each between its own min and max. Macros
belong to the Liveset, to one song or to one section. **16 slots** say which macro each knob
of the controller moves; a song can override any slot of the Liveset, a section any slot of
the song. See
[Playing live](playing.md#macros).

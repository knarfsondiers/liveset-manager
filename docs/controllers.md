# MIDI Map

The **MIDI Map** (in the main menu) says which MIDI message drives each live command:
sections, mute groups, TEMP, macros, snapshots. The messages come from a controller: any MIDI
port that is not one of your devices. The commands, by family:

| Action | Control | Behaviour |
|---|---|---|
| Previous section / Next section | button | During a transition, *next* plays the next step; while a step waits for a device, it forces it. |
| Mute Group 1–8 | button | CC: high = the group plays, low = cut (a lit latching button means the group plays). Note: each press toggles. The LED shows the state back. |
| TEMP | button | First press catches, second press brings back. Lit while it listens. |
| Store a snapshot (then a pad) | button | Lit while it waits for a pad: the next pad pressed is overwritten. |
| Snapshot pad 1–16 | button | Empty: stores the values of this moment into it. Stored: recalls it, or overwrites it when Store was pressed just before. LED: bright (127) = last recalled or stored, dim (40) = stored, off = empty. |
| Macro slot 1–16 | knob | Absolute (0–127). Motorised knobs and LED rings follow the section. |

Latching and momentary buttons both work: a latching button sends high then low on
alternate presses, both count as presses.

## Mapping

These ways all write the same list:

- **MIDI Learn** (desktop app): MIDI Map, **Learn** next to an action, then move the
  button or knob; **Learn All** goes through a whole family (transport, mute groups, TEMP, macros,
  snapshots) in a row (**Next** skips one).
- **MIDI Map** in the editor: for each action, the controller (picked among those
  plugged in), the channel, CC or note.
- **Learn on norns**: CONTROLS page, select an action, **K3**, then press the button.
  On the MIX page, **K2** learns the button of the selected group.
- **Teach a programmable controller**: CONTROLS page, select an action, put the controller
  in its MIDI learn mode, select a button on it, then **E3**: norns sends that action's own
  CC to the controller.

The CCs norns teaches, all on channel 16: 102–107 for previous / next section and cut groups 1–4,
108 for TEMP, 110–113 for cut groups 5–8, 70–85 for the 16 macro slots, 109 for Store a snapshot, 86–101 for the 16 snapshot pads.

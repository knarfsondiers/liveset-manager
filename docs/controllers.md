# Controllers

Any MIDI port that is not one of your devices is treated as a controller. Its buttons and
knobs are mapped to **actions**:

| Action | Control | Behaviour |
|---|---|---|
| Previous section / Next section | button | During a transition, *next* plays the next step; while a step waits for a device, it forces it. |
| Cut kick / bass / drums / instruments | button | CC: high = the group plays, low = cut (a lit latching button means the group plays). Note: each press toggles. The LED shows the state back. |
| TEMP | button | First press catches, second press brings back. Lit while it listens. |
| Store a snapshot (then a pad) | button | Lit while it waits for a pad: the next pad pressed is overwritten. |
| Snapshot pad 1–16 | button | Empty: stores the values of this moment into it. Stored: recalls it, or overwrites it when Store was pressed just before. LED: bright (127) = last recalled or stored, dim (40) = stored, off = empty. |
| Macro slot 1–16 | knob | Absolute (0–127). Motorised knobs and LED rings follow the section. |

Latching and momentary buttons both work: a latching button sends high then low on
alternate presses, both count as presses.

## Mapping

Three ways, which all write the same list:

- **Controllers page** of the editor: for each action, the port, channel, CC or note.
- **Learn on norns**: CONTROLS page, select an action, **K3**, then press the button.
  On the MIX page, **K2** learns the button of the selected group.
- **Teach a programmable controller**: CONTROLS page, select an action, put the controller
  in its MIDI learn mode, select a button on it, then **E3**: norns sends that action's own
  CC to the controller.

The CCs norns teaches, all on channel 16: 102–107 for previous / next section and the four
cuts, 108 for TEMP, 70–85 for the 16 macro slots, 109 for Store a snapshot, 86–101 for the 16 snapshot pads.
The presets below do not map snapshots.

## Presets

The Controllers page has starting points. Check them on your unit: some were written from
the manufacturer's factory settings and not yet tried.

| Controller | Mapping |
|---|---|
| Melbourne Instruments Roto-Control | channel 16: buttons CC 102–108 (as toggles), knobs CC 70–85 (two pages of 8) |
| Oxi E16 | channel 16: buttons CC 102–108, the 16 encoders CC 70–85 |
| DJ TechTools Midi Fighter Twister | factory bank 1: pushes on channel 2 (CC 0–3 cuts, 4–5 sections, 6 TEMP), encoders on channel 1 (CC 0–15 macro slots). Set pushes 1–4 to CC Toggle in Midi Fighter Utility. |
| Novation Launch Control XL | factory template 1 (channel 9): track control buttons 1–4 (notes 73–76) cuts, ◀ ▶ (CC 106–107) sections, button 5 (note 77) TEMP, knob rows 1–2 (CC 13–20, 29–36) macro slots |

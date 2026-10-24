#!/usr/bin/env python3
"""Two fake devices on virtual MIDI ports (macOS / Linux), to try the desktop app
without instruments and measure its timing:

* "Fake Digitakt II": clock master. Sends Start then the MIDI clock, echoes a program
  change half a beat before the bar where it switches (as the Digitakt II does), logs
  the mutes and CCs it gets with their position in the bar.
* "Fake Digitone": follower. Measures the clock the app relays to it.

Usage: fake_devices.py [seconds] [bpm]. Give the two devices port_match "Fake Digitakt II"
and "Fake Digitone" (or use a copy of your data where they are renamed).
"""
import statistics
import sys
import threading
import time

import rtmidi

SECONDS = float(sys.argv[1]) if len(sys.argv) > 1 else 30
BPM = float(sys.argv[2]) if len(sys.argv) > 2 else 126
TICK = 60 / BPM / 24


def port(name):
    # clients named after the device: on ALSA the port is "<client>:<port>", the same for
    # its input and output only when both clients have the same name
    o, i = rtmidi.MidiOut(name=name), rtmidi.MidiIn(name=name)
    o.open_virtual_port(name)
    i.ignore_types(sysex=True, timing=False, active_sense=True)
    i.open_virtual_port(name)
    return o, i


dt_out, dt_in = port("Fake Digitakt II")
dn_out, dn_in = port("Fake Digitone")
state = {"ticks": -1, "t0": None, "pending_pc": None}
log, dn_ticks = [], []


def beat_now():
    return max(state["ticks"], 0) / 24


def on_dt(event, _):
    msg, _ = event
    if not msg:
        return
    b = beat_now()
    if msg[0] & 0xF0 == 0xC0:                 # program change: echo before the next bar
        bar = (int(b // 4) + 1) * 4
        if bar - 0.5 < b:
            bar += 4
        state["pending_pc"] = (bar - 0.5, msg)
        log.append((b, "DT got PC %d" % msg[1]))
    elif msg[0] & 0xF0 == 0xB0:
        log.append((b, "DT cc%d=%d ch%d" % (msg[1], msg[2], (msg[0] & 15) + 1)))


def on_dn(event, _):
    msg, _ = event
    if msg and msg[0] == 0xF8:
        dn_ticks.append(time.perf_counter())
    elif msg and msg[0] & 0xF0 in (0xB0, 0xC0):
        log.append((beat_now(), "DN %s" % msg))


dt_in.set_callback(on_dt)
dn_in.set_callback(on_dn)
print("fake devices up: waiting 4 s for the app to see them", flush=True)
time.sleep(4)
dt_out.send_message([0xFA])
start = time.perf_counter()
n = 0
while time.perf_counter() - start < SECONDS:
    target = start + n * TICK
    while time.perf_counter() < target - 0.002:
        time.sleep(0.0005)
    while time.perf_counter() < target:
        pass
    dt_out.send_message([0xF8])
    state["ticks"] += 1
    pc = state["pending_pc"]
    if pc and beat_now() >= pc[0]:
        dt_out.send_message(pc[1])
        log.append((beat_now(), "DT echo PC %d" % pc[1][1]))
        state["pending_pc"] = None
    n += 1
dt_out.send_message([0xFC])
time.sleep(0.3)

iv = [b - a for a, b in zip(dn_ticks, dn_ticks[1:])]
print("\nclock as the Digitone gets it: %d ticks, interval %.3f ms (ideal %.3f), jitter (stdev) %.3f ms, worst %.3f ms"
      % (len(dn_ticks), statistics.mean(iv) * 1000, TICK * 1000, statistics.pstdev(iv) * 1000,
         max(abs(x - TICK) for x in iv) * 1000) if len(iv) > 2 else "\nno clock relayed to the Digitone")
print("\nevents (beat.position in bar):")
for b, what in log:
    print("  bar %3d beat %.3f  %s" % (int(b // 4) + 1, b % 4 + 1, what))

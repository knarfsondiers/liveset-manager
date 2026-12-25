"""Liveset Manager desktop engine: runs norns/liveset_manager/lib/player.lua (the file
norns runs) on a computer, with the norns API it needs provided by norns_shim.lua.

Python side: MIDI ports (python-rtmidi: CoreMIDI, Windows MIDI, ALSA/JACK), the MIDI
clock followed on the clock master and relayed to the followers straight from the MIDI
thread, and a ~1 ms loop that resumes the player's clock tasks. Lua runs on the engine
thread only; the web server talks to it through a queue and a state snapshot.
"""
import collections
import os
import queue
import re
import statistics
import sys
import threading
import time

import rtmidi
from lupa.lua53 import LuaRuntime, lua_type   # Lua 5.3, as on norns

HERE = os.path.dirname(os.path.abspath(__file__))   # norns_shim.lua and live.lua sit here
REALTIME = {0xF8, 0xFA, 0xFB, 0xFC}
# the app's own MIDI clients. ALSA lists them as ports ("Liveset Manager:… 130:0"), and
# Midi Through too: kept out of the slots, or each port opened shows up as a new device
# and the 16 slots fill with the app itself (Raspberry Pi, 24/10)
CLIENT = "Liveset Manager"
NOT_DEVICES = (CLIENT + ":", "Midi Through:", "Microsoft GS Wavetable Synth", "Microsoft MIDI Mapper")
REFUSED_RETRY = 5                         # seconds
ALSA_ADDRESS = re.compile(r" \d+:\d+$")   # "Synth:Synth MIDI 1 20:0"


def port_label(name):
    """A port's name without its ALSA address: the numbers change from one plug to the
    next, and a virtual port's input and output sit on two clients (two addresses)."""
    return ALSA_ADDRESS.sub("", name)


def port_labels(names, windows=sys.platform == "win32"):
    """The labels of a list of ports, in the same order. On Windows, rtmidi ends each name
    with the port's index, which differs between the input and the output of one device
    ("Synth 0" and "Synth 1"): dropped, and a second identical device becomes "Synth #2"."""
    if not windows:
        return [port_label(n) for n in names]
    out = []
    for i, n in enumerate(names):
        n = n[:-len(str(i)) - 1] if n.endswith(" %d" % i) else n
        out.append(n)
    return [n if out[:i].count(n) == 0 else "%s #%d" % (n, out[:i].count(n) + 1) for i, n in enumerate(out)]


class Engine:
    def __init__(self, code_dir, data_root):
        self.code_dir = os.path.join(os.path.abspath(code_dir), "")
        self.data_root = os.path.join(os.path.abspath(data_root), "")
        self.t0 = time.perf_counter()
        self.events = queue.Queue()      # from the MIDI threads: (port, bytes) or ("transport", kind)
        self.actions = queue.Queue()     # from the web server: (name, args)
        self.snap, self.snap_lock = {}, threading.Lock()
        self.send_lock = threading.Lock()
        # ports: 16 slots as on norns, a name keeps its slot while it is plugged
        self.slots = [None] * 16
        self.ins, self.outs = {}, {}     # slot -> MidiIn / MidiOut
        # MIDI clock followed on the master
        self.clock_port, self.internal = None, True
        self.followers = []
        self.ticks, self.running, self.last_tick = 0, False, None
        self.tick_dt = 60 / 120 / 24     # smoothed interval between clock ticks
        self.internal_t0, self.internal_bpm = self.t0, 120.0
        # clock report
        self.intervals = collections.deque(maxlen=24 * 16)   # the last 4 bars of ticks
        self.relay_cost = collections.deque(maxlen=24 * 16)
        self.lateness = collections.deque(maxlen=512)
        self.lua = None
        self.probe = None
        self.refused = {}                              # port name -> when to try it again
        self.port_lock = threading.Lock()

    # ---------- host API for norns_shim.lua ----------
    def now(self):
        return time.perf_counter() - self.t0

    def beats(self):
        if self.internal:
            return (time.perf_counter() - self.internal_t0) * self.internal_bpm / 60
        if not self.running or self.last_tick is None:
            return max(self.ticks, 0) / 24
        frac = min((time.perf_counter() - self.last_tick) / self.tick_dt, 0.999)
        return max(self.ticks + frac, 0) / 24

    def beat_sec(self):
        return 60 / self.internal_bpm if self.internal else self.tick_dt * 24

    def is_running(self):
        return True if self.internal else self.running

    def late(self, beats):
        self.lateness.append(beats * self.beat_sec())

    def send(self, slot, *data):
        out = self.outs.get(int(slot))
        if out is None:
            return
        msg = [int(b) for b in data if b is not None]
        with self.send_lock:
            self._write(out, msg)

    @staticmethod
    def _write(out, msg):
        """A device unplugged this instant, or a driver that refuses: never stop the player."""
        try:
            out.send_message(msg)
        except rtmidi.RtMidiError:
            pass

    def scandir(self, path):
        try:
            names = sorted(os.listdir(path))
        except OSError:
            return ""
        return "\n".join(n + "/" if os.path.isdir(os.path.join(path, n)) else n for n in names)

    def set_clock_port(self, slot):
        self.clock_port = int(slot) if 1 <= int(slot) <= 16 else None
        self.internal = self.clock_port is None

    def set_clock_source(self, v):
        if int(v) == 1:
            self.internal = True

    def on_relay(self, master, followers):
        self.followers = [int(x) for x in str(followers).split(",") if x]

    # ---------- MIDI ports ----------
    def _names(self):
        # one probe each, kept: a new MidiIn / MidiOut is a new CoreMIDI client
        try:
            if self.probe is None:
                self.probe = (rtmidi.MidiIn(name=CLIENT), rtmidi.MidiOut(name=CLIENT))
            ins, outs = port_labels(self.probe[0].get_ports()), port_labels(self.probe[1].get_ports())
        except rtmidi.SystemError:
            return [], [], []
        return sorted(n for n in set(ins) | set(outs) if not n.startswith(NOT_DEVICES)), ins, outs

    def refresh_ports(self):
        names, ins, outs = self._names()
        gone = [i for i, n in enumerate(self.slots) if n is not None and n not in names]
        for n in [n for n in self.refused if n not in names]:
            del self.refused[n]
        # a port that refused to open (Windows: used by another program) is tried again
        new = [n for n in names if n not in self.slots and time.monotonic() >= self.refused.get(n, 0)]
        if not gone and not (new and None in self.slots):
            return False
        changed = bool(gone)
        with self.port_lock:                           # the reader never polls a port being changed
            for i in gone:                             # unplugged: free the slot
                self._close(i + 1)
                self.slots[i] = None
            for n in new:                              # plugged: first free slot
                if None in self.slots:
                    slot = self.slots.index(None) + 1
                    try:
                        self._open(slot, n, ins, outs)
                    except rtmidi.RtMidiError as e:
                        self._close(slot)
                        if n not in self.refused:
                            print("MIDI port refused: %s (%s)" % (n, e), flush=True)
                        self.refused[n] = time.monotonic() + REFUSED_RETRY
                        continue
                    self.refused.pop(n, None)
                    self.slots[slot - 1] = n
                    changed = True
        return changed

    # MIDI input is polled, never called back. A Python callback runs on CoreMIDI's
    # thread and needs the GIL; opening or closing a port waits for that thread, while
    # holding the GIL: the whole app froze, clock relay included (05/10). Polled, the
    # CoreMIDI thread only fills rtmidi's queue.
    def _read_midi(self):
        while True:
            with self.port_lock:
                for slot, i in list(self.ins.items()):
                    while True:
                        try:
                            m = i.get_message()
                        except rtmidi.RtMidiError:
                            break
                        if not m:
                            break
                        self._on_midi(m, slot)
            time.sleep(0.0005)

    def _open(self, slot, name, ins, outs):
        if name in outs:
            o = rtmidi.MidiOut(name=CLIENT)
            o.open_port(outs.index(name))
            self.outs[slot] = o
        if name in ins:
            i = rtmidi.MidiIn(name=CLIENT)
            i.ignore_types(sysex=True, timing=False, active_sense=True)
            i.open_port(ins.index(name))   # read by _read_midi
            self.ins[slot] = i

    def _close(self, slot):
        for d in (self.ins, self.outs):
            p = d.pop(slot, None)
            if p is not None:
                try:
                    p.close_port()
                except rtmidi.RtMidiError:
                    pass

    # MIDI reader: the clock is followed and relayed here, everything else queued
    def _on_midi(self, event, slot):
        msg, _ = event
        if not msg:
            return
        b = msg[0]
        if b in REALTIME and slot == self.clock_port:
            t = time.perf_counter()
            if b == 0xF8:
                if self.last_tick is not None and self.running:
                    dt = t - self.last_tick
                    if 0 < dt < 0.1:
                        self.intervals.append(dt)
                        self.tick_dt += (dt - self.tick_dt) * 0.08
                self.ticks += 1
                self.last_tick = t
            elif b == 0xFA:
                self.ticks, self.running, self.last_tick = -1, True, None
                self.events.put(("transport", "start"))
            elif b == 0xFB:
                self.running = True
                self.events.put(("transport", "continue"))
            elif b == 0xFC:
                self.running = False
                self.events.put(("transport", "stop"))
            with self.send_lock:
                for f in self.followers:
                    o = self.outs.get(f)
                    if o is not None:
                        self._write(o, msg)
            if b == 0xF8:
                self.relay_cost.append(time.perf_counter() - t)
            return
        if b in REALTIME:
            return
        self.events.put((slot, list(msg)))

    # ---------- the engine thread ----------
    def start(self):
        # the MIDI reader waits at most this long for the GIL (default 5 ms)
        sys.setswitchinterval(0.0005)
        threading.Thread(target=self._read_midi, name="liveset-midi", daemon=True).start()
        threading.Thread(target=self._run, name="liveset-engine", daemon=True).start()

    def post(self, name, args):
        self.actions.put((name, list(args or [])))

    def snapshot(self):
        with self.snap_lock:
            return dict(self.snap)

    def port_lines(self):
        return "\n".join(n or "" for n in self.slots)

    def port_names(self):
        return [n for n in self.slots if n]

    def _run(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        host = HostTable(self)
        shim = self.lua.execute(open(os.path.join(HERE, "norns_shim.lua"), encoding="utf-8").read(), host)
        self.refresh_ports()
        shim.ports(self.port_lines())
        live = self.lua.execute('return dofile(...)', os.path.join(HERE, "live.lua"))
        live.init(shim)
        last_ports, last_snap, last_poll = time.perf_counter(), 0, 0
        while True:
            try:
                while True:
                    ev = self.events.get_nowait()
                    if ev[0] == "transport":
                        shim.transport(ev[1])
                    else:
                        shim.on_midi(ev[0], *(ev[1] + [None, None, None])[:3])
            except queue.Empty:
                pass
            try:
                while True:
                    name, args = self.actions.get_nowait()
                    live.act(name, *args)
            except queue.Empty:
                pass
            shim.tick()
            now = time.perf_counter()
            if now - last_ports > 2:
                last_ports = now
                if self.refresh_ports():
                    shim.ports(self.port_lines())
                    self.lua.globals().midi.add()
            if now - last_poll > 1:
                last_poll = now
                live.poll()
            if now - last_snap > 0.05:
                last_snap = now
                st = to_py(live.state())
                st["clock"] = self.clock_report()
                st["ports"] = self.port_names()
                with self.snap_lock:
                    self.snap = st
            time.sleep(0.001)

    def clock_report(self):
        iv, lt, rc = list(self.intervals), list(self.lateness), list(self.relay_cost)
        return {
            "source": "internal" if self.internal else (self.slots[self.clock_port - 1] if self.clock_port else None),
            "bpm": round(60 / self.beat_sec(), 1),
            "tick_jitter_ms": round(statistics.pstdev(iv) * 1000, 3) if len(iv) > 2 else None,
            "relay_ms": round(max(rc) * 1000, 3) if rc else None,
            "late_ms_avg": round(statistics.mean(lt) * 1000, 2) if lt else None,
            "late_ms_max": round(max(lt) * 1000, 2) if lt else None,
        }


class HostTable:
    """What norns_shim.lua calls as host.xxx()."""
    def __init__(self, e):
        self.code_dir, self.data_dir = e.code_dir, e.data_root
        self.now, self.beats, self.beat_sec, self.running = e.now, e.beats, e.beat_sec, e.is_running
        self.late, self.send, self.scandir = e.late, e.send, e.scandir
        self.set_clock_port, self.set_clock_source = e.set_clock_port, e.set_clock_source
        self.on_relay = e.on_relay

    @staticmethod
    def read_file(path):
        try:
            with open(path, encoding="utf-8", newline="") as f:
                return f.read()
        except (OSError, ValueError):
            return None

    @staticmethod
    def write_file(path, text):
        try:
            with open(path, "w", encoding="utf-8", newline="") as f:
                f.write(text)
            return True
        except (OSError, ValueError):
            return False

    @staticmethod
    def rename(src, dst):
        try:
            os.replace(src, dst)
            return True
        except OSError:
            return False


def to_py(v):
    """Lua table -> dict / list (1..n keys) for JSON."""
    if lua_type(v) == "table":
        items = list(v.items())
        keys = [k for k, _ in items]
        if not keys:
            return []
        if all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [to_py(x) for _, x in sorted(items)]
        return {str(k): to_py(x) for k, x in items}
    return v

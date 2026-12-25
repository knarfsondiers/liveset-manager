#!/usr/bin/env python3
"""Starts the packaged app (desktop/dist) with an empty data folder and checks that it
answers: version, editor, Live page, MIDI ports. Leaves it running for `test_app.py --keep`
(screenshots in the build workflow), stops it otherwise. Exit 1 on a failure."""
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
DIST = os.path.join(HERE, "..", "dist")
NAME = "Liveset Manager"
APP = {"darwin": os.path.join(DIST, NAME + ".app", "Contents", "MacOS", NAME),
       "win32": os.path.join(DIST, NAME, NAME + ".exe")}.get(sys.platform, os.path.join(DIST, NAME, NAME))
PORT = os.environ.get("LIVESET_PORT", "8080")
URL = "http://localhost:%s" % PORT

LOG = os.path.join(tempfile.mkdtemp(), "app.log")
env = dict(os.environ, LIVESET_HOME=os.path.join(tempfile.mkdtemp(), "Réglages d'été"), LIVESET_PORT=PORT, LIVESET_NO_BROWSER="1", LIVESET_LOG=LOG)
app = subprocess.Popen([APP], env=env)


def get(path):
    with urllib.request.urlopen(URL + path, timeout=5) as r:
        return r.read().decode("utf-8")


def post(path, data):
    r = urllib.request.Request(URL + path, json.dumps(data).encode("utf-8"), {"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(r, timeout=5) as a:
        return json.loads(a.read().decode("utf-8"))


def wait(what, ok):
    """The Live state once ok(state) holds, within 10 s."""
    end = time.time() + 10
    while time.time() < end:
        live = json.loads(get("/api/live"))
        if ok(live):
            return live
        time.sleep(0.2)
    raise AssertionError(what)


def play():
    """A Liveset with accents, loaded by the player; two snapshots, saved one over the other."""
    rig, name = "Scène", "Fête à Noël"
    post("/api/project/create", {"category": rig, "name": name})
    q = "?" + urllib.parse.urlencode({"c": rig, "p": name})
    p = json.loads(get("/api/project" + q))
    p["songs"] = [{"id": "s1", "title": "Été", "bpm": 126, "camelot": "5A", "tracks": [],
                   "sections": [{"id": "x1", "name": "Intro", "patterns": {}, "muted": {}, "params": []}]}]
    r = urllib.request.Request(URL + "/api/project" + q, json.dumps(p).encode("utf-8"), {"Content-Type": "application/json"}, method="PUT")
    urllib.request.urlopen(r, timeout=5).close()
    post("/api/live", {"action": "load", "args": [rig, name]})
    wait("the Liveset never loaded", lambda s: [x["title"] for x in s.get("songs") or []] == ["Été"])


def check():
    start = time.time()
    while True:                                 # the first start unpacks and is scanned: be patient
        try:
            version = json.loads(get("/api/version"))
            break
        except OSError:
            if app.poll() is not None:
                return "the app stopped (exit %s)" % app.returncode
            if time.time() - start > 60:
                return "no answer after 60 s"
            time.sleep(0.5)
    print("answers after %.1f s: %s" % (time.time() - start, version))
    with open(os.path.join(HERE, "..", "..", "norns", "liveset_manager", "VERSION")) as f:
        if version["version"] != f.read().strip():
            return "wrong version"
    if "Liveset Manager" not in get("/"):
        return "no editor"
    live = {}                                   # the Lua player and rtmidi, inside the package
    while "clock" not in live:
        if time.time() - start > 60:
            return "the player never started"
        time.sleep(0.3)
        live = json.loads(get("/api/live"))
    print("live: clock %s, ports %s" % (live["clock"], live["ports"]))
    try:
        play()
    except AssertionError as e:
        return str(e)
    time.sleep(2)
    return "the app stopped (exit %s)" % app.returncode if app.poll() is not None else None


error = check()
if error or "--keep" not in sys.argv:
    app.terminate()
if error and os.path.exists(LOG):
    with open(LOG, encoding="utf-8", errors="replace") as f:
        print("".join(x for x in f if '"GET /api/' not in x)[-4000:])
print("FAIL " + error if error else "ok")
sys.exit(1 if error else 0)

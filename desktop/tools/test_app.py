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
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
DIST = os.path.join(HERE, "..", "dist")
NAME = "Liveset Manager"
APP = {"darwin": os.path.join(DIST, NAME + ".app", "Contents", "MacOS", NAME),
       "win32": os.path.join(DIST, NAME, NAME + ".exe")}.get(sys.platform, os.path.join(DIST, NAME, NAME))
PORT = os.environ.get("LIVESET_PORT", "8080")
URL = "http://localhost:%s" % PORT

env = dict(os.environ, LIVESET_HOME=tempfile.mkdtemp(), LIVESET_PORT=PORT, LIVESET_NO_BROWSER="1")
app = subprocess.Popen([APP], env=env)


def get(path):
    with urllib.request.urlopen(URL + path, timeout=5) as r:
        return r.read().decode("utf-8")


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
    live = json.loads(get("/api/live"))         # the Lua player and rtmidi, inside the package
    print("live: clock %s, ports %s" % (live["clock"], live["ports"]))
    time.sleep(3)
    return "the app stopped (exit %s)" % app.returncode if app.poll() is not None else None


error = check()
if error or "--keep" not in sys.argv:
    app.terminate()
print("FAIL " + error if error else "ok")
sys.exit(1 if error else 0)

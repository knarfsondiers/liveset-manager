#!/usr/bin/env python3
"""Liveset Manager for a computer (macOS, Windows, Linux), without norns.

Runs the same player as norns (norns/liveset_manager/lib/player.lua) and the same web
editor, plus a Live page that replaces the norns screen: http://localhost:8080/#/live

Data: LIVESET_HOME (default: the app data folder of the system)/liveset/ — the same
layout as dust/data/liveset/ on norns, so a norns set can be copied over as is.
"""
import os
import shutil
import sys
import threading
import webbrowser

HERE = os.path.dirname(os.path.abspath(__file__))
CODE = os.environ.get("LIVESET_CODE", os.path.join(HERE, "..", "norns"))


def app_home():
    if os.environ.get("LIVESET_HOME"):
        return os.environ["LIVESET_HOME"]
    if sys.platform == "darwin":
        return os.path.expanduser("~/Library/Application Support/Liveset Manager")
    if sys.platform.startswith("win"):
        return os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "Liveset Manager")
    return os.path.join(os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share")), "liveset-manager")


def main():
    home = app_home()
    data = os.path.join(home, "liveset")
    os.makedirs(data, exist_ok=True)
    # first run: the default device profiles, as the norns script does
    if not os.path.exists(os.path.join(data, "devices.json")):
        shutil.copy(os.path.join(CODE, "liveset_manager", "data", "devices.json"), os.path.join(data, "devices.json"))
    os.environ["LIVESET_DATA"] = data
    sys.path.insert(0, os.path.join(CODE, "liveset_manager", "web"))
    import server                                # the editor's server, shared with norns
    from engine import Engine

    engine = Engine(CODE, home)
    engine.start()
    server.LIVE = engine
    port = int(os.environ.get("LIVESET_PORT", "8080"))
    httpd = server.ThreadingHTTPServer(("127.0.0.1", port), server.Handler)
    httpd.daemon_threads = True
    url = "http://localhost:%d/#/live" % port
    print("Liveset Manager: %s  (data: %s)" % (url, data), flush=True)
    if not os.environ.get("LIVESET_NO_BROWSER"):
        threading.Timer(0.8, lambda: webbrowser.open(url)).start()
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

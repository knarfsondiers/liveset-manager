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

# packaged app (PyInstaller): everything sits in the bundle; from the repository: ../norns
BASE = getattr(sys, "_MEIPASS", None)
HERE = os.path.join(BASE, "desktop") if BASE else os.path.dirname(os.path.abspath(__file__))
CODE = os.environ.get("LIVESET_CODE", os.path.join(BASE, "norns") if BASE else os.path.join(HERE, "..", "norns"))
sys.path.insert(0, HERE)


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
    base = "http://localhost:%d/" % port
    print("Liveset Manager: %s#/live  (data: %s)" % (base, data), flush=True)
    if not os.environ.get("LIVESET_NO_BROWSER"):
        threading.Timer(0.8, lambda: webbrowser.open(base + "#/live")).start()
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    try:
        control_window(base, data, engine)      # closing it quits the app
    except Exception:                           # no display / no tkinter: console only
        try:
            threading.Event().wait()
        except KeyboardInterrupt:
            pass


def control_window(base, data, engine):
    """A small window: the app has no other one (the pages open in the browser)."""
    import tkinter as tk
    root = tk.Tk()
    root.title("Liveset Manager")
    root.resizable(False, False)
    fr = "fr" in (os.environ.get("LANG", "") + os.environ.get("LC_ALL", "")).lower()
    T = (lambda f, e: f) if fr else (lambda f, e: e)
    tk.Label(root, text="Liveset Manager", font=("Helvetica", 16, "bold")).pack(padx=20, pady=(16, 4))
    status = tk.Label(root, text="", justify="left")
    status.pack(padx=20, pady=4)
    row = tk.Frame(root)
    row.pack(padx=20, pady=10)
    tk.Button(row, text=T("Page Live", "Live page"), command=lambda: webbrowser.open(base + "#/live")).pack(side="left", padx=4)
    tk.Button(row, text=T("Éditeur", "Editor"), command=lambda: webbrowser.open(base + "#/")).pack(side="left", padx=4)
    tk.Label(root, text=T("Fermer cette fenêtre quitte l'app.", "Closing this window quits the app."), fg="#666").pack(padx=20, pady=(0, 14))

    def refresh():
        st = engine.snapshot()
        ports = st.get("ports") or []
        clk = (st.get("clock") or {}).get("source") or T("interne", "internal")
        status.config(text=T("Machines vues : ", "Devices seen: ") + (", ".join(ports) or "—") + "\n" + T("Horloge : ", "Clock: ") + clk)
        root.after(1000, refresh)
    refresh()
    root.mainloop()


if __name__ == "__main__":
    main()

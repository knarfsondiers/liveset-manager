#!/usr/bin/env python3
"""Liveset Manager for a computer (macOS, Windows, Linux), without norns.

Runs the same player as norns (norns/liveset_manager/lib/player.lua) and the same web
editor, plus a Live page that replaces the norns screen: http://localhost:8080/#/live

Data: LIVESET_HOME (default: the app data folder of the system)/liveset/ — the same
layout as dust/data/liveset/ on norns, so a norns set can be copied over as is.
"""
import http.client
import json
import os
import shutil
import socket
import subprocess
import sys
import threading
import webbrowser
from concurrent.futures import ThreadPoolExecutor

# packaged app (PyInstaller): everything sits in the bundle; from the repository: ../norns
BASE = getattr(sys, "_MEIPASS", None)
HERE = os.path.join(BASE, "desktop") if BASE else os.path.dirname(os.path.abspath(__file__))
CODE = os.environ.get("LIVESET_CODE", os.path.join(BASE, "norns") if BASE else os.path.join(HERE, "..", "norns"))
sys.path.insert(0, HERE)


def app_version():
    """"0.5.0 (37532c5, 2026-10-05 16:40)": VERSION, and the commit and date of the build
    (BUILD, written by build.sh; from the repository: the current commit)."""
    def read(name):
        try:
            with open(os.path.join(CODE, "liveset_manager", name), encoding="utf-8") as f:
                return f.read().strip()
        except OSError:
            return ""
    v, b = read("VERSION") or "?", read("BUILD")
    if not b and not BASE:
        try:
            b = subprocess.run(["git", "-C", HERE, "rev-parse", "--short", "HEAD"], capture_output=True, text=True).stdout.strip() + ", source"
        except OSError:
            b = "source"
    return v + (" (" + b + ")" if b else "")


def app_home():
    if os.environ.get("LIVESET_HOME"):
        return os.environ["LIVESET_HOME"]
    if sys.platform == "darwin":
        return os.path.expanduser("~/Library/Application Support/Liveset Manager")
    if sys.platform.startswith("win"):
        return os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "Liveset Manager")
    return os.path.join(os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share")), "liveset-manager")


def main():
    # a windowed app on Windows has no console: sys.stdout and sys.stderr are None there,
    # and any write to them would raise. LIVESET_LOG names a file to read them in.
    log = os.environ.get("LIVESET_LOG")
    for name in ("stdout", "stderr"):
        if log or getattr(sys, name) is None:
            setattr(sys, name, open(log or os.devnull, "a", encoding="utf-8", buffering=1))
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

    # a port given by hand, or no screen to show another one: that port or an error
    ports = [int(os.environ.get("LIVESET_PORT", "8080"))]
    if not os.environ.get("LIVESET_PORT") and not os.environ.get("LIVESET_NO_BROWSER"):
        running, ports = find_ports(PORTS)
        if running:                             # a second player would send everything twice
            print("already running on port %d" % running, flush=True)
            webbrowser.open("http://localhost:%d/#/live" % running)
            return
    engine = Engine(CODE, home)
    engine.start()
    server.LIVE = engine
    web = WebServer(server, ports, data)
    web.start(lan_setting(data))
    print("Liveset Manager %s: %s#/live  (data: %s)" % (app_version(), web.local_url(), data), flush=True)
    if not os.environ.get("LIVESET_NO_BROWSER"):
        threading.Timer(0.8, lambda: webbrowser.open(web.local_url() + "#/live")).start()
    try:
        control_window(web, engine)             # closing it quits the app
    except Exception:                           # no display / no tkinter: console only
        try:
            threading.Event().wait()
        except KeyboardInterrupt:
            pass


# ---------- open to the local network (an iPad or a phone as the Live screen) ----------
def lan_setting(data):
    """settings.json "desktop_lan": the pages reachable from other devices of the network.
    Off by default: anyone on the network could then play the set."""
    if os.environ.get("LIVESET_HOST"):
        return os.environ["LIVESET_HOST"] != "127.0.0.1"
    try:
        with open(os.path.join(data, "settings.json"), encoding="utf-8") as f:
            return bool(json.load(f).get("desktop_lan"))
    except (OSError, ValueError):
        return False


def save_lan_setting(data, on):
    path = os.path.join(data, "settings.json")
    try:
        with open(path, encoding="utf-8") as f:
            s = json.load(f)
    except (OSError, ValueError):
        s = {}
    s["desktop_lan"] = bool(on)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(s, f, ensure_ascii=False, indent=1)
    os.replace(tmp, path)


def lan_addresses():
    """The addresses other devices can use: the .local name and the IP on the network."""
    out = []
    name = socket.gethostname()
    if name:
        out.append(name if name.endswith(".local") else name.split(".")[0] + ".local")
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("192.0.2.1", 9))              # no packet is sent: it only picks the interface
        out.append(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    return out


# 8080 first. Another program can hold it, and Windows can reserve it (Hyper-V, WSL, Docker:
# whole blocks of ports, refused with WinError 10013 though nothing listens there): the others
# are far apart for that reason. 0: any port the system has left.
PORTS = [8080, 8765, 18080, 28080, 0]


def probe(port):
    """What answers on a port of this computer: "liveset" (this app), "other" or None."""
    c = http.client.HTTPConnection("localhost", port, timeout=0.5)
    try:
        c.connect()
    except OSError:
        return None
    try:
        c.request("GET", "/api/live")
        r = c.getresponse()
        return "liveset" if r.status == 200 and r.getheader("Server", "").startswith("liveset-web") else "other"
    except (OSError, http.client.HTTPException):
        return "other"
    finally:
        c.close()


def find_ports(ports):
    """(the port where this app already runs, or None; the ports to try). Asked rather than
    left to bind(): it can accept a port that another program already uses."""
    fixed = [p for p in ports if p]
    with ThreadPoolExecutor(len(fixed)) as pool:    # Windows is slow to refuse: all at once
        found = dict(zip(fixed, pool.map(probe, fixed)))
    running = next((p for p in fixed if found[p] == "liveset"), None)
    return running, [p for p in ports if not found.get(p)]


class WebServer:
    """The editor's HTTP server, on this computer only or on the local network too."""
    def __init__(self, server, ports, data):
        self.server, self.ports, self.data = server, ports, data
        self.port = ports[0]
        self.httpd, self.lan = None, False

    def start(self, lan):
        self.stop()
        self.lan = lan
        host = "0.0.0.0" if lan else "127.0.0.1"
        ports = [self.port] + [p for p in self.ports if p != self.port]     # keep the current one
        for i, port in enumerate(ports):
            try:
                self.httpd = self.server.ThreadingHTTPServer((host, port), self.server.Handler)
                break
            except OSError as e:
                print("port %d refused: %s" % (port, e), flush=True)
                if i == len(ports) - 1:
                    raise
        self.port = self.httpd.server_address[1]
        self.httpd.daemon_threads = True
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def stop(self):
        if self.httpd:
            self.httpd.shutdown()
            self.httpd.server_close()
            self.httpd = None

    def local_url(self):
        return "http://localhost:%d/" % self.port

    def lan_urls(self):
        return ["http://%s:%d/#/live" % (a, self.port) for a in lan_addresses()] if self.lan else []


def ui_language(data):
    """The window's language: the one chosen in the editor, else the system's."""
    try:
        with open(os.path.join(data, "settings.json"), encoding="utf-8") as f:
            chosen = json.load(f).get("language")
        if chosen:
            return chosen
    except (OSError, ValueError, AttributeError):
        pass
    lang = os.environ.get("LC_ALL") or os.environ.get("LANG") or ""
    try:
        if sys.platform == "darwin":            # an app opened from the Finder has no LANG
            out = subprocess.run(["defaults", "read", "-g", "AppleLanguages"], capture_output=True, text=True, timeout=5).stdout
            lang = out.replace("(", " ").replace('"', " ").split()[0]
        elif sys.platform == "win32":
            import ctypes
            import locale
            lang = locale.windows_locale.get(ctypes.windll.kernel32.GetUserDefaultUILanguage(), "")
    except (OSError, IndexError, ValueError, subprocess.SubprocessError):
        pass
    return "fr" if lang.lower().startswith("fr") else "en"


def control_window(web, engine):
    """A small window: the app has no other one (the pages open in the browser)."""
    import tkinter as tk
    root = tk.Tk()
    version = app_version()
    root.title("Liveset Manager " + version.split(" ")[0])
    root.resizable(False, False)
    fr = ui_language(web.data) == "fr"
    T = (lambda f, e: f) if fr else (lambda f, e: e)
    tk.Label(root, text="Liveset Manager", font=("Helvetica", 16, "bold")).pack(padx=20, pady=(16, 0))
    tk.Label(root, text="v" + version, fg="#666").pack(padx=20, pady=(0, 4))
    status = tk.Label(root, text="", justify="left")
    status.pack(padx=20, pady=4)
    row = tk.Frame(root)
    row.pack(padx=20, pady=10)
    tk.Button(row, text=T("Page Live", "Live page"), command=lambda: webbrowser.open(web.local_url() + "#/live")).pack(side="left", padx=4)
    tk.Button(row, text=T("Éditeur", "Editor"), command=lambda: webbrowser.open(web.local_url() + "#/")).pack(side="left", padx=4)

    # an iPad or a phone as the Live screen
    lan = tk.BooleanVar(value=web.lan)
    lan_box = tk.Frame(root)
    lan_box.pack(padx=20, pady=(4, 4), fill="x")
    lan_urls = tk.Label(lan_box, text="", justify="left", fg="#1f5fbf", font=("Helvetica", 13, "bold"))
    lan_help = tk.Label(lan_box, text="", justify="left", fg="#666", wraplength=340)

    def show_lan():
        urls = web.lan_urls()
        lan_urls.config(text="\n".join(urls))
        lan_help.config(text=T("Ouvrez cette adresse sur l'iPad ou le téléphone (même réseau Wi-Fi). "
                               "Tout appareil du réseau peut alors piloter le set.",
                               "Open this address on the iPad or phone (same Wi-Fi network). "
                               "Any device on the network can then play the set.") if urls else "")

    def toggle():
        try:
            web.start(lan.get())
            save_lan_setting(web.data, lan.get())
        except OSError as e:
            lan.set(web.lan)
            lan_help.config(text=str(e))
            return
        show_lan()

    tk.Checkbutton(lan_box, text=T("Accessible depuis le réseau local (iPad, téléphone)",
                                   "Reachable from the local network (iPad, phone)"),
                   variable=lan, command=toggle).pack(anchor="w")
    lan_urls.pack(anchor="w", pady=(4, 0))
    lan_help.pack(anchor="w")
    show_lan()
    tk.Label(root, text=T("Fermer cette fenêtre quitte l'app.", "Closing this window quits the app."), fg="#666").pack(padx=20, pady=(8, 14))

    def refresh():
        st = engine.snapshot()
        ports = st.get("ports") or []
        clk = (st.get("clock") or {}).get("source") or T("interne", "internal")
        status.config(text=T("Machines vues : ", "Devices seen: ") + (", ".join(ports) or "—") + "\n" + T("Horloge : ", "Clock: ") + clk
                      + "\n" + T("Adresse : ", "Address: ") + web.local_url())
        root.after(1000, refresh)
    refresh()

    # the browser opens right after and covers this window: bring it back to the front
    def to_front():
        root.lift()
        root.attributes("-topmost", True)
        root.after(400, lambda: root.attributes("-topmost", False))
    root.after(2000, to_front)
    # macOS: a click on the app's icon (Dock, Finder) while it runs shows this window again
    try:
        root.createcommand("tk::mac::ReopenApplication", lambda: (root.deiconify(), to_front()))
    except tk.TclError:
        pass
    root.mainloop()


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""liveset-web: web editor for Liveset Manager, served by norns.

Standard library only (Python 3.9, no pip on norns).
Data: dust/data/liveset/  (devices.json, categories.json, settings.json,
      macros.json, <category>/<project>.json)
devices.json is the library of device profiles; categories.json says which of them
each category uses, in which order, and which one is the clock master. macros.json
holds the macro presets, shared by every project.
Error responses carry a stable "error" code; the client translates it.
"""
import json
import os
import re
import shutil
import sys
import time
import urllib.parse
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from threading import Lock

HERE = os.path.dirname(os.path.abspath(__file__))
STATIC = os.path.join(HERE, "static")
DATA = os.environ.get("LIVESET_DATA", os.path.expanduser("~/dust/data/liveset"))
BACKUPS = os.path.join(DATA, ".backups")
TRASH = os.path.join(DATA, ".trash")
PORT = int(os.environ.get("LIVESET_PORT", "8080"))
KEEP_BACKUPS = 50  # per project

lock = Lock()
# the desktop app plugs its engine here (Live page); on norns there is none: the
# script plays the set and shows it on the norns screen
LIVE = None
VALID_NAME = re.compile(r"^[^/\\\x00]{1,80}$")
VALID_ID = re.compile(r"^[A-Za-z0-9_-]{1,8}$")
CLOCKS = ("master", "follower", "none")


class ApiError(Exception):
    def __init__(self, status, code):
        super().__init__(code)
        self.status, self.code = status, code


def check_name(name):
    if not name or not VALID_NAME.match(name) or name.startswith("."):
        raise ApiError(400, "invalid_name")
    return name


def project_path(category, name):
    return os.path.join(DATA, check_name(category), check_name(name) + ".json")


def read_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def write_json(path, data):
    """Atomic write: temp file, fsync, rename."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def backup(path, category, name):
    if not os.path.exists(path):
        return
    folder = os.path.join(BACKUPS, category)
    os.makedirs(folder, exist_ok=True)
    shutil.copy2(path, os.path.join(folder, "%s-%s.json" % (name, time.strftime("%Y%m%d-%H%M%S"))))
    old = sorted(f for f in os.listdir(folder) if f.startswith(name + "-"))
    for f in old[:-KEEP_BACKUPS]:
        os.remove(os.path.join(folder, f))


def backup_file(path, stem):
    """Copy of a shared file (devices, categories) before it is overwritten."""
    if not os.path.exists(path):
        return
    os.makedirs(BACKUPS, exist_ok=True)
    shutil.copy2(path, os.path.join(BACKUPS, "%s-%s.json" % (stem, time.strftime("%Y%m%d-%H%M%S"))))
    old = sorted(f for f in os.listdir(BACKUPS) if f.startswith(stem + "-"))
    for f in old[:-KEEP_BACKUPS]:
        os.remove(os.path.join(BACKUPS, f))


def check_devices(d):
    devices, order = d.get("devices"), d.get("order")
    if not isinstance(devices, dict) or not isinstance(order, list):
        raise ApiError(400, "bad_devices")
    if sorted(order) != sorted(devices) or len(set(order)) != len(order):
        raise ApiError(400, "bad_devices")
    for i, p in devices.items():
        if not VALID_ID.match(i) or not isinstance(p, dict):
            raise ApiError(400, "invalid_device_id")
        if not isinstance(p.get("tracks"), int) or not 1 <= p["tracks"] <= 64:
            raise ApiError(400, "bad_devices")
    return d


def check_categories(d):
    cats = d.get("categories")
    if not isinstance(cats, dict):
        raise ApiError(400, "bad_categories")
    for name, c in cats.items():
        check_name(name)
        used = c.get("devices") if isinstance(c, dict) else None
        if not isinstance(used, list):
            raise ApiError(400, "bad_categories")
        ids = [u.get("id") for u in used if isinstance(u, dict)]
        if len(ids) != len(used) or len(set(ids)) != len(ids):
            raise ApiError(400, "bad_categories")
        if any(u.get("clock", "none") not in CLOCKS for u in used):
            raise ApiError(400, "bad_categories")
        if sum(u.get("clock") == "master" for u in used) > 1:
            raise ApiError(400, "two_masters")
    return d


def check_presets(d):
    presets = d.get("presets")
    if not isinstance(presets, dict):
        raise ApiError(400, "bad_presets")
    for name, macros in presets.items():
        check_name(name)
        if not isinstance(macros, list) or not all(isinstance(m, dict) and isinstance(m.get("targets"), list) for m in macros):
            raise ApiError(400, "bad_presets")
    return d


def device_usage():
    """Device id -> ["category / project", ...] for every project with a track on it."""
    usage = {}
    for p in list_projects():
        try:
            project = read_json(project_path(p["category"], p["name"]))
        except (OSError, ValueError):
            continue
        ids = {t.get("device") for s in project.get("songs", []) for t in s.get("tracks", [])}
        for i in ids:
            usage.setdefault(i, []).append("%s / %s" % (p["category"], p["name"]))
    return usage


def midi_ports():
    """Names of the USB MIDI devices plugged into norns (ALSA card names), or the
    ports the desktop engine sees."""
    if LIVE is not None:
        return LIVE.port_names()
    try:
        with open("/proc/asound/cards", encoding="utf-8") as f:
            names = re.findall(r"^\s*\d+ \[[^\]]*\]: .*? - (.+)$", f.read(), re.M)
    except OSError:
        return []
    return [n.strip() for n in names if not n.startswith("snd-")]


def list_projects():
    projects = []
    if not os.path.isdir(DATA):
        return projects
    for category in sorted(os.listdir(DATA)):
        folder = os.path.join(DATA, category)
        if category.startswith(".") or not os.path.isdir(folder):
            continue
        for f in sorted(os.listdir(folder)):
            if not f.endswith(".json"):
                continue
            try:
                songs = len(read_json(os.path.join(folder, f)).get("songs", []))
            except (OSError, ValueError):
                songs = None
            projects.append({"category": category, "name": f[:-5], "songs": songs})
    return projects


def empty_project(category, name):
    return {"version": 1, "rev": 0, "category": category, "name": name,
            "tempo_range": 6, "songs": []}


class Handler(SimpleHTTPRequestHandler):
    server_version = "liveset-web/1"

    def __init__(self, *a, **kw):
        super().__init__(*a, directory=STATIC, **kw)

    def log_message(self, fmt, *args):
        if (self.path or "").startswith("/api/"):
            sys.stderr.write("%s %s\n" % (self.log_date_time_string(), fmt % args))

    def end_headers(self):
        self.send_header("Cache-Control", "no-store" if self.path.startswith("/api/") else "no-cache")
        super().end_headers()

    def send(self, status, data=None):
        body = json.dumps({} if data is None else data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def body(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n > 5_000_000:
            raise ApiError(413, "too_large")
        try:
            return json.loads(self.rfile.read(n).decode("utf-8") or "{}")
        except ValueError:
            raise ApiError(400, "bad_json")

    def parse(self):
        u = urllib.parse.urlparse(self.path)
        return u.path, {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}

    def dispatch(self, method):
        path, query = self.parse()
        try:
            handler = getattr(self, "%s_%s" % (method, path[len("/api/"):].replace("/", "_")), None)
            if handler is None:
                raise ApiError(404, "not_found")
            status, data = handler(query)
            self.send(status, data)
        except ApiError as e:
            self.send(e.status, {"error": e.code})
        except KeyError as e:
            self.send(400, {"error": "missing_field", "field": str(e)})
        except OSError as e:
            self.send(500, {"error": "io_error", "detail": str(e)})

    def do_GET(self):
        if not self.path.startswith("/api/"):
            return super().do_GET()
        self.dispatch("get")

    def do_PUT(self):
        self.dispatch("put")

    def do_POST(self):
        self.dispatch("post")

    # ---- routes ----
    def get_devices(self, q):
        return 200, read_json(os.path.join(DATA, "devices.json"))

    def put_devices(self, q):
        data = check_devices(self.body())
        path = os.path.join(DATA, "devices.json")
        with lock:
            backup_file(path, "devices")
            write_json(path, data)
        return 200, {"ok": True}

    def get_devices_usage(self, q):
        return 200, device_usage()

    def get_midi_ports(self, q):
        return 200, midi_ports()

    def get_categories(self, q):
        path = os.path.join(DATA, "categories.json")
        return 200, read_json(path) if os.path.exists(path) else {"version": 1, "categories": {}}

    def put_categories(self, q):
        data = check_categories(self.body())
        path = os.path.join(DATA, "categories.json")
        with lock:
            backup_file(path, "categories")
            write_json(path, data)
        return 200, {"ok": True}

    def get_macros(self, q):
        path = os.path.join(DATA, "macros.json")
        return 200, read_json(path) if os.path.exists(path) else {"version": 1, "presets": {}}

    def put_macros(self, q):
        data = check_presets(self.body())
        path = os.path.join(DATA, "macros.json")
        with lock:
            backup_file(path, "macros")
            write_json(path, data)
        return 200, {"ok": True}

    def get_live(self, q):
        if LIVE is None:
            raise ApiError(404, "no_live")
        return 200, LIVE.snapshot()

    def post_live(self, q):
        if LIVE is None:
            raise ApiError(404, "no_live")
        d = self.body()
        LIVE.post(d["action"], d.get("args") or [])
        return 200, {"ok": True}

    def get_settings(self, q):
        path = os.path.join(DATA, "settings.json")
        return 200, read_json(path) if os.path.exists(path) else {}

    def put_settings(self, q):
        data = self.body()
        with lock:
            write_json(os.path.join(DATA, "settings.json"), data)
        return 200, {"ok": True}

    def get_projects(self, q):
        return 200, list_projects()

    def get_project(self, q):
        path = project_path(q.get("c"), q.get("p"))
        if not os.path.exists(path):
            raise ApiError(404, "project_not_found")
        return 200, read_json(path)

    def put_project(self, q):
        category, name = q.get("c"), q.get("p")
        path = project_path(category, name)
        new = self.body()
        with lock:
            if not os.path.exists(path):
                raise ApiError(404, "project_not_found")
            current = read_json(path)
            # two devices editing at once: never overwrite blindly
            if new.get("rev") != current.get("rev"):
                raise ApiError(409, "conflict")
            backup(path, category, name)
            new["rev"] = current.get("rev", 0) + 1
            new["category"], new["name"] = category, name
            write_json(path, new)
        return 200, {"rev": new["rev"]}

    def post_project_create(self, q):
        d = self.body()
        with lock:
            path = project_path(d["category"], d["name"])
            if os.path.exists(path):
                raise ApiError(409, "project_exists")
            write_json(path, empty_project(d["category"], d["name"]))
        return 201, {"ok": True}

    def _copy(self, remove_source):
        d = self.body()
        with lock:
            src = project_path(d["category"], d["name"])
            dst = project_path(d["to_category"], d["to_name"])
            if not os.path.exists(src):
                raise ApiError(404, "project_not_found")
            if os.path.exists(dst):
                raise ApiError(409, "project_exists")
            p = read_json(src)
            p["category"], p["name"], p["rev"] = d["to_category"], d["to_name"], 0
            write_json(dst, p)
            if remove_source:
                backup(src, d["category"], d["name"])
                os.remove(src)
        return 200, {"ok": True}

    def post_project_rename(self, q):
        return self._copy(remove_source=True)

    def post_project_duplicate(self, q):
        return self._copy(remove_source=False)

    def post_project_delete(self, q):
        d = self.body()
        with lock:
            src = project_path(d["category"], d["name"])
            if not os.path.exists(src):
                raise ApiError(404, "project_not_found")
            folder = os.path.join(TRASH, d["category"])
            os.makedirs(folder, exist_ok=True)
            os.replace(src, os.path.join(folder, "%s-%s.json" % (d["name"], time.strftime("%Y%m%d-%H%M%S"))))
        return 200, {"ok": True}


def main():
    os.makedirs(DATA, exist_ok=True)
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    server.daemon_threads = True
    print("liveset-web: http://norns.local:%d  (data: %s)" % (PORT, DATA), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()

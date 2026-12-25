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
import ipaddress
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
# Windows reserves these ("C:" would even leave the data folder)
WINDOWS_RESERVED = re.compile(r'[<>:"|?*]')
# names a local network gives its machines; LIVESET_ALLOWED_HOSTS adds others (comma
# separated: a VPN name, a domain of your own)
LOCAL_SUFFIXES = (".local", ".localhost", ".lan", ".home", ".internal", ".localdomain", ".home.arpa")
ALLOWED_HOSTS = {h.strip().lower() for h in os.environ.get("LIVESET_ALLOWED_HOSTS", "").split(",") if h.strip()}
VALID_ID = re.compile(r"^[A-Za-z0-9_-]{1,8}$")
CLOCKS = ("master", "follower", "none")


def send_osc(path, args, port=10111):
    """One OSC message to norns (matron) on this machine: strings and ints."""
    import socket
    import struct
    def pad(b):
        return b + b"\0" * (4 - len(b) % 4)
    tags, data = ",", b""
    for a in args:
        if isinstance(a, int):
            tags += "i"
            data += struct.pack(">i", a)
        else:
            tags += "s"
            data += pad(str(a).encode("utf-8"))
    msg = pad(path.encode()) + pad(tags.encode()) + data
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.sendto(msg, ("127.0.0.1", port))


def app_version():
    """VERSION (in the repository) and BUILD (commit and date, written by the desktop
    build and the norns deploy): which version runs."""
    def read(name):
        try:
            with open(os.path.join(HERE, "..", name), encoding="utf-8") as f:
                return f.read().strip()
        except OSError:
            return ""
    return {"version": read("VERSION") or "?", "build": read("BUILD")}


class ApiError(Exception):
    def __init__(self, status, code):
        super().__init__(code)
        self.status, self.code = status, code


def local_host(host):
    """True when a Host header names this machine as a local network does: an IP address,
    a bare name, a local suffix. A public domain pointed at a local address (DNS
    rebinding) is refused."""
    try:
        name = (urllib.parse.urlsplit("//" + (host or "")).hostname or "").rstrip(".")
    except ValueError:
        return False
    if not name:
        return False
    try:
        ipaddress.ip_address(name)
        return True
    except ValueError:
        return "." not in name or name.endswith(LOCAL_SUFFIXES) or name in ALLOWED_HOSTS


def check_name(name):
    if not name or not VALID_NAME.match(name) or name.startswith(".") or (os.name == "nt" and WINDOWS_RESERVED.search(name)):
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
        if any("usb" in u and not isinstance(u["usb"], bool) for u in used):
            raise ApiError(400, "bad_categories")
        check_wiring(c, ids)
    return d


def check_wiring(c, ids):
    """The setup's MIDI wiring: devices without a profile (extras) and DIN cables."""
    extras, cables = c.get("extras", []), c.get("cables", [])
    if not isinstance(extras, list) or not isinstance(cables, list):
        raise ApiError(400, "bad_wiring")
    for e in extras:
        if not isinstance(e, dict) or not VALID_ID.match(str(e.get("id", ""))) or not isinstance(e.get("name", ""), str):
            raise ApiError(400, "bad_wiring")
    nodes = ids + [e["id"] for e in extras]
    if len(set(nodes)) != len(nodes):
        raise ApiError(400, "bad_wiring")
    ins, outs = set(), set()
    for k in cables:
        if not isinstance(k, dict) or k.get("from") not in nodes or k.get("to") not in nodes \
                or k.get("port") not in ("out", "thru") or k["from"] == k["to"]:
            raise ApiError(400, "bad_wiring")
        # one plug per socket
        if k["to"] in ins or (k["from"], k["port"]) in outs:
            raise ApiError(400, "socket_taken")
        ins.add(k["to"])
        outs.add((k["from"], k["port"]))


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


# ---------- export / import ----------
# An export file carries one set of Liveset machines: its setup, the profiles of its
# devices, and one or all of its Livesets; importing it elsewhere (norns <-> desktop)
# rebuilds the same set. Macro presets, settings and controllers stay where they are.
EXPORT_FORMAT = "liveset-manager"


def walk_devices(obj, ids=None, found=None):
    """Device ids a Liveset names ("device" fields, keys of "patterns"); with ids, renames
    them in place."""
    if isinstance(obj, list):
        for x in obj:
            walk_devices(x, ids, found)
    elif isinstance(obj, dict):
        for k, v in list(obj.items()):
            if k == "device" and isinstance(v, str):
                if found is not None:
                    found.add(v)
                if ids and v in ids:
                    obj[k] = ids[v]
            elif k == "patterns" and isinstance(v, dict):
                if found is not None:
                    found.update(v)
                if ids:
                    obj[k] = {ids.get(d, d): x for d, x in v.items()}
            else:
                walk_devices(v, ids, found)


def used_params(project):
    """Device id -> parameter names the Liveset uses (settings, macros, ramps)."""
    out = {}
    def walk(obj, tracks):
        if isinstance(obj, list):
            for x in obj:
                walk(x, tracks)
        elif isinstance(obj, dict):
            if isinstance(obj.get("param"), str):
                d = obj.get("device") or tracks.get(obj.get("track"))
                if isinstance(d, str):
                    out.setdefault(d, set()).add(obj["param"])
            for v in obj.values():
                walk(v, tracks)
    for song in project.get("songs", []):
        walk(song, {t.get("id"): t.get("device") for t in song.get("tracks", [])})
    walk(project.get("macros", []), {})
    return out


def read_library():
    path = os.path.join(DATA, "devices.json")
    lib = read_json(path) if os.path.exists(path) else {"version": 1, "order": [], "devices": {}}
    lib.setdefault("devices", {})
    lib.setdefault("order", list(lib["devices"]))
    return lib


def read_categories():
    path = os.path.join(DATA, "categories.json")
    c = read_json(path) if os.path.exists(path) else {"version": 1, "categories": {}}
    c.setdefault("categories", {})
    return c


def build_export(category, name=None):
    check_name(category)
    names = [p["name"] for p in list_projects() if p["category"] == category]
    if name is not None:
        if name not in names:
            raise ApiError(404, "project_not_found")
        names = [name]
    lib, cats = read_library(), read_categories()["categories"]
    if not names and category not in cats:
        raise ApiError(404, "category_not_found")
    projects = [read_json(project_path(category, n)) for n in names]
    # a category never set plays with the whole library, as on norns
    setup = cats.get(category) or {"devices": [{"id": i, "clock": lib["devices"][i].get("clock", "none")}
                                                for i in lib["order"] if i in lib["devices"]]}
    wanted = {u["id"] for u in setup["devices"]}
    for p in projects:
        walk_devices(p, found=wanted)
    order = [i for i in lib["order"] if i in wanted and i in lib["devices"]]
    for p in projects:
        p.pop("rev", None)
    return {"format": EXPORT_FORMAT, "version": 1, "exported": time.strftime("%Y-%m-%dT%H:%M:%S"),
            "machines": category, "setup": setup, "order": order,
            "devices": {i: lib["devices"][i] for i in order}, "livesets": projects}


def check_export(b):
    if not isinstance(b, dict) or b.get("format") != EXPORT_FORMAT:
        raise ApiError(400, "bad_export")
    if not isinstance(b.get("version"), int) or b["version"] > 1:
        raise ApiError(400, "export_too_new")
    check_name(b.get("machines"))
    check_devices({"devices": b.get("devices"), "order": b.get("order")})
    check_categories({"categories": {b["machines"]: b.get("setup")}})
    if not isinstance(b.get("livesets"), list):
        raise ApiError(400, "bad_export")
    for p in b["livesets"]:
        if not isinstance(p, dict) or not isinstance(p.get("songs"), list):
            raise ApiError(400, "bad_export")
        check_name(p.get("name"))
    return b


def has_projects(category):
    return any(p["category"] == category for p in list_projects())


def free_name(category, name):
    """name, or "name (2)", "name (3)"... not taken on these machines."""
    n, out = 2, name
    while os.path.exists(project_path(category, out)):
        out = "%s (%d)" % (name, n)
        n += 1
    return out


def import_plan(b, target):
    """What an import would do: each device new / same / different from the library,
    the setup, the Livesets that already exist."""
    check_name(target)
    lib, cats = read_library(), read_categories()["categories"]
    params = {}
    for p in b["livesets"]:
        for d, names in used_params(p).items():
            params.setdefault(d, set()).update(names)
    usage = device_usage()
    devices = []
    for i in b["order"]:
        mine, theirs = lib["devices"].get(i), b["devices"][i]
        state = "new" if mine is None else ("same" if mine == theirs else "differs")
        # what the local profile would lack if it is kept
        missing = sorted(n for n in params.get(i, ()) if n not in (mine or {}).get("params", {}))
        devices.append({"id": i, "name": theirs.get("name", ""), "local_name": (mine or {}).get("name"),
                        "state": state, "missing": missing if state == "differs" else [],
                        "used_by": usage.get(i, []) if state == "differs" else []})
    mine = cats.get(target)
    if mine is None and has_projects(target):   # never set: the whole library
        mine = {"devices": [{"id": i} for i in lib["order"]]}
    setup = "new" if mine is None else ("same" if mine.get("devices") == b["setup"]["devices"] else "differs")
    livesets = [{"name": p["name"], "songs": len(p["songs"]),
                 "exists": os.path.exists(project_path(target, p["name"])),
                 "free": free_name(target, p["name"])} for p in b["livesets"]]
    return {"machines": b["machines"], "target": target, "setup": setup,
            "local_setup": [u["id"] for u in mine["devices"]] if mine else None,
            "devices": devices, "livesets": livesets, "library": list(lib["devices"])}


def do_import(b, target, choices):
    with lock:
        return _import(b, target, choices)


def _import(b, target, choices):
    """choices: devices {id: "keep" | "replace" | "as:<new id>"}, setup "keep" | "replace",
    livesets {name: "replace" | "copy" | "skip"} (a Liveset that does not exist is added)."""
    check_name(target)
    lib, cats = read_library(), read_categories()
    renames, dev_choice = {}, choices.get("devices") or {}
    for i in b["order"]:
        c = dev_choice.get(i, "keep")
        if c.startswith("as:"):
            new = c[3:]
            if not VALID_ID.match(new) or new in lib["devices"] or new in renames.values():
                raise ApiError(400, "invalid_device_id")
            renames[i] = new
        elif c not in ("keep", "replace"):
            raise ApiError(400, "bad_export")
    changed_lib = False
    for i in b["order"]:
        nid = renames.get(i, i)
        if i in renames or nid not in lib["devices"] or dev_choice.get(i) == "replace":
            if nid not in lib["devices"]:
                lib["order"].append(nid)
            lib["devices"][nid] = b["devices"][i]
            changed_lib = True
    setup = {"devices": [dict(u, id=renames.get(u["id"], u["id"])) for u in b["setup"]["devices"]]}
    changed_cats = choices.get("setup") == "replace" or (target not in cats["categories"] and not has_projects(target))
    if changed_cats:
        cats["categories"][target] = setup
        check_categories(cats)
    done = []
    if changed_lib:
        path = os.path.join(DATA, "devices.json")
        backup_file(path, "devices")
        write_json(path, check_devices(lib))
    if changed_cats:
        path = os.path.join(DATA, "categories.json")
        backup_file(path, "categories")
        write_json(path, cats)
    for p in b["livesets"]:
        p = json.loads(json.dumps(p))
        walk_devices(p, renames)
        name, rev = p["name"], 0
        path = project_path(target, name)
        if os.path.exists(path):
            c = (choices.get("livesets") or {}).get(name, "copy")
            if c == "skip":
                continue
            if c == "copy":
                name = free_name(target, name)
                path = project_path(target, name)
            else:
                # a newer rev: an editor still open on the old one gets a conflict
                rev = read_json(path).get("rev", 0) + 1
                backup(path, target, name)
        p["category"], p["name"], p["rev"] = target, name, rev
        write_json(path, p)
        done.append(name)
    return {"livesets": done, "devices": renames}


class Handler(SimpleHTTPRequestHandler):
    server_version = "liveset-web/1"

    def __init__(self, *a, **kw):
        super().__init__(*a, directory=STATIC, **kw)

    def log_message(self, fmt, *args):
        # a windowed app on Windows has no stderr
        if sys.stderr and (getattr(self, "path", "") or "").startswith("/api/"):
            sys.stderr.write("%s %s\n" % (self.log_date_time_string(), fmt % args))

    def end_headers(self):
        self.send_header("Cache-Control", "no-store" if self.path.startswith("/api/") else "no-cache")
        self.send_header("X-Frame-Options", "SAMEORIGIN")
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
        if n > 20_000_000:
            raise ApiError(413, "too_large")
        try:
            return json.loads(self.rfile.read(n).decode("utf-8") or "{}")
        except ValueError:
            raise ApiError(400, "bad_json")

    def parse(self):
        u = urllib.parse.urlparse(self.path)
        return u.path, {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}

    def check_origin(self):
        """Only the editor's own pages use the API: any site open in the same browser could
        otherwise play or delete a set (a form or a fetch sent to localhost)."""
        host = self.headers.get("Host", "")
        if not local_host(host):
            raise ApiError(403, "forbidden_host")
        origin = self.headers.get("Origin")
        if origin is not None and urllib.parse.urlsplit(origin).netloc.lower() != host.lower():
            raise ApiError(403, "forbidden_origin")
        if int(self.headers.get("Content-Length") or 0) and self.headers.get_content_type() != "application/json":
            raise ApiError(415, "json_only")

    def dispatch(self, method):
        path, query = self.parse()
        try:
            self.check_origin()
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

    def post_launch(self, q):
        """Launch a section from the editor while the set is being designed: the desktop
        engine directly, the norns script by OSC (matron listens on 10111)."""
        d = self.body()
        c, p, song, i = check_name(d["c"]), check_name(d["p"]), str(d["song"]), int(d["section"])
        if LIVE is not None:
            LIVE.post("launch_in", [c, p, song, i])
        else:
            send_osc("/liveset/launch", [c, p, song, i])
        return 200, {"ok": True}

    def get_version(self, q):
        return 200, app_version()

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
            # its snapshots (written by the player next to it) go with it
            snap = src[:-5] + ".snap"
            if os.path.exists(snap):
                shutil.copy2(snap, dst[:-5] + ".snap")
            if remove_source:
                backup(src, d["category"], d["name"])
                os.remove(src)
                if os.path.exists(snap):
                    os.remove(snap)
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
            stamp = time.strftime("%Y%m%d-%H%M%S")
            os.replace(src, os.path.join(folder, "%s-%s.json" % (d["name"], stamp)))
            if os.path.exists(src[:-5] + ".snap"):
                os.replace(src[:-5] + ".snap", os.path.join(folder, "%s-%s.snap" % (d["name"], stamp)))
        return 200, {"ok": True}

    # ---- setups (a category: the devices a Liveset plays with) ----
    def post_category_rename(self, q):
        """A setup changes name: its folder, the name inside each of its Livesets, its
        entry in categories.json and norns' last loaded Liveset."""
        d = self.body()
        old, new = check_name(d["category"]), check_name(d["to"])
        with lock:
            cpath = os.path.join(DATA, "categories.json")
            cats = read_json(cpath) if os.path.exists(cpath) else {"version": 1, "categories": {}}
            src, dst = os.path.join(DATA, old), os.path.join(DATA, new)
            if os.path.exists(dst) or new in cats["categories"]:
                raise ApiError(409, "category_exists")
            if not os.path.isdir(src) and old not in cats["categories"]:
                raise ApiError(404, "category_not_found")
            if os.path.isdir(src):
                os.rename(src, dst)
                for f in os.listdir(dst):
                    if f.endswith(".json"):
                        path = os.path.join(dst, f)
                        p = read_json(path)
                        p["category"] = new
                        write_json(path, p)
            if old in cats["categories"]:
                backup_file(cpath, "categories")
                cats["categories"][new] = cats["categories"].pop(old)
                write_json(cpath, cats)
            last = os.path.join(DATA, "last.txt")
            if os.path.exists(last):
                with open(last, encoding="utf-8") as f:
                    lines = f.read().split("\n")
                if lines and lines[0] == old:
                    lines[0] = new
                    with open(last, "w", encoding="utf-8") as f:
                        f.write("\n".join(lines))
        return 200, {"ok": True}

    def post_category_delete(self, q):
        """Only an empty setup goes: its Livesets must be moved or deleted first."""
        d = self.body()
        name = check_name(d["category"])
        with lock:
            folder = os.path.join(DATA, name)
            if os.path.isdir(folder):
                if any(f.endswith(".json") for f in os.listdir(folder)):
                    raise ApiError(409, "category_not_empty")
                try:
                    os.rmdir(folder)
                except OSError:             # stray files: the folder stays, unlisted
                    pass
            cpath = os.path.join(DATA, "categories.json")
            if os.path.exists(cpath):
                cats = read_json(cpath)
                if name in cats.get("categories", {}):
                    backup_file(cpath, "categories")
                    del cats["categories"][name]
                    write_json(cpath, cats)
        return 200, {"ok": True}

    def get_export(self, q):
        return 200, build_export(q.get("c"), q.get("p"))

    def post_import_check(self, q):
        d = self.body()
        b = check_export(d.get("export"))
        return 200, import_plan(b, d.get("target") or b["machines"])

    def post_import(self, q):
        d = self.body()
        b = check_export(d.get("export"))
        return 200, do_import(b, d.get("target") or b["machines"], d)


def main():
    os.makedirs(DATA, exist_ok=True)
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    server.daemon_threads = True
    print("liveset-web: http://norns.local:%d  (data: %s)" % (PORT, DATA), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()

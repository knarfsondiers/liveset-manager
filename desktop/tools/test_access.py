#!/usr/bin/env python3
"""Who can use the editor's API: its own pages, on a local address, and nobody else.
Runs the real server on a free port with an empty data folder. Exit 1 on a failure."""
import http.client
import json
import os
import sys
import tempfile
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
os.environ["LIVESET_DATA"] = tempfile.mkdtemp()
os.environ["LIVESET_ALLOWED_HOSTS"] = "stage.example.org"
sys.path.insert(0, os.path.join(HERE, "..", "..", "norns", "liveset_manager", "web"))
import server  # noqa: E402

httpd = server.ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
threading.Thread(target=httpd.serve_forever, daemon=True).start()
PORT = httpd.server_address[1]
JSON = "application/json"
failed = 0


def check(label, expected, method="GET", path="/api/projects", host="localhost:8080", origin=None, ctype=JSON, body=None):
    global failed
    c = http.client.HTTPConnection("127.0.0.1", PORT, timeout=5)
    headers = {"Host": host}
    if origin:
        headers["Origin"] = origin
    if body is not None:
        headers["Content-Type"] = ctype
    c.request(method, path, body=body, headers=headers)
    got = c.getresponse().status
    ok = got == expected
    failed += not ok
    print("%s %s: %s%s" % ("ok  " if ok else "FAIL", label, got, "" if ok else " (expected %s)" % expected))


def new(name):
    return json.dumps({"category": "Rig", "name": name})


for h in ("localhost:8080", "127.0.0.1:8080", "[::1]:8080", "192.168.1.20:8080", "norns.local:8080", "liveset", "mac.lan:8080", "stage.example.org"):
    check("read from " + h, 200, host=h)
for h in ("evil.example.com", "localhost.evil.com", "local", ""):
    check("read with host '%s'" % h, 200 if h == "local" else 403, host=h)
create = {"method": "POST", "path": "/api/project/create"}
check("create from the editor", 201, body=new("a"), origin="http://localhost:8080", **create)
check("create from an iPad", 201, body=new("b"), host="mac.local:8080", origin="http://mac.local:8080", **create)
check("create from a script, no origin", 201, body=new("c"), **create)
check("create from another site", 403, body=new("d"), origin="https://evil.example.com", **create)
check("create from another local port", 403, body=new("e"), origin="http://localhost:3000", **create)
check("create from a sandboxed page", 403, body=new("f"), origin="null", **create)
check("create as a plain form", 415, body=new("g"), ctype="text/plain", **create)
check("the pages themselves", 200, path="/")
stderr, sys.stderr = sys.stderr, None              # a windowed app on Windows
check("read without a console", 200)
sys.stderr = stderr
left = sorted(p["name"] for p in server.list_projects())
if left != ["a", "b", "c"]:
    failed += 1
    print("FAIL what was written:", left)
httpd.shutdown()
sys.exit(1 if failed else 0)

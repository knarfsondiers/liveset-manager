#!/usr/bin/env python3
"""The port of the editor when 8080 is not available: used by another program, already used
by this app, or refused by the system. Runs the real server with an empty data folder.
--reserve (Windows, administrator): also reserves a port the way Hyper-V does, WinError
10013. Exit 1 on a failure."""
import os
import socket
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.environ["LIVESET_DATA"] = tempfile.mkdtemp()
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", "..", "norns", "liveset_manager", "web"))
import liveset_app as app  # noqa: E402
import server  # noqa: E402

failed = 0


def check(label, got, expected):
    global failed
    failed += got != expected
    print("%s %s: %s%s" % ("ok  " if got == expected else "FAIL", label, got, "" if got == expected else " (expected %s)" % (expected,)))


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Player:                                       # what the server asks of the engine
    def snapshot(self):
        return {}


server.LIVE = Player()
a, b = free_port(), free_port()
check("nothing runs", app.find_ports([a, b, 0]), (None, [a, b, 0]))

other = socket.create_server(("127.0.0.1", a))      # accepts and never answers
check("another program", app.find_ports([a, b, 0]), (None, [b, 0]))
web = app.WebServer(server, app.find_ports([a, b, 0])[1], DATA)
web.start(False)
check("next port", web.port, b)
check("this app already runs", app.find_ports([a, b, 0])[0], b)
web.start(True)
check("same port once open to the network", web.port, b)
check("its address", web.local_url(), "http://localhost:%d/" % b)
check("it answers", app.probe(b), "liveset")
web.stop()
other.close()


class Refusing(server.ThreadingHTTPServer):         # nothing listens, bind() is refused
    def server_bind(self):
        if self.server_address[1] == a:
            raise PermissionError(10013, "refused")
        super().server_bind()


real, server.ThreadingHTTPServer = server.ThreadingHTTPServer, Refusing
web = app.WebServer(server, [a, 0], DATA)
web.start(False)
check("refused: any other port", web.port not in (0, a) and app.probe(web.port), "liveset")
web.stop()
try:
    app.WebServer(server, [a], DATA).start(False)
    check("a port given by hand is not replaced", "started", "error")
except OSError:
    check("a port given by hand is not replaced", "error", "error")
server.ThreadingHTTPServer = real

if "--reserve" in sys.argv:
    netsh = ["netsh", "int", "ipv4"]
    where = ["excludedportrange", "protocol=tcp", "startport=8080", "numberofports=1"]
    subprocess.run(netsh + ["add"] + where, check=True)
    try:
        try:
            real(("127.0.0.1", 8080), server.Handler).server_close()
            check("8080 reserved", "accepted", 10013)
        except OSError as e:
            check("8080 reserved", e.winerror, 10013)
        web = app.WebServer(server, app.find_ports(app.PORTS)[1], DATA)
        web.start(False)
        check("the app starts all the same", web.port != 8080 and app.probe(web.port), "liveset")
        web.stop()
    finally:
        subprocess.run(netsh + ["delete"] + where, check=True)
sys.exit(1 if failed else 0)

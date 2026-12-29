#!/usr/bin/env python3
"""The port of the editor when 8080 is not available: used by another program, already used
by this app, or refused by the system (on Windows: a real WinError 10013 on 8080). Runs the
real server with an empty data folder. Exit 1 on a failure."""
import os
import socket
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

if sys.platform == "win32":                         # the real refusal, on the real port
    # held for itself by another program, without listening: nothing answers, as with a
    # block reserved by Hyper-V, and bind() gives the same WinError 10013
    holder = socket.socket()
    holder.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
    holder.bind(("0.0.0.0", 8080))
    try:
        real(("127.0.0.1", 8080), server.Handler).server_close()
        check("8080 refused by Windows", "accepted", 10013)
    except OSError as e:
        check("8080 refused by Windows", e.winerror, 10013)
    running, ports = app.find_ports(app.PORTS)
    check("nothing answers on 8080", (running, ports[0]), (None, 8080))
    web = app.WebServer(server, ports, DATA)
    web.start(False)
    check("the app starts on the next port", (web.port, app.probe(web.port)), (8765, "liveset"))
    web.stop()
    holder.close()
sys.exit(1 if failed else 0)

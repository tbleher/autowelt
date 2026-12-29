#!/usr/bin/env python3
"""Serves a folder and runs report.py under /fehlerbericht and meet.py under /treffpunkt, for
testing on this computer. Mails are not sent but added to an mbox file.

    tools/server/dev_server.py build/web 8060 /tmp/reports.mbox

With "lan" at the end, other devices in the same network can open it, too:

    tools/server/dev_server.py tools/net_test 8061 /tmp/reports.mbox lan
"""
import os
import socket
import subprocess
import sys
import tempfile
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SCRIPTS = {"/fehlerbericht": "report.py", "/treffpunkt": "meet.py", "/treffpunkt/meet.py": "meet.py"}
FAKE_SENDMAIL = """#!/bin/sh
{ echo "From test $(date -u '+%a %b %e %H:%M:%S %Y')"; sed 's/^From />From /'; echo; } >> "$REPORT_MBOX"
"""


class Handler(SimpleHTTPRequestHandler):
    environment = {}

    def do_POST(self):
        if self.path not in SCRIPTS:
            self.send_error(404)
            return
        env = {"REQUEST_METHOD": "POST", "CONTENT_LENGTH": self.headers.get("Content-Length", ""), **self.environment}
        env["REMOTE_ADDR"] = self.client_address[0]
        if env["REMOTE_ADDR"] == "127.0.0.1":
            # Browsers connect to each other by the address in the network, also on one computer.
            env["REMOTE_ADDR"] = get_lan_address()
        for name in ("Origin", "Referer"):
            if name in self.headers:
                env["HTTP_" + name.upper()] = self.headers[name]
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        done = subprocess.run([sys.executable, "-I", Path(__file__).with_name(SCRIPTS[self.path])], input=body, env=env, stdout=subprocess.PIPE, check=False)
        head, _, content = done.stdout.partition(b"\n\n")
        lines = dict(line.split(": ", 1) for line in head.decode().splitlines())
        self.send_response(int(lines.pop("Status").split()[0]))
        for name, value in lines.items():
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)


def make_server(folder, port, mbox, state, address="127.0.0.1", **settings):
    sendmail = Path(state, "sendmail")
    sendmail.write_text(FAKE_SENDMAIL)
    sendmail.chmod(0o755)
    environment = {"PATH": os.environ["PATH"], "REPORT_TO": "to@example.org", "REPORT_FROM": "games@example.org",
                   "REPORT_HOSTS": "localhost 127.0.0.1 spiele.fam-bleher.de", "REPORT_STATE": str(state),
                   "MEET_HOSTS": f"localhost 127.0.0.1 {address}", "MEET_STATE": str(state),
                   "MEET_STUN_PORT": "47600",
                   "REPORT_SENDMAIL": str(sendmail), "REPORT_MBOX": str(mbox), **settings}
    handler = type("ConfiguredHandler", (Handler,), {"environment": environment})
    return ThreadingHTTPServer((address, port), partial(handler, directory=folder))


def get_lan_address():
    """This computer's address in its network. Connecting UDP only looks up the route; nothing is sent."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.connect(("192.0.2.1", 9))
        return probe.getsockname()[0]


if __name__ == "__main__":
    own_address = get_lan_address() if sys.argv[4:] == ["lan"] else "127.0.0.1"
    with tempfile.TemporaryDirectory() as state_folder:
        server = make_server(sys.argv[1], int(sys.argv[2]), Path(sys.argv[3]).resolve(), state_folder, own_address)
        print(f"http://{own_address}:{server.server_port}/", flush=True)
        server.serve_forever()

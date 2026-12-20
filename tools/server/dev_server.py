#!/usr/bin/env python3
"""Serves a folder and runs report.py under /fehlerbericht, for testing on this
computer. Mails are not sent but added to an mbox file.

    tools/server/dev_server.py build/web 8060 /tmp/reports.mbox
"""
import os
import subprocess
import sys
import tempfile
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SCRIPT = Path(__file__).with_name("report.py")
FAKE_SENDMAIL = """#!/bin/sh
{ echo "From test $(date -u '+%a %b %e %H:%M:%S %Y')"; sed 's/^From />From /'; echo; } >> "$REPORT_MBOX"
"""


class Handler(SimpleHTTPRequestHandler):
    environment = {}

    def do_POST(self):
        if self.path != "/fehlerbericht":
            self.send_error(404)
            return
        env = {"REQUEST_METHOD": "POST", "CONTENT_LENGTH": self.headers.get("Content-Length", ""), **self.environment}
        for name in ("Origin", "Referer"):
            if name in self.headers:
                env["HTTP_" + name.upper()] = self.headers[name]
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        done = subprocess.run([sys.executable, "-I", SCRIPT], input=body, env=env, stdout=subprocess.PIPE, check=False)
        head, _, content = done.stdout.partition(b"\n\n")
        lines = dict(line.split(": ", 1) for line in head.decode().splitlines())
        self.send_response(int(lines.pop("Status").split()[0]))
        for name, value in lines.items():
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)


def make_server(folder, port, mbox, state, **settings):
    sendmail = Path(state, "sendmail")
    sendmail.write_text(FAKE_SENDMAIL)
    sendmail.chmod(0o755)
    environment = {"PATH": os.environ["PATH"], "REPORT_TO": "to@example.org", "REPORT_FROM": "games@example.org",
                   "REPORT_HOSTS": "localhost 127.0.0.1 spiele.fam-bleher.de", "REPORT_STATE": str(state),
                   "REPORT_SENDMAIL": str(sendmail), "REPORT_MBOX": str(mbox), **settings}
    handler = type("ConfiguredHandler", (Handler,), {"environment": environment})
    return ThreadingHTTPServer(("127.0.0.1", port), partial(handler, directory=folder))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as state_folder:
        make_server(sys.argv[1], int(sys.argv[2]), Path(sys.argv[3]).resolve(), state_folder).serve_forever()

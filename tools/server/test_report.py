#!/usr/bin/env python3
"""Tests report.py through dev_server.py: good reports, abuse and limits."""
import base64
import json
import mailbox
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from email import policy
from email.parser import BytesParser
from pathlib import Path

from dev_server import make_server

PNG = b"\x89PNG\r\n\x1a\n" + bytes(range(256))
GOOD = {"game": "Autowelt", "version": "1 (abc+)", "message": "Das Auto hängt – im Tunnel!\nFrom hier an.",
        "info": "Grafik: Ünicode", "files": [{"name": "driving.csv", "text": "t,x\n1,2\n"},
                                             {"name": "screenshot.png", "base64": base64.b64encode(PNG).decode()}]}


class ReportTest(unittest.TestCase):
    def start(self, **settings):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.mbox = Path(folder.name, "mbox")
        server = make_server(folder.name, 0, self.mbox, folder.name, **settings)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.url = f"http://127.0.0.1:{server.server_port}/fehlerbericht"

    def post(self, report, headers=None):
        body = report if isinstance(report, bytes) else json.dumps(report).encode()
        headers = {"Origin": "https://spiele.fam-bleher.de"} if headers is None else headers
        try:
            with urllib.request.urlopen(urllib.request.Request(self.url, body, headers)) as answer:
                return answer.status
        except urllib.error.HTTPError as error:
            error.close()
            return error.code

    def mails(self):
        if not self.mbox.exists():
            return []
        box = mailbox.mbox(self.mbox, factory=lambda f: BytesParser(policy=policy.default).parse(f))
        mails = list(box)
        box.close()
        return mails

    def test_good(self):
        self.start()
        self.assertEqual(self.post(GOOD), 200)
        mail, = self.mails()
        self.assertEqual(mail["To"], "to@example.org")
        self.assertIn("[Autowelt] Fehlerbericht: Das Auto hängt – im Tunnel!", mail["Subject"])
        self.assertIn("Das Auto hängt – im Tunnel!", mail.get_body().get_content())
        self.assertIn("Grafik: Ünicode", mail.get_body().get_content())
        csv, image = mail.iter_attachments()
        self.assertEqual(csv.get_content(), "t,x\n1,2\n")
        self.assertEqual(image.get_content(), PNG)

    def test_readable_as_it_is(self):
        self.start()
        files = [{"name": "a.csv", "text": "1,2," * 40}, {"name": "b.txt", "text": "ä" * 5000}]
        self.assertEqual(self.post({**GOOD, "files": files}), 200)
        self.assertIn("Das Auto hängt – im Tunnel!\n>From hier", self.mbox.read_text())
        self.assertIn("1,2," * 40, self.mbox.read_text())
        self.assertEqual([f.get_content().strip() for f in self.mails()[0].iter_attachments()], [f["text"] for f in files])

    def test_minimal_and_referer(self):
        self.start()
        self.assertEqual(self.post({"game": "Hüpfen", "message": ""}, {"Referer": "https://spiele.fam-bleher.de/x/"}), 200)

    def test_refused(self):
        self.start()
        for headers in ({}, {"Origin": "https://evil.example"}, {"Origin": "null"}, {"Origin": "http://["},
                        {"Referer": "https://spiele.fam-bleher.de.evil.example/"},
                        {"Origin": "https://evil.example", "Referer": "https://spiele.fam-bleher.de/"}):
            self.assertEqual(self.post(GOOD, headers), 403, headers)
        image = {"name": "a.jpg", "base64": base64.b64encode(b"<html>").decode()}
        for change in ({"game": "A\nBcc: x@example.org"}, {"game": "A\n"}, {"game": None}, {"game": ""}, {"message": 5},
                       {"files": [image]}, {"files": [{"name": "a.exe", "text": ""}]}, {"files": [{"name": "../a.txt"}]},
                       {"files": [{"name": "a.jpg", "base64": 5}]}, {"files": [{"name": "a.jpg", "base64": "ä"}]},
                       {"files": ["x"]}, {"files": 3}, {"files": [{"name": "a.txt"}] * 7}):
            self.assertEqual(self.post({**GOOD, **change}), 400, change)
        self.assertEqual(self.post(b"\xff"), 400)
        self.assertEqual(self.post(b"[]"), 400)
        self.assertEqual(self.post(b"[" * 200000), 400)
        self.assertEqual(self.post(b" " * 3_000_001), 413)
        self.assertEqual(self.mails(), [])

    def test_control_characters(self):
        """Godot writes them into the JSON as they are, and a vertical tab as \\v."""
        self.start(REPORT_PER_HOUR="99", REPORT_PER_DAY="99")
        body = json.dumps({**GOOD, "message": "rot@hier"}).encode()
        for bad in [bytes([c]) for c in range(32)] + [b"\x7f", b"\\v", b"\xff"]:
            self.assertEqual(self.post(body.replace(b"@", bad)), 200, bad)
        # A backslash before a v is something else.
        self.assertEqual(self.post({**GOOD, "message": "C:\\video"}), 200)
        mails = self.mails()
        self.assertEqual(len(mails), 36)
        self.assertIn("rothier", mails[27].get_body().get_content())
        self.assertIn("C:\\video", mails[-1].get_body().get_content())

    def test_headers_cannot_be_injected(self):
        self.start()
        text = "Hallo\r\nBcc: x@example.org\u2028\x85Cc: y@example.org\ud800\x00"
        self.assertEqual(self.post({**GOOD, "message": text, "version": text}), 200)
        mail, = self.mails()
        self.assertIsNone(mail["Bcc"])
        self.assertIsNone(mail["Cc"])

    def test_limit(self):
        self.start(REPORT_PER_HOUR="2")
        self.assertEqual([self.post(GOOD) for _ in range(4)], [200, 200, 429, 429])
        self.assertEqual(len(self.mails()), 2)

    def test_mail_failure_is_reported(self):
        self.start(REPORT_SENDMAIL="/bin/false")
        self.assertEqual(self.post(GOOD), 500)


if __name__ == "__main__":
    unittest.main()

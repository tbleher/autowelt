#!/usr/bin/env python3
"""Tests meet.py through dev_server.py: two players meeting, abuse and limits."""
import json
import os
import socket
import struct
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

import meet
import stun
from dev_server import make_server

OFFER, ANSWER = "v=0\r\noffer", "v=0\r\nanswer"


def read_command(process):
    try:
        return (process / "cmdline").read_text()
    except OSError:
        return ""


class MeetTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.state = Path(folder.name, "meet.json")
        server = make_server(folder.name, 0, Path(folder.name, "mbox"), folder.name)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.url = f"http://127.0.0.1:{server.server_port}/treffpunkt"

    def post(self, body, origin="http://localhost:8061"):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        try:
            with urllib.request.urlopen(urllib.request.Request(self.url, body, {"Origin": origin})) as answer:
                return answer.status, json.load(answer)
        except urllib.error.HTTPError as error:
            with error:
                return error.code, json.load(error)

    def ask(self, **request):
        status, answer = self.post(request)
        self.assertEqual(status, 200, answer)
        return answer

    def test_meeting(self):
        room = self.ask(do="open", offer=OFFER)
        self.assertRegex(room["code"], r"^\d{4}$")
        self.assertIsNone(self.ask(do="wait", **room)["answer"])
        guest = self.ask(do="join", code=room["code"])
        self.assertEqual(guest["offer"], OFFER)
        self.ask(do="answer", code=room["code"], key=guest["key"], answer=ANSWER)
        self.assertEqual(self.ask(do="wait", **room)["answer"], ANSWER)
        # Nothing is left of the two.
        self.assertNotIn("v=0", self.state.read_text())
        self.assertEqual(self.state.stat().st_mode & 0o777, 0o600)

    def test_more_guests(self):
        """One code for several guests, one after the other."""
        room = self.ask(do="open", offer=OFFER, more=True)
        for i in range(3):
            guest = self.ask(do="join", code=room["code"])
            self.assertEqual(guest["offer"], OFFER + str(i or ""))
            self.assertEqual(self.post({"do": "join", "code": room["code"]})[0], 409, "two at once")
            self.ask(do="answer", code=room["code"], key=guest["key"], answer=ANSWER)
            self.assertEqual(self.post({"do": "join", "code": room["code"]})[0], 409, "before the answer is fetched")
            self.assertEqual(self.ask(do="wait", **room)["answer"], ANSWER)
            self.assertNotIn("v=0", self.state.read_text())
            self.assertEqual(self.post({"do": "join", "code": room["code"]})[0], 409, "no new offer yet")
            self.assertEqual(self.post({"do": "answer", "code": room["code"], "key": guest["key"], "answer": ANSWER})[0], 404)
            self.assertIsNone(self.ask(do="wait", **room)["answer"])
            self.assertEqual(self.post({"do": "open", "offer": OFFER, "code": room["code"], "key": "guess"})[0], 404)
            self.assertEqual(self.ask(do="open", offer=f"{OFFER}{i + 1}", more=True, **room), room)
        self.assertEqual(self.post({"do": "close", "code": room["code"], "key": "guess"})[0], 404)
        self.ask(do="close", **room)
        self.assertEqual(self.post({"do": "join", "code": room["code"]})[0], 404)

    def test_silent_guest(self):
        """Who takes the offer and never answers does not block the code."""
        now = time.time()
        state = {"rooms": {}, "wrong": []}
        room = meet.handle({"do": "open", "offer": OFFER, "more": True}, state, now)
        join = {"do": "join", "code": room["code"]}
        first = meet.handle(join, state, now)
        with self.assertRaises(meet.Refused):
            meet.handle(join, state, now + meet.ANSWER_TIME - 1)
        self.assertEqual(meet.handle(join, state, now + meet.ANSWER_TIME + 1)["offer"], OFFER)
        with self.assertRaises(meet.Refused):
            meet.handle({"do": "answer", "code": room["code"], "key": first["key"], "answer": ANSWER}, state, now)
        self.assertEqual(state["wrong"], [now], "being busy is no wrong code")

    def test_stun(self):
        """The answer names the asker's own address; anything else gets none; one server at a time."""
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        folder = self.state.parent
        os.environ["MEET_STUN_PORT"] = str(port)
        self.addCleanup(os.environ.pop, "MEET_STUN_PORT")
        self.assertEqual(meet.start_stun(str(folder)), {"port": port})
        meet.start_stun(str(folder))
        request = struct.pack("!HHI", 1, 0, stun.COOKIE) + b"twelve bytes"
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as browser:
            browser.bind(("127.0.0.1", 0))
            browser.settimeout(0.2)
            for _ in range(25):
                browser.sendto(request, ("127.0.0.1", port))
                try:
                    answer = browser.recv(100)
                    break
                except (TimeoutError, ConnectionError):
                    continue
            else:
                self.fail("no answer")
            self.assertEqual(answer[:20], struct.pack("!HHI", 0x101, 12, stun.COOKIE) + b"twelve bytes")
            _, _, _, family, seen, host = struct.unpack("!HHBBHI", answer[20:])
            self.assertEqual((family, seen ^ 0x2112), (1, browser.getsockname()[1]))
            self.assertEqual(socket.inet_ntoa(struct.pack("!I", host ^ stun.COOKIE)), "127.0.0.1")
            while True:  # late answers to repeated requests
                try:
                    browser.recv(100)
                except TimeoutError:
                    break
            for bad in (b"", b"x" * 20, request + b"1234", request[:4] + b"\0" * 16, answer, request * 9):
                browser.sendto(bad, ("127.0.0.1", port))
            with self.assertRaises(TimeoutError):
                browser.recv(100)
        running = [p for p in Path("/proc").glob("[0-9]*") if str(folder) in read_command(p)]
        self.assertEqual(len(running), 1)
        os.kill(int(running[0].name), 15)

    def test_address(self):
        hidden = "a=candidate:1 1 {} 2113937151 ab-12.local 51234 typ host generation 0\r\n"
        letter = "v=0\r\n" + hidden.format("udp") + hidden.format("tcp") + "a=mid:0\r\n"
        real = "a=candidate:19 1 udp 2113937151 {} 51234 typ host generation 0\r\n"
        for address, written in (("192.168.1.7", "192.168.1.7"), ("::ffff:192.168.1.7", "192.168.1.7"), ("2003:d5::7", "2003:d5::7")):
            self.assertEqual(meet.add_address(letter, address), "v=0\r\n" + hidden.format("udp")
                             + real.format(written) + hidden.format("tcp") + "a=mid:0\r\n")
        self.assertEqual(meet.add_address(letter, ""), letter)

    def test_strangers(self):
        room = self.ask(do="open", offer=OFFER)
        code = room["code"]
        self.assertEqual(self.post({"do": "wait", "code": code, "key": "guess"})[0], 404)
        self.assertEqual(self.post({"do": "wait", "code": code})[0], 404)
        # No answer before somebody has joined, whatever the key.
        for key in (None, "", "None", room["key"]):
            self.assertEqual(self.post({"do": "answer", "code": code, "key": key, "answer": ANSWER})[0], 404)
        self.ask(do="join", code=code)
        self.assertEqual(self.post({"do": "join", "code": code})[0], 404, "a second guest")

    def test_bad_requests(self):
        for body in (b"", b"[]", b"{", {}, {"do": "open"}, {"do": "open", "offer": "hello"},
                     {"do": "open", "offer": "v=0\u0000"}, {"do": "open", "offer": 3}):
            self.assertEqual(self.post(body)[0], 400, body)
        self.assertEqual(self.post({"do": "join", "code": ["1"]})[0], 404)
        self.assertEqual(self.post(b" " * (meet.MAX_BYTES + 1))[0], 413)
        self.assertEqual(self.post({"do": "open", "offer": OFFER}, "https://example.org")[0], 403)

    def test_limits(self):
        now = time.time()
        state = {"rooms": {}, "wrong": []}
        room = meet.handle({"do": "open", "offer": OFFER}, state, now)
        with self.assertRaises(meet.Refused):
            meet.handle({"do": "join", "code": room["code"]}, state, now + meet.LIFETIME + 1)
        for _ in range(meet.MAX_ROOMS):
            meet.handle({"do": "open", "offer": OFFER}, state, now)
        with self.assertRaises(meet.Refused) as caught:
            meet.handle({"do": "open", "offer": OFFER}, state, now)
        self.assertEqual(caught.exception.status, 429)
        statuses = []
        for i in range(meet.MAX_WRONG + 1):
            with self.assertRaises(meet.Refused) as caught:
                meet.handle({"do": "join", "code": "none"}, state, now)
            statuses.append(caught.exception.status)
        self.assertEqual(statuses, [404] * meet.MAX_WRONG + [429])


if __name__ == "__main__":
    unittest.main()

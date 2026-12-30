#!/usr/bin/python3 -I
"""CGI script: lets two browsers find each other for a direct connection (WebRTC).

It only passes on one letter each way (the SDP texts); the game's data never comes here.
Every request is a POST with JSON, and so is the answer:

    {"do": "stun"}                                     -> {"port": 3478}
    {"do": "open", "offer": "v=0..."}                  -> {"code": "4821", "key": "..."}
    {"do": "wait", "code": "4821", "key": "..."}       -> {"answer": "v=0..." or null}
    {"do": "join", "code": "4821"}                     -> {"offer": "v=0...", "key": "..."}
    {"do": "answer", "code": "4821", "key": "...", "answer": "v=0..."} -> {}
    {"do": "close", "code": "4821", "key": "..."}      -> {}

Browsers hide their addresses behind names (abc.local) that the other one must look up by multicast,
which fails in some networks. So the address that a request came from is added to its letter. That is
the right one if both devices and the server are in one network, or if they reach the server by IPv6.
On the internet, "stun" starts stun.py for some minutes, which tells browsers how their router shows
them; most home routers lead that address back to the other device at home.

A code works for ten minutes. Usually it is for one guest. With "more": true in "open" it stays: once
the host has fetched an answer, it opens the same code again with its key and a new offer, for the
next guest. Until then "join" is refused with 409 (busy): ask again after a second.

The letters hold network addresses, so each is deleted once it has done its work. Codes are short, for
children to type, so guesses are limited.
"""
import fcntl
import ipaddress
import json
import os
import re
import secrets
import subprocess
import sys
import time
from urllib.parse import urlsplit

MAX_BYTES = 20_000
LIFETIME = 600
# A guest who has not answered for so many seconds makes room for the next one.
ANSWER_TIME = 20
MAX_ROOMS = 100
# Wrong codes per minute, of all players together.
MAX_WRONG = 30
STATUS = {200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed",
          409: "Conflict", 411: "Length Required", 413: "Content Too Large", 429: "Too Many Requests",
          500: "Internal Server Error"}


class Done(Exception):
    """The answer is ready without the rooms."""


class Refused(Exception):
    def __init__(self, status, reason):
        super().__init__(reason)
        self.status = status


def read_request(env, stream):
    if env.get("REQUEST_METHOD") != "POST":
        raise Refused(405, "only POST")
    try:
        host = urlsplit(env.get("HTTP_ORIGIN", "")).hostname
    except ValueError:
        host = None
    if host not in env["MEET_HOSTS"].split():
        raise Refused(403, "wrong origin")
    length = env.get("CONTENT_LENGTH", "")
    if not (length.isascii() and length.isdigit()):
        raise Refused(411, "no length")
    if int(length) > MAX_BYTES:
        raise Refused(413, "too large")
    try:
        request = json.loads(stream.read(int(length)))
    except (ValueError, RecursionError):
        raise Refused(400, "not JSON") from None
    if not isinstance(request, dict):
        raise Refused(400, "not an object")
    return request


def get_letter(request, key):
    letter = request.get(key)
    if not isinstance(letter, str) or not letter.startswith("v=0") or not re.fullmatch(r"[\x20-\x7e\r\n]+", letter):
        raise Refused(400, f"bad {key}")
    return letter


def add_address(letter, address):
    """Repeats each hidden UDP address with the real one."""
    try:
        address = ipaddress.ip_address(address)
    except ValueError:
        return letter
    address = getattr(address, "ipv4_mapped", None) or address
    return re.sub(r"^a=candidate:(\S+) (\d+) (udp) (\d+) \S+\.local (.*(?:\r?\n|$))",
                  lambda m: f"{m[0]}a=candidate:{m[1]}9 {m[2]} {m[3]} {m[4]} {address} {m[5]}",
                  letter, flags=re.MULTILINE | re.IGNORECASE)


def start_stun(folder):
    """Starts stun.py, which ends by itself. If one is running, the new one sees that and ends at once."""
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "stun.py")
    port = int(os.environ.get("MEET_STUN_PORT", "3478"))
    subprocess.Popen([sys.executable, "-I", script, folder, str(port)], stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True, cwd="/")
    return {"port": port}


def find_room(state, request, now, role):
    """The room of a code, for its "host" or "guest" with their key, or for a "new" guest, who may find it busy."""
    code = request.get("code")
    room = state["rooms"].get(code) if isinstance(code, str) else None
    key = request.get("key")
    if role == "new":
        good = room is not None and (room["more"] or room["guest"] is None)
    else:
        expected = room and room[role]
        good = isinstance(key, str) and bool(expected) and secrets.compare_digest(key.encode(), expected.encode())
    if not good:
        state["wrong"].append(now)
        raise Refused(404, "unknown code")
    return code, room


def handle(request, state, now, address=""):
    state["rooms"] = {c: r for c, r in state["rooms"].items() if now - LIFETIME < r["time"] <= now}
    state["wrong"] = [t for t in state["wrong"] if now - 60 < t <= now]
    if len(state["wrong"]) >= MAX_WRONG:
        raise Refused(429, "too many wrong codes")
    rooms = state["rooms"]
    match request.get("do"):
        case "open":
            offer = add_address(get_letter(request, "offer"), address)
            if "code" in request:
                code, room = find_room(state, request, now, "host")
                room.update(guest=None, offer=offer, answer=None)
                return {"code": code, "key": room["host"]}
            if len(rooms) >= MAX_ROOMS:
                raise Refused(429, "too many codes")
            code = next(c for c in iter(lambda: f"{secrets.randbelow(10000):04}", None) if c not in rooms)
            key = secrets.token_urlsafe(16)
            rooms[code] = {"time": now, "host": key, "guest": None, "joined": 0, "offer": offer,
                           "answer": None, "more": request.get("more") is True}
            return {"code": code, "key": key}
        case "join":
            _, room = find_room(state, request, now, "new")
            if room["offer"] is None or room["guest"] and now - room["joined"] < ANSWER_TIME:
                raise Refused(409, "busy")
            room.update(guest=secrets.token_urlsafe(16), joined=now)
            offer = room["offer"]
            if not room["more"]:
                room["offer"] = None
            return {"offer": offer, "key": room["guest"]}
        case "answer":
            answer = add_address(get_letter(request, "answer"), address)
            _, room = find_room(state, request, now, "guest")
            room.update(answer=answer, offer=None)
            return {}
        case "wait":
            code, room = find_room(state, request, now, "host")
            answer = room["answer"]
            if answer and room["more"]:
                room.update(guest=None, answer=None)
            elif answer:
                del rooms[code]
            return {"answer": answer}
        case "close":
            code, _ = find_room(state, request, now, "host")
            del rooms[code]
            return {}
    raise Refused(400, "unknown request")


def main():
    status = 200
    try:
        request = read_request(os.environ, sys.stdin.buffer)
        if request.get("do") == "stun":
            answer = start_stun(os.environ["MEET_STATE"])
            raise Done
        with open(os.path.join(os.environ["MEET_STATE"], "meet.json"), "a+", encoding="ascii") as file:
            os.fchmod(file.fileno(), 0o600)
            fcntl.flock(file, fcntl.LOCK_EX)
            file.seek(0)
            state = json.loads(file.read() or '{"rooms": {}, "wrong": []}')
            try:
                answer = handle(request, state, time.time(), os.environ.get("REMOTE_ADDR", ""))
            finally:  # Wrong codes are counted, too.
                file.seek(0)
                file.truncate()
                file.write(json.dumps(state))
    except Done:
        pass
    except Refused as error:
        status, answer = error.status, {"error": str(error)}
    except Exception as error:  # Goes to Apache's error log; the caller learns no details.
        print(f"meet.py: {type(error).__name__}: {error}", file=sys.stderr)
        status, answer = 500, {"error": "internal error"}
    print(f"Status: {status} {STATUS[status]}\nContent-Type: application/json\nCache-Control: no-store\n")
    print(json.dumps(answer))


if __name__ == "__main__":
    main()

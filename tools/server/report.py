#!/usr/bin/python3 -I
"""CGI script: turns an error report from a game into a mail. Works for any game.

The game POSTs JSON (UTF-8):

    {"game": "Autowelt", "version": "...", "message": "what the player wrote",
     "info": "text about device and game",
     "files": [{"name": "driving.csv", "text": "..."},
               {"name": "screenshot.jpg", "base64": "..."}]}

Only game and message are required. Files may be .txt, .csv, .json, .jpg or .png.
The answer is JSON with "ok"; the HTTP status says what went wrong.

Anyone can call this, so the recipient comes only from the web server's
configuration (environment variables, see README.md), never from the request.
"""
import base64
import binascii
import fcntl
import json
import os
import re
import subprocess
import sys
import time
from email.message import EmailMessage
from email.utils import formatdate, make_msgid
from urllib.parse import urlsplit

MAX_BYTES = 3_000_000
MAX_FILES = 6
MAX_MESSAGE = 5_000
MAX_INFO = 50_000
TEXT_TYPES = {"txt": "plain", "csv": "csv", "json": "plain"}
IMAGE_TYPES = {"jpg": ("jpeg", b"\xff\xd8\xff"), "png": ("png", b"\x89PNG\r\n\x1a\n")}
STATUS = {200: "OK", 400: "Bad Request", 403: "Forbidden", 405: "Method Not Allowed",
          411: "Length Required", 413: "Content Too Large", 429: "Too Many Requests",
          500: "Internal Server Error"}


class Refused(Exception):
    def __init__(self, status, reason):
        super().__init__(reason)
        self.status = status


def check_sender(env):
    """Only pages of our own site. Easy to fake, but it stops simple bots.

    Browsers send Origin with every POST, installed web apps included; the desktop
    game sets a Referer itself.
    """
    allowed = env["REPORT_HOSTS"].split()
    source = env.get("HTTP_ORIGIN") or env.get("HTTP_REFERER") or ""
    try:
        host = urlsplit(source).hostname
    except ValueError:
        host = None
    if host not in allowed:
        raise Refused(403, "wrong origin")


def parse_json(data):
    """Also takes what Godot's JSON.stringify makes of control characters: it writes
    them as they are, or as \\v, both of which JSON forbids. get_text removes them."""
    text = data.decode("utf-8", errors="replace")
    text = re.sub(r"\\(.)", lambda m: m[0] if m[1] in '"\\/bfnrtu' else " ", text, flags=re.DOTALL)
    return json.loads(text, strict=False)


def read_request(env, stream):
    if env.get("REQUEST_METHOD") != "POST":
        raise Refused(405, "only POST")
    check_sender(env)
    length = env.get("CONTENT_LENGTH", "")
    if not (length.isascii() and length.isdigit()):
        raise Refused(411, "no length")
    if int(length) > MAX_BYTES:
        raise Refused(413, "too large")
    try:
        report = parse_json(stream.read(int(length)))
    except json.JSONDecodeError as error:
        raise Refused(400, f"not JSON: {error.msg} at {error.pos}") from None
    except (ValueError, RecursionError):
        raise Refused(400, "not JSON") from None
    if not isinstance(report, dict):
        raise Refused(400, "not an object")
    return report


def get_text(source, key, limit):
    value = source.get(key, "")
    if not isinstance(value, str):
        raise Refused(400, f"{key} is not text")
    # No control characters except tabs and line breaks, and no lone surrogates.
    value = value.replace("\r\n", "\n").replace("\r", "\n")
    value = re.sub(r"[^\t\n\x20-\x7e\xa0-\ud7ff\ue000-\U0010ffff]", "", value)
    return value[:limit]


def choose_encoding(text):
    """Keeps the mail readable as it is; only overlong lines must be encoded."""
    if any(len(line.encode()) > 900 for line in text.split("\n")):
        return "quoted-printable"
    return "7bit" if text.isascii() else "8bit"


def make_mail(report, env):
    game = report.get("game")
    if not isinstance(game, str) or not re.fullmatch(r"[\w .-]{1,40}", game) or not game.isprintable():
        raise Refused(400, "bad game name")
    message = get_text(report, "message", MAX_MESSAGE).strip()
    version = " ".join(get_text(report, "version", 100).split())
    info = get_text(report, "info", MAX_INFO).strip()
    files = report.get("files", [])
    if not isinstance(files, list) or len(files) > MAX_FILES:
        raise Refused(400, "bad files")

    mail = EmailMessage()
    mail["From"] = env["REPORT_FROM"]
    mail["To"] = env["REPORT_TO"]
    mail["Subject"] = f"[{game}] Fehlerbericht: {' '.join(message.split())[:60] or '(ohne Text)'}"
    mail["Date"] = formatdate(localtime=True)
    mail["Message-ID"] = make_msgid(domain=env["REPORT_FROM"].rpartition("@")[2])
    mail["Auto-Submitted"] = "auto-generated"
    body = (f"Spiel: {game}\nVersion: {version or '?'}\n\n"
            f"--- Nachricht ---\n{message or '(ohne Text)'}\n\n"
            f"--- Angaben des Spiels ---\n{info or '(keine)'}\n")
    mail.set_content(body, cte=choose_encoding(body))
    for entry in files:
        add_file(mail, entry)
    return mail


def add_file(mail, entry):
    name = entry.get("name") if isinstance(entry, dict) else None
    match = re.fullmatch(r"[A-Za-z0-9_-]{1,40}\.([a-z]{3,4})", name) if isinstance(name, str) else None
    kind = match and match[1]
    if kind in TEXT_TYPES:
        text = get_text(entry, "text", MAX_BYTES)
        mail.add_attachment(text, subtype=TEXT_TYPES[kind], filename=name, cte=choose_encoding(text))
    elif kind in IMAGE_TYPES:
        subtype, magic = IMAGE_TYPES[kind]
        try:
            data = base64.b64decode(entry.get("base64", ""), validate=True)
        except (binascii.Error, TypeError, ValueError):
            raise Refused(400, "bad base64") from None
        if not data.startswith(magic):
            raise Refused(400, "not an image")
        mail.add_attachment(data, maintype="image", subtype=subtype, filename=name)
    else:
        raise Refused(400, "bad file name")


def count_mail(env):
    """Limits the mails of the last hour and day, for all senders together."""
    limits = ((3600, int(env.get("REPORT_PER_HOUR", "20"))), (86400, int(env.get("REPORT_PER_DAY", "60"))))
    now = time.time()
    with open(os.path.join(env["REPORT_STATE"], "sent"), "a+", encoding="ascii") as file:
        fcntl.flock(file, fcntl.LOCK_EX)
        file.seek(0)
        times = [t for t in map(float, file.read().split()) if now - 86400 < t <= now]
        for seconds, limit in limits:
            if sum(t > now - seconds for t in times) >= limit:
                raise Refused(429, "too many reports")
        file.seek(0)
        file.truncate()
        # Rounded down: a time in the future would not be counted.
        file.write("".join(f"{int(t)}\n" for t in times + [now]))


def send(mail, env):
    command = [env.get("REPORT_SENDMAIL", "/usr/sbin/sendmail"), "-i", "-f", env["REPORT_FROM"], env["REPORT_TO"]]
    done = subprocess.run(command, input=mail.as_bytes(), capture_output=True, timeout=40, check=False)
    if done.returncode:
        raise RuntimeError(f"sendmail: {done.returncode} {done.stderr.decode(errors='replace')[:500]}")


def main():
    status, answer = 200, {"ok": True}
    try:
        mail = make_mail(read_request(os.environ, sys.stdin.buffer), os.environ)
        count_mail(os.environ)
        send(mail, os.environ)
    except Refused as error:  # Apache's error log tells why; the reasons hold no text of the sender.
        print(f"report.py: refused, {error.status} {error}", file=sys.stderr)
        status, answer = error.status, {"ok": False, "error": str(error)}
    except Exception as error:  # Goes to Apache's error log; the caller learns no details.
        print(f"report.py: {type(error).__name__}: {error}", file=sys.stderr)
        status, answer = 500, {"ok": False, "error": "internal error"}
    print(f"Status: {status} {STATUS[status]}\nContent-Type: application/json\nCache-Control: no-store\n")
    print(json.dumps(answer))


if __name__ == "__main__":
    main()

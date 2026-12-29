#!/usr/bin/python3 -I
"""Tells browsers which address and port their router shows for them (STUN, RFC 8489, IPv4 only).

Started by meet.py when players want to meet, so nothing needs to be set up, watched or restarted:
it ends after ten minutes without a request, and a second one ends at once. It answers one kind of
request of at most 100 bytes with 32 bytes, keeps and logs nothing, and answers at most 50 a second,
so it is of no use for flooding others.

    stun.py <folder for the lock> <port>
"""
import fcntl
import os
import socket
import struct
import sys
import time

COOKIE = 0x2112A442
IDLE = 600
MAX_PER_SECOND = 50


def make_answer(request, address):
    """The answer to a binding request, or None for anything else."""
    if not 20 <= len(request) <= 100:
        return None
    kind, length, cookie = struct.unpack_from("!HHI", request)
    if kind != 0x0001 or cookie != COOKIE or length != len(request) - 20:
        return None
    host, port = address
    mapped = struct.pack("!HHBBHI", 0x0020, 8, 0, 1, port ^ (COOKIE >> 16),
                         struct.unpack("!I", socket.inet_aton(host))[0] ^ COOKIE)
    return struct.pack("!HHI", 0x0101, len(mapped), COOKIE) + request[8:20] + mapped


def serve(server, idle=IDLE):
    server.settimeout(5)
    last = second = time.monotonic()
    count = 0
    while time.monotonic() - last < idle:
        try:
            request, address = server.recvfrom(200)
        except (TimeoutError, ConnectionError):
            continue
        answer = make_answer(request, address)
        now = time.monotonic()
        if now - second > 1:
            second, count = now, 0
        count += 1
        if answer is None or count > MAX_PER_SECOND:
            continue
        last = now
        try:
            server.sendto(answer, address)
        except OSError:
            pass


def main():
    with open(os.path.join(sys.argv[1], "stun.lock"), "w", encoding="ascii") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
            server.bind(("", int(sys.argv[2])))
            serve(server)


if __name__ == "__main__":
    main()

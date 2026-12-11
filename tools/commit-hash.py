#!/usr/bin/env python3
"""Compute a Tavern Chest score commitment offline.

Usage:
  python3 tools/commit-hash.py --entry 3 --scores 8,7,9 \
      --reason "Clear setup steps, design section is thin" [--salt SALT] [--criteria 3]

If --salt is left out, a random one is made. Keep the salt: you need the
exact same entry, scores, reason and salt to reveal.

The hash matches chest.CommitHash in gno.land/p/<namespace>/chest/v0:
sha256 of "tavernchest/v1\n<entry>\n<s1,s2,...>\n<byte length of reason>:<reason>\n<salt>"
You can also check it on chain, read-only, with the realm's CommitHash function.
"""
import argparse
import hashlib
import secrets
import sys

MAX_SCORE = 10
MAX_REASON = 280
MAX_SALT = 128
DOMAIN = "tavernchest/v1"


def commit_hash(entry, scores, reason, salt):
    msg = "\n".join([
        DOMAIN,
        str(entry),
        ",".join(str(s) for s in scores),
        "%d:%s" % (len(reason.encode("utf-8")), reason),
        salt,
    ])
    return hashlib.sha256(msg.encode("utf-8")).hexdigest()


def fail(msg):
    print("error: " + msg, file=sys.stderr)
    sys.exit(1)


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--entry", type=int, required=True, help="entry number")
    p.add_argument("--scores", required=True, help="comma-separated scores, 0-10, one per criterion")
    p.add_argument("--reason", required=True, help="one line, up to 280 characters")
    p.add_argument("--salt", help="secret salt; a random one is made if left out")
    p.add_argument("--criteria", type=int, help="number of rubric criteria, to check the score count")
    a = p.parse_args()

    if a.entry < 1:
        fail("entry numbers start at 1")
    scores = []
    for part in a.scores.split(","):
        part = part.strip()
        if not part.isdigit():
            fail("scores must be whole numbers from 0 to %d" % MAX_SCORE)
        v = int(part)
        if v > MAX_SCORE:
            fail("scores must be whole numbers from 0 to %d" % MAX_SCORE)
        scores.append(v)
    if a.criteria is not None and len(scores) != a.criteria:
        fail("this rubric needs %d scores, you gave %d" % (a.criteria, len(scores)))

    # The realm checks these rules at reveal time, after the hash. A reason
    # that breaks them could never be revealed, so catch it now.
    r = a.reason
    if r != r.strip():
        fail("the reason must not start or end with spaces")
    if not r or "\n" in r or "\r" in r:
        fail("the reason must be one non-empty line")
    if len(r.encode("utf-8")) > MAX_REASON:
        fail("the reason is over %d bytes" % MAX_REASON)

    salt = a.salt if a.salt is not None else secrets.token_hex(16)
    if len(salt.encode("utf-8")) > MAX_SALT:
        fail("the salt is over %d bytes" % MAX_SALT)

    h = commit_hash(a.entry, scores, r, salt)
    print("hash:   " + h)
    print("salt:   " + salt)
    print("scores: " + ",".join(str(s) for s in scores))
    print("Keep the salt and the exact reason. You need both to reveal.")


if __name__ == "__main__":
    main()

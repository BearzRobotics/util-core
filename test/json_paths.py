# SPDX-License-Identifier: GPL-2.0-or-later
# Every record on standard input (an array, or one object per line) must name an
# existing file by its path, taken from path_bytes when the name is not UTF-8,
# and at least one record must be such a name.
import json, os, sys

text = sys.stdin.read()
records = json.loads(text) if text.startswith("[") else [json.loads(l) for l in text.splitlines()]
exact = 0
for r in records:
    if r.get("total"):
        continue
    if "path_bytes" in r:
        path = bytes.fromhex(r["path_bytes"])
        exact += 1
    else:
        path = os.fsencode(r["path"])
    os.lstat(path)
sys.exit(0 if records and exact else 1)

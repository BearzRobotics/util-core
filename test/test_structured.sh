#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# test_structured.sh - the description files in data/structured say what the
# programs really do.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$ROOT/zig-out/bin}
export LC_ALL=C
W="$(mktemp -d)" || exit 1
trap 'rm -rf "$W"' EXIT
python3 - "$ROOT" "$BIN" "$W" <<'PY'
import json, os, pathlib, shutil, subprocess, sys

root, bin_dir, work = sys.argv[1:4]
os.chdir(work)
pathlib.Path("f").write_text("x\n")
os.symlink("f", "l")
if os.path.exists(os.path.join(bin_dir, "updatedb")):
    subprocess.run([os.path.join(bin_dir, "updatedb"), "--localpaths=" + work, "--output=" + work + "/db"], capture_output=True)
passed = failed = 0

def check(name, ok):
    global passed, failed
    if ok:
        passed += 1
    else:
        failed += 1
        print("FAIL", name)

def run(*args, **kw):
    return subprocess.run(args, capture_output=True, **kw)

# how to call each so that it writes at least one record; df needs a mount point
operands = {"date": [], "printenv": [], "df": ["/"], "find": ["f"], "env": [], "users": [], "readlink": ["l"],
            "factor": ["12"], "numfmt": ["1000"], "locate": ["-d", work + "/db", "f"], "time": ["true"]}
build = pathlib.Path(root, "build.zig").read_text()
described = build.split("const described = [_][]const u8{")[1].split("}")[0]
listed = sorted(x.strip().strip('"') for x in described.split(",") if x.strip())
files = sorted(p.stem for p in pathlib.Path(root, "data/structured").glob("*.json"))
check("build.zig installs every description", listed == files)

for name in files:
    d = json.loads(pathlib.Path(root, "data/structured", name + ".json").read_text())
    prog = os.path.join(bin_dir, name)
    if not os.path.exists(prog):
        continue
    check(name + ": command", d["command"] == name and d["version"] == 1)
    help_text = run(prog, "--help").stdout.decode()
    check(name + ": identify", d["identify"] and all(m in help_text for m in d["identify"]))
    # a program of the same name elsewhere in PATH (GNU's) must not be taken for ours
    path = [x for x in os.environ.get("PATH", "").split(":") if x and os.path.realpath(x) != os.path.realpath(bin_dir)]
    other = shutil.which(name, path=":".join(path))
    if other and os.path.realpath(other) != os.path.realpath(prog):
        try:
            theirs = run(other, "--help", timeout=10).stdout.decode()
        except Exception:
            theirs = ""
        check(name + ": identify does not match " + other, not all(m in theirs for m in d["identify"]))
    if "json_args" in d:
        ops = operands.get(name, ["f"])
        args = ops + d["json_args"] if d.get("json_args_at") == "end" else d["json_args"] + ops
        r = run(prog, *args)
        text = r.stdout.decode()
        records = json.loads(text) if text.startswith("[") else [json.loads(l) for l in text.splitlines()]
        check(name + ": writes records", r.returncode == 0 and records)
        if records and d.get("shape") != "map":
            missing = [c for c in d.get("columns", []) if c not in records[0]]
            check(name + ": columns exist " + str(missing), not missing)
            if "path_key" in d:
                check(name + ": path key", d["path_key"] in records[0])
    if "json_in_args" in d:
        needs = ["."] if d.get("json_in_needs") else []
        args = d["json_in_args"] + (d.get("json_in_needs", []) + needs)
        r = run(prog, *args, input=b"")
        check(name + ": takes empty input and does nothing", r.returncode == 0 and r.stdout == b"")

print("Summary: %d passed, %d failed" % (passed, failed))
sys.exit(1 if failed else 0)
PY

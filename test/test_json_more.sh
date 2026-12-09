#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# --json of sum, readlink, realpath, locate, numfmt, factor, env, users, time,
# uniq and tree (decision 0003). GNU has no --json, so the values are compared
# with the system tools' text output where there is one, and the text output
# of our own programs must not change. Needs python3.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$ROOT/zig-out/bin}
export LC_ALL=C
W="$(mktemp -d)" || exit 1
trap 'rm -rf "$W"' EXIT
python3 - "$BIN" "$W" <<'PY'
import json, os, subprocess, sys

bin_dir, work = sys.argv[1:3]
os.chdir(work)
passed = failed = 0

def check(name, ok):
    global passed, failed
    if ok:
        passed += 1
    else:
        failed += 1
        print("FAIL", name)

def run(prog, *args, input=None, env=None):
    e = dict(os.environ)
    if env:
        e.update(env)
    return subprocess.run([os.path.join(bin_dir, prog), *args], capture_output=True, input=input, env=e)

def lines(r):
    return [json.loads(l) for l in r.stdout.decode().splitlines()]

def gnu(prog, *args, input=None):
    return subprocess.run([prog, *args], capture_output=True, input=input)

open("a", "w").write("hello\n")
open("b c", "w").write("world")
open("rnd", "wb").write(bytes(range(256)) * 300)
open("empty", "w").write("")
os.symlink("a", "l")
os.symlink("nowhere", "dangling")
os.mkdir("d")
os.symlink("../a", "d/up")
bad = b"bad\xffname"
open(bad, "w").write("x")
os.symlink(b"tg\xfe", b"badlink")

# ---------------------------------------------------------------- sum
for flag, algo in (("-r", "bsd"), ("-s", "sysv"), ("--sysv", "sysv"), (None, "bsd")):
    for f in ("a", "b c", "rnd", "empty"):
        args = ([flag] if flag else []) + [f]
        text = run("sum", *args).stdout.decode().split()
        j = lines(run("sum", "--json", *args))[0]
        check("sum %s %s" % (flag, f), j["path"] == f and j["algorithm"] == algo and
              [j["checksum"], j["blocks"]] == [int(x) for x in text[:2]] and isinstance(j["checksum"], int))
        g = gnu("sum", *args).stdout.decode().split()
        check("sum vs GNU %s %s" % (flag, f), [j["checksum"], j["blocks"]] == [int(x) for x in g[:2]])
r = run("sum", "--json", "a", "nonexistent", "b c")
check("sum missing: other objects, status 1", r.returncode == 1 and len(lines(r)) == 2 and b"nonexistent" in r.stderr)
j = lines(run("sum", "--json", input=b"hello\n"))[0]
check("sum stdin path is null", j["path"] is None)
j = lines(run("sum", "--json", "-", input=b"hello\n"))[0]
check("sum - path is null", j["path"] is None)
j = lines(run("sum", "--json", bad))[0]
check("sum non-UTF-8 name", j["path_bytes"] == bad.hex() and "�" in j["path"])
check("sum text unchanged", run("sum", "a").stdout == gnu("sum", "a").stdout)

# ---------------------------------------------------------------- readlink / realpath
j = lines(run("readlink", "--json", "l"))[0]
check("readlink target", j == {"path": "l", "target": "a"})
r = run("readlink", "--json", "a", "l", "dangling")
check("readlink: non-link prints no object, status 1", r.returncode == 1 and [x["path"] for x in lines(r)] == ["l", "dangling"])
j = lines(run("readlink", "--json", "-f", "l"))[0]
check("readlink -f resolved", j["path"] == "l" and j["resolved"] == gnu("readlink", "-f", "l").stdout.decode().strip() and "target" not in j)
check("readlink -m missing", lines(run("readlink", "--json", "-m", "nope/x"))[0]["resolved"] == gnu("readlink", "-m", "nope/x").stdout.decode().strip())
r = run("readlink", "--json", "-e", "nope", "l")
check("readlink -e failure", r.returncode == 1 and len(lines(r)) == 1)
j = lines(run("readlink", "--json", b"badlink".decode()))[0]
check("readlink non-UTF-8 target", j["target_bytes"] == b"tg\xfe".hex())
check("readlink -z with --json refused", run("readlink", "--json", "-z", "l").returncode == 1)
check("readlink text unchanged", run("readlink", "l").stdout == b"a\n" and run("readlink", "-n", "l").stdout == b"a")

j = lines(run("realpath", "--json", "d/up"))[0]
check("realpath", j == {"path": "d/up", "resolved": gnu("realpath", "d/up").stdout.decode().strip()})
r = run("realpath", "--json", "-e", "a", "nope", "b c")
check("realpath -e: failing operand has no object", r.returncode == 1 and [x["path"] for x in lines(r)] == ["a", "b c"])
j = lines(run("realpath", "--json", "--relative-to=" + work, "d/up"))[0]
check("realpath relative", j["relative"] == gnu("realpath", "--relative-to=" + work, "d/up").stdout.decode().strip() == "a")
j = lines(run("realpath", "--json", "--relative-base=" + work + "/d", "d/up"))[0]
check("realpath relative-base outside base: text form is the absolute name",
      j["relative"] == gnu("realpath", "--relative-base=" + work + "/d", "d/up").stdout.decode().strip())
check("realpath no relative key without option", "relative" not in lines(run("realpath", "--json", "a"))[0])
r = subprocess.run([os.path.join(bin_dir, "realpath"), "--json", "-m", os.path.join(work.encode(), b"x\xff")], capture_output=True)
j = json.loads(r.stdout)
check("realpath non-UTF-8 name", j["resolved_bytes"] == (work.encode() + b"/x\xff").hex() and j["path_bytes"] == j["resolved_bytes"])
check("realpath -z with --json refused", run("realpath", "--json", "-z", "a").returncode == 1)
check("realpath text unchanged", run("realpath", "a").stdout == gnu("realpath", "a").stdout)

# ---------------------------------------------------------------- locate
names = ["/x/one", "/x/two words", "/x/café", "/x/Three", "/x/bad\xffn"]
open("list", "wb").write(b"\n".join(n.encode("latin-1") if n.endswith("n") and "\xff" in n else n.encode() for n in names) + b"\n")
os.mkdir("e")
open(b"e/n\xffm", "w").close()
updatedb = os.path.join(bin_dir, "updatedb")
db = os.path.join(work, "db")
if os.path.exists(updatedb):
    r = subprocess.run([updatedb, "--localpaths=" + work + "/d " + work + "/a " + work + "/e", "--output=" + db], capture_output=True)
    if os.path.exists(db):
        text = run("locate", "-d", db, "/").stdout.decode(errors="replace").split("\n")[:-1]
        arr = json.loads(run("locate", "-d", db, "--json", "/").stdout)
        check("locate array = text names", [x["path"] for x in arr] == text and len(arr) > 0)
        ln = lines(run("locate", "-d", db, "--json=lines", "/"))
        check("locate lines = text names", [x["path"] for x in ln] == text)
        check("locate -b matches", [x["path"] for x in json.loads(run("locate", "-d", db, "--json", "-b", "up").stdout)] ==
              run("locate", "-d", db, "-b", "up").stdout.decode().split("\n")[:-1])
        bj = [x for x in arr if "path_bytes" in x]
        check("locate non-UTF-8 name: path_bytes", len(bj) == 1 and bytes.fromhex(bj[0]["path_bytes"]) == work.encode() + b"/e/n\xffm" and "\ufffd" in bj[0]["path"])
        check("locate lines non-UTF-8", any("path_bytes" in x for x in ln))
        check("locate -c", json.loads(run("locate", "-d", db, "--json", "-c", "/").stdout) == {"count": len(text)})
        check("locate no match: empty array, status 1", run("locate", "-d", db, "--json", "zzzqqq").stdout == b"[]\n" and
              run("locate", "-d", db, "--json", "zzzqqq").returncode == 1)
        check("locate lines no match: no output", run("locate", "-d", db, "--json=lines", "zzzqqq").stdout == b"")
        check("locate -l limit", len(json.loads(run("locate", "-d", db, "--json", "-l", "1", "/").stdout)) == 1)
        check("locate -0 refused", run("locate", "-d", db, "--json", "-0", "/").returncode == 1)
        check("locate -S refused", run("locate", "-d", db, "--json", "-S", "/").returncode == 1)
        check("locate bad form", run("locate", "-d", db, "--json=xml", "/").returncode == 1)
        check("locate text unchanged", run("locate", "-d", db, "-b", "up").stdout == b"%s/d/up\n" % work.encode())
r = run("locate", "-d", "/nonexistent/db", "--json", "x")
check("locate missing database: diagnostic, no JSON", r.returncode != 1 or r.stdout in (b"", b"[]\n"))

# ---------------------------------------------------------------- numfmt
def numfmt(*args, input=None):
    return run("numfmt", *args, input=input)

for args, inp in ((["--to=si"], "1000\n2500000\n"), (["--to=iec"], "2048\n"), (["--from=si"], "1K\n3M\n"),
                  (["--to=iec-i", "--padding=8"], "4096\n"), (["--grouping"], "1234567\n"), (["--from-unit=1024"], "3\n"),
                  (["--field=2"], "a 1000 b\n"), (["--suffix=B", "--to=si"], "5000B\n"), (["--format=%.2f"], "1.5\n")):
    t = numfmt(*args, input=inp.encode())
    j = lines(numfmt("--json", *args, input=inp.encode()))
    gt = gnu("numfmt", *args, input=inp.encode())
    check("numfmt %s: output = text line" % args, [x["output"] for x in j] == t.stdout.decode().split("\n")[:-1] or
          args[0] == "--field=2" and j[0]["output"] == t.stdout.decode().split()[1])
    check("numfmt %s: text = GNU" % args, t.stdout == gt.stdout)
    check("numfmt %s: input" % args, [x["input"] for x in j] == [s for s in inp.split("\n") if s] or args[0] == "--field=2")
j = lines(numfmt("--json", "--to=si", "1500"))[0]
check("numfmt value number", j == {"input": "1500", "output": "1.5k", "value": 1500} and isinstance(j["value"], int))
j = lines(numfmt("--json", "--from=si", "1K"))[0]
check("numfmt from value", j["value"] == 1000 and j["output"] == "1000")
j = lines(numfmt("--json", "--format=%.2f", "1.5"))[0]
check("numfmt fractional value", j["value"] == 1.5 and j["output"] == "1.50")
r = numfmt("--json", "--invalid=warn", "--from=si", "1K", "abc", "2K")
js = lines(r)
check("numfmt invalid=warn: object with the input as output and no value",
      len(js) == 3 and js[1] == {"input": "abc", "output": "abc"} and b"invalid number" in r.stderr and r.returncode == 0)
r = numfmt("--json", "--invalid=fail", "--from=si", "1K", "abc", "2K")
check("numfmt invalid=fail: status 2, stderr", r.returncode == 2 and len(lines(r)) == 3 and b"invalid number" in r.stderr)
r = numfmt("--json", "--from=si", "1K", "abc", "2K")
check("numfmt invalid=abort: stops, status 2", r.returncode == 2 and len(lines(r)) == 1)
r = numfmt("--json", "--invalid=ignore", "--from=si", "abc")
check("numfmt invalid=ignore: silent", r.returncode == 0 and r.stderr == b"" and lines(r) == [{"input": "abc", "output": "abc"}])
r = numfmt("--json", "--header", "--to=si", input=b"H1 H2\n1000\n")
check("numfmt header skipped", [x["input"] for x in lines(r)] == ["1000"])
check("numfmt text unchanged", numfmt("--to=si", "1500").stdout == gnu("numfmt", "--to=si", "1500").stdout)

# ---------------------------------------------------------------- factor
for n in ("0", "1", "2", "12", "360", "97", "18446744073709551615", "340282366920938463463374607431768211455",
          "1000000000000000000000000000057"):
    j = lines(run("factor", "--json", n))[0]
    t = run("factor", n).stdout.decode().strip().split(":")
    g = gnu("factor", n).stdout.decode().strip().split(":")
    check("factor %s" % n, j["number"] == t[0] and j["factors"] == t[1].split() and all(isinstance(x, str) for x in j["factors"]))
    if g[0] == t[0]:
        check("factor %s vs GNU" % n, j["factors"] == g[1].split())
r = run("factor", "--json", "12", "x", "7")
check("factor invalid token", r.returncode == 1 and [x["number"] for x in lines(r)] == ["12", "7"] and b"not a valid" in r.stderr)
check("factor stdin", [x["number"] for x in lines(run("factor", "--json", input=b"6 10\n15\n"))] == ["6", "10", "15"])
check("factor -h refused", run("factor", "--json", "-h", "12").returncode == 1)
check("factor text unchanged", run("factor", "12").stdout == b"12: 2 2 3\n" and run("factor", "-h", "12").stdout == b"12: 2^2 3\n")

# ---------------------------------------------------------------- env
env = {"JSON_A": "1", "JSON_B": "café \"q\""}
r = run("env", "--json", env=env)
d = json.loads(r.stdout)
check("env map", d.get("JSON_A") == "1" and d.get("JSON_B") == env["JSON_B"] and set(d) == set(os.environ) | set(env))
check("env = printenv --json", d == json.loads(run("printenv", "--json", env=env).stdout))
d = json.loads(run("env", "--json", "-i", "X=1", "Y=2").stdout)
check("env -i with assignments", d == {"X": "1", "Y": "2"})
d = json.loads(run("env", "--json", "-u", "JSON_A", env=env).stdout)
check("env -u", "JSON_A" not in d and "JSON_B" in d)
d = json.loads(run("env", "--json", "-i").stdout)
check("env -i empty", d == {})
r = run("env", "--json", "echo", "hi")
check("env --json with a command: usage error 125", r.returncode == 125 and r.stdout == b"")
r = run("env", "--json", "-0")
check("env --json -0 refused", r.returncode == 125)
t = run("env", "-i", "A=1", "B=2")
check("env text unchanged", t.stdout == b"A=1\nB=2\n")

# ---------------------------------------------------------------- users
def utmp(names):
    out = b""
    for n in names:
        rec = bytearray(384)
        rec[0:2] = (7).to_bytes(2, "little")
        rec[44:44 + len(n)] = n
        out += bytes(rec)
    return out
open("utmp", "wb").write(utmp([b"zed", b"amy", b"amy", b"caf\xc3\xa9"]))
j = json.loads(run("users", "--json", "utmp").stdout)
check("users", j == {"users": ["amy", "amy", "café", "zed"], "count": 4})
check("users names = text", " ".join(j["users"]) == run("users", "utmp").stdout.decode().strip())
open("utmp0", "wb").write(b"")
check("users empty", json.loads(run("users", "--json", "utmp0").stdout) == {"users": [], "count": 0})
check("users unreadable file", json.loads(run("users", "--json", "nonexistent").stdout) == {"users": [], "count": 0})
check("users default file parses", "count" in json.loads(run("users", "--json").stdout))
check("users text unchanged", run("users", "utmp").stdout == b"amy amy caf\xc3\xa9 zed\n" and run("users", "utmp0").stdout == b"")
open("utmpb", "wb").write(utmp([b"x\xff"]))
check("users non-UTF-8", json.loads(run("users", "--json", "utmpb").stdout)["count"] == 1)

# ---------------------------------------------------------------- time
r = run("time", "--json", "true")
j = json.loads(r.stderr)
check("time report on stderr", r.stdout == b"" and j["command"] == ["true"] and j["exit_status"] == 0 and j["signal"] is None)
check("time fields", all(isinstance(j[k], (int, float)) for k in ("real", "user", "sys", "max_rss_kb", "page_size")) and j["real"] >= 0)
r = run("time", "--json", "-o", "rep", "sh", "-c", "exit 3")
j = json.loads(open("rep").read())
check("time -o file, status passed on", r.returncode == 3 and j["exit_status"] == 3 and j["command"] == ["sh", "-c", "exit 3"] and r.stderr == b"")
run("time", "--json", "-a", "-o", "rep", "true")
check("time -a appends", len(open("rep").read().splitlines()) == 2)
r = run("time", "--json", "sh", "-c", "kill -9 $$")
j = json.loads(r.stderr)
check("time signal", j["exit_status"] is None and j["signal"] == 9 and r.returncode == 137)
r = run("time", "--json", "no-such-command-xyz")
j = json.loads(r.stderr.decode().splitlines()[-1])
check("time unrunnable command: diagnostic, report, status", r.returncode == 127 and j["exit_status"] == 127 and b"cannot run" in r.stderr)
for opt in (["-f", "%e"], ["-p"], ["-v"], ["--format=%e"], ["--bench"]):
    check("time --json with %s refused" % opt, run("time", "--json", *opt, "true").returncode == 125)
check("time -q accepted", run("time", "--json", "-q", "false").returncode == 1)
t = run("time", "-p", "true")
check("time text unchanged", t.stderr.startswith(b"real ") and b"user" in t.stderr)

# ---------------------------------------------------------------- uniq
data = b"a\na\nb\nc\nc\nc\nA\n"
j = lines(run("uniq", "--json", input=data))
check("uniq groups", j == [{"line": "a", "count": 2}, {"line": "b", "count": 1}, {"line": "c", "count": 3}, {"line": "A", "count": 1}])
t = [l.split(None, 1) for l in run("uniq", "-c", input=data).stdout.decode().splitlines()]
check("uniq counts = -c", [(x["count"], x["line"]) for x in j] == [(int(a), b) for a, b in t])
check("uniq -d", [x["line"] for x in lines(run("uniq", "--json", "-d", input=data))] == run("uniq", "-d", input=data).stdout.decode().split())
check("uniq -u", [x["line"] for x in lines(run("uniq", "--json", "-u", input=data))] == run("uniq", "-u", input=data).stdout.decode().split())
j = lines(run("uniq", "--json", "-i", input=data))
check("uniq -i groups", [x["count"] for x in j] == [int(l.split()[0]) for l in run("uniq", "-ci", input=data).stdout.decode().splitlines()] and j[0]["count"] == 2)
check("uniq -D like -d groups", [x["line"] for x in lines(run("uniq", "--json", "-D", input=data))] == ["a", "c"] and
      [x["count"] for x in lines(run("uniq", "--json", "-D", input=data))] == [2, 3])
check("uniq -c accepted, no effect", lines(run("uniq", "--json", "-c", input=data)) == lines(run("uniq", "--json", input=data)))
j = lines(run("uniq", "--json", "-f1", "-s1", "-w1", input=b"x ab\ny ac\nz zz\n"))
check("uniq -f -s -w", j == [{"line": "x ab", "count": 2}, {"line": "z zz", "count": 1}] and
      [x["line"] for x in j] == [l.split(None, 1)[1] for l in run("uniq", "-c", "-f1", "-s1", "-w1", input=b"x ab\ny ac\nz zz\n").stdout.decode().splitlines()])
j = lines(run("uniq", "--json", "-z", input=b"a\0a\0b\n\0"))
check("uniq -z", j == [{"line": "a", "count": 2}, {"line": "b\n", "count": 1}])
j = lines(run("uniq", "--json", input=b"x\xff\nx\xff\n"))
check("uniq non-UTF-8 line", j == [{"line": "x�", "line_bytes": "78ff", "count": 2}])
run("uniq", "--json", "-", "out", input=b"q\nq\n")
check("uniq output file operand", json.loads(open("out").read()) == {"line": "q", "count": 2})
check("uniq --group refused", run("uniq", "--json", "--group", input=b"a\n").returncode == 1)
check("uniq empty input", run("uniq", "--json", input=b"").stdout == b"")
check("uniq text unchanged", run("uniq", "-c", input=b"a\na\n").stdout == b"      2 a\n")

# ---------------------------------------------------------------- tree
os.mkdir("t")
os.mkdir("t/sub")
open("t/sub/f", "w").write("x")
open("t/g", "w").write("yy")
for args in ([], ["-a"], ["-f"], ["-s"], ["-h"], ["-L", "1"], ["-d"], ["--du", "-s"]):
    a = run("tree", "-J", *args, "t")
    b = run("tree", "--json", *args, "t")
    check("tree --json = -J %s" % args, a.stdout == b.stdout and a.returncode == b.returncode and json.loads(a.stdout))
check("tree --json missing dir = -J", run("tree", "-J", "nope").stdout == run("tree", "--json", "nope").stdout)
check("tree --json after -X wins as -J does", run("tree", "-X", "-J", "t").stdout == run("tree", "-X", "--json", "t").stdout)
check("tree text unchanged", b"sub" in run("tree", "t").stdout)

print("Summary: %d passed, %d failed" % (passed, failed))
sys.exit(1 if failed else 0)
PY

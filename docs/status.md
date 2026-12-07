See docs/HANDOFF.md for the working method and pitfalls.

# Implementation status

Updated 2026-12-07. Every implemented command has a differential test suite
against GNU coreutils 9.7 (`test/test_<cmd>.sh`), a compatibility record
(`docs/compatibility/<cmd>.md`) and a manual page (`docs/manpages/<cmd>.md`).

## Implemented (106)

true false yes echo basename dirname cat wc dircolors pwd printenv sleep tee
head tac tail seq mkdir rmdir cut paste uniq fold nl tr expand unexpand comm
tsort sort cksum md5sum sha1sum sha224sum sha256sum sha384sum sha512sum b2sum
sum base64 base32 basenc factor join arch nproc whoami logname hostid users
unlink link readlink realpath truncate ln rm test [ printf expr env nice nohup
timeout time less sync chroot stdbuf pathchk mkfifo mknod mktemp split od fmt
shuf numfmt pr ptx csplit date touch stat ls dir vdir du df cp mv install dd
shred xargs sed grep find tree locate updatedb cmp diff diff3 sdiff

## Diffutils (added 2026-11-20)

cmp diff diff3 sdiff: libraries `util_core.cmp`, `diffcore` (shared comparison
engine), `diff`, `diff3`, `sdiff`; differential suites `test/test_cmp.sh`,
`test_diff.sh`, `test_diff3.sh`, `test_sdiff.sh` and the `--json` suites
`test_*_json.sh`. Gap: locale collation. See the compatibility records.

## Not in this project

chmod, id, groups, tty, uname, chown, chgrp, chcon, runcon, kill, stty, who,
pinky, hostname and uptime live in util-unix.

## Known gaps in implemented commands

See each command's `docs/compatibility/<cmd>.md`. The larger ones: factor has
no elliptic-curve method, users has no systemd-logind fallback, and
collation, date formats and digit grouping are those of the C locale
(decision 0008). `docs/HANDOFF-features.md`
tracks what is being added now.

## Come back to

- **`sync` suite: 24/24 pass without the two global-flush cases** ("no args" and
  "-f no args"; with no operand sync flushes every mounted file system and can
  block for many minutes). Those two run only with `SYNC_GLOBAL=1`; run them on an
  idle machine or drive, never on the development drive (maintainer's instruction,
  2026-11-19). The scratch files now live on tmpfs.
- `shred`: the `/dev/full` case of `test_shred.sh` is opt-in (`SHRED_DEVFULL=1`). `shred /dev/full` fsyncs the device and waits, uninterruptibly (`sync_inodes_sb`), for the machine's pending disk writeback, for GNU shred as well as ours, so it only completes on an idle machine. Run it there, then delete this item.
- Wrappers for sed, grep and updatedb pass `smp_allocator`; check whether they
  still need to.
- Two modules quote file names (`src/quote.zig`, `src/quotearg.zig`) and
  `src/lib/printf.zig` has its own shell quoting; merge where they agree.
- Better diagnostics where GNU gives none (decision 0005 update): audit the
  commands, implement, document in man pages.

## How to continue

- Build for tests with `zig build -Doptimize=ReleaseSafe` (some suites, e.g.
  factor, are too slow in Debug).
- Add a command: write `src/commands/<name>.zig`, register it in
  `src/commands.zig` (both lists), write `test/test_<name>.sh` with `run_cmp`
  (text commands) or `run_tree` (file-system commands), then generate the docs
  with `tools/gendoc.py`.
- OS facilities `std.Io` lacks go through `src/sys.zig` and decision 0002.
- `sh bench/run.sh <util>` compares speed and size with GNU using poop.

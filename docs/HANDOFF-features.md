# Missing features (started 2026-12-07)

**Released 2026-12-07:** util-core 0.4.0 (with the vendored source archive),
util-unix 0.6.0 and dkman 0.7.2. dkbuild, dkde and util-terminal were told.
What is left is the unticked item at the end and what waits for the
maintainer's word.

Maintainer: implement all of these and whatever dkbuild reports, then release.
regex-zig and dkman may be changed too; a regex-zig release means updating
util-core and dkman (dkman also builds against util-core, for `less`).

Branches: util-core `features`, checked out in the worktree
`/stuff/git/util-core-features` (not in `/stuff/git/util-core`: util-terminal
builds against that folder, which stays on released code); util-unix
`features`.
Library changes should be additive (dkman uses `util_core`).

## Next batch (maintainer, 2026-12-07, after the releases)

Decided: `sh` gets the extensions, documented as such, with a strict switch;
`who`/`pinky` may read logind but must work under dinit and keep the POSIX
behaviour; account lookup may go beyond the files; the 16 MiB stack stays.
JSON input is explicit (`--json-in`), **never auto-detected**. dksh's `|>` runs
a command on records directly; the plan for dksh is its
`docs/PLAN-structured-pipeline.md` (uncommitted, branch `value-pipe`). After
the next release, move dkman to it.

- [x] util-unix `sh`: `read -n -s -t`, `printf -v`, `set -o posix` (no `REPLY`: asked)
- [ ] `who`, `pinky`: utmp first (unchanged), then logind session files, then
      `/proc` terminal sessions (proposed to the maintainer, not objected to).
      On musl nothing writes utmp, and FenrirOS defaults to seatd.
- [ ] accounts: files first, then the `nscd` socket (as musl does); replaces
      util-unix decision 0004
- [x] JSON: `path` key on every file record; `path_bytes` for non-UTF-8 names
- [x] JSON: `--json=lines` for listings
- [x] JSON: description files per command (util-core `data/structured/`;
      util-unix still to do)
- [x] JSON: `--json-in` on commands that take file names (util-core; still
      to do: chmod, chown, chgrp in util-unix)
- [ ] release, then dkman

## Seen while rewriting, kept as before

- `csplit`: a standard output write error is lost (status 0) when `/re/ {*}`
  runs out of matches; GNU reports it. Running out of memory while reading
  exits 1 with no message. `-b %#.3o` gives `0001`, GNU `001`.
- Date strings, where we differ from GNU: `2 jan +99` gives a negative year; a
  `T` after `YYYY-MM-DD` with no number is taken as zone T; with the local
  zone's own abbreviation, skipped and repeated times are judged the other way;
  `XYZ DST` passes in a zone without daylight time;
  `2147485547-12-31 1 day` is accepted; `2011-12-31 12:00 yesterday` in
  Pacific/Apia stays on the 31st; `TZ="../zoneinfo/..."` gives UTC (tz.zig).
- `cp -u a h z`, with `a` and `h` hard linked and both present and up to date in
  `z`, replaces `z/h` with a link to `z/a` (GNU does too). `cp -r d ''` copies
  into the current directory.
- Windows: `cp -b name NAME` fails with "cannot open" and leaves the file
  spelled `NAME`.
- The `locale` quoting style prints ASCII quotes in UTF-8 locales; GNU prints
  curly ones.

## util-core

- [x] `wc --files0-from`, `--total`
- [x] `tac -r`
- [x] `nl` numbering style `pBRE`
- [x] `tail --max-unchanged-stats`
- [x] `find -files0-from`
- [x] `seq -f %a`
- [x] `chroot --userspec`, `--groups`
- [x] `cp --reflink`
- [x] `mv --exchange`
- [x] `sort`: external merge (`-S`, `-T`, `--batch-size`, `--compress-program`), `--parallel`
- [x] `less`: regex search, `:n`/`:p`, marks, numeric prefixes, `+CMD`, `LESS`
- [x] `tree`: `-H`, `--gitignore`, `--fromfile`, `--info`
- [x] `du`: optional dust-style view (`--chart`) (SPECS 8.3)
- [x] UTF-8 characters (`ls`, `stat`, `wc`, `expr`, `printf`)
- [x] date formats and digit grouping (maintainer said add them; collation
      stays byte order), `docs/decisions/0008-locales.md`
- [x] docs: `status.md` and `architecture.md` are out of date

## util-unix

- [x] `sh`: remaining `ulimit` limits
- [x] `hostname -A`, `-I` (`-A` from /etc/hosts only)
- [x] `runcon -c` (not run against a SELinux policy)
- [x] `id -Z` (same)
- [x] `stty` arbitrary baud rates
- [ ] found 2026-12-07: Zig's startup raises the soft stack limit to 16 MiB
      and `sh`'s children inherit it (dash keeps 8 MiB). Left as is: with
      8 MiB the shell could only nest half as deep. Maintainer's call.
      (The segfault on deep recursion found with it is fixed, SH4007.)

Needs the maintainer's word first, because a rule or decision says otherwise:
`sh` extensions beyond POSIX (`read -t`/`-n`, `printf -v`; SPECS 3), `who` and
`pinky` reading systemd-logind, account lookup beyond `/etc/passwd` and
`/etc/group` (decision 0004).

## Consumers

- Pins: util-core 0.4.0 and dkman 0.7.2 use regex-zig 0.6.0; dkman uses
  util-core 0.4.0. util-terminal builds against `../util-core` directly, which
  is still the 0.3.1 checkout.
- dkbuild may still report shell results.

## From dkbuild

Its session (dkbuild-e4), 2026-12-07; shell results still to come. Option
names only were compared (GNU coreutils 9.12 and friends); behaviour was not.
It will try these as a test machine's system commands. After a release send it
version, URL and sha256.

- [x] `cut -F -O -w --whitespace-delimited --no-partial` (`-M` is not in GNU 9.12: tell dkbuild)
- [x] `basenc --base58`
- [x] `du -A`
- [x] `env --env0-from`
- [x] `fold -c`/`--characters`
- [x] `numfmt --unit-separator`
- [x] `realpath -E`
- [x] `tail --debug`, `--max-unchanged-stats`
- [x] `wc --debug` (`--total`, `--files0-from` done)
- [x] `uname -A`/`--all-labeled` (util-unix)
- [x] `less`: many options (done except tags -t -T; -D -P --use-color accepted only) (-a -A -b -B -D -f -g -G -h -j -J -k -o -O -p -P -r
      -t -T -u -V -W -x -y -z, --mouse, --use-color, --incsearch,
      --follow-name, --header, --wordwrap and more); "the one people will notice"
- [x] `--help` text omits accepted options: checksum `-b -t` (b2sum `-l`),
      `cksum -a -l --base64 --raw --untagged`, `tail -F --retry`,
      `realpath --canonicalize`

Note: several of these are newer than our reference GNU 9.7 (9.12 has them), so
their behaviour has to be checked against 9.12 sources or a build.
The verified 9.12 source is unpacked in a session scratchpad for reading;
building it was blocked by Claude Code's permission check, so ask the
maintainer before building an oracle.

## Release

Done 2026-12-07, by util-core's and util-unix's `docs/release.md`. Checked
before the tags: CI, all safe suites, the Windows VM (`cmd.exe` 415/415,
PowerShell 7.7.0 398/414 as before), the util-unix QEMU guest (76/76). The
wine suite was not repeated after the locale changes; the VM run covers them.

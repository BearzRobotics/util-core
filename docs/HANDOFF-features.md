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

- regex-zig 0.6.0 released 2026-12-07; util-core `features` and dkman master pin it.
- dkman: pin the new util-core after its release, then release dkman.
- Tell by message after releasing: dkbuild (version, URL, sha256), dkde (new
  dkman only), util-terminal (builds against `../util-core` directly).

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

util-core `docs/release.md`, util-unix `docs/release.md`; regex-zig and dkman
as needed.

State 2026-12-07: all safe suites pass in both repositories, the wine suite
passes, dkman builds and tests against `features`, Linux and Windows archives
package. Nothing is pushed or version-bumped yet. Waiting for the maintainer:
the win11 password for the VM recheck, the version numbers, and decision 0008.

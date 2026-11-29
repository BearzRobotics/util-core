# Handoff: bug hunt (written 2026-11-27)

## The task (maintainer's words)

> "go through and fix one at a time commit and push. Once all of these are
> fixed update docs and vendor a new release."

Approach, also the maintainer's: be a bug hunter. Keep the existing
functionality, and assume the logic is wrong until it is proven good.

## Safety rules

- **Cap memory** whenever a tool gets endless or huge input:
  `(ulimit -v 1000000; timeout 20 zig-out/bin/NAME ...)`. A time limit alone is
  not enough. Uncapped runs got `pr` (19 GB, 11-26 05:40) and `cut` (24 GB,
  11-26 16:18) killed by the kernel; the second ended the session, and the
  first very likely ended the one before. Put the cap in test cases too.
- Never run `test/test_sync.sh`, `test/test_df.sh` or `test/run_all_tests.sh`.
  Run `test/test_rm.sh` only in a sandbox with a read-only root.
- Fuzzing stays paused. INFRA-003 and INFRA-004 are about the fuzz tooling.
  The three `.claude/worktrees` hold unmerged fuzzing work: leave them.

## State

- Branch `bug-fixes`; every report in `docs/bugs/` has a Status section (none
  open, 2026-11-27). The last code fix is `cd6600a`.
- Partly done, as their Status sections say: REGX-019 (xz output is still held
  whole, a limit of Zig's decoder, and so is the compressed file), REGX-025
  (a repeat count stacked on a repetition, `a*\{2\}`, is accepted where GNU
  sed refuses it), INFRA-014 (leaving the built-in pager while its input is
  blocked, and dd on SIGINT, end the process), DISK-032 (documented; names are
  not looked up through NSS).
- 0.3.0 is released; see the end of this file. Next: Windows.

### CI

`ci.yml` now runs the differential suites in an Ubuntu 26.04 container
(`scripts/suites-container.sh`; allow-list in `scripts/run-suites.sh`, which
fails on an unlisted suite), and `release.yml` needs CI to pass. A push cancels
the branch's previous run and the suite job takes about 20 minutes, so watch
the last one (`gh run watch`). The container uses mawk, so suites that make
random cases with awk try other values there than here: that has found real
bugs.

## How to work

For each bug: reproduce against `/usr/bin/<cmd>` (`LC_ALL=C`), compare random
inputs where that fits, fix, add the case to `test/test_<cmd>.sh`, then:

```sh
zig build -Doptimize=ReleaseSafe            # check its exit status: a failed
                                            # build leaves the old binaries
sh test/test_<cmd>.sh                       # cap the output (head -c)
zig build test -Doptimize=ReleaseSafe
git add FILES && git commit && git push origin bug-fixes
printf '\n## Status\n\nFixed in %s.\n' HASH >> docs/bugs/ID-*.md
```

- One commit per bug. Add files by name.
- End commit messages with the attribution line Claude Code gives.
- Reports are in `docs/bugs/` (ignored by git). The README table is ordered by
  severity but lists only 241 of the 265 files, so find open ones with
  `grep -L '^## Status' docs/bugs/[A-Z]*-[0-9]*.md`.
- Duplicates and reports that an earlier fix covers get a Status naming it.
- A deliberate difference from GNU goes in the man page,
  `docs/compatibility/<cmd>.md` and `docs/compatibility/extensions.md`.
  Clearer diagnostics than GNU's are welcome if documented.
- `test/pty_less.py` is timing-sensitive and fails now and then under load.

## Seen, not changed

- diff3 -e, -E and -A, when two of the files differ only in a final newline:
  GNU treats them differently from its own default and -m output; we do not.
- timeout leaves a signal that was ignored ignored in the command; GNU's
  handlers make exec reset it.
- `grep '[&&]'` fails in the C locale (also with regex-zig 0.4.0); GNU accepts.
- `cut -z -f...`: when the last record has no terminator and ends in the field
  delimiter, GNU writes no final NUL; we write one.
- Not in the audit, seen under `ulimit -v` (fix like cut and pr):
  `paste /dev/zero /dev/zero` buffers whole lines where GNU streams; `fmt`
  reads its whole input and, out of memory, exits 1 silently (`numfmt` streams
  since 7b4e134; its old case has not been retried); `join`
  out of memory is silent too; `nl /dev/zero` says "OutOfMemory"; `tac` says
  "read error: OutOfMemory" on endless input; `grep -a a /dev/zero` was still
  running after 8 s where GNU had said "memory exhausted".
- `date -d @9223372036854775807` prints a nine-digit-plus year; GNU says
  "time ... is out of range" (also for huge relative times).
- Invalid TZ rule fields show "UTC"
  where glibc keeps the standard name (same offset in the cases tried).
- A `%a` of a denormal long double and the printf status after underflow
  differ from GNU (found while testing MISC-016).
- From a date fuzz, not compared with a build from before 751aa2e:
  `date -d 'seconds 1 jan +2147483647'` gives year 2147483647 in GNU and
  "invalid date" here (the new range check refuses the parsed year
  -2147483647); `'-4294967296 minutes -'` in EST5EDT differs around DST.
- `tree --du` (and `--prune` with `-P`) lists each subtree once per level
  above it. Since FSOP-033 it finishes 1500 levels, but 2040 take over 60 s on a
  busy machine, where tree 2.3.1 is quick. Not in the audit.
- Quoting (`quotearg.zig`, `quote.zig`) knows the C locale only (except cat's
  diagnostics): in UTF-8, stat %N and others escape what GNU prints.
- grep -P in UTF-8: `\w` leaves out non-decimal numbers, `\h \v` are ASCII,
  `\R \X \N \K` are missing, and a variable-width look-behind falls back to
  byte matching. The first and last need work in regex-zig.
- backups: in a directory that may not be listed, --backup=existing makes a
  simple backup over an older one, as GNU does (FSOP-029).
- cat's query of the terminal background (theme auto) opens and closes the
  terminal with TCSAFLUSH: what the user had typed ahead is lost, and so is
  what arrives while it waits. Found with test/pty_less.py on one loaded CPU.
  Not in the audit.
- head: when `-n -N` writes nothing we leave stdin where it was (documented).

## After 0.3.0: Windows

Maintainer, 2026-11-27: release 0.3.0 for Linux only; then widen the Windows
tests and fix the Windows bugs, keeping Linux as it is. Branch `windows-fixes`;
results and behaviour are in `docs/portability.md`, changes in `CHANGELOG.md`.
Planned as 0.3.1: keep library signatures (only `link.run` has changed; compare
public declarations with v0.3.0 again before releasing).

- Code that splits or trims a path must use `src/winpath.zig` ("/" only on
  Linux). Code that only knew "/" made `rm -rf dir\..` remove the current
  directory. std.Io on Windows also takes "" for the directory itself
  (`rm -rf ""` emptied it, found 2026-11-29 just before 0.3.1): the wrapper
  refuses it. Try odd names ("", " ", trailing separators) against GNU on
  fresh files for anything that deletes or overwrites. The same module wraps `std.Io` on Windows ("." and "..", names
  Windows would trim, device names, junctions); a direct Windows call needs
  `winpath.verify` itself.
- Tests: `test/windows_cases*.sh` through `test/test_windows_wine.sh` and
  `test/test_windows_vm.sh`; `test/windows_init_test.ps1`;
  `scripts/run-suites-wine.sh` (the Linux suites under wine, sandboxed). Wine
  is not Windows: it showed neither the junction failure nor how rights fail.
- Open: sort the wine suite failures into bugs (left failing) and what cannot
  pass on Windows or wine (`test/windows_expected_failures.txt`, still empty;
  the runner therefore reports most suites as failed). Before 0.3.1 the same
  suites were run on a 0.3.0 Windows build and the failure names compared: that
  found `cp /dev/null` broken (fixed). The rest of what newly failed: paths
  written with "\", owner names in the JSON forms, test files named `nul` (now
  the device), and what only Linux has. Do that comparison before a release
  until the list is filled; it finds regressions, not old bugs.
- VM now has `gsudo` 2.6.1 in `C:\Users\aimgr\gsudo-2.6.1` (not on PATH) and
  Windows' `sudo` in inline mode (set up 2026-11-29). `sudo` refuses an SSH
  session ("not allowed": it wants a desktop sign-in with a split token), and
  a `runas /trustlevel` prompt does not make `gsudo` elevate.
- Wildcards are expanded after `gsudo` (it keeps the quotes), never after
  `sudo` (it loses them): `winglob.typedInCmd`.
- Real elevation through both was checked from the VM's desktop (2026-11-29).
  An SSH session has SeCreateSymbolicLinkPrivilege switched on, a desktop
  "administrator" prompt has it off: that hid a broken `ln -s`. Turn
  privileges off in a test where it matters.
- Not tested: whole drives (maintainer, on a real installation); symbolic
  links with Developer Mode on (off on the VM: ask before changing it); a user
  who is not an administrator; domain account names.
- 0.3.1 publishes Windows zips again (x86_64 tested, aarch64 never run).
- VM: libvirt domain `win11`, OpenSSH, user `aimgr` (ask for the password,
  never store it). The SSH session is an administrator: keep destructive cases
  inside nested temporary folders. `runas /trustlevel:0x20000` gives a prompt
  without the rights. cmd takes `mkdir.exe` and `date.exe` for its own
  commands: use full paths.
- On this host a saved NetworkManager connection `virbr0` stops libvirt's
  `default` network: `nmcli connection down virbr0` before
  `virsh net-start default`; afterwards `virsh net-destroy default` and
  `nmcli connection up virbr0`.

## Release

0.3.1: Linux archives, Windows zips, SHA256SUMS and the vendored source
archive (`docs/release.md`). 0.3.0 (2026-11-27, `651a3d5`) was Linux only.

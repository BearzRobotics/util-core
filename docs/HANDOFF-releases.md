# Handoff: util-core, util-unix, dkman (2026-12-10)

## Released

| Project | Version | Branch head |
|---|---|---|
| util-core | 0.6.0 | `main` 1a73a25 |
| util-unix | 0.8.0 | `main` d8620f9 |
| dkman | 0.7.4 (Linux and Windows x86_64 attached) | `master` 563c73e |
| gtroff-zig | 0.7.1 | `master` 5e50bde |

dkman 0.7.4 uses util-core 0.6.0, regex-zig 0.8.0, gtroff-zig 0.7.1 and
md-zig 0.8.0. `dkman.exe` was run under Wine only, not on real Windows.

dkbuild, dkde and dksh were sent the release notice; no reply seen when this was
written. util-terminal had no running session and was **not** told.

## What the maintainer has granted

- 2026-12-07: "You have domain over both this and util-unix". regex-zig and dkman
  may be changed and released when the work needs it. Ask before releasing any
  other repository (gtroff-zig was asked).
- Spec: every program that can should have `--json` for output and `--json-in`
  for input ("Everything that takes file operands" for `--json-in`).
- Licensing: libraries LGPL-2.1-or-later WITH Simple-Library-Usage-exception,
  programs GPL-3.0-or-later; the diff family, `fmt` and `ptx` stay GPL.
- Keep `util_core` API changes small and additive (dkman uses it).

## Where to work

- util-core: leave `/stuff/git/util-core` as it is (an old checkout that
  util-terminal builds against). For new work add a temporary `git worktree` of
  `main` outside `/stuff/git`, and remove it when done. The maintainer does not
  want extra checkouts left in `/stuff/git`.
- Paused fuzzing work: branches `worktree-agent-*` in util-core; what was not
  committed is in `/home/dakota/util-core-fuzz-leftovers`.
- util-unix: `/stuff/git/util-unix`, currently on `main`; `features` has been
  merged.
- dkman: `/stuff/git/dkman`. No session or project notes of its own were found;
  releases have been made from the util-core session.

## Releasing

- Follow `docs/release.md` in util-core and util-unix. Release workflows take
  about 30 minutes. Attach util-core's vendored archive by hand.
- New `test/test_*.sh` files must be listed in util-core
  `scripts/run-suites.sh` (RUN or SKIP), or CI fails.
- Windows check: libvirt domain `win11`, user `aimgr`. Ask for the password;
  never store it. `nmcli connection down virbr0`, `virsh -c qemu:///system
  net-start default`, start the domain, `test/test_windows_vm.sh` in `cmd` and
  PowerShell 7, `test/windows_init_test.ps1` on an unpacked zip; then shut down,
  `net-destroy default`, `nmcli connection up virbr0`.
  Baseline: cmd 415/415, pwsh 398/414, init 53/53.
- dkman has no workflow or release script: bump `build.zig.zon`, update
  dependencies with `zig fetch --save=NAME URL`, `zig build test`, build both
  targets with `-Doptimize=ReleaseSafe`, then package by hand and
  `gh release create` with: source tarball (`git archive`), dependency sources
  (from `zig-pkg/`), `x86_64-linux.tar.gz` (stripped `bin/`, `share/`, LICENSE,
  README), `x86_64-windows.zip` (`dkman.exe`, LICENSE, README,
  `docs/manpages/dkman.1.md` as `dkman-manual.md`) and `SHA256SUMS`. Copy the
  layout of the previous release.

## Tests

Suites use `zig-out/bin`; build with `-Doptimize=ReleaseSafe` (debug builds of
everything are very slow). Never run `sync`, `test_df`, `test_rm` or
`run_all_tests` unsandboxed.

## Open

- The maintainer has not reviewed the shapes of the new JSON output
  (`data/structured/*.json`, util-core decision 0003, util-unix 0007).
- `xargs -x` with an unmatched quote; `find -L`/`-H` with `-delete` on a
  symlink; `install -D src dir/` with a trailing slash.
- `df -h` still refuses `--json`; dksh drops the option on its side (agreed).
- `locate --json` is untested with a newline in a name. One `who` test failed
  once and was not seen again.
- Older differences kept on purpose, and the `sh` stack-limit question: see
  [HANDOFF-features.md](HANDOFF-features.md). Its unticked items for `who`/`pinky`
  and nscd account lookup have since shipped.

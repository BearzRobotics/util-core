# Cutting a release

Releases are built by `.github/workflows/release.yml` when a tag `v*` is pushed. The
workflow installs Zig 0.17.1 (pinned), calls `scripts/package.sh` for each target, writes
`SHA256SUMS`, takes the release notes from the `CHANGELOG.md` section of the version and
creates the GitHub release, only after every job of `ci.yml` has passed on the tagged
commit. Running the workflow by hand (workflow_dispatch) is a dry run:
it builds the archives as workflow artifacts and publishes nothing.

## Assets

| File | Target |
|---|---|
| `util-core-VERSION-linux-x86_64.tar.gz` | x86_64-linux-musl (static) |
| `util-core-VERSION-linux-aarch64.tar.gz` | aarch64-linux-musl (static) |
| `util-core-VERSION-windows-x86_64.zip` | x86_64-windows |
| `util-core-VERSION-windows-aarch64.zip` | aarch64-windows (compiled only, never run) |
| `util-core-VERSION-vendored.tar.gz` and `.sha256` (attached by hand) | sources with the dependencies, builds offline |
| `SHA256SUMS` | checksums of the above |

Each archive holds one directory with `bin/` (all standalone commands and the `util-core`
multicall binary), `share/man/man1/` (the manual pages), `LICENSE`, `README.md` and
`CHANGELOG.md`; the Windows zips also hold `init.cmd` and `init.ps1`. Built with
`-Doptimize=ReleaseSafe -Dstrip=true`.

The vendored archive is `git archive` of the tag with both dependencies (`regex`, `yaml`)
copied from `zig-pkg/` to `vendor/`, each dependency in `build.zig.zon` changed to
`.path = "vendor/NAME"` and `"vendor"` added to `.paths`. It must build with an empty
`ZIG_GLOBAL_CACHE_DIR` and no `zig-pkg/`. Attach it and its checksum with
`gh release upload`.

macOS: no prebuilt binaries are published, because no maintainer owns a Mac. macOS builds
from source and `ci.yml` compile-checks x86_64-macos and aarch64-macos (nothing is run).
Prebuilt macOS binaries will be offered once a volunteer with a Mac steps up to test and
maintain that platform.

## Checklist

1. `main` is green in CI (`zig build`, `zig build test`, the differential suites, all
   three modes, all cross targets).
2. To run the suites locally, after `zig build -Doptimize=ReleaseSafe`, use the container
   described in `scripts/suites-container.sh`, or `sh scripts/run-suites.sh` on a machine
   with the same GNU versions. CI does not run `sync` and `df` (they call sync on the
   whole system), `rm` (it needs a read-only root) or the wine suite. Do not use
   `test/run_all_tests.sh`.
3. Recheck Windows on the real VM: `test/test_windows_vm.sh` in `cmd.exe` and
   PowerShell 7 (its header says how), after
   `zig build -Dtarget=x86_64-windows -Doptimize=ReleaseSafe`;
   `test/windows_init_test.ps1` for `init.ps1`. Try an unpacked zip too. Record the result
   and any new difference in `docs/portability.md`. Do not tag if a regression is found.
4. Bump the version in `build.zig.zon` **and** `pub const version` in `src/cli.zig`; update
   the version in the manual pages (`This manual describes util-core X.Y.Z.`).
5. Add a `## X.Y.Z` section to `CHANGELOG.md`; check it renders as release notes:
   `scripts/release-notes.sh X.Y.Z`.
6. Update README, `docs/status.md` and `docs/portability.md` if platform status changed.
7. Test packaging locally: `scripts/package.sh x86_64-linux-musl linux-x86_64 dist` (runs the
   binary), then unpack and try it. Cross targets: `scripts/package.sh x86_64-windows windows-x86_64 dist`
   (runs under wine when installed).
8. Commit, merge to `main`, then tag and push: `git tag -a vX.Y.Z -m "util-core X.Y.Z"` and
   `git push origin main vX.Y.Z`. The workflow refuses a tag that differs from `build.zig.zon`.
9. Watch the workflow; check the release page, `SHA256SUMS`, and download one Linux archive
   and run `bin/util-core echo --version`.
10. Optional dry run before tagging: Actions, release, "Run workflow".

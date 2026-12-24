# util-core

Core utilities in Zig (`ls`, `cat`, `cp`, `sort`, `date`, `find`, `sed`, ...),
as a **library** (`util_core`) plus thin command-line wrappers, and a
multicall binary, `util-core` (`util-core ls ...`, or invoked through a link
named after a command; `util-core --list` lists the commands). Spec and rules: `ai/`; design
decisions and compatibility records: `docs/`.

## Build modes

```
zig build                      # everything: one binary per command, plus util-core (multicall)
zig build -Dmode=standalone    # only the one-binary-per-command executables
zig build -Dmode=multicall     # only the util-core multicall binary
zig build -Dcommands=ls,cat,cp # a subset of the commands
zig build -Doptimize=ReleaseSafe --prefix ~/.local   # install bin/ and share/man/man1
zig build test                 # unit tests
```

Needs Zig 0.17.1. Release builds are stripped (`-Dstrip=false` keeps debug info).

## Binary size

The programs are larger than you might expect, and most of that is a fixed
cost of Zig's standard library, above all its new I/O layer, not of what the
commands do. We accept it for now and expect it to shrink as Zig improves.

Upstream issues, both open on 2026-11-28:

* [ziglang/zig #31421](https://codeberg.org/ziglang/zig/issues/31421): unused
  `std.Io` functions are not optimized out. This is the one to follow.
* [ziglang/zig #31073](https://codeberg.org/ziglang/zig/issues/31073): an empty
  program grew after Zig 0.15.2. Related; the issue does not settle the cause.

A program that does nothing, built with Zig 0.17.1 and stripped (bytes):

| Program | Build | x86_64 Linux (musl) | x86_64 Windows |
|---|---|---|---|
| `pub fn main() u8` | ReleaseSmall | 4,840 | 4,608 |
| takes `std.process.Init`, which sets up `std.Io` | ReleaseSmall | 148,016 | 439,296 |
| `pub fn main() u8` | ReleaseSafe | 298,648 | 548,864 |
| takes `std.process.Init` | ReleaseSafe, as released | 349,672 | 603,648 |

ReleaseSafe is large even without `std.Io` in the signature, from the safety
and crash-reporting code it brings in. With that and `std.Io` both switched off,
an empty program is under 5 KB again, but the commands need them.

Every standalone command pays that last figure: `true` is 353 KB on Linux and
641 KB on Windows. With about 100 programs, all of `bin/` comes to 58 MB on
Linux and 89 MB on Windows. For a small install, build only the multicall
binary (`-Dmode=multicall`) and link the command names to it;
`-Doptimize=ReleaseSmall` makes it smaller still, without ReleaseSafe's runtime
safety checks.

## Manual pages

The pages are Markdown in the dkman layout (`docs/manpages/`). `-Dman` (on by default,
`-Dman=false` to skip) installs them to `PREFIX/share/man/man1/NAME.1.md`, where
dkman and dkde-help find them; `tools/mdman-convert.py` and any Markdown-to-man tool
can produce man(7) if you need it.

## Use as a library

`build.zig.zon`: `.dependencies = .{ .util_core = .{ .url = "...", .hash = "..." } }`
(`zig fetch --save` fills both), then in `build.zig`:

```zig
const uc = b.dependency("util_core", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("util_core", uc.module("util_core"));
```

The library takes `std.Io`, parses no arguments and prints nothing it was not
asked to; each command is a module (`util_core.grep`, `util_core.diff`, ...).
See `docs/decisions/0004-library-first-architecture.md` and the header comment
of each `src/lib/*.zig`.

## Download

Prebuilt archives are attached to each [release](https://github.com/BearzRobotics/util-core/releases):
`util-core-VERSION-linux-x86_64.tar.gz` and `-linux-aarch64.tar.gz` (static musl),
`-windows-x86_64.zip` and `-windows-aarch64.zip`, with `SHA256SUMS`, and the
sources with their dependencies in `-vendored.tar.gz`. Each binary archive holds
`bin/` (every command plus the `util-core` multicall binary) and `share/man/man1/`.

```
sha256sum -c --ignore-missing SHA256SUMS
tar xzf util-core-0.7.0-linux-x86_64.tar.gz
```

On Windows the zip is portable: unpack it anywhere, such as a USB drive, then run
`init.cmd` in a `cmd.exe` window, or `. .\init.ps1` in PowerShell 7.4 or later.
It puts the commands first on `PATH` for that window only. See
`docs/portability.md` for what differs there, and note that `dd` on whole disks
is untested.

## Supported platforms

| Platform | Prebuilt download | Tested |
|---|---|---|
| Linux x86_64, aarch64 | yes (static musl) | x86_64: every test suite, differential against GNU |
| Windows x86_64 | yes (portable zip) | cases compared with Linux on Windows 11, far fewer than on Linux (see `docs/portability.md`) |
| Windows aarch64 | yes (portable zip) | compiled only, never run |
| macOS x86_64, aarch64 | no | compile-checked in CI only |
| Redox x86_64 | no | built with `-Dlibc=FILE` through relibc; unreleased; unit tests only, no shell suites yet (`docs/portability.md`) |

macOS builds from source (`zig build`, or `-Dtarget=aarch64-macos` from another host) and is
compile-checked in CI, but no prebuilt binaries are provided because no maintainer owns a Mac.
Prebuilt macOS binaries will be offered once a volunteer with a Mac steps up to test and
maintain that platform. What works where is in `docs/portability.md`.

Cutting a release: `docs/release.md`. Changes: `CHANGELOG.md`.

## License

Copyright (c) 2026 Dakota Keeler and the util-core contributors.

- **The programs** are free software under the GNU General Public License,
  version 3 or (at your option) any later version (`GPL-3.0-or-later`, text in
  `LICENSE`).
- **The library** (the `util_core` module, everything `src/lib.zig` imports) is under
  `LGPL-2.1-or-later WITH Simple-Library-Usage-exception` (`LICENSE.LGPL`), so
  a program built with it need not be under the GPL.
  Not part of it: the commands, `fmt`, `ptx` and the diff family, which are
  GPL-3.0-or-later.
- Tables derived from Unicode data carry the notice in `LICENSE.Unicode`.

Each source file says which license it is under in its first line. It is
distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY.

Compatibility is checked against the GNU programs. Parts of util-core were written with
reference to their source code, and many help texts reproduce GNU's. Library
code of that origin was rewritten without it; how far that can be relied on is
set out in `docs/decisions/0009-library-license.md`.

**util-core uses [regex-zig](https://github.com/BearzRobotics/regex-zig)**,
under `LGPL-2.1-or-later WITH Simple-Library-Usage-exception`.

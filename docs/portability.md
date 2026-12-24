# Portability: Linux, macOS, Windows

Every command and the whole library compile for the targets below. Operating
system facilities live only in `src/sys.zig` (Linux) and `src/sys/other.zig`
(macOS, Windows), with a Windows or macOS implementation behind the same
function signatures wherever `std` provides what is needed
(decision `docs/decisions/0002-std-io-exceptions.md`). A facility that cannot
exist on a platform fails with a one-line diagnostic and the command's usual
failure status; it never silently succeeds. WASI is not supported.

## Targets and status

| Target | Compiles (multicall and standalone) | Run | Test status |
|---|---|---|---|
| x86_64-linux-musl, aarch64-linux-musl | yes | yes | every `test/test_*.sh` suite (differential against GNU coreutils) |
| x86_64-windows | yes | yes | `test/test_windows_wine.sh` (191 cases, a smoke test) under wine; `test/test_windows_vm.sh` on Windows 11, see "Known to fail on Windows" |
| aarch64-windows | yes | no | compiled only |
| aarch64-macos, x86_64-macos | yes | no | compiled only; no Mac was available. The libc code in `src/sys/other.zig` is unexecuted |
| x86_64-redox (relibc) | yes, with `-Dlibc=FILE` | yes | not in a released version; see "Redox" below. `zig build test` passes (unit tests, run on the host); the `test/test_*.sh` suites have not been run on Redox |

### Known to fail on Windows

`test/test_windows_vm.sh` runs the cases on a real Windows machine over SSH and
compares them with the Linux build. On 2026-12-09, on Windows 11, with the
0.6.0 build (`cmd.exe` and PowerShell 7.7.0 gave the same counts as 0.5.0, and
`windows_init_test.ps1` passed 53 of 53 with the 0.6.0 binaries; the 5.1 row is the
run of 2026-11-29 with 0.3.1). On 2026-12-24 the 0.7.0 build gave the same
`cmd.exe`, PowerShell 7.7.0 and `init.ps1` counts; 5.1 was not run:

| Shell | Passed | Not run |
|---|---|---|
| `cmd.exe` | 415 of 415 | |
| PowerShell 7.7.0 | 398 of 414 | `yes \| head`, checked by hand |
| Windows PowerShell 5.1 | 304 of 414 | `yes \| head`, which never ends there |

The 5.1 failures are how it treats what is typed or what goes through a pipe,
see "PowerShell" below (many cases use `||`, which it cannot read, so they test
nothing there). Of the 16 under 7.7.0, 15 are its syntax and one is its
dropping an empty argument to `find.exe`. Most commands have only a few cases
(some only show that
the program starts), and nothing interactive is covered (paging on a
console, Ctrl-C, prompts). The runs go over SSH with administrator rights; see
"Administrator rights" for what was tried without.

Fixed since 0.3.0: setting file times and permissions crashed (`touch`,
`install`, `mkdir -m`, `cp -p`, `cp -a`); `dd oflag=append` overwrote instead
of appending; `split`, `link`, `ln`, `cp -l`, `shred -u`, `whoami`, changing
the case of a name with `mv`, and the commands that run another program (`env`,
`nice` and the rest) failed.

"Compiles" means `zig build -Dtarget=T -Doptimize=ReleaseSmall` with both
`-Dmode=multicall` and `-Dmode=standalone`, all commands.

## Cross-compiling

```
zig build -Dtarget=x86_64-windows -Doptimize=ReleaseSmall            # util-core.exe and one NAME.exe per command
zig build -Dtarget=aarch64-macos  -Doptimize=ReleaseSmall -Dmode=multicall
zig build -Dtarget=x86_64-windows -Dcommands=cat,ls,cp -Dmode=standalone   # quick iteration
```

`-Dlibc=FILE` names a Zig libc installation file for the target. It is needed for libc-only targets such as Redox and applies to the target artifacts only, not to the host-side build script.

```
zig build -Dtarget=x86_64-redox -Dlibc=/path/to/redox-libc.txt -Dmode=multicall
```

`-Dman=false` skips the manual pages. Nothing in `build.zig` depends on the
host.

### Redox

Redox is reached through the libc backend in `src/sys/other.zig` on top of relibc.
The sources recognise it by `@tagName(builtin.os.tag)`, so they still build with a
Zig that has no `.redox` tag. Differences from Linux:

- `time` fails with an error: relibc's `getrusage()` is a stub, so the figures
  would be invented zeros.
- `mkfifo` and `mknod` fail with an error: relibc's `mknodat()` creates only
  regular files.
- `timeout` polls for the child (no kqueue, pidfd, signalfd or `waitid`), so it
  checks on a timer rather than being woken by the kernel.
- No file birth time is read on Redox; the libc backend has none to offer.
- Owner and group names (`ls -l`, `stat`) come from Redox's `;`-separated passwd and
  group files.
- `df` uses `statvfs` instead of `statfs`; the CPU count (`nproc`) comes from
  `sysconf`.

## What works where

| Area | Linux | macOS | Windows |
|---|---|---|---|
| Wildcards in arguments | the shell's job | the shell's job | expanded by the program when `cmd.exe` started it, see below |
| Text, data and hashing commands (cat, wc, sort, cut, tr, uniq, sed, grep, seq, printf, md5sum, ...) | yes | yes | yes |
| File commands (cp, mv, rm, mkdir, touch, ln, find, ls, du, stat, tail, tee, ...) | yes | yes | yes, with the differences below |
| `date` | yes | yes | yes; `date -s` is `Function not implemented` |
| Owner and group names (`ls -l`, `stat %U %G`, `find -ls`, `-printf %u %g`, the `--json` forms) | yes | yes | the account names of the file's Windows owner and primary group, a space shown as `_`; `?` or `UNKNOWN` where Windows will not say (checked with local accounts, not domain ones) |
| Numeric ids, device numbers, hard-link counts; `find -user`, `test -O` | yes | yes | Windows has no numeric ids: every file reports owner and group 0 (so `ls -n` and `stat %u` print 0, and `find -user NAME` does not match by Windows name), devices 0; `chown`-style requests succeed only for owner 0 or "unchanged", else `Operation not permitted` |
| Permission bits | yes | yes | only the read-only attribute: `chmod` toggles it, `stat` shows 644/755 (755 for directories and `.exe .bat .cmd .com`), read-only files lose write bits |
| Symbolic links (`ln -s`, `readlink`, `cp -P`) | yes | yes | need the symlink privilege (error otherwise) |
| `mknod`, `mkfifo`, `chroot` | yes | yes (needs root) | `Function not implemented` |
| `nice` | yes | yes | `nice` prints 0; setting fails with `Function not implemented` |
| `nohup` | yes | yes | exits 125 with "not supported on this platform" |
| `timeout` | yes | yes (kqueue) | yes: waits on the process handle, terminates it on timeout (status 124); signal choice is ignored, no signal forwarding |
| `env --block-signal/--default-signal/--ignore-signal` | yes | yes | fail with a diagnostic |
| `sync` | yes | yes | per-file sync works; plain `sync` is `Function not implemented` |
| `df` | yes (`statfs`) | yes | the drive letters, with total, used and free space and the file system type (`-T`); no inode counts, and volumes mounted only on folders are not listed |
| `tee -a`, `nohup.out` append | atomic `O_APPEND` | atomic `O_APPEND` | open, then seek to the end (not atomic between writers) |
| Disk usage (`du`, `ls -s`, the `total` of `ls -l`, `stat %b`) | allocated blocks | allocated blocks | the allocation Windows reports (checked on Windows 11 with sparse, compressed and tiny files); each file and directory is opened once more to ask |
| Sparse copy (`cp --sparse`, `dd conv=sparse` hole detection) | yes | yes | holes are written as data |
| Open flags (`dd iflag=`/`oflag=` such as `append`, `dsync`, `sync` (see "Devices"), `nonblock`, `noctty`, `nofollow`; `touch`, `truncate`, `sync` and `split` not waiting on a FIFO) | yes | yes, through `openat(2)` and `fcntl` (compile-checked); `direct` and `noatime` are ignored | ignored |
| SELinux / extended-attribute contexts (`ls -Z`, `stat %C`, `cp --context`) | yes | not supported | not supported |
| `uname`, `arch`, `hostid`, `nproc` | yes | yes | `uname` reports `Windows_NT`, the computer name, the NT version and build; `nproc` as `std` reports it |
| Signals (`kill`-like behaviour, `ls` colour reset on SIGINT, SIGPIPE) | yes | yes | no signals; the code compiles to no-ops |

Wildcards: `cmd.exe` passes `*.txt` on as it is, so on Windows each program
expands it, by the Unix shell's rules: `*` and `?` count only outside double
quotes (`find . -name "*.txt"` gets the pattern), a pattern that matches nothing
stays, matches are sorted, and a name starting with "." needs a pattern starting
with ".". Names match whatever their case (ASCII letters only). `[` is an
ordinary character, and the hidden attribute does not hide a file. This happens
only when `cmd.exe` is the program that started the command, or started the
`gsudo` that did. Arguments passed
by other programs (`xargs`, `find -exec`, `env`) are never expanded, as on
Unix, and neither are those from PowerShell, so `ls.exe *.txt` gets the text
`*.txt` there.

### Paths

`/` and `\` both separate names. `realpath` and `readlink -f` write `\`, and
`stat %m` names the root of the drive or share (a folder another volume is
mounted on is not told apart). In `--exclude` and the like, a `\` in the
*pattern* still quotes the next character, as on Unix: write `/` there.
`mktemp` uses `TMPDIR`, else `TMP` or `TEMP`.

Windows itself takes `.` and `..` out of a path as text, so that
`dir\nosuch\..` means `dir` although there is no `nosuch`; a mistyped path then
names another file. util-core does as Unix does: whatever stands before `.` or
`..` must exist and be a directory, or the command fails with "No such file or
directory" or "Not a directory". This differs from many Windows programs. It
covers the commands, not programs that use the library. `rm -r`, `rmdir` and
`mv` refuse a path that ends in `.` or `..`, with either separator, and `rm -r`
refuses the root of a drive or share (`D:\`) as it refuses `/`; a bare `D:` is
the current directory of that drive and counts as `.`.

One difference from Unix remains: where `link` is a junction or a symbolic link
to a directory, `link\..` means the directory that holds `link`, as elsewhere
on Windows, not the parent of the link's target.

Windows also drops the dots and spaces that end a name in a full path (one
starting with a drive, `\` or `\\`, or a relative one that climbs above where
it starts): `C:\x\name.` means `C:\x\name`, while a plain relative `name.` is a
name of its own. Rather than use another file than the one named, the commands
refuse such a path ("Invalid argument", after a line that says why). Starting
the full path with `\\?\` makes Windows take it as written.

Checked on Windows 11, junctions and directory links included:
`rm -r` and `find -delete` remove the link and leave what it leads to alone
(`rm -rf link\` refuses).

### Devices

A bare device name (`NUL`, `CON`, `COM1` and the like, in any case) is the
device, as on Windows 11, and so is `/dev/null`. `dd` also reads `/dev/zero`,
`/dev/urandom` and `/dev/random`; other commands do not. `dd oflag=sync` and
`oflag=dsync` write through to the disk; `iflag=direct` and `oflag=direct` are
refused ("Operation not supported").

### Administrator rights

No command asks for rights or starts itself elevated. Run it from an elevated
prompt, or through `sudo` (Windows 11, with it turned on) or `gsudo`. Where
Windows' own error would not say that rights are what is missing, a line before
the command's message does:

* creating a symbolic link without Developer Mode;
* starting a program that asks for administrator rights;
* opening a drive or volume (`\\.\PhysicalDrive1`), and only when the command is
  in fact not elevated.

The exit status is the one GNU would give. All three were checked on Windows 11,
the second from an ordinary (not elevated) desktop prompt. A user who is not an
administrator at all is untested, and so are symbolic links with Developer Mode
on: the line about it repeats what Microsoft documents.

`ln -s` switches on the right to create links that an elevated desktop prompt
holds switched off, as `cmd.exe`'s `mklink` does.

In `cmd.exe`, wildcards work after `gsudo` (`gsudo rm *.log`): it hands the
command line on with its quotes. They are **not** expanded after Windows'
`sudo`, which quotes again only the arguments that hold a space or a tab, so
`"*.txt"` and `*.txt` reach the command alike; such a command then says, for
example, `cannot access '*.txt': Invalid argument`. `init.ps1` expands
wildcards after both in PowerShell. There, name the program with `.exe` after
them (`gsudo rm.exe x`), since the elevated shell has its own `rm`.

`gsudo` 2.6.1 was tried on Windows 11 from a prompt that already had the rights
(wildcards, quoting, exit status, pipes, the current directory). From an
ordinary desktop prompt, both it and Windows' `sudo` (inline mode) gave the
command administrator rights and `ln -s` made a link; wildcards and quoting
were checked there too, and `sudo` was seen to drop the quotes, as its source
says.

### Not tested: whole drives

`dd` on whole disks and partitions (`\\.\PhysicalDrive1`) has never been run on
Windows, and cannot be tested in the virtual machine used for the other tests.
It needs a real installation. Until then, do not rely on the Windows build to
write or image a drive.

### Environment variables

The shell replaces variables before a program starts; util-core expands none in
its arguments. In `cmd.exe`, quote a value that may hold spaces and keep a
wildcard outside the quotes: `ls "%APPDATA%"\*.txt` lists the files, while
`ls "%APPDATA%\*.txt"` looks for that very name. In a batch file a variable
that is not set becomes empty, so check it before using it in a path to remove
or overwrite. PowerShell replaces `$env:APPDATA` unquoted or in double quotes.

### Portable use

The Windows archive `scripts/package.sh` builds can be unpacked anywhere, a
flash drive included. Nothing is installed: run `init.cmd` in a `cmd.exe`
window, or `. .\init.ps1` in PowerShell. Each puts the `bin` folder beside it
first on `PATH` for that window. The archive holds one program per command as
well as `util-core.exe`, because FAT32 and exFAT have no hard links to give one
program many names.

### PowerShell

PowerShell 7.4 or later is supported (tested: 7.7.0). Load `windows/init.ps1`
with a dot, with the programs in a `bin` folder beside it or in its own folder:

    . E:\util-core\init.ps1

For that session it

* puts the programs first on `PATH`, ahead of the `sort.exe` and `find.exe` in
  `C:\Windows\System32`;
* removes `cat`, `cp`, `diff`, `dir`, `echo`, `ls`, `mkdir`, `mv`, `pwd`, `rm`,
  `rmdir`, `sleep`, `sort` and `tee`, PowerShell's own aliases and function, so
  that those names run util-core. What expects PowerShell's `ls` or `rm` in the
  same session gets util-core's;
* expands unquoted wildcards in util-core commands typed at the prompt, by the
  rules above. `ls *.txt` lists the files, and `find . -name '*.txt'` gets the
  pattern.

PowerShell gives a program the same text for `*.txt` and `'*.txt'`, so the
programs cannot do this. The script looks at the typed line and replaces each
unquoted pattern with a call that lists the names; `Get-History` shows that
form. **Scripts are not read this way**, nor is `pwsh -Command`. There, and
without `init.ps1` (where several of the names need their `.exe`), let
PowerShell list the names:

    ls.exe -l (Get-ChildItem -Name *.txt)          # names in this directory
    ls.exe -l (Resolve-Path -Relative sub\*.txt)   # in another one

When nothing matches those give no names at all, so `cat.exe` and the like then
wait for standard input.

**Windows PowerShell 5.1 is not supported.** `init.ps1` there sets `PATH` and
the names, says so, and leaves wildcards alone. Its handling of pipes and `>`
changes data, see below; Microsoft's coreutils package asks for PowerShell 7.4
as well.

**Quote what PowerShell would read as its own.** Both versions change these
before the program sees them; in single quotes they arrive as typed.

| Typed | The program gets | Write |
|---|---|---|
| `cut.exe -d, -f1` | nothing: a syntax error | `cut.exe -d ',' -f1`, `'-t,'` |
| `date.exe -d @0` | `-d` | `'@0'` |
| `sed.exe -i.bak` | `-i` `.bak` | `'-i.bak'` |
| `-exec cat.exe {} +`, `-I{}` | `-encodedCommand` and other words | `'{}'`, `'-I{}'` |
| `echo.exe "a"*` | `a` `*` | `'a*'` |

Windows PowerShell 5.1 also drops an empty argument (`''`) and loses double
quotes inside an argument. PowerShell 7.7.0 passes both on, but replaces a bare
`~` with the home directory.

**An empty argument may never arrive.** For a program named `find.exe`,
PowerShell 7.7.0 drops an empty argument, so with `$dir` empty,
`find.exe $dir -delete` reaches the program as `find.exe -delete`, which GNU
find takes to mean the current directory. So on Windows `find` refuses
`-delete` without a starting directory (`find . -delete` means the current
one). It does **not** refuse `-exec` and the like: check a variable before
`find.exe $dir -exec`. Setting `$PSNativeCommandArgumentPassing = 'Standard'`
passes the empty argument on (checked); it also changes how arguments reach
batch files and `cmd.exe`, so `init.ps1` leaves it alone. Other commands get
the empty argument from 7.7.0 and answer "No such file or directory". 5.1 drops
it for every program.

**Pipes and `>`.** Windows PowerShell 5.1 treats what programs write as text. In
the tests, `>` wrote UTF-16 files, pipes between two programs added carriage
returns (`wc.exe` counted 37 bytes for 31), non-ASCII text and binary data
changed, and `md5sum.exe a > sums` followed by `md5sum.exe -c sums` failed. A
pipeline whose first program writes for ever (`yes.exe | head.exe -n 3`) does
not end: it had taken 3.2 GB when it was stopped. Use PowerShell 7 or
`cmd.exe` for such work. In PowerShell 7.7.0 the pipe and `>` cases passed.
When the second program ends before reading everything, it may report "The pipe
is being closed" for the first.

### cmd.exe

Wildcards work as typed. Only double quotes quote; `'` is an ordinary
character. `cmd.exe` has commands of its own named `dir`, `echo`, `mkdir`,
`rmdir` and `date`, which run in place of util-core's. In the tests on Windows
11 even `mkdir.exe` and `date.exe` ran the built-in one, so give the program's
full path.

Paths: Windows accepts `/` and `\`; the commands print the path text they were
given. Text is never translated (no CRLF conversion).

## Testing

* Linux: the whole suite (`test/run_all_tests.sh`), unchanged by the portable
  work. The suites run against the Linux build only.
* Windows: `test/test_windows_wine.sh` runs the x86_64-windows build under
  wine 10.0 (in a private wine prefix) and compares standard output and exit
  status of 191 small cases with the Linux build. The commands covered are cat,
  wc, sort, ls, cp, rm, mkdir, date, find, grep, sed, printf, test, env, seq,
  md5sum, tr, cut, uniq, tee, head, tail, du, stat, basename and readlink. It
  skips cleanly when wine or either build is missing. Standard error is not
  compared. Result: **191 passed, 0 failed.** Differences found while writing
  it and kept out of the comparison on purpose: directory sizes (`ls -S`
  sorts a directory by 4096 on Linux, 0 on Windows).
  **This is wine, not Windows.** Wine runs the same PE binaries against its own
  reimplementation of the Windows API, so it shows the programs start, parse
  arguments, read and write files and pipes, and walk directories, but not how
  real Windows file systems, permissions, symbolic links or console behave. That
  is what the Windows 11 runs are for.
* `test/windows_init_test.ps1` checks `windows/init.ps1` on a Windows machine
  (53 checks in PowerShell 7.7.0, 16 in 5.1). It calls the line rewriting
  directly; typing at a prompt was checked separately over SSH on 2026-11-28.
* macOS: compile-checked only. The libc paths (open, stat, chown, signals, kqueue
  watcher, statfs) have never been executed; treat them as untested.

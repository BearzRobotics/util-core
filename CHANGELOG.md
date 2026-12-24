# Changelog

## 0.7.0

Closes the differences from GNU listed in the issues (#1 to #10) and the
compatibility records, and the syntax highlighting gaps of `cat`. Needs
regex-zig 0.9.0.

### Data safety

- `rm -r` asks before descending into a write-protected directory and keeps what was declined; it deleted files GNU would keep (#3).
- `find -delete` under `-L`/`-H` no longer removes a followed link to a directory (#6).
- `diff --no-dereference` no longer reports a link and a file as equal (#7).
- `od -N`/`-j` no longer consume more shared input than asked (#9).
- `sed`: labels end at `}` and `#`, `\n` works in brackets, and several patterns that edited the wrong text are fixed (#4).

Not tested: `rm --preserve-root=all`, which changed in this release; its cases need mounts that the test sandbox does not allow.

### Commands

- Messages quote by the locale's codeset as GNU's do: ‘ ’ and printable non-ASCII names in UTF-8 locales.
- `factor`: elliptic-curve factoring; 2^128+1 and products of two 64-bit primes take under a second.
- `date --debug` writes GNU's parse trace (differences remain for absurdly large dates).
- `env` accepts an empty variable name; no tool aborts when the environment holds one.
- `paste` takes lines of any length; `seq` rounds large values as GNU does; `seq`, `printf`, `numfmt` and `sort -g` read numbers of more than 19 digits correctly.
- `less`: `:e`, `s`, bracket matching and `-P` prompts; `%f`, `%F` and `%x` are now shell-escaped in `#` commands and `LESSEDIT`.
- `head`, `tail`, `sort`, `sed` write and read errors, and `updatedb --output=DIR`, match GNU.
- `grep -P` takes PCRE2 syntax as GNU does, rejects what GNU rejects, and takes one pattern (#2, #5).
- `grep`: `-l`/`-L` override `-c`; directories, context after binary files, `-T`, `-i` with characters sharing a capital, and many diagnostics match GNU (#5).
- `sed`: `--posix` turns GNU extensions off; escapes such as `\x2e` act as operators; `$`, `a\`, `0r` and error messages match GNU (#4).
- `printf`: numbered arguments, `\u`, `0b` numbers, range errors, `%I`, `%q` (#10).
- `tail` and `uniq` take `+N`; `tail` follows FIFOs; `fmt` writes as it reads instead of loading all input (#9).
- `od` takes the traditional options and size suffixes; `cksum -b/-t`; `sort -y`, and `-g` compares in long double (#9).
- `cat` refuses to copy a file onto itself and takes abbreviated long options.
- `less`: `&`, tags, `v`, `!`, `#`, `|`, lesskey, `LESSOPEN`/`LESSCLOSE`, `LESSSECURE`, more long options, wide characters.
- `tree`: `--compress`, `--condense`, `--hyperlink`, `--acl`, `--opt-toggle`.
- `find`, `xargs`, `locate`, `updatedb`: the findings of #6; `xargs` no longer crashes on `--process-slot-var` with `=`.
- `diff`, `diff3`, `sdiff`: `--color`, file name quoting, `-` twice, missing operands (#7).
- File and text commands: option checks, quoting, write errors, closed standard input and many messages match GNU (#8, #9, #10).

### cat highlighting

- JavaScript and CSS in HTML, code in Markdown fences, SQL in strings; heredocs, raw strings and YAML block scalars end correctly; `.tsx`; bold and italic.
- Sublime grammars: `embed`, back-references, `with_prototype`, `extends`, `clear_scopes`, Unicode matching. `branch_point` is not implemented.
- `-r/--line-range`, `-H/--highlight-line`, `snip` and `rule` styles; columns are counted as the terminal shows them; later files no longer lose highlighting.

### Library (`util_core`)

- `pager.Request` has four new variants (`examine`, `complete`, `save`, `answer`) for an exhaustive `switch`.
- Added: `datetime.parseTraced`, `lines.LineReader.nextPiece`, `cli.quoteArg`, `cli.quoteMarks`, opt-in `utf8` fields for quoting, `pager.Options.prompts`, `Pager.insertFile`, `ask` and `expandPrompt`.
- Behaviour: `env.applyAssignments` keeps empty names; `ls`/`stat` `locale` quoting styles give ‘ ’ in UTF-8; the pager has bracket keys and GNU's `-m`/`-M` wording.
- An exhaustive `switch` needs new cases: `sed.Event.readlink_failed`, `date.Event.time_out_of_range`, `rm.Event.preserve_all`.
- Additions include `pager.Options.host_commands` and `pager.Request` (programs are run only by hosts that opt in), `cat.LineRange`, `Options.line_ranges` and `View.highlight_lines`.
- Behaviour: `paste -s` goes on after a bad file, `fmt` streams, `tail` follows FIFOs, `xargs.parseDelimiter` accepts what GNU does.

## 0.6.3

- Documentation: every command's manual page rewritten as a full offline reference: per-option semantics, operands, input and output behavior, exit statuses, environment, DIAGNOSTICS and TROUBLESHOOTING with the real messages, examples run against the binaries, and diagrams. Several wrong statements corrected (environment variables read by ls, grep, printf and others; `sed --debug`; `mkdir -m +t`; `base64` options). No code changes.

## 0.6.2

(0.6.1 was tagged but never released: its CI failed on a help-text difference. 0.6.2 is the same content with that fixed.)

- Redox: builds and runs through relibc (`-Dtarget=x86_64-redox -Dlibc=FILE`); `time`, `mkfifo` and `mknod` report relibc's gaps as errors. See `docs/portability.md`.
- Documentation: every option of the built-in help is now in its manual page (an OPTION REFERENCE section on `cp`, `mv`, `ls`, `dir`, `vdir`, `grep`, `sort`, `diff`, `sdiff`, `pr`, `ptx`, `tree`, ...), `locate` lists all its options, the library has a section 3 page.

## 0.6.0

- `--json` (not in GNU) on the commands whose output is records or a structured
  value and had none: `sum`, `readlink`, `realpath`, `locate` (`--json[=lines]`),
  `numfmt`, `factor` (numbers as strings), `env` (the environment as one object),
  `users`, `time` (the report as one JSON line on stderr or `-o`), `uniq` (one
  object per group with its count) and `tree` (same as `-J`). Description files
  in `share/structured/` for all of them. The commands that only pass bytes
  through (`cat`, `sort`, `sed`, ...) and the single-value ones (`whoami`,
  `nproc`, ...) stay without.
- `--json-in` (not in GNU) on every command that takes file names: `cat`, `head`,
  `tail`, `sort`, `grep`, `sed`, `ls`, `diff`, `ln`, `install`, `mkdir`, `truncate`
  and the rest (not `find`, `xargs`, `split`, `csplit`, `link`, `mknod`, `tee`).
  The names come from JSON records on standard input, as for `rm` and `cp`;
  `grep` and `sed` still take their pattern or script from the command line,
  `ln` and `install` need `-t DIR`. `--help` lists it on a last line marked
  "(not in GNU)".

## 0.5.0

- **Data loss fixed:** `cp -a`, `cp --preserve=xattr` and `mv` between file
  systems dropped extended attributes without a word, and `mv` then removed the
  source. They are now copied, files and directories alike. 0.4.1 and earlier
  are affected.
- `mv` between file systems keeps the source when the copy cannot be given its
  mode, times, ACLs or extended attributes because of an error such as an I/O
  failure (GNU removes the source). A refusal for lack of rights or support is
  still passed over.
- `tee`, `csplit` and `sort -o` ignored a failing `close` of their output (where
  a delayed write error shows) and exited 0; they now fail. 0.4.1 and earlier
  are affected.
- `shred` on a device of unknown size took any write error for its end; only
  running out of room ends it now.
- `sed -i` with a backup suffix puts the original back when it cannot move the
  new file into place.
- `xargs -I... -n1` keeps `-I`, as GNU does.
- `cat`'s git change marks no longer use the `diff` engine. When a changed
  block could be placed in more than one way, the marks may sit on other lines.
- **License:** the programs are now GPL-3.0-or-later. The library is
  LGPL-2.1-or-later with a library usage exception.
- **Library API:** `commands`, `fmt`, `ptx`, `diffcore`, `diff`, `diff3` and
  `sdiff` are no longer exported; they stay under the GPL.
- `grep`: `--max-columns-preview` no longer crashes on some lines; `--json`
  keeps the terminator of before-context lines; `-P` rejects unbalanced
  parentheses, as GNU does; `-w` with a large word list and `-o`, colour or
  counting is no longer very slow.
- Library: `ls.Options` no longer has the `align_variable_outer_quotes` and
  `normalized` fields, which `normalize` set for itself.
- `find -regex` and `locate -r` no longer use more memory for every name they
  test, and `find` no longer crashes on very long expressions.
- `df --json` no longer prints freed memory as the `target` of a file whose
  file system is not in the mount table.
- `cp` of a sysfs file no longer pads it with NUL bytes to 4096, and a failed
  seek in a sparse source is an error instead of a silently wrong copy.
- `pr` no longer loops forever when a column is too narrow for the first
  character of a line (GNU does).
- Accounts that are not in `/etc/passwd` and `/etc/group` (LDAP and the like)
  are found through nscd, nsncd or unscd when one is running: `ls`, `stat`,
  `find`, `tree`, `whoami`, `logname`, `chroot`, `install` and `updatedb`.
- `du`, `ls` and the other size printers no longer crash on a block size of
  9223372036854775808 or more (`du --apparent-size -B 9223372036854775808`).
- regex-zig 0.8.0 (no change in behaviour; its license is now
  LGPL-2.1-or-later with a library usage exception).
- `--version` of `find`, `grep`, `sed`, `xargs`, `locate`, `updatedb` and
  `tree` printed the other project's name, authors and license. Each now names
  util-core and GPL-3.0-or-later, with a "Compatible with ..." line for scripts
  that look for the program followed. Their `--help` no longer sends bug reports
  to GNU. `util-core --version` works.
- Description files in `share/structured/` say how to get JSON from a command
  and give it back, for shells that pass records around.
- `--json-in` (not in GNU) on `rm`, `cp`, `mv`, `stat`, `du`, `wc`, `touch`,
  `shred` and the checksum tools takes the files from JSON records on standard
  input: `find . -name '*.o' -json | rm --json-in`. Input is never read as
  JSON without it, and one bad record means nothing is done.
- `ls`, `dir`, `vdir`, `du` and `df` take `--json=lines`: one object per line
  with no array, so a reader need not wait for the end.
- `--json` records of files (`ls`, `dir`, `vdir`, `find -json`, `stat`, `du`,
  `wc`, the checksum tools) all have `path`, the name that opens the file;
  null for standard input. A record with `"total":true` names no file.
- A file name that is not valid UTF-8 now keeps its bytes: `name_bytes` and
  `path_bytes`, in hexadecimal, next to the `name` and `path` with U+FFFD.

## 0.4.1

- **Data loss fixed:** when closing a copied file failed (a delayed write error,
  as on network file systems), `mv` between file systems reported it, exited 0
  and removed the source. `cp`, `mv` and `install` now fail, and `mv` keeps the
  source. 0.4.0 and earlier are affected: upgrade.

## 0.4.0

Missing features filled in, and locale support. For users of the library:
`sort.Event` has new variants (`temporary_failed`, `temporary_write_failed`,
`compress_failed`), so an exhaustive `switch` over it needs them; other
changes only add.

Locales:

- UTF-8 locales: `ls` and `stat` show non-ASCII names instead of `??` or octal
  escapes, `wc` counts words, characters and widths as GNU does (and `-m`
  counts bytes in the C locale), `expr` counts characters, and
  `printf "'é"` gives the character's code.
- Locales (Linux, read from the system's locale data): day and month names and
  date formats in `date`, `ls -l`, `find` and `sort -M`; digit grouping for
  the `'` flag in `printf`, `seq`, `numfmt` and block sizes; `sort -n`, `-h`
  and `-g` follow the locale's number separators. Sorting text stays byte
  order.

Added:

- `wc --files0-from` and `--total`.
- `tac -r` (regular-expression separator).
- `nl`: the `pBRE` numbering style.
- `find -files0-from`.
- `chroot --userspec` and `--groups`.
- `cut -w`/`--whitespace-delimited[=trimmed]`, `-F`, `-O` and
  `--no-partial` (coreutils 9.12). A second list (`-f1 -f2`) is now refused,
  as in GNU.
- From coreutils 9.12: `realpath -E`, `du -A`, `fold -c`,
  `numfmt --unit-separator`, `env --env0-from`, `basenc --base58`.
- `--help` of the checksum commands, `cksum` and `realpath` lists the options
  they accept.
- `sort` handles input larger than memory through temporary files (`-S`,
  `-T`, `--batch-size`, `--compress-program` now do something) and sorts on
  several threads (`--parallel`).
- `du --chart` draws the biggest files and directories, as dust does (not in
  GNU).
- `tree` writes HTML (`-H`, `-T`, `--nolinks`, `--hintro`, `--houtro`),
  draws listings (`--fromfile`, `--fromtabfile`, `--fflinks`), and honours
  `--gitignore`/`--gitfile` and `--info`/`--infofile`. These options were
  accepted and ignored.
- `less` does far more of what less does: regular-expression search with
  highlighting, counts, marks, separate files (`:n`, `:p`), `+commands`, the
  `LESS` variable, overstruck manual pages, sideways scrolling, and most
  options (`-e -j -J -m -M -o -p -s -x -X -z -~`, `--header`, `--incsearch`,
  `--mouse`, `--follow-name`, `--wordwrap` and more). Chopped lines end in
  `>`.
- `seq -f %a`. `seq` now works in long double throughout, as GNU does, and
  `-w` pads as GNU does: leading zeros of an operand count (`seq -w 08 11`),
  hexadecimal operands do not.
- `printf %a` of the smallest (subnormal) numbers matches GNU.
- `cp --reflink` (and cloning by default where the file system can, as GNU
  does), and `mv --exchange`.
- `tail --max-unchanged-stats` and `--debug`, `wc --debug`; `tail --help` lists
  `-F` and `--retry`.
- regex-zig 0.6.0.

Fixed:

- `wc` reports a file's error where it happens instead of before all the
  counts, and quotes a name with a newline as GNU does.

## 0.3.1

Windows fixes, and Windows downloads again: portable zips for x86_64 and ARM64
(the ARM64 one has never been run). Unpack one anywhere, such as a USB drive,
and run `init.cmd` in `cmd.exe`, or `. .\init.ps1` in PowerShell 7.4 or later.
Writing whole disks with `dd` is untested on Windows: do not rely on it.

**On Windows, `find` refuses `-delete` without a starting directory;** write
`find . -delete` to mean the current one. PowerShell 7.7.0 drops an empty
argument to `find.exe` before it starts, so `find.exe $dir -delete` with `$dir`
empty would otherwise delete everything below the current directory. `-exec` is
not refused: check such variables before using it (see docs/portability.md).

Windows:

- Fixed, **data loss**: an empty name meant the current directory.
  `rm -rf ""`, which a script runs when a variable is unset, deleted
  everything in it; so did `find "" -delete`. `mv`, `cp` and `install` to `""`
  put the file there, and `ls`, `find` and `grep -r` listed or searched it.
  As on Linux, `""` now names nothing.
- Fixed: `ln -s` with a target over about 4,000 characters crashed; it is
  refused as "File name too long". So did `unlink ""`.
- Wildcards such as `*.txt` are expanded for commands started by `cmd.exe`.
  Quoted ones are left alone. Done after `gsudo` too. Not done for PowerShell,
  after Windows' `sudo`, or for arguments another program passes on (see
  docs/portability.md).
- New `windows/init.ps1` for PowerShell 7.4 and later: puts the commands on
  `PATH`, removes the aliases that hide them and expands wildcards typed at the
  prompt. Windows PowerShell 5.1 is not supported.
- The Windows archive now carries `init.cmd` and `init.ps1`, to use the
  commands from wherever it is unpacked.
- Tested under `cmd.exe`, PowerShell 7.7.0 and Windows PowerShell 5.1;
  docs/portability.md says what to watch for in PowerShell.
- Fixed, **data loss**: `rm -rf dir\..` removed the whole current directory,
  and `rm -rf .\` emptied it. The checks that protect `.` and `..` only knew
  `/`. `rm -r` now also refuses the root of any drive or share unless
  `--no-preserve-root` is given.
- Fixed, **data loss**: `dir/nosuch/..` meant `dir`, so a mistyped path could
  delete or overwrite another file (`find dir/nosuch/.. -delete` deleted all of
  `dir`). What stands before `.` or `..` must now exist and be a directory.
- A full path with a name ending in a dot or a space (`C:\x\name.`) is now
  refused: Windows would have used `C:\x\name`. Start it with `\\?\` to mean
  it as written.
- Fixed: `realpath` and `readlink -f` took `C:\x` for a relative name and put
  the current directory before it (so did `ln -r` and `ls` through the same
  code). `basename` and `dirname` did not know `\`; nor did parts of `du`,
  `grep`, `tree`, `mktemp` and `pathchk`. `mktemp`, `sdiff` and `diff3` now use
  `TEMP` when `TMPDIR` is unset, and `stat %m` names the drive's root.
- Fixed: `df` printed nothing; it now lists the drives. `sync FILE` failed
  with "Permission denied".
- Fixed: `dd of=NUL`, `tee nul` and the like made an ordinary file called
  `NUL`. Bare device names and `/dev/null` are the devices. `dd` reads
  `/dev/zero` and `/dev/urandom`, honours `oflag=sync` and `dsync`, and refuses
  `direct`.
- Fixed: `ls` could not list files in use such as `pagefile.sys`; messages
  doubled the backslashes in paths.
- Errors that come from missing administrator rights now say so.
- Fixed: `ln -s` (and `cp -s`) failed from an elevated desktop prompt, saying
  administrator rights were needed. A symbolic link that could not be made
  left an empty file or directory under its name.
- Fixed: `rm -r`, `rm` and `find -delete` could not remove a junction or a link
  to a directory ("Is a directory"). They remove the link and leave what it
  leads to alone.
- Fixed: `mv`, `cp`, `ln`, `install`, `mkdir -p`, `rmdir -p`, `sed -i`,
  `shred`, backups and `find` did not take `\` as a separator everywhere:
  `mkdir -p x\y\z` failed.
- Fixed: setting file times and permissions crashed (`touch`, `install`,
  `mkdir -m`, `cp -p`, `cp -a`); `dd oflag=append` overwrote instead of
  appending; `split`, `link`, `ln`, `cp -l`, `shred -u`, `whoami`, changing the
  case of a name with `mv`, and the commands that run another program (`env`,
  `nice` and the rest) failed.
- `ls -l`, `stat` and `find` show the Windows names of a file's owner and
  group instead of "root". Numeric ids are still 0.
- Fixed: `du`, `ls -s` and `ls -l` estimated disk usage from file sizes, so a
  sparse file counted in full. They now ask Windows for the space allocated.
- Fixed: `rm -f` failed on a wildcard that matched nothing; `cat`, `head`,
  `sort` and others printed `BadPathName` for such a name.

Library: `link.run` now returns `!void` instead of `Io.Dir.HardLinkError!void`,
because Windows has errors of its own there. No other signature changed.

## 0.3.0

A bug-fix release: an audit of every command, and the fixes for what it found. Behaviour is
checked against GNU case by case; where the two differ on purpose, the command's record in
`docs/compatibility/` says so.

**No Windows downloads in this release.** Tests on Windows 11 showed that several commands
fail or crash there (`cp -a`, `touch`, `install`, `split` and others; the list is in
`docs/portability.md`). Wine had not shown it, and `cp` could not copy any file on real
Windows in 0.2.0; that one is fixed. Windows builds from source as before. Archives will
return once the Windows build has been fixed and tested.

**Security and data safety**
- `tree` walks from open directories, so a directory swapped for a link while it runs cannot
  lead it elsewhere. `sed -i` uses random temporary names.
- `sdiff` and `diff3` keep their temporary copies private and remove them when a signal ends them.
- `less` and `cat` no longer send control characters from file names or C1 controls from files
  to the terminal; `less -R` passes only colours and links.
- `nohup` creates `nohup.out` with mode 0600 whatever the umask.
- `cp -a` and cross-device `mv` copy the ACLs of a directory that cannot be read.
- `timeout` passes on a signal that arrives while the command is starting; before, `timeout`
  could die and leave the command running without a limit.
- A grammar file can no longer exhaust memory through repeated includes or nested variables.

**Crashes, hangs and memory**
- Numbers too large to handle (widths, precisions, tab stops, repeat counts, dates, time zone
  strings, zone files) are refused or bounded instead of overflowing.
- `cut`, `pr`, `factor`, `numfmt`, `date -f`, `checksum -c` and `head -n -N` work through
  input as it arrives. `grep --decompress` no longer holds large gzip, zlib or zstd output in
  memory.
- Much faster on bad cases: `join` with long lines, `sort -m` with many files, `grep -B` with
  a large count, `du --exclude` on deep trees, `less` loading a long line.
- `diff -r` copes with deep trees and stops at directory loops.

**Wrong or lost output**
- Output or input that fails is reported with a failing status in many places that were silent
  (among them `rm -v`, `mkdir -v`, `split`, `shred`, `dd`, `mktemp`, `diff -q`, `sed`,
  `xargs`, `less`). Where GNU or tree stays silent (`tree` on a full disk, a failed read in
  `sed -f`, `xargs` or `less`), this is deliberate and documented.
- `cat` quotes its pager command as a shell would, and reports a pager that fails instead of
  showing nothing.
- `grep --decompress` verifies checksums, so damaged data is no longer searched as if sound.
- A program that embeds a command through `util_core.commands` is no longer ended by it.

**Closer to GNU**
- Fixes in the text tools (`tr`, `comm`, `join`, `sort`, `tsort`, `od`, `nl`, `uniq`,
  `shuf`, `seq`, `printf`), in file tools (`rm`, `ln`, `stat`, `ls`, `du`, `dd`, `find`,
  `xargs`, `realpath`), in `diff`, `diff3`, `sdiff` and `cmp`, and in `date` format flags.
- Regular expressions: `grep -P` matches characters in a UTF-8 locale; malformed intervals,
  leading operators, bare `[:class:]`, `[[=a=]]` and `[[.a.]]` behave as in GNU.
- Command-line details: `nice -N` anywhere, `test -l STRING`, `du -X -`, scripts without
  `#!` under `env`, `nice`, `timeout` and friends, more checksum list formats.

**Packaging and tests**
- `syntax-probe` is no longer installed by default (`zig build syntax-probe`).
- CI runs the differential suites, and a release requires CI to pass.

**`cat`**
- Grammars are read with the `yaml-zig` package: `.sublime-syntax` files may now use anchors,
  aliases, tags and multi-line quoted strings. Invalid YAML and repeated keys are now refused.
- Fixed: Elixir `~s'''` and `~s"""` heredocs were not highlighted (invalid YAML in the grammar).

## 0.2.0

Two new commands (`time`, `less`), a bat-faithful `cat` with highlighting for 73 languages, themes, git markers and paging, and a Windows console fix.

**New commands: `time` and `less`** (105 commands)

**`time`**
- GNU time 1.9 behaviour: `-f/--format` with every format letter and the `TIME` variable, `-p`,
  `-v`, `-o`, `-a`, `-q`, the "Command exited with non-zero status" and "Command terminated by
  signal" lines, exit status 126/127/128+N; differential suite `test/test_time.sh` against
  `/usr/bin/time`. Linux (wait4 rusage), macOS (compile-checked) and Windows (GetProcessTimes,
  peak working set; compile-checked).
- `--bench` (extension, decision 0005): crap-style comparison of commands (mean ± σ, min … max,
  outliers, delta with significance; hardware counters on Linux where the kernel allows), with
  hyperfine-style `--runs/--min-runs/--max-runs/--warmup`, `--setup/--prepare/--conclude/--cleanup`,
  `--parameter-list/--parameter-scan`, `--input`, `--bench-output`, `--env`, `--metrics`,
  `--export-json` and `--export-csv`. Library module `util_core.time`.

**New command: `less`**
- A streaming pager with the usual keys (scroll, search, follow), `-F -R -S -N -i -I`; it shows a pipe
  while it is still being written. Built in so paging works on Windows without a separate download.
  Library module `util_core.pager`; shared terminal layer `sys.Tty`.

**`cat`**
- Syntax highlighting out of the box: 73 built-in grammars of our own: C, C++, C#, Rust, Zig, Go, Java,
  Kotlin, Scala, Swift, Dart, Groovy, JavaScript, TypeScript, Python, Ruby, Perl, PHP, Lua, Julia, R,
  Elixir, Erlang, Clojure, Haskell, F#, Visual Basic, Pascal, Odin, Nim, Tcl, AWK, shell, PowerShell,
  batch, Vim script, SQL, HTML, XML, CSS, SCSS, Sass, Less, JSON, YAML, TOML, INI, generic config
  files, `.env`, Markdown, reStructuredText, AsciiDoc, LaTeX, Jinja, Handlebars, CSV, diff, Makefile,
  CMake, qmake, Meson, Ninja, Terraform/HCL, Nix, Protobuf, GraphQL, Dockerfile, git ignore,
  Verilog, VHDL, GLSL, HLSL and assembly.
- Themes: `--theme`, `--theme-dark`, `--theme-light`, `--list-themes`, `$BAT_THEME`; five built-in themes (`ansi`, `night`, `ember`, `day`, `paper`) with 24-bit colors reduced to 256/16 colors as the terminal allows; `auto` asks the terminal for its background color. User themes in `~/.config/cat/themes`.
- Git change markers in the line-number gutter (`changes` style, on by default), as in bat.
- Paging like bat: a long view goes through `$BAT_PAGER`/`$PAGER` or the built-in pager, which
  scrolls while `cat` is still writing; `--paging`, `-P`, `--pager`.
- The terminal view now matches bat 0.26.1's default: no `Size:` line (only `--style=full` adds
  it), and long lines and long file names wrap under a blank line-number column.
- Windows: the console is switched to ANSI escape processing and UTF-8 output before the view is drawn.

**Library**
- `sys.waitUsage` (child resource usage), `sys.Perf` (perf_event_open counters) and
  `sys.enableAnsiOutput` (Windows console setup).

**Platforms**
- The Windows console view of `cat` and the built-in pager (`less`) were checked on real Windows
  (Windows Terminal) with the 0.2.0 release candidate: ANSI colors, no stair-stepping, key input, scrolling.

## 0.1.0

First release. 103 commands (everything in `docs/status.md`), each with a manual page,
a compatibility record and a differential test suite against the GNU reference.

**Architecture**
- Library first: every command is a function in the `util_core` Zig module that takes
  `std.Io`, parses no arguments, prints nothing it was not asked to and changes no process
  state; the executables are thin wrappers (decisions 0002 and 0004). Other Zig projects
  import `util_core` as a package dependency.
- Build modes: `-Dmode=standalone` (one binary per command), `-Dmode=multicall` (one `util-core`
  binary: `util-core ls ...`, `util-core --list`, or invoked through a link named after a
  command) or `-Dmode=all` (default). `-Dcommands=a,b,c` builds a subset; `-Dman=false` skips
  the manual pages; release builds are stripped by default (`-Dstrip`).
- Manual pages in the dkman layout (Markdown, `docs/manpages/`), installed with `-Dman`
  (default on) to `share/man/man1/NAME.1.md`.

**Commands**
- The coreutils set (text, file, hashing, system and shell-utility commands), plus `sed`,
  `grep`, `find`, `tree`, `locate` and `updatedb`.
- Diffutils: `cmp`, `diff`, `diff3` and `sdiff` with the GNU algorithm, every output format
  and the directory options (verified against GNU diffutils 3.12). Known gap: locale collation (C locale only).
- `grep` extensions (decision 0006): ripgrep-, ugrep- and FreeBSD-derived options, all opt-in
  (`--smart-case`, `--glob`, `--replace`, `--count-matches`, `--stats`, `--type`, `--and`/`--not`,
  `--decompress`, ...), with clearer diagnostics.

**GNU compatibility and its extensions**
- GNU behaviour is the default and is checked against GNU coreutils 9.7, grep 3.12 and
  diffutils 3.12. Departures are opt-in or terminal-only and are indexed in
  `docs/compatibility/extensions.md` (decision 0005): `--json` structured output on `ls`, `stat`,
  `df`, `du`, `wc`, `date`, `printenv`, the checksum commands, `cmp`, `diff`, `diff3`, `sdiff`,
  `grep` and `find -json`; a bat-style view for `cat` on a terminal; and diagnostics that are
  clearer than GNU's where GNU is silent, each documented in the command's manual page.

**Platforms**
- Linux x86_64 and aarch64: the reference platform; every test suite runs here.
- Windows x86_64 and aarch64: the whole library and all commands compile; x86_64 passes
  `test/test_windows_wine.sh` (79 cases, wine 10.0) under wine; this release was NOT rechecked on real Windows (the maintainer's VM would not get a network address
  on release day); it is the first item for 0.1.1. See `docs/release.md`. Windows-specific differences are in `docs/portability.md`.
- macOS x86_64 and aarch64: builds from source and is compile-checked in CI, but has never
  been run (no maintainer owns a Mac), and no prebuilt macOS binaries are published.

**Known gaps**: see `docs/status.md` and each `docs/compatibility/<cmd>.md` (for example `sort`
has no external merge, locale-dependent behaviour is C-locale only).

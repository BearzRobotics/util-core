# 0003: `--json` output, and extracting data into the library

Status: proposed (branch `structured-output`). Date: 2026-11-14

## Context

The commands in `src/commands/` mix argument parsing, data gathering and
printing, so `util_core` exports helpers but no command results. The
maintainer wants structured output for the commands whose output is records
(stat, ls, df, du, find, ...), usable both as `--json` and as a Zig library
(from dksh and DKDE). ai/SPECS.md 6.1 asks for extraction "where reuse is
meaningful", not for every command.

## Decision

- The shared rules for every `--json` command (which commands qualify,
  framing, key names, value types, errors) are util-unix decision 0007. They
  apply here unchanged.
- Extract per command, only for commands that get `--json`. Data and its
  formatting move into a library module that prints nothing and reads no
  process state; the command keeps argument parsing, diagnostics and the GNU
  text path.
- The text path is not rewritten. If the command already has a data struct
  (stat: `sys.FileStat`, `sys.StatFs`) the library module consumes it. If it
  does not (ls, df, du, find), the command is split first, behind its GNU
  differential suite, before any JSON is added.
- `--json` is a long option only. It was first kept out of `--help`; since
  2026-11-19 it is listed there on one line marked "(not in GNU)" (find lists
  `-json` on an "Actions (not in GNU)" line) and in each man page. The
  differential `--help` tests drop exactly those lines before comparing with
  GNU's text (`help_cmp` in test/testlib.sh, `help_cmp_find`).
- `src/json.zig` is a copy of util-unix `src/lib/json.zig`. Two small copies
  are cheaper than a package for one 70-line file; revisit if a third
  consumer appears.

## First command: stat

`src/fileinfo.zig` (exported as `util_core.fileinfo`) now owns `fileType`,
`modeString` and the file-system type table, moved out of `stat.zig` without
change, plus `writeJson` and `writeFsJson`. `stat.zig` aliases the moved
names, so the GNU text path is the same code. Verified: `test/test_stat.sh`
989/989 against GNU stat 9.7 before and after, and `test/test_stat_json.sh`
compares every JSON field with GNU's own value.

## Second command: df

`df` builds string cells for its table, so there was no data struct to reuse.
`getDev` now also records a numeric `fsusage.Entry` beside each row it adds
(same order, same filtering, so the entry list is exactly the rows `df` would
print), and `--json` prints the entries instead of the table. The text table
code is untouched. `fsusage.zig` (exported as `util_core.fsusage`) holds the
`Entry` type and the writer. Units are fixed (bytes and plain counts), so
`--json` is refused with the block-size, human-readable, inode, portability,
type and `--output` options, which only change the text layout.
Verified: `test/test_df.sh` 290/290 before and after; `test/test_df_json.sh`.

## Third command: du

`du` has one print point (`printSize`) for every line, and the path it is
given is a temporary that is freed right after, so each entry is serialized
as it is produced (`diskusage.writeEntry`) into a buffer that is written when
the walk ends. The traversal and the text path are untouched. `diskusage.zig`
(exported as `util_core.diskusage`) holds `Entry` and the writer. Verified:
`test/test_du.sh` 315/315 before and after; `test/test_du_json.sh`.

## Fourth command: ls (with dir and vdir)

`ls` already collects a `FileInfo` per file (with the `sys.FileStat`), sorts
the list and then dispatches on the format, so `--json` is a branch in
`printCurrentFiles` that prints the sorted list through `fileinfo`. Directory
headers, the `total` line and the blank separators are suppressed, and the
array brackets are written by the first and last entry. `--json` selects the
`-l` format internally, so every field is available and symlinks are not
followed by default (a symlink to a directory is listed as a link; `-L`/`-H`
change that). That is a deliberate difference from plain `ls`, which follows a
command-line symlink to a directory. Presentation options are accepted and
have no effect; they are not refused, because there are dozens and ls users
combine them freely. Verified: `test/test_ls.sh` 1291/1291, `test_dir.sh` and
`test_vdir.sh` 38/38, `test/test_ls_json.sh`.

## Fifth group: wc, printenv, date and the checksum tools

These need no restructuring of the text path. Each gets a small library module
holding the data and its writer (`wordcount`, `dateinfo`, `digestinfo`;
`printenv` uses `json` directly) and a hook where the command already has the
finished values. Choices that follow decision 0007:

- `wc`, the checksum tools and `date` report per input, so one object per line.
  Only the selected counts of `wc` are present (an unselected count is absent,
  not null, because null means unknown).
- `factor` was left out: its numbers can exceed 128 bits and JSON numbers are
  not exact past 2^53, so every value would have to be a string, and the text
  form is already trivial to parse. `users` (covered by `who --json`) and
  `locate` (`@(locate x)` already yields the list) were left out too.
- `date --json` is refused with any format option, since the fields are fixed.
- Found by the unit test, not by GNU comparison: Zig prints a signed integer
  with a fill width as `+2009`, so the year is clamped to unsigned before
  formatting (`dateinfo.zig`).
- `wc` keeps its documented deviation from GNU (code points for `-m`, ASCII
  whitespace for words); the JSON reports this wc's counts, and the test
  compares with GNU only where the deviation does not apply.

Verified: the GNU text baselines of all these commands unchanged (wc 82, printenv
14, the digest tools 116 each, cksum 556, date 3755), plus the four `--json`
test scripts.

## Sixth: find

`find` is an expression evaluator, so the natural form is an action, not a
global flag: `-json` is a primary like `-print` that prints one object per
file, streamed, with the same fields as `ls --json` (`printJson` in
`find.zig`, over `fileinfo`). It is the streaming form decision 0007 left open
for `find`: one object per line, not an array. The traversal, the tests and
the existing actions are untouched. Verified: `test/test_find.sh` 1987/1987
before and after; `test/test_find_json.sh`.

## Seventh: tree (no new flag)

`tree` is not a GNU command and already has structured output: `-J` (JSON)
and `-X` (XML), compatible with tree 2.3.1, which is installed here and is the
reference. A `--json` flag would only duplicate `-J`, so none was added;
scripts should use `tree -J`. Its shape (nested `contents`, a final `report`
object) is the reference's, not decision 0007's: compatibility with the
reference wins for a command that is a clone of an existing program.

Comparing `-J`/`-X` with the real tree on more option combinations found four
gaps in util-core's tree, all fixed and now covered by the differential test:
`-f` must put the full path in `name`; `-h` and `--si` write the JSON size as
a string; the time is the text listing's format and honours `--timefmt` (ours
had printed an ISO timestamp in JSON and ignored `--timefmt`); and `--du` adds
the total to the report (and exits 0 with an unreadable directory, as the
text listing does). Differences left alone are listed in
docs/compatibility/tree.md. Verified: `test/test_tree.sh` 741/741 (657 before).

## Consequences

- Every later command adds one library module and one test script in the same
  pattern; the key names for file metadata (`mode_octal`, `atime_nsec`,
  `link_target`, ...) are fixed by `fileinfo` and reused by ls, find and du.
- The listings (ls, du, df) also take `--json=lines`, the streaming form that
  convention 2 of decision 0007 left open.
- Since 2026-12-07 every record of a file has `path`, the name that opens it
  from where the command ran (null for standard input), whatever else the
  command calls it. A record with `"total":true` names no file, even where it
  has a `path` (du's "total").
- A name that is not valid UTF-8 appears with U+FFFD, followed by
  `name_bytes`/`path_bytes` (convention 5 of decision 0007). `link_target`,
  `file` and `dir` have no such twin: act on `path`.

## Reading JSON: `--json-in` (2026-12-07)

Maintainer: no program guesses that its input is JSON; the flag is needed.
These rules were also given to util-terminal.

- For commands that take file names: rm, cp, mv, stat, du, wc, touch, shred
  and the checksum tools (`src/jsonin.zig`, test/test_json_in.sh). Records come from standard input, as one
  array or one object per line.
- The file is `path_bytes` if the record has it, else `path`; other keys are
  ignored. Records with `"total":true` are skipped. Any other record without a
  path, and input that is not JSON, is an error.
- A command that changes or deletes files refuses a `path` holding U+FFFD with
  no `path_bytes`.
- No records: nothing is done. Never the current directory, never stdin as data.
- Together with file operands it is a usage error; a destination is given by
  an option (`-t DIR`).

## Scope widened (2026-12-09)

Maintainer (the shell spec): every program that can write records or a
structured value has `--json`, and every program that takes file names has
`--json-in`. This replaces rule 1 of util-unix decision 0007, which kept
filters, single-value commands and a few others out (`factor`, `users`,
`locate`, ...). Still without `--json`: the byte-stream filters (`cat`,
`sort`, `sed`, `cut`, ...), whose output is the input's bytes, the actions
(`cp`, `rm`, ...) and the commands whose whole output is one string or one
number (`whoami`, `nproc`, `hostname`, `pwd`, ...), where `$(cmd)` is already
the value.

`--json-in` for the commands that take file names and had none: one wrapper,
`jsonin.wrap`, applied by `commands.get` (so the standalone programs and the
multicall binary alike). It looks for the option before the command's own
argument parsing, reads the records, and runs the command with the names
after `--`. `jsonin.specFor` says, per command, how many operands are not file
names (the pattern of `grep`, the script of `sed`), which options take a
value, whether the command changes files (U+FFFD names are then refused), the
most names it accepts (`uniq`, `unlink`, `base64`, ...: one) and whether the
names are sources that need `-t DIR` (`ln`, `install`). The wrapper counts
operands by a light reading of the arguments; a value taken for an operand can
only make it refuse a call, never act on another file. `--help` ends with one
line "Not in GNU: --json-in ... (not in GNU)", which the differential help
tests drop. Commands with their own `--json-in` code (`rm`, `cp`, `mv`,
`stat`, `du`, `wc`, `touch`, `shred`, the checksum tools) keep it.
Left without it because their operands are not all file names: `find`,
`xargs`, `split`, `csplit`, `link`, `mknod`, `tee`, `tr`, `locate`.

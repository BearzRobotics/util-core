# Library license (2026-12-07; applied 2026-12-09)

## Decision

The library code of util-core and util-unix is to be offered under
`LGPL-2.1-or-later WITH Simple-Library-Usage-exception` (as regex-zig and the
other libraries have it); the programs stay under the GPL. Third parties can then build on the libraries without their own code
becoming GPL. (Zig compiles a library into the program, so the LGPL without an
exception would ask them to make their program relinkable.)

The programs are GPL-3.0-or-later (decided 2026-12-08): some command files
were written from GNU source, which is GPL-3.0-or-later. The audit and the
rewrites below are the record of how the library got there.

## Audit

A text search of the comments of every file the library imports. It finds what
the files say about themselves; a file that says nothing is not thereby proven
independent. GNU's sources are GPL-3.0-or-later.

**Say they are ports of, or keep the control flow of, GNU source.** These
cannot be put under the LGPL, and the GPL-2.0-or-later label on them is
doubtful too:

| File | Taken from |
|---|---|
| src/copy.zig (cp, mv, install) | coreutils src/copy.c |
| src/lib/pr.zig | pr.c, "line-by-line" |
| src/lib/csplit.zig | csplit.c |
| src/datetime.zig | gnulib parse-datetime.y |
| src/human.zig | gnulib human.c |
| src/quotearg.zig | gnulib quotearg.c |
| src/argmatch.zig | gnulib argmatch |

**Cite GNU source as consulted** (each needs reading to judge): backup,
backup_args, fileinfo, filevercmp, paths, posixre, replacelink, strftime, sys;
lib/ baseenc, cp, dd, df, dircolors, du, find, fmt, grep, install, locate, ls,
mkdir, mv, numfmt, ptx, sed, shred, shuf, sort, stat, sync, updatedb, wc;
commands/ dd, df, du, ls, shuf. util-unix: lib/chmod, lib/ownership,
lib/userspec (the last two say they are independent).

**Say nothing of GNU source:** about 245 of 291 util-core files, 57 of 60 in
util-unix (all of `sh`).

**Other points**

- src/help/*.txt reproduce GNU's help texts.
- `util_core.commands` exports every command, so the programs' code is part of
  the library. Under two licenses it has to leave the library's root; that
  changes the API (no consumer in the other projects uses it).
- regex-zig, which the library links, is LGPL-2.0-or-later without an
  exception, and needs the same one.

## Decided (2026-12-07): rewrite the ported files

Behaviour must stay what it is now, including the deliberate differences from
GNU (`--json`, `--json-in`, clearer diagnostics). Sources for a rewrite: POSIX,
GNU's manuals and documentation, running the GNU programs and the previous
build, and our own tests. Not GNU source, and not the files being replaced.

Whoever writes a replacement gets the sources without history, with the old file
cut down to its public declarations and tests. This cannot rule out what a
model remembers of GNU's code.

Rewritten so far: `src/argmatch.zig`, `src/human.zig`, `src/quotearg.zig`,
`src/lib/csplit.zig`, `src/lib/pr.zig`, `src/datetime.zig`, `src/copy.zig`: all
the files that called themselves ports. Their public declarations are
unchanged, and some names in them still follow GNU's design: the option bits and
error names of `human`, many fields of `pr.Options` (`storing_columns`,
`print_across_flag`, ...) and some of csplit's. Renaming those changes the
library API.

## The files that consulted GNU source (rewritten 2026-12-08)

Also rewritten, the same way: `backup`, `backup_args`, `fileinfo`,
`filevercmp`, `paths`; `lib/` cp, dd, df, dircolors, du, find, grep, install,
locate, ls, mv, numfmt, sed, shred, shuf, stat, updatedb and wc; and in
util-unix `lib/` chmod, ownership and userspec. `sort` now uses the shared
version comparison. `lib/fmt` and `lib/ptx` have rewrites that are not merged:
their author reports relying on memory of GNU's code for much of the layout
logic, so whether to take them as LGPL is undecided.

These are not clean-room in a strict sense. No author was seen reading GNU
source, but several report that parts may come from memory of it. Where to look
hardest, if that matters:

| File | Reported |
|---|---|
| lib/updatedb | the shape of GNU's updatedb script, in the pruning |
| lib/shred | the design of the pass table and pass order |
| lib/shuf | the design of the random draw that keeps unused bits |
| lib/dd | general organisation; a read error after a short read |
| lib/ls | column fitting, when to stat, order of the colour codes |
| filevercmp | character weights and the suffix scan |
| lib/du, lib/grep, util-unix lib/chmod | single decisions or conditions |

Other points:

- 37 file system magic numbers in `fileinfo`, found in no header or man page,
  were carried over from the old table.
- The dircolors database holds the data of GNU's `dircolors.hin` with our own
  comments (see docs/compatibility/dircolors.md).
- Cutting the old files down lost some public declarations; they were put back
  by comparing interfaces. `ls.Options` lost two fields that `normalize` set
  for itself, and `backup.findBackupName`, which the library does not export,
  is gone.
- The command files (`commands/` dd, df, du, ls, shuf) and util-unix
  `ownership_cli.zig` still cite GNU source. They are programs and stay GPL.

The audit missed the coreutils 9.12 additions, written from its source. Two were
in library files, `cut`'s whitespace splitting and base58 in `baseenc`; both
were rewritten the same day. The rest of them is in command files.

## Applied (2026-12-09)

`commands`, `fmt`, `ptx`, `diffcore`, `diff`, `diff3` and `sdiff` left the
library's root. The user chose to keep `fmt` and `ptx` under the GPL.

The compatibility documents, which the audit had not searched, say that the
diffutils sources were read for `diff`, `diff3` and `sdiff`, and that `fold`'s
line breaking follows GNU's source.

**Decided:** the diff family stays under the GPL (it is not exported by the
library). `lib/gitchanges`, which `lib/cat` uses, has its own line matching
(`src/linematch.zig`), so no LGPL file imports a GPL one. Where a changed block
could be placed in more than one way, the marks may sit differently from before
(46 of 600 random edits). `fold` was rewritten without GNU source; its author
notes the retry loop may echo what they know of GNU's design.

`strftime`, `replacelink` and `lib/mkdir`, whose comments named GNU source, were
rewritten too. Their author read none of it and reports that familiarity may
show in the `O` modifier of `strftime`, the temporary name of a replaced link
and `mkdir`'s handling of special mode bits. Two passages of a few lines (the
open in `lib/sync`, the no-replace rename in `sys`) were left as they are.


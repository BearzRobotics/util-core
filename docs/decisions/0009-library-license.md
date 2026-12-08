# Library license (2026-12-07; chosen, not yet applied)

## Decision

The library code of util-core and util-unix is to be offered under
`LGPL-2.1-or-later WITH Simple-Library-Usage-exception` (as regex-zig and the
other libraries have it); the programs stay under the GPL. Third parties can then build on the libraries without their own code
becoming GPL. (Zig compiles a library into the program, so the LGPL without an
exception would ask them to make their program relinkable.)

No header has been changed yet: what follows has to be settled first.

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

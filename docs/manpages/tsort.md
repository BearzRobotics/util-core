# NAME

tsort - topological sort of a directed graph given as pairs

# SYNOPSIS

    tsort [-w] [FILE]
    tsort --help | --version

# DESCRIPTION

**tsort** reads pairs of names that mean "the first must come before the second" and writes all the names in an order that respects every pair. This is a *topological sort* (dependency ordering, build order, "order tasks by prerequisites", "order libraries for linking", "sort a DAG"). Typical input is a list of edges such as `shirt tie`, `tie jacket`, `pants belt`.

    input pairs               edges                output (one valid order)
    shirt tie                 shirt -> tie -> jacket   pants
    tie jacket                shirt -> belt -> jacket  shirt
    belt jacket               pants -> belt            socks
    socks shoes               pants -> shoes           belt
    pants shoes               socks -> shoes           tie
    pants belt                                         shoes
    shirt belt                                         jacket

If the pairs contain a *cycle* (a before b, b before c, c before a) no valid order exists. tsort then reports the loop on standard error, breaks it by dropping one edge, and still prints every name (see CAVEATS).

Reading input: all whitespace-separated tokens are collected; consecutive tokens are paired up (token 1 before token 2, token 3 before token 4, ...), regardless of line breaks. A pair of identical tokens (`a a`) does not create an edge; it only registers the name, which makes it a way to list an item that has no dependencies.

# CONVENTIONS

FILE is a path; `-` or no FILE reads standard input. Tokens are separated by space, TAB, newline, vertical tab, form feed or carriage return. Names are compared as raw bytes.

# OPTIONS

-w
: Make the exit status the number of cycles found, at most 125, instead of 1. This option is in POSIX.1-2024 but not in GNU 9.7, so there is no GNU output to compare with. Without **-w** any cycle gives exit status 1. The loop reports on standard error are the same either way.

--help, --version
: Print help or version, exit 0, to standard output.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU.

# OPERANDS

FILE
: One input file. A second operand is `tsort: extra operand 'b'` (exit 1). A directory: `tsort: DIR: read error: Is a directory`.

# INPUT

The whole input is read first. An odd number of tokens is an error: `tsort: FILE: input contains an odd number of tokens`, exit 1 and no output. Empty input is valid and prints nothing. Pairs may span lines or share a line; there is no comment syntax and quoting is not interpreted, so names cannot contain whitespace.

# OUTPUT

Standard output
: One name per line, every distinct token once. Names with no predecessors come first, in bytewise order; a name is released when all its predecessors have been written. Among independent names the order follows GNU tsort's algorithm and so is reproducible for the same input, but is only one of several valid orders.

Standard error
: Cycle reports: `tsort: FILE: input contains a loop:` followed by one `tsort: NAME` line per member of the loop. `FILE` is `-` for standard input.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success, no cycle. |
| 1 | Cycle found (without -w), odd token count, unreadable input, or usage error. |
| 1-125 | With -w: number of cycles found (capped at 125). |

# ENVIRONMENT

None.

# EXAMPLES

Order a build:

    $ printf 'shirt tie\ntie jacket\nbelt jacket\nsocks shoes\npants shoes\npants belt\nshirt belt\n' | tsort | tr '\n' ' '
    pants shirt socks belt tie shoes jacket

Register an isolated name (`x x`) alongside dependencies:

    printf 'a b\nx x\n' | tsort

Detect a cycle in a script:

    if ! tsort deps.txt >order.txt 2>cycle.log; then
        echo "dependency cycle:" >&2; cat cycle.log >&2
    fi

Count independent cycles:

    $ printf 'a b\nb c\nc a\nc d\nd c\n' | tsort -w; echo $?
    (two loop reports, then names)
    2

Build the pairs from a table of "package: dependencies" lines (sh):

    awk -F': ' '{ n = split($2, d, " "); for (i = 1; i <= n; i++) print d[i], $1 }' deps.txt | tsort

(print each dependency before the package that needs it).

# DIAGNOSTICS

tsort: -: input contains a loop:
: Followed by `tsort: NAME` lines, one per member of the cycle. The first listed cycle is the one found; use these names to find the circular dependency in your data. Exit 1 (or the number of cycles with **-w**). All names are still printed.

tsort: FILE: input contains an odd number of tokens
: One name has no partner. Look for a missing name, or a name with embedded space that was split into two tokens. Exit 1, no output.

tsort: nosuch: No such file or directory
: Input cannot be opened (or `Permission denied`). Exit 1.

tsort: FILE: read error: Is a directory
: A directory was given.

tsort: extra operand 'b'
: More than one FILE. Followed by `Try 'tsort --help' for more information.`

# CAVEATS

* After a cycle is reported its closing edge is dropped and sorting continues, so the output on cyclic input is *not* a valid topological order; treat the exit status as an error.
* Which cycle is printed, and which node it starts at, follows GNU's internal walk and may differ from GNU on some cyclic graphs; acyclic output is expected to match.
* The input is held in memory.

# TROUBLESHOOTING

"odd number of tokens"
: Check that each line has exactly two names; blank-containing names must be renamed. `awk 'NF != 2' file` lists bad lines.

Output order is not what I expected
: Any order that respects the pairs is valid. To enforce a different tie-break add extra pairs.

Items missing from output
: A name appears only if it occurs as a token. Add `name name` for isolated nodes.

# SEE ALSO

sort(1), make(1), ld(1), comm(1), docs/compatibility/tsort.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/tsort --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-06: the GNU manual node "tsort invocation" (`info '(coreutils) tsort invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tsort-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), tsort, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/tsort.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_tsort.sh`).

See docs/compatibility/tsort.md for details.

# LIMITATIONS

- Which cycle GNU reports, and where it starts, follows GNU's internal tree walk. This implementation models it and matches on most small graphs and always on acyclic input, but identical diagnostics for every cyclic graph are not guaranteed.
- An odd number of tokens is rejected as in GNU.


# VERSION

This manual describes util-core 0.7.0.

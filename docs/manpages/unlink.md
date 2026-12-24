# NAME

unlink - remove a file by calling unlink(2)

# SYNOPSIS

    unlink FILE
    unlink --json-in < record
    unlink --help | --version

# DESCRIPTION

**unlink** removes exactly one directory entry by calling unlink(2) directly. It is the minimal sibling of rm(1): no options, no prompts, no recursion, no directories, no **-f**. If FILE is a symbolic link the link is removed, not its target. If the file had other hard links its data survive under them; when the last name goes, and no process still has the file open, the data are freed. **There is no undo.**

It refuses directories: `unlink: cannot unlink 'd': Is a directory` (use rmdir(1) or `rm -r`). It does not accept `-f` or any other option; the only options are **--help**, **--version** and **--json-in**.

# CONVENTIONS

Exactly one FILE. **--** ends option processing, so `unlink -- -f` removes a file named `-f`.

# OPTIONS

--help
: Print usage on standard output and exit 0.

--version
: Print the version on standard output and exit 0.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The name was removed (or **--json-in** read no records). |
| 1 | Missing or extra operand, bad option, or unlink(2) failed. |

# ENVIRONMENT

None. Locale variables are ignored.

# STANDARD STREAMS

Nothing is printed on success. Diagnostics go to standard error prefixed `unlink: `. Standard input is read only with **--json-in**.

# EXAMPLES

Remove a file, and check that it is gone:

    $ unlink old.log
    $ ls old.log
    ls: cannot access 'old.log': No such file or directory

Remove a symbolic link without touching its target:

    unlink sl

Remove a file whose name begins with a dash:

    unlink -- -f
    unlink ./-f

Remove the one file named by a JSON record (at most one record is accepted):

    ls --json a | unlink --json-in

# TROUBLESHOOTING

`unlink: missing operand` / `unlink: extra operand 'b'`
: Exactly one operand is required. For several files use `rm`. Each message is followed by `Try 'unlink --help' for more information.`

`unlink: cannot unlink 'nope': No such file or directory`
: No such name. Check the path with `ls -ld`.

`unlink: cannot unlink 'd': Is a directory`
: Use `rmdir d` (empty) or `rm -r d`.

`unlink: cannot unlink 'x': Permission denied`
: Removing a name needs write and search permission on the containing directory, not on the file itself. See `ls -ld .` and `chmod u+w DIR`. In a sticky directory such as /tmp you must own the file or the directory (that case is reported as `Operation not permitted`).

`unlink: invalid option -- 'f'`
: There is no **-f**; use `rm -f`, or `--` for a file that is called `-f`.

`unlink: --json-in: ...`
: Input records are checked before anything is removed; messages: `--json-in: record 1: invalid JSON`, `record N: not an object`, `record 1: no path`, `record N: empty path`; and `--json-in: 2 records, but unlink takes at most 1 file name(s)` when there is more than one record.

# CAVEATS

Deleting is immediate and permanent. Hard links protect data: `unlink` of one name leaves the others. Open files stay readable by processes holding them until they close.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/unlink --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "unlink invocation" (`info '(coreutils) unlink invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/unlink-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), unlink, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/unlink.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_unlink.sh`).

See docs/compatibility/unlink.md for details.

# LIMITATIONS

- None known.


# SEE ALSO

rm(1), rmdir(1), link(1), ln(1), unlink(2), docs/compatibility/unlink.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.

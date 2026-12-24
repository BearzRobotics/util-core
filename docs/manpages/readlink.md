# NAME

readlink - print the value of a symbolic link or a canonical file name

# SYNOPSIS

    readlink [-fenmqsvz] FILE...
    readlink --help | --version

# DESCRIPTION

Print the value of a symbolic link or a canonical file name.

readlink has two jobs, selected by the options **-f**, **-e**, **-m**:

1. Without them it reads a symbolic link and prints the text stored in the link (where the link points), exactly as stored, relative or absolute, with no checking that the target exists. A file that is not a symbolic link is an error (silent unless **-v**).
2. With **-f**, **-e** or **-m** it canonicalizes a path: it makes it absolute, follows every symbolic link in every component, removes `.` and `..` and repeated slashes, and prints the result. This works on any path, not only on links, and is how scripts find the real location of a file or of themselves (`readlink -f "$0"`). `realpath(1)` does the same with friendlier defaults.

```text
 readlink f              -> reads link text:           real/file
 readlink -f f           -> absolute, fully resolved:  /home/me/rl/real/file
 readlink -f up          -> where  up -> ../r/dir  ends up (fails if a
                            parent is missing)

 which components must exist?        -f        -e        -m
   all but the last one              yes       yes       no
   the last one                      no        yes       no
```

By default failures print nothing and only set the exit status to 1 (so that scripts can test quietly); **-v** shows the reason.

# OPTIONS

-f, -e, -m
: Canonicalise: last component may be missing / all must exist / nothing needs to exist.

-n
: No trailing delimiter, neither newline nor the NUL of **-z** (ignored with several operands, with a warning).

-q, -s, -v
: Quiet (default) / verbose errors.

-z
: NUL-terminated output.

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per operand that resolved: `{"path": operand, "target": link text}`, or with `-f`, `-e` or `-m` `{"path": operand, "resolved": canonical name}`. An operand that fails prints no object, only the usual diagnostic (with `-v`) and exit status 1. `path_bytes`, `target_bytes` and `resolved_bytes` carry a name that is not valid UTF-8, in hex. `-n` has no effect; `-z` cannot be combined with `--json`. Not in GNU readlink.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION DETAILS

(no option)
: Print the link text of each operand. `readlink f` prints `real/file` when `f` is a link to `real/file`. The text is not resolved: it can be relative to the link's own directory. If the operand is not a link (a regular file, a directory) nothing is printed and the status is 1; with **-v**: `readlink: real/file: Invalid argument`. A missing operand with **-v**: `readlink: nonexist: No such file or directory`.

-f, --canonicalize
: Resolve all links. Every component except the last must exist and be a directory (or a link to one). The last component may be missing; its name is then added to the resolved directory. A dangling link as last component is resolved to its target text (`readlink -f dangling` prints `.../nowhere`). If an earlier component is missing the command prints nothing and fails.

-e, --canonicalize-existing
: Like **-f** but every component, including the last, must exist. A dangling link fails (`readlink -ev dangling`: `readlink: dangling: No such file or directory`).

-m, --canonicalize-missing
: Nothing needs to exist, and components need not be directories. Missing parts are kept as written, with `.`/`..` simplified; links that do exist are resolved. Links that loop are not an error with **-m**, they are printed unresolved (`readlink -m loop1` prints `.../loop1`).

The last of **-f -e -m** wins.

-n, --no-newline
: Do not write the end-of-line character after the (single) result. With several operands it is ignored and `readlink: ignoring --no-newline with multiple arguments` is printed. Useful to write a path into a file or a variable-like context without a newline.

-q, --quiet, -s, --silent
: Do not print error messages (the default).

-v, --verbose
: Print error messages. Status is not changed.

-z, --zero
: End each result with NUL instead of newline. Cannot be combined with **--json**.

--json
: One JSON object per operand that succeeded; see OUTPUT.

--json-in
: Read the operands from JSON records on standard input.

--
: End of options; use for operands that begin with `-`.

# OPERANDS

FILE
: One or more file names; at least one is required (`readlink: missing operand`, then `Try 'readlink --help' for more information.`, status 1). Each is handled independently; one failing does not stop the next, and the status is 1 if any failed. `-` is a file named `-`. A trailing slash (`f/`) requires the name to be a directory, so `readlink -f f/` fails when `f` is a link to a regular file.

# OUTPUT

Standard output
: One result per successful operand, newline- or NUL-terminated, in operand order. Failed operands print nothing there.

Standard error
: Diagnostics only with **-v** (and the `ignoring --no-newline` and usage messages, which are always printed).

JSON
: `{"path":"f","target":"real/file"}` without canonicalization, `{"path":"f","resolved":"/abs/real/file"}` with **-f/-e/-m**. Bytes that are not UTF-8 are given as `path_bytes`, `target_bytes`, `resolved_bytes` in hex. A failed operand prints no object.

# EXAMPLES

All run in a scratch directory with `f -> real/file`, `r -> real`, `dangling -> nowhere`, and a loop `loop1 <-> loop2`.

Where does a link point?

    readlink f
    real/file

Absolute real path of a file reached through links and `..`:

    readlink -f real/../r/file
    /home/me/rl/real/file

Directory of the running script, resolving links:

    dir=$(dirname "$(readlink -f "$0")")

Test whether something is a symbolic link (quietly):

    if readlink real/file >/dev/null; then echo link; else echo "not a link"; fi

A link to a missing target:

    readlink -f dangling            # prints the would-be path
    readlink -e dangling; echo $?   # prints nothing, status 1
    1

Show the reason:

    readlink -ev dangling
    readlink: dangling: No such file or directory
    readlink -fv loop1
    readlink: loop1: Too many levels of symbolic links

NUL separators for names with newlines:

    readlink -z f | xargs -0 ls -l

JSON:

    readlink --json f
    {"path":"f","target":"real/file"}
    readlink --json -f f
    {"path":"f","resolved":"/home/me/rl/real/file"}

Resolve every link in a tree:

    find . -type l -print0 | xargs -0 -n1 readlink -f

# DIAGNOSTICS (shown only with -v unless noted)

readlink: NAME: Invalid argument
: NAME exists but is not a symbolic link.

readlink: NAME: No such file or directory
: NAME, or with **-e**/**-f** a parent directory or the target, does not exist.

readlink: NAME: Too many levels of symbolic links
: A loop (a link that leads back to itself) or more than 40 links in the chain; only for **-f** and **-e**.

readlink: NAME: Not a directory
: A component used as a directory is a file.

readlink: missing operand
: Always shown.

readlink: ignoring --no-newline with multiple arguments
: Always shown; the newlines are written.

readlink: --json cannot be combined with -z
: Conflicting options.

# TROUBLESHOOTING

Nothing is printed and the status is 1
: By default errors are silent. Re-run with **-v**.

`readlink f` prints a relative path
: That is the stored link text. Use **-f** for an absolute, resolved name.

`readlink file` prints nothing for a normal file
: A non-link has no link text. For its absolute path use `readlink -f`, or `realpath`.

`-f` fails on a path with a missing directory in the middle
: **-f** requires all but the last component to exist. Use **-m** if nothing needs to exist.

# CAVEATS

Canonicalization is not atomic: the file system can change between resolving and using the name (time-of-check to time-of-use). Do not use the result of `readlink -f` for security decisions in shared directories.

# OPTION REFERENCE

Every option as `readlink --help` lists it, with its long names. Descriptions follow the built-in help.

-f, --canonicalize
: canonicalize by following every symlink in every component of the given name recursively; all but the last component must exist

-e, --canonicalize-existing
: canonicalize by following every symlink in every component of the given name recursively, all components must exist

-m, --canonicalize-missing
: canonicalize by following every symlink in every component of the given name recursively, without requirements on components existence

-n, --no-newline
: do not output the trailing delimiter

-q, --quiet, -s, --silent
: suppress most error messages (on by default)

-v, --verbose
: report error messages

-z, --zero
: end each output line with NUL, not newline

--json
: print one JSON object per name (not in GNU)

--help
: display this help and exit

--version
: output version information and exit

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error occurred (or, for check-style modes, a check failed). |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/readlink --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "readlink invocation" (`info '(coreutils) readlink invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/readlink-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), readlink, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/readlink.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_readlink.sh`).

See docs/compatibility/readlink.md for details.

# LIMITATIONS

- None known.

# SEE ALSO

realpath(1), ls(1), ln(1), stat(1), find(1), dirname(1), basename(1), symlink(7), docs/compatibility/readlink.md

# VERSION

This manual describes util-core 0.6.3.


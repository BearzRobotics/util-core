# NAME

realpath - print the resolved absolute file name

# SYNOPSIS

    realpath [OPTION]... FILE...
    realpath --help | --version

# DESCRIPTION

Print the resolved absolute file name.

realpath turns any path into its canonical absolute form: relative parts are made absolute, `.` and `..` are simplified, repeated slashes are removed and (by default) every symbolic link is followed. Use it to find where a file really is, to compare two names for the same file, to normalize paths before storing them, and, with **--relative-to**, to compute relative paths between two places (for example for `ln -s`). It does the work of `readlink -f` with more modes, and it prints a result for a missing last component by default.

```text
 operand -> make absolute (prepend $PWD) -> split into components
        for each component:
             "."         -> skip
             ".."        -> -P (default): parent of the resolved dir so far
                            -L: remove the previous textual component first
             symlink     -> -P: replace by its target and continue (limit 40)
                            -s: keep the link name unexpanded
             other       -> append; must exist? (-E: all but last,
                            -e: all, -m: none)
        -> result [-> relative to --relative-to / --relative-base] -> stdout
```

Existence rules, as for readlink: **-E** (default) wants every component except the last to exist; **-e** wants all; **-m** wants none. Failures print `realpath: NAME: REASON` on standard error and set exit status 1, unless **-q**.

# OPTIONS

-E, --canonicalize
: All but the last component must exist, the default.

-e, -m
: All components must exist / none need to.

-s, --strip, --no-symlinks
: Do not expand symbolic links (existence and loops are still diagnosed as GNU does). Of -s, -L and -P the last one given counts.

-L, -P
: Resolve `..` before symbolic links / as encountered (default).

-q
: Quiet.

-z
: NUL-terminated.

--relative-to=DIR, --relative-base=DIR
: Relative output; a relative-to directory outside the relative-base disables it.

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per operand that resolved: `path` (the operand) and `resolved` (the absolute name). With `--relative-to` or `--relative-base` a `relative` member holds what the text form would print (the resolved name itself when it is not below the base). An operand that fails prints no object, only the usual diagnostic and exit status 1. `path_bytes`, `resolved_bytes` and `relative_bytes` carry a name that is not valid UTF-8, in hex. `-z` cannot be combined with `--json`. Not in GNU realpath.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION DETAILS

-E, --canonicalize
: Default. The last component may be missing: `realpath nonexist` prints `$PWD/nonexist`. All earlier components must exist and be directories.

-e, --canonicalize-existing
: Every component must exist. `realpath -e nonexist` fails: `realpath: nonexist: No such file or directory`.

-m, --canonicalize-missing
: No component needs to exist; `realpath -m nonexist/a/../b` prints `$PWD/nonexist/b`. Links that exist are still resolved.

-P, --physical
: Resolve each symbolic link as it is met, so `link/..` is the parent of the link's target. Default.

-L, --logical
: Resolve `..` textually, before expanding links: the `..` removes the name just before it. With `d2 -> real/dir`, `realpath -L d2/..` prints the directory that holds `d2` (here `$PWD`), while `realpath -P d2/..` prints `$PWD/real`, the parent of the link's target.

-s, --strip, --no-symlinks
: Do not expand symbolic links; only simplify `.`, `..` and slashes lexically. Existence checks and loop checks are still made as for the other modes, so `realpath -s loop1` still fails with `Too many levels of symbolic links`. Of **-s**, **-L**, **-P** the last one given counts.

-q, --quiet
: Do not print error messages. The status is unchanged.

-z, --zero
: Output ends with NUL. Cannot be combined with **--json**.

--relative-to=DIR
: Print each result relative to DIR (itself canonicalized by the same rules as the operands, so it must be valid for the mode, and with **-e** a directory; **-q** does not silence its failure): `realpath --relative-to=real r/file` is `file`; from a sibling it is `../real/file`. When the result equals DIR the output is `.`.

--relative-base=DIR
: Print relative paths only for results that are below DIR; every other result is printed as an absolute path. With both options, the relative-to directory must itself be below the base, otherwise relative output is turned off: `realpath --relative-to=real --relative-base=. /etc` prints `/etc`.

--json
: JSON object per resolved operand; see OUTPUT. Not in GNU.

--json-in
: Operands from JSON records on standard input. Not in GNU.

# OPERANDS

FILE
: One or more names; `realpath: missing operand` otherwise. The empty name is an error (`realpath: '': No such file or directory`). A name starting with `-` needs `--`. `-` is the file named `-`. A trailing slash demands a directory. Operands are processed in order; a failure sets status 1 and processing continues.

# OUTPUT

Standard output
: One absolute path per successful operand, with newline (or NUL with **-z**). With **--relative-to** and **--relative-base**, relative paths.

Standard error
: Diagnostics `realpath: NAME: REASON`, suppressed by **-q**.

JSON
: `{"path":"f","resolved":"/abs/real/file"}` and, when **--relative-to**/**--relative-base** is used, `"relative":"file"` holds what the text form would print (the resolved name when it is not below the base). `path_bytes`, `resolved_bytes`, `relative_bytes` for non-UTF-8 names. A failed operand prints no object.

# EXAMPLES

All run in a scratch directory with `f -> real/file`, `r -> real`, and a loop `loop1 <-> loop2`.

Real path of a link and of a path with `..`:

    realpath f r/file real/../r
    /home/me/rl/real/file
    /home/me/rl/real/file
    /home/me/rl/real

A name that does not exist (allowed for the last component):

    realpath nonexist
    /home/me/rl/nonexist
    realpath -e nonexist; echo $?
    realpath: nonexist: No such file or directory
    1

Normalize a path without touching the file system's links:

    realpath -s ./r/../real/./file
    /home/me/rl/real/file

Create a relative symbolic link:

    ln -s "$(realpath --relative-to=/srv/app/etc /srv/shared/conf)" /srv/app/etc/conf

Relative path from one directory to another:

    realpath --relative-to=real f
    file

Keep absolute names outside a base:

    realpath --relative-base=. real/file /etc/passwd
    real/file
    /etc/passwd

Many files, safe with odd names:

    find . -type f -print0 | xargs -0 realpath -z | sort -z

Quiet existence test:

    realpath -eq "$file" >/dev/null && echo exists

JSON:

    realpath --json --relative-to=real f
    {"path":"f","resolved":"/home/me/rl/real/file","relative":"file"}

# DIAGNOSTICS

realpath: NAME: No such file or directory
: A component that has to exist does not (mode **-E**/**-e**), or NAME is empty, or **--relative-to=DIR** names a directory that fails the mode's rule.

realpath: NAME: Not a directory
: A path component that must be a directory is a file (`realpath real/file/x`).

realpath: NAME: Too many levels of symbolic links
: A loop of links, or a chain of more than 40. Also reported by **-s** (it still detects loops), but **-m** prints the unresolved name.

realpath: NAME: Permission denied
: A directory on the path cannot be searched.

realpath: missing operand
: Followed by `Try 'realpath --help' for more information.`; status 1.

realpath: --json cannot be combined with -z

# TROUBLESHOOTING

The output is not what `readlink` printed
: `readlink` without options prints the link text; `realpath` always canonicalizes.

Result differs depending on **-L** and **-P**
: Only when `..` follows a symbolic link. **-P** follows the link first (physical), **-L** drops the previous name first (logical, like the shell's `cd -L`).

A symlink created from the result is wrong after moving the tree
: The result is absolute. Use **--relative-to** the link's directory.

A nonexistent path is accepted
: The default allows a missing last component; use **-e**.

# CAVEATS

The result describes the file system at the moment of the call; it may change before it is used. In shared directories do not treat it as a security check.

# OPTION REFERENCE

Every option as `realpath --help` lists it, with its long names. Descriptions follow the built-in help.

-E, --canonicalize
: all but the last component must exist (default)

-e, --canonicalize-existing
: all components of the path must exist

-m, --canonicalize-missing
: no path components need exist or be a directory

-L, --logical
: resolve '..' components before symlinks

-P, --physical
: resolve symlinks as encountered (default)

-q, --quiet
: suppress most error messages

--relative-to=DIR
: print the resolved path relative to DIR

--relative-base=DIR
: print absolute paths unless paths below DIR

-s, --strip, --no-symlinks
: don't expand symlinks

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

Reference: GNU coreutils 9.7 (`/usr/bin/realpath --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "realpath invocation" (`info '(coreutils) realpath invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/realpath-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), realpath, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/realpath.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_realpath.sh`).

See docs/compatibility/realpath.md for details.

# LIMITATIONS

None known.

# SEE ALSO

readlink(1), pwd(1), ln(1), dirname(1), basename(1), pathchk(1), symlink(7), docs/compatibility/realpath.md

# VERSION

This manual describes util-core 0.6.3.


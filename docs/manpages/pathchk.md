# NAME

pathchk - check whether file names are valid or portable

# SYNOPSIS

    pathchk [OPTION]... NAME...
    pathchk --help | --version

# DESCRIPTION

Check whether file names are valid or portable.

pathchk answers the question "can I create a file with this name, here or on any other POSIX system, without it being rejected or truncated?" It looks only at the text of each NAME operand; it never creates, opens or modifies anything. Use it in build and packaging scripts, before you generate a file name from user input, or before you copy an archive to a system with tighter limits (old file systems, ISO 9660, FAT, tape formats).

There are three levels of checking:

- With no option, a name is checked against what this system accepts. The name is looked up with `lstat`-style semantics (a missing file is fine, any other failure is not), then each component is limited to 255 bytes (NAME_MAX); a name of 4096 bytes or more is rejected by the lookup itself with `File name too long`. The limits are the Linux defaults and are not read from the file system.
- With **-p**, the name must be strictly portable per POSIX: only the characters `A-Z a-z 0-9 . _ - /`, no empty name, at most 14 bytes per component (_POSIX_NAME_MAX) and at most 255 bytes overall (_POSIX_PATH_MAX is 256, including the NUL).
- With **-P** (and **--portability**, which is **-p -P**), names that are empty or that have a component starting with `-` are rejected, because such a name can be mistaken for an option by other programs.

Every operand is checked, even after a failure, so one run reports all bad names. Each problem produces one diagnostic line on standard error, naming the offending operand, and the exit status is 1 if any operand failed. A good name produces no output at all.

# OPTIONS

-p
: Check the POSIX portable character set and the minimum limits (14 per component, 255 per name).

-P
: Reject empty names and components that start with `-`.

--portability
: Same as -p -P.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION DETAILS

-p
: Strict POSIX portability check. A byte outside `A-Za-z0-9._-/` is reported, including space, `*`, a tab, and every byte of a multibyte UTF-8 character (the first byte is shown, in octal, as `\303`). Component limit 14, total limit 255. An empty name is rejected. The file system is not consulted.

-P
: Reject an empty name and any component that begins with `-`. Components are split at `/`. Used alone, the file system check of the no-option mode still runs and the usual 255/4095 limits apply. The hyphen check is done first, so a name that is both hyphen-leading and too long is reported as hyphen-leading.

--portability
: Exactly **-p -P**. Long options may be abbreviated (`--port`).

--
: Ends option processing. Required to test a name that starts with `-`, such as `pathchk -p -- -x` (which passes, because without **-P** a leading hyphen is allowed).

Options may be repeated and clustered (`-pP`). There is no precedence between them; they only add checks.

Order of checks for one name: (1) leading hyphen if **-P**; (2) empty name if **-p** or **-P**; (3) characters if **-p**, or the file system lookup if not **-p**; (4) total length; (5) each component length. The first failure ends the checks for that operand, so only one diagnostic is printed per operand.

# OPERANDS

NAME
: One or more names, relative or absolute. They are never read as files, and `-` is just a name (it is portable). At least one is required, unless **--json-in** is used.

# EXAMPLES

Check a name for the local system (silent, status 0):

    $ pathchk reports/2026/summary.txt; echo $?
    0

Check strict portability, with a bad character:

    $ pathchk -p 'my report.txt'
    pathchk: non-portable character ' ' in file name 'my report.txt'

A component that is longer than 14 bytes:

    $ pathchk -p aaaaaaaaaaaaaaaaaaaa
    pathchk: limit 14 exceeded by length 20 of file name component 'aaaaaaaaaaaaaaaaaaaa'

Reject names that look like options, using **--portability**:

    $ pathchk -P a/-b
    pathchk: leading '-' in a component of file name 'a/-b'

Check every name in a list, null-safe, and report all bad ones:

    find . -print0 | xargs -0 pathchk -p -- ; echo $?

Check the output of `find` through JSON, with no quoting trouble:

    find . -json | pathchk -p --json-in

Use in a script:

    if ! pathchk -pP -- "$name"; then
        echo "refusing unportable name" >&2
        exit 1
    fi

# DIAGNOSTICS

pathchk: missing operand
: No NAME was given and **--json-in** was not used. Followed by the "Try 'pathchk --help'" line. Status 1.

pathchk: empty file name
: With **-p** or **-P**, the name was the empty string. Without them an empty name gives `pathchk: '': No such file or directory`.

pathchk: leading '-' in a component of file name NAME
: **-P** found a component starting with `-`. Rename it or prefix with `./`.

pathchk: non-portable character 'C' in file name NAME
: **-p** found a byte outside the portable set. Control characters are shown as escapes (`\t`, `\n`) and other bytes in octal (`\303`). Replace it with `_` or `-`.

pathchk: limit N exceeded by length M of file name component C
: A component is longer than 14 (**-p**) or 255 bytes. Shorten it.

pathchk: limit N exceeded by length M of file name NAME
: With **-p** the whole name is longer than 255 bytes. Without **-p** this text is not normally seen: a name over PATH_MAX makes the file system lookup fail first, which gives `pathchk: NAME: File name too long` (status 1). The limit shown is one less than PATH_MAX because of the terminating NUL.

pathchk: NAME: Permission denied
: Without **-p**, a directory on the path cannot be searched, so the name could not be examined. Fix the permissions, or use **-p** to check the text only.

pathchk: extra operand 'x', file operands cannot be combined with --json-in
: Operands were given with **--json-in**.

# TROUBLESHOOTING

A name is accepted by pathchk but cannot be created
: Without **-p** the limits are fixed Linux defaults. The target file system may be tighter (for example eCryptfs 143 bytes). Test by creating the file, or check with `getconf NAME_MAX DIR`.

Valid UTF-8 names fail with **-p**
: By design: POSIX portability is ASCII only. Run without **-p** to check them for this system.

No output but status 1
: Standard error was discarded; the diagnostics are on stderr, not stdout.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All names acceptable. |
| 1 | Some name is not acceptable, or a usage error. |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/pathchk --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "pathchk invocation" (`info '(coreutils) pathchk invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/pathchk-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), pathchk, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/pathchk.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_pathchk.sh`).

See docs/compatibility/pathchk.md for details.

# LIMITATIONS

- Without -p the limits are the Linux defaults (NAME_MAX 255, PATH_MAX 4096); `pathconf` of the actual file system is not consulted.
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

basename(1), dirname(1), realpath(1), find(1), getconf(1), docs/compatibility/pathchk.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.


# NAME

find - search for files in a directory hierarchy

# SYNOPSIS

    find [-H] [-L] [-P] [-Olevel] [-D debugopts] [path...] [expression]
    find --help | --version

# DESCRIPTION

Search for files in a directory hierarchy.

find walks each starting point (a directory, or any file) and evaluates a boolean expression for every file it meets. Files for which the expression is true are acted on: printed, listed, passed to a command, deleted, or written as JSON. It is the tool for questions such as "which files are bigger than 1 MiB", "which files changed in the last day", "delete every `*.tmp` older than a week", "run a command on every `*.c` file" or "print file names safely for another program". It is a GNU findutils 4.10 compatible implementation; this page documents what this version does, including where it differs.

If no starting point is given the current directory `.` is used. If no expression is given, or the expression has no action other than `-prune` or `-quit`, `-print` is added around the whole expression, so `find` alone lists everything below `.`.

Without a leading `-L` or `-H` symbolic links are not followed (`-P`, the default): a link is reported as a link and its target is never descended into.

## Command line layout

```text
find [-H|-L|-P] [-D opts] [-Olevel] START... EXPRESSION...
      ^^^^^^^^^^                    ^^^^^   ^^^^^^^^^^
      must come first               paths   first argument starting with
                                            '-', '(' , '!' or ',' begins
                                            the expression
```

The first argument that starts with `-` (other than a lone `-`), or that is `(` or `!`, ends the list of starting points. Everything after is expression. A start point that really starts with `-` or is named `(` or `!` must be written `./-name`. The leading options **-H -L -P -D -O** must come before the starting points; used later they are errors (`unknown predicate '-H'`). `--` after the leading options ends them.

## How the expression is evaluated

```text
 for each file found (pre-order, or post-order with -depth):
     expr = A -a B -a C ...      (-a is implied between neighbours)

        +---+   true   +---+   true   +---+   true
   ---->| A |--------->| B |--------->| C |--------> file is "selected"
        +---+          +---+          +---+
          | false        | false        | false
          +--------------+--------------+----> stop, skip rest of the -a chain
```

Operators, from highest to lowest precedence:

```text
  ( EXPR )                 grouping (quote it: \( \) )
  ! EXPR   -not EXPR       negation
  EXPR EXPR   -a   -and    both (implied if no operator is written)
  -o   -or                 either; right side is skipped if the left is true
  ,                        list: evaluate both, value is the right side
```

Expressions are short-circuit: the right side of `-a` is not evaluated when the left is false, and the right side of `-o` is not evaluated when the left is true. This is how `-prune` and side-effecting actions work, and it is the most common source of surprises. Compare:

```text
find . -name 'l*' -o -name 'd*' -print       # -print only after 'd*'
find . \( -name 'l*' -o -name 'd*' \) -print # -print applies to both
```

Because the implicit `-print` is added around the whole expression only if no other action is present, the first command above prints only the `d*` names. Always parenthesize `-o`.

Options such as `-maxdepth` and `-depth` are not tests; they apply to the whole search and always evaluate true. GNU find warns when a normal option appears after a test; this version accepts the same positions.

# OPTIONS

-H, -L, -P
: Symbolic link handling: command-line only, always, never (default).

-O level, -D opts
: Accepted; optimisation levels and debug options have no effect (-D help lists them).

-maxdepth N, -mindepth N, -depth/-d, -mount/-xdev, -noleaf, -ignore_readdir_race, -follow, -daystart, -warn/-nowarn
: Traversal options.

-name, -iname, -path/-wholename, -ipath, -lname, -ilname, -regex, -iregex, -regextype
: Name tests (fnmatch globs; regular expressions default to the Emacs syntax).

-type, -xtype, -size, -perm, -user, -group, -uid, -gid, -nouser, -nogroup, -links, -inum, -samefile, -empty, -fstype, -readable, -writable, -executable
: File property tests.

-atime, -ctime, -mtime, -amin, -cmin, -mmin, -used, -newer, -anewer, -cnewer, -newerXY
: Time tests; X and Y are a, c, m (and t for a date string); B (birth time) is rejected as GNU does here.

-print, -print0, -printf, -fprint, -fprint0, -fprintf, -ls, -fls
: Output actions; -printf supports all GNU directives and flags.

-exec, -execdir, -ok, -okdir (; and +), -delete, -prune, -quit
: Command, removal and control actions. On Windows, -delete needs a starting
directory ("find . -delete"): a shell can drop an empty one before find starts.

( ) ! -not -a -and -o -or ,
: Operators with GNU's precedence and error messages.

--help, --version
: Print help or version and exit.

-json
: An action, like `-print`: write one JSON object for the file, one per line, with the fields of `ls --json` (`path` opens the file; a name that is not valid UTF-8 also has `name_bytes` and `path_bytes`, in hexadecimal). Not in GNU find.

# OPTION DETAILS

## Symbolic link options (before the starting points)

-P
: Never follow symbolic links. A link is a file of type `l`; `-type l`, `-lname`, `-printf %l` and `-xtype` see the link itself. Default.

-H
: Follow a symbolic link only when it is a starting point named on the command line, and only to decide how to treat that starting point. Below it nothing is followed. `find -H lnk -type l` prints nothing when lnk is a link to a file, while `find lnk -type l` prints `lnk`.

-L
: Follow every symbolic link. Links to directories are descended into; a link to a missing target is reported as a broken link (type `l`). Loops are detected and reported as `File system loop detected; X is part of the same file system loop as Y.`, status 1. A link that cannot be followed for another reason than a missing target (a loop of links, a directory that may not be searched) is reported, status 1. The old predicate `-follow` is like `-L` but is positional and may appear after the starting points.

-D opts, -O level
: Accepted for compatibility. `-D help` prints the list of debug flags; unknown flags give `Ignoring unrecognised debug flag NAME`. The flags do nothing. `-O` needs a decimal digit (`-O3`); the level has no effect.

## Normal options (apply to the whole search)

-maxdepth N, -mindepth N
: Descend at most N levels below the starting points (0 means only the starting points themselves), or do not apply tests and actions at levels less than N. Missing N gives `missing argument to `-maxdepth'`; a non-number gives `Expected a positive decimal integer argument to -maxdepth, but got 'x'`.

-depth, -d
: Process a directory after its contents (post-order). Needed to rename or delete a directory tree from the inside; implied by `-delete`. `-prune` has no effect under `-depth`.

-mount, -xdev
: Do not descend into directories on another file system. The directory itself, as a mount point, is still reported.

-noleaf, -ignore_readdir_race, -noignore_readdir_race, -files0-from FILE
: `-noleaf` is accepted and has no effect. `-ignore_readdir_race` silences the error when a file disappears between being listed and examined. `-files0-from FILE` reads the starting points from FILE (`-` is standard input), NUL separated, instead of taking operands; see OPERANDS.

-daystart, -warn, -nowarn, -regextype TYPE
: Positional options, in force for the tests after them. `-daystart` measures `-atime`, `-ctime`, `-mtime` from the start of today instead of 24 hours ago. `-regextype` selects the syntax for the following `-regex`/`-iregex`: `emacs` (default), `posix-basic`, `posix-extended`, and other GNU names; an unknown name is an error.

## Tests

In a numeric test N means exactly N, `+N` more than N, `-N` fewer than N.

-name GLOB, -iname GLOB
: Match the last component (base name) against a shell glob (`*`, `?`, `[...]`); `-iname` ignores case. A leading `.` is matched by `*`, unlike the shell. The glob is a pattern, so quote it to stop the shell expanding it first. In a UTF-8 locale `?` and a bracket expression also take a whole character and `-iname` ignores the case of letters outside ASCII; `-path`, `-lname` and `-regex` read characters the same way.

-path GLOB, -wholename, -ipath, -iwholename
: Match the whole path as printed, including the starting point. `*` matches `/` too. `-path './d'` matches only the start point exactly as written.

-regex RE, -iregex RE
: The whole path (not a substring) must match the regular expression. Syntax per `-regextype`; Emacs by default. Written to a Perl-style engine internally; leftmost-longest alternation is not emulated.

-lname GLOB, -ilname GLOB
: Match the target text of a symbolic link. False for non-links.

-type C, -xtype C
: File type: `f` regular, `d` directory, `l` symlink, `b` block, `c` character, `p` FIFO, `s` socket, `D` door (never true on Linux). Several types may be given comma separated, as in `-type f,d`. `-xtype` tests the type of the target (`-xtype l` finds broken links under `-P`). An unknown letter is `Unknown argument to -type: z`.

-size N[cwbkMG]
: Size, rounded up to whole units: `c` bytes, `w` two-byte words, `b` 512-byte blocks (the default if no suffix), `k` KiB, `M` MiB, `G` GiB. Because of rounding up, `-size -1M` means empty files only, and `-size 1M` means 1 to 1048576 bytes. Use `+2k` for strictly more than two KiB (after rounding).

-empty
: Regular file of size 0, or directory with no entries.

-perm MODE, -perm -MODE, -perm /MODE
: Exact permission bits; all of the bits; any of the bits. MODE is octal (`644`) or symbolic (`u=rw,go=r`, `u+x`). `/MODE` is true if any one bit is set; `-MODE` if all bits listed are set. `-perm -u=r` matches files the owner can read.

-user NAME, -group NAME, -uid N, -gid N, -nouser, -nogroup
: Owner by name or by number (a numeric NAME that is not a known user is taken as an id). `-nouser`/`-nogroup` find files whose owner has no entry in `/etc/passwd`/`/etc/group` (or nscd).

-links N, -inum N, -samefile FILE
: Number of hard links; inode number; same device and inode as FILE (follows links only with `-L`).

-atime N, -ctime N, -mtime N, -amin N, -cmin N, -mmin N, -used N
: Last access, status change or modification time. The `*time` tests count 24-hour periods, rounded down: `-mtime 0` is "less than 24 hours ago", `-mtime +1` is "at least 48 hours ago", `-mtime 1` is "between 24 and 48 hours ago". The `*min` tests count minutes and round up. `-used N` is days between last status change and last access. N may be a fraction (`-mtime -1.5`, `-mmin +0.5`). `-daystart` moves the origin to local midnight.

-newer FILE, -anewer FILE, -cnewer FILE, -newerXY REF
: Modified (access, status change) more recently than FILE's modification time. `-newerXY`: X is the time of the file being tested (`a`, `c`, `m`), Y the time of REF (`a`, `c`, `m`), or `t` meaning REF is a date string: `-newermt '2026-01-01 12:00'`. `B` (birth time) is rejected as GNU does.

-readable, -writable, -executable
: Tested with `access(2)` for the real user, which includes ACLs and read-only mounts.

-fstype TYPE
: File system type from `/proc/self/mountinfo` (`ext4`, `tmpfs`, ...). A file system not listed there is `unknown` (as seen in some containers).

-true, -false
: Constants, useful in generated expressions.

-context
: Not implemented (SELinux).

## Actions

-print, -print0
: Write the path and a newline, or a NUL. Use **-print0** with `xargs -0`, `sort -z`, `cpio -0` and `while IFS= read -rd ''` so names with spaces and newlines are safe. On a terminal unprintable bytes of a name show as `?`; in a pipe or file the bytes are exact.

-printf FORMAT, -fprintf FILE FORMAT, -fprint FILE, -fprint0 FILE
: Format directives as GNU: `%p` path, `%f` base name, `%h` directory, `%P` path without starting point, `%s` size, `%b` blocks, `%m` octal mode, `%M` symbolic mode, `%u %g` names, `%U %G` ids, `%y %Y` type (`%Y` of link target), `%l` link target, `%d` depth, `%i` inode, `%n` links, `%F` file system type, `%T@`, `%TY-%Tm-%Td`, `%A`, `%C` times; escapes `\n \t \0 \\`, `%%`. `-printf` adds no newline by itself. The flags `+` and space apply to `%d` and `%S`. An unknown directive is a warning (`unrecognized format directive`) and is copied literally; `%{`, `%[` and `%(` are reserved and are errors. The `-f` forms write to FILE instead of standard output, creating or truncating it when the search starts.

-ls, -fls FILE
: `ls -dils` style listing (inode, blocks, mode, links, owner, group, size, mtime, name, `-> target`); names are quoted.

-json
: Not in GNU. One JSON object per file, one per line; counts as an action.

-exec CMD ARGS ; / -exec CMD ARGS {} +
: Run CMD, replacing `{}` with the path (`;` form: one run per file; true if CMD exits 0). The `+` form appends as many paths as fit (up to 128 KiB per command line) to the end, running again as needed; its result is always true, but a non-zero exit of any run makes find's own status 1. `{}` must be the last argument before `+`. Quote `;` as `\;`.

-execdir CMD ARGS ; / -execdir CMD ARGS {} +
: Like **-exec** but runs CMD in the directory that holds the file, with `./name` as `{}`. Safer against races. Refused (`The current directory is included in the PATH environment variable, which is insecure in combination with the -execdir action of find.`) if PATH has an empty entry or a relative directory.

-ok CMD ;, -okdir CMD ;
: Prompt `< CMD ... FILE > ?` on standard error and read a line from standard input; run only if the line starts with `y` or `Y`. Standard input is the answer source, so it cannot be a pipe of file names; the command itself is run with its standard input closed, as in GNU. Not allowed with `-files0-from -`.

-delete
: Remove the file or empty directory (`rmdir`). Implies **-depth**. It is true if the removal succeeded; failure prints `cannot delete NAME: REASON` and status 1. See CAVEATS.

-prune
: If the file is a directory, do not descend into it. Always true. Has no effect with **-depth** or **-delete**. Typical use: `-path ./node_modules -prune -o -print`.

-quit
: Stop the whole search at once. The files already found keep their effects.

## Option interactions

- `-delete` turns on `-depth`, and `-prune` does nothing under `-depth`, so the combination is refused: `find: The -delete action automatically turns on -depth, but -prune does nothing when -depth is in effect.  If you want to carry on anyway, just explicitly use the -depth option.` (status 1, nothing is deleted).
- `-maxdepth`/`-mindepth` are evaluated before the expression: a pruned subtree below `-maxdepth` is never visited.
- `-L` and links: with `-L` the link is already followed, so `-type l` matches only broken links (`find -L . -type l` is a way to list them).
- `-print0` and `-printf '%p\0'` are equivalent; `-fprint0` writes to a file.

# OPERANDS

START
: Zero or more starting points, files or directories, relative or absolute. A missing one gives `find: 'NAME': No such file or directory` and status 1, but the other starting points are still searched. Paths are printed as given: `find d` prints `d/small`, `find d/` prints `d/small` also (a trailing slash is not doubled), `find ./d` prints `./d/small`. A starting point that is a symbolic link is not followed (see **-H**/**-L**), so `find lnk/` fails with `Not a directory` when lnk points to a file.

EXPRESSION
: Tests, actions, options and operators. Arguments that are shell metacharacters (`(`, `)`, `;`, `!`, `*`) must be quoted or backslashed.

-files0-from FILE
: Replace the starting points with the NUL-separated names in FILE (`-` for standard input). Empty FILE means nothing to search (not the current directory). An empty name in the list is `FILE:N: invalid zero-length file name` and gives status 1 after the rest are searched. It cannot be combined with operands (`extra operand NAME` / `file operands cannot be combined with -files0-from`). The list is read as the search goes, so **-quit** stops reading it.

# INPUT

find reads no data from standard input, except for the answers to `-ok`/`-okdir` and the list given to `-files0-from -`. It reads directory entries and file metadata only; it never reads file contents. Directories are visited in readdir order (not sorted); pipe through `sort` if you need a stable order. The order is unspecified between runs and between file systems.

# OUTPUT

Standard output
: The result of `-print`, `-print0`, `-printf`, `-ls`, `-json` and the standard output of `-exec` commands. Output is written as files are found (block-buffered when not a terminal); a command that is run by `-exec` inherits find's standard output and writes on its own timing.

Standard error
: Diagnostics, `-ok` prompts and warnings, prefixed `find: `.

The `-json` object has these fields (same as `ls --json`): `dir`, `name`, `path`, `type`, `type_desc`, `size`, `blocks`, `block_size`, `mode`, `mode_octal`, `mode_string`, `nlink`, `inode`, `uid`, `user`, `gid`, `group`, `dev`, `dev_major`, `dev_minor`, `rdev_major`, `rdev_minor`, `atime`, `atime_nsec`, `mtime`, `mtime_nsec`, `ctime`, `ctime_nsec`, `birth`, `birth_nsec`, `link_target`. Times are Unix seconds with a separate nanosecond field; a field that does not apply is `null`. The starting point has `dir: null` when it contains no slash.

# EXAMPLES

All of these were run in a scratch directory.

List everything below the current directory (what `find` alone does):

    find .

Regular files named `*.txt`, with their sizes, one per line:

    find . -name '*.txt' -type f -printf '%p %s\n'

Files larger than two KiB:

    find . -size +2k -type f

Skip a directory, print the rest (the `-o` form is the standard idiom):

    find . -path ./d -prune -o -print

Names containing spaces, handed safely to another program:

    find . -type f -print0 | xargs -0 wc -c
    find . -type f -exec wc -c {} +

Run a command per file, in the file's directory:

    find . -name '*.orig' -execdir mv {} {}.bak \;

Confirm each removal (answer on standard input; here "n" declines):

    echo n | find d -name small -ok rm {} \;
    < rm ... d/small > ? 

Remove files matching a pattern. Test with `-print` first.

    find d -name '*.tmp' -print
    find d -name '*.tmp' -delete

Modified in the last 24 hours, or more than 7 days ago:

    find . -type f -mtime 0
    find . -type f -mtime +7

Newer than a reference file or a date:

    find . -type f -newer d/big
    find . -type f -newermt '2026-01-01'

Broken symbolic links:

    find . -type l -xtype l
    find -L . -type l

Search a list of start points produced elsewhere, NUL separated:

    printf 'd\0.hid\0' | find -files0-from - -type f

Feed `find` output to another utility as JSON (see `ls(1)` for fields):

    find . -type f -json | stat --json-in

Stop at the first match:

    find . -name 'a*' -print -quit

# DIAGNOSTICS

find: 'NAME': No such file or directory
: The starting point does not exist or is a dangling name. Other start points are still searched; status 1.

find: 'NAME': Permission denied
: A directory could not be opened or read, or `-delete`'s parent was not writable. The search continues elsewhere; status 1. Fix with `chmod`, or run as a user that can read it, or hide the noise with `2>/dev/null` (status stays 1).

find: invalid mode '+600' / invalid user name or UID argument to -user: 'nosuchuser' / invalid argument `abc' to `-mtime'
: A value is not valid for its test. Status 1; nothing is searched.

find: unknown predicate `-nosuch'
: A word beginning with `-` is not a test, action or option. Often a quoting error: `-name *.c` with an unquoted glob that expanded to several names, or a start point beginning with `-`. Status 1.

find: missing argument to `-name'
: An option or test at the end of the command line has no value.

find: Unknown argument to -type: z / invalid -size type `x'
: Bad value; see the option's description.

find: paths must precede expression: `x'
: A start point appears after the first test.

find: The current directory is included in the PATH environment variable, which is insecure in combination with the -execdir action of find. Please remove the current directory from your $PATH
: **-execdir**/**-okdir** with `.`, an empty entry or a relative directory in PATH. Fix PATH.

find: warning: unrecognized format directive `%z'
: **-printf** with an unknown directive; the text is printed literally. Status unchanged.

find: missing argument to `-exec'
: `-exec` with no command or without `;` / `+`. Remember to escape: `\;`.

find: File system loop detected; X is part of the same file system loop as Y.
: Under **-L**, a symbolic link points to an ancestor.

find: cannot delete NAME: Directory not empty
: **-delete** on a directory that still has entries (for example files you did not match). Delete the contents too, or use `-depth` with a wider test.

find: 'NAME': File name too long
: The walk goes deeper than 10000 levels or 64 KiB of path.

# TROUBLESHOOTING

Nothing prints, no error
: The tests are false for every file, or `-maxdepth` is below the files. Add `-print` to a bare `-o` branch, or run `find . -maxdepth 1` to check the starting point. Check case (`-name` is case sensitive; use `-iname`).

Pattern matches only the current directory's files
: The shell expanded the glob. Quote it: `-name '*.c'`.

`-delete` removed too much
: `-delete` is a test that deletes as it is evaluated. `find d -delete -name x` deletes everything under `d` (the `-name x` test comes after). Put `-delete` last, and run the same command with `-print` first.

Output order is odd or different between runs
: Entries are produced in directory order. Use `| sort` (or `sort -z` with `-print0`).

Command in `-exec` does not see the file name
: `{}` was not unquoted, or you used `{} +` with `{}` not last. Write `-exec cmd {} +`; for several uses of the name, use `-exec sh -c 'cmd "$1" ...' sh {} \;`.

`-exec ... \;` failed but find exits 0
: The `;` form only makes the test false. With `+`, a failure gives status 1. Test status explicitly with `-exec cmd {} \; -o -print`.

Slow on network file systems or huge trees
: Use `-xdev`, `-maxdepth` and `-prune` to limit the walk, and put cheap tests (`-name`, `-type`) before expensive ones (`-exec`).

# CAVEATS

- `-delete` is irreversible and has no confirmation. It uses `unlink` or `rmdir` on the entry found; with `-L` or `-H` a link to a directory is refused (`cannot delete 'X': Not a directory`) and stays, as do the directories above it, though the files found through it are deleted.
- The expression is evaluated left to right with short-circuit; a test that comes after `-delete`, `-exec` or `-ok` does not protect the files already handled.
- Names with newlines are printed unchanged by `-print` when not on a terminal; use `-print0`.
- The result of `-exec ... {} +` is always true.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All files were processed without error. |
| 1 | An error occurred (unreadable directory, missing start point, failed -delete or -exec ... +, invalid expression). |

Status 1 is returned for every kind of error; the search carries on after file-level errors (a missing start point, an unreadable directory) and reports status 1 at the end. A bad expression is detected before anything is searched. The `;` forms of `-exec`/`-execdir`/`-ok` never change the status; a failing command only makes that test false (`find . -exec false {} \;` exits 0). A run of the `+` forms that exits non-zero makes the status 1. Death by SIGINT/SIGPIPE ends find by the signal.


# ENVIRONMENT

LC_ALL, LC_CTYPE, LANG: a UTF-8 charset makes names and patterns be read as characters and messages quote names with typographic marks; messages are in English. PATH: finds the programs of `-exec`; `-execdir` refuses relative entries. TZ: times shown and `-daystart`.

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

As in GNU find, where -print, -fprint, -printf or -fprintf write to a terminal, each unprintable character of a file name (%p, %f, %h, %H, %P, %l) is shown as `?`, so that a name cannot send control sequences to the terminal. In the C locale that is every byte outside printable ASCII. Pipes, files, -print0 and -fprint0 get the names byte for byte, and -ls quotes them wherever it writes.

# COMPATIBILITY

Reference: GNU findutils 4.10.0 (`/usr/bin/find --version` on the development machine). Consulted 2026-11-07: the GNU find manual (https://www.gnu.org/software/findutils/manual/html_mono/find.html) and POSIX.1-2024 find, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/find.html. Behaviour was checked by differential tests against the GNU binary (`sh test/test_find.sh`).

See docs/compatibility/find.md for details.

# LIMITATIONS

- User and group names come from `/etc/passwd` and `/etc/group`, then from the name service cache daemon (nscd, nsncd or unscd) if one is running; no NSS module is loaded. GNU asks the C library, which knows more sources. With no such daemon, for accounts that exist only in LDAP, SSSD, systemd-homed or as systemd dynamic users, `-user NAME` and `-group NAME` do not know them, `-nouser` and `-nogroup` take them for missing, and `-ls` and `-printf` give numbers.
- `-regex` accepts Emacs, POSIX basic and extended syntax by translating them to the regex-zig Perl dialect.
- -context (SELinux), -D tracing output and the optimiser (-O) are not implemented.
- `-fstype` reads /proc/self/mountinfo; file systems not listed there report `unknown`.

# SEE ALSO

locate(1), updatedb(8), ls(1), stat(1), du(1), xargs(1), tree(1), test(1), sort(1), pathchk(1), fnmatch(3), regex(7), docs/compatibility/find.md

# VERSION

This manual describes util-core 0.7.0.


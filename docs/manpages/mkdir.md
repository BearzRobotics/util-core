# NAME

mkdir - make directories (folders)

# SYNOPSIS

    mkdir [-pvZ] [-m MODE] DIRECTORY...
    mkdir --json-in [-pvZ] [-m MODE] < records
    mkdir --help | --version

# DESCRIPTION

**mkdir** creates each DIRECTORY named on the command line. Without **-p** the parent of every new directory must already exist, and a name that already exists (as a directory or any other file) is an error. With **-p** missing parents are created too and an existing directory is not an error.

A new directory gets mode 0777 minus the process umask (typically 0755), unless **-m** gives an explicit mode. The owner and group are those of the creating process, except that a parent with the set-group-ID bit passes its group (and the bit) on to new directories on Linux. Every operand is attempted even if an earlier one failed; the exit status reports whether all succeeded.

# CONVENTIONS

DIRECTORY operands are paths. **--** ends option processing, so `mkdir -- -d` creates a directory called `-d`. Trailing slashes are harmless (`mkdir a/`). Modes use chmod(1) syntax (octal numbers or symbolic clauses such as `u=rwx,g=rx,o=`).

# OPTIONS

-m, --mode=MODE
: Set the mode of each directory created, chmod syntax. **Symbolic modes start from a=rwx (0777)**, not from the umask-reduced default, and the umask is applied only to clauses that name no who (`+t`, `-w`, `+x`); clauses with a who (`g+w`, `a=rx`) apply as written. Examples with umask 022: `-m 700` gives drwx------; `-m g+w` gives drwxrwxrwx (it starts from 0777 and adds nothing new); `-m +t` gives drwxr-xr-t (1755, as GNU 9.7); `-m 4755` gives drwsr-xr-x; `-m 2775` gives the set-group-ID bit. In a directory, set-ID bits that the mode does not mention are kept as inherited (a numeric mode of fewer than five digits mentions only those it sets), so a set-group-ID parent keeps passing its group on; as in GNU, the umask shows in write bits a mode such as `g-s` leaves open. With **-p**, **-m** applies only to the final directory, not to parents made on the way. An invalid mode fails with `mkdir: invalid mode 'bogus'` before anything is created. Repeating **-m**: the last one wins.

-p, --parents
: Create missing parent directories, each with mode 0777 minus umask plus u+wx (so that you can create children even under a restrictive umask); do not complain if a directory already exists. Parents created by **-p** inherit a set-group-ID bit from their parent. If a path component exists but is not a directory the error is `cannot create directory 'f/g': Not a directory` (for `mkdir -p f/g` it is reported against `f`). `.` and `..` components are accepted when they resolve (`x/y/../w` works).

-v, --verbose
: Print `mkdir: created directory 'X'` on standard output for each directory actually created (not for ones that already existed under **-p**). Parents made by **-p** are announced too, outermost first. The prefix `mkdir: ` is part of the message.

-Z, --context[=CTX]
: Accepted and ignored: there is no SELinux or SMACK support. **--context** with a CTX warns `ignoring --context; it requires an SELinux/SMACK-enabled kernel`, as GNU does.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

At least one DIRECTORY is required (`mkdir: missing operand`). An empty string is an error (`cannot create directory '': No such file or directory`). `-` is a plain name. `mkdir -p ///tmp` and `mkdir -p existing/` succeed silently.

# INPUT, OUTPUT AND STREAMS

Standard output has only **-v** lines. Errors go to standard error, one line per failed operand, then the run continues. Standard input is read only with **--json-in**.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every directory was created, or already existed with **-p**. |
| 1 | An invalid option or mode, no operand, or any directory could not be created or have its mode set. |

# ENVIRONMENT

None, but the process umask is consulted. Locale variables are ignored.

# FILES

Needs write and search permission on the parent directory. The umask comes from umask(2) (the shell's `umask`).

# MODE RESOLUTION

    no -m:      0777 & ~umask                        (usually 0755)
    -m NUMBER:  exactly NUMBER (set-ID bits not mentioned are inherited)
    -m SYMBOLIC: start at 0777; clauses without who see ~umask;
                 clauses with who (u g o a) apply as written
    -p parents: (0777 & ~umask) | u+wx, set-group-ID inherited
    final dir with -p -m MODE: MODE (parents are not affected)

# EXAMPLES

Create a directory and a tree:

    mkdir logs
    mkdir -pv x/y/z

Private directory, no matter what the umask is:

    mkdir -m 700 secrets

Tree in which only the leaf is private:

    mkdir -pm 700 p/q/r      # p and p/q are drwxr-xr-x, r is drwx------

Several siblings with brace expansion (done by the shell):

    mkdir -p project/{src,docs,tests}

A directory with a leading dash or spaces:

    mkdir -- -d
    mkdir 'my notes'

Idempotent setup in scripts:

    mkdir -p "$HOME/.cache/app"

Directories named by JSON records (written by hand or by another program):

    printf '{"path":"new/dir"}\n' | mkdir --json-in -pv

# TROUBLESHOOTING

`mkdir: missing operand` and `Try 'mkdir --help' for more information.`
: No DIRECTORY given (status 1).

`mkdir: cannot create directory 'a': File exists`
: The name exists, as a directory or as any other file. Add **-p** if only directories matter; `ls -ld a` shows what is there.

`mkdir: cannot create directory 'nope/q': No such file or directory`
: A parent is missing. Use **-p**.

`mkdir: cannot create directory 'f/g': Not a directory`
: A path component is a regular file. `mkdir -p f/g` reports `cannot create directory 'f': Not a directory`.

`mkdir: cannot create directory 'c/d': Permission denied`
: The parent is not writable or searchable for you: `ls -ld c`, `chmod u+wx c`.

`mkdir: cannot create directory '/proc/x': No such file or directory` (or `Read-only file system`)
: Special or read-only file systems do not allow it.

`mkdir: cannot create directory '': No such file or directory`
: An empty argument, often an unset shell variable. Quote and check variables.

`mkdir: invalid mode 'bogus'`
: **-m** was not a valid chmod mode. Nothing was created.

`mkdir: cannot set permissions of 'X': Operation not permitted`
: The directory was created but the final chmod failed (for example the file system does not support the mode).

`mkdir: option '--mode' requires an argument` / `option requires an argument -- 'm'`
: Give a MODE.

`No space left on device` / `Disk quota exceeded`
: Free space or inodes (`df -i`).

# CAVEATS

A directory with mode 0700 or less than 0300 for you cannot be entered, so `mkdir -m 400 d/e` followed by use of it will fail. With **-p -m**, parents keep the default modes; set them separately if they matter.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/mkdir --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "mkdir invocation" (`info '(coreutils) mkdir invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mkdir-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mkdir, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mkdir.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_mkdir.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/mkdir.md for details.

# LIMITATIONS

- The umask is read with umask(2) on Linux; elsewhere 022 is assumed.
- -Z / --context are ignored; --context=CTX warns as GNU does.
- Windows: mode bits are not meaningful; untested.


# SEE ALSO

rmdir(1), mkfifo(1), install(1), chmod(1), umask(2), mkdir(2), docs/compatibility/mkdir.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.

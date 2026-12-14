# NAME

mktemp - create a temporary file or directory safely and print its name

# SYNOPSIS

    mktemp [OPTION]... [TEMPLATE]
    mktemp --help | --version

# DESCRIPTION

**mktemp** creates a new, empty, uniquely named file (or, with **-d**, directory) and prints its name on standard output. Unlike inventing a name such as `/tmp/myprog.$$`, which an attacker can predict and pre-create or symlink, **mktemp** picks random names and creates the file with the exclusive-create flag (`O_EXCL`), so the name is guaranteed to be new and owned by you. If a chosen name already exists it tries another. The file is created with mode 0600 and the directory with 0700, minus the umask, so nobody else can read it.

TEMPLATE is a file name whose last run of at least three capital `X` characters is replaced by random letters and digits (`a-z A-Z 0-9`, 62 symbols per position, so `XXXXXX` gives about 56 billion names). Anything after that run is a fixed suffix. With no TEMPLATE the template is `tmp.XXXXXXXXXX` in the temporary directory.

# CONVENTIONS

The temporary directory is **$TMPDIR** if set and not empty, else `/tmp`. An empty value of `TMPDIR` or of the **-p** argument counts as not given. **--** ends options. The printed name is followed by a newline; capture it with `f=$(mktemp)`.

# OPTIONS

-d, --directory
: Create a directory instead of a file (mode 0700 minus umask).

-u, --dry-run
: Do not create anything, only print a name that was unused a moment ago. **Unsafe:** another process can create it before you do, so it defeats the purpose of mktemp. It can be used with a non-existent or unwritable directory without error (`mktemp -u -p /nonexistent XXXXXX` prints `/nonexistent/Wz90vn`).

-q, --quiet
: Suppress the diagnostic about failure to create the file or directory (status is still 1). It does not silence usage and template errors.

--suffix=SUFF
: Append SUFF to the name. SUFF must not contain `/`, and the template must end in `X` (`mktemp: with --suffix, template 'abc' must end in X`). Without **--suffix**, text after the last `X` of the template is the suffix, so `mktemp abcXXXXXX.log` also works.

-p DIR, --tmpdir[=DIR]
: Put the file under DIR (or, without `=DIR`, under `$TMPDIR`, else `/tmp`). With **-p** the TEMPLATE must not be absolute (`invalid template, '/abcXXX'; with --tmpdir, it may not be absolute`) but may contain slashes; only the last component is created, so the leading directories must already exist. **-p** is implied when there is no TEMPLATE. Note that the short form needs the directory as the next argument: `-p DIR`; the long form with an optional argument must use `=`: `--tmpdir=DIR`.

-t
: Treat TEMPLATE as a single file name (no `/`; `invalid template, 'a/bXXX', contains directory separator`) placed in `$TMPDIR` if set, else the **-p** directory, else `/tmp`. Deprecated in GNU; kept for compatibility. Note the order: with **-t**, `TMPDIR` beats **-p**; without **-t**, **-p** beats `TMPDIR`.

--help, --version
: Print help or version on standard output and exit 0. `-V` also prints the version.

# DIRECTORY SELECTION

    TEMPLATE given?  -t   -p DIR   result directory
    ---------------  ---  -------  -----------------------------------------
    no               -    -        $TMPDIR or /tmp         (tmp.XXXXXXXXXX)
    no               -    DIR      DIR
    yes              -    -        current directory (template may have /)
    yes              -    DIR      DIR/template   (template not absolute)
    yes              yes  -        $TMPDIR or /tmp  (template has no /)
    yes              yes  DIR      $TMPDIR if set, else DIR, else /tmp

# INPUT, OUTPUT AND STREAMS

The name (absolute if a directory was applied, otherwise exactly as built from the template) is printed once on standard output followed by a newline. Diagnostics go to standard error. If the name cannot be written to standard output, the created file is removed again and the status is 1, so a caller that never saw the name cannot be left with an orphan. Standard input is not read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The name was printed (and the file or directory created, unless **-u**). |
| 1 | Bad template or options, no free name, failure to create (for example a missing or unwritable directory), or failure to print the name. |

# ENVIRONMENT

TMPDIR
: The directory for **-t**, **--tmpdir** without an argument, and the default template; ignored when empty. Locale variables are ignored.

# FILES

`/tmp` is the fallback directory. The file is created with mode 0600 (directory 0700) minus the umask.

# EXAMPLES

A private scratch file, cleaned up on exit:

    tmp=$(mktemp) || exit 1
    trap 'rm -f -- "$tmp"' EXIT

A scratch directory:

    work=$(mktemp -d) && cd "$work"

A recognizable name with a suffix:

    $ mktemp --suffix=.txt abcXXXXXX
    abcpmwZXx.txt
    $ mktemp abcXXXXXX.log
    abcGailsM.log

In a chosen directory:

    mktemp -p /var/tmp myappXXXXXX
    mktemp -d -p "$HOME/.cache" buildXXXXXX

Always under TMPDIR (old style):

    $ TMPDIR=/mnt/fast mktemp -t foo.XXXXXX
    /mnt/fast/foo.HUGI6W

Print a name without creating it (unsafe, only for display):

    mktemp -u

# TROUBLESHOOTING

`mktemp: too few X's in template 'XX'`
: The template needs at least three X at the end (before any suffix). Not suppressed by **-q**.

`mktemp: failed to create file via template '/nonexistent/XXXXXX': No such file or directory`
: The directory does not exist (or, with `Permission denied`, is not writable; with `No space left on device`, is full). Check `$TMPDIR` with `echo "$TMPDIR"; ls -ld "$TMPDIR"`. `-q` hides this message only.

`mktemp: invalid template, 'a/bXXX', contains directory separator`
: A `/` with **-t**. Use **-p DIR** instead.

`mktemp: invalid template, '/abcXXX'; with --tmpdir, it may not be absolute`
: Remove the leading `/` or drop **-p**.

`mktemp: with --suffix, template 'abc' must end in X`
: Add the X run before **--suffix**.

`mktemp: invalid suffix '/x', contains directory separator`
: A suffix may not contain `/`.

`mktemp: too many templates` / `Try 'mktemp --help' for more information.`
: Give at most one TEMPLATE.

`mktemp: option requires an argument -- 'p'`
: **-p** needs a DIR (`-p DIR`).

The file appears in the current directory, not /tmp: with an explicit template and no **-p** or **-t** the template is used as given. Add `-p "${TMPDIR:-/tmp}"` or use **-t**.

# CAVEATS

Remove the file yourself; mktemp never cleans up. Do not use **-u** and then create the name yourself in a world-writable directory. Names are random, not secret: the file is protected by its mode and `O_EXCL`, not by the name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/mktemp --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "mktemp invocation" (`info '(coreutils) mktemp invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mktemp-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mktemp, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mktemp.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_mktemp.sh`).

See docs/compatibility/mktemp.md for details.

# LIMITATIONS

- `--help` omits the "GNU coreutils online help" footer.


# SEE ALSO

mkdir(1), install(1), touch(1), mkstemp(3), docs/compatibility/mktemp.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.

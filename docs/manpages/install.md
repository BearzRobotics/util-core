# NAME

install - copy files and set attributes; create directories

# SYNOPSIS

    install [OPTION]... [-T] SOURCE DEST
    install [OPTION]... SOURCE... DIRECTORY
    install [OPTION]... -t DIRECTORY SOURCE...
    install [OPTION]... -d DIRECTORY...
    install --json-in [OPTION]... -t DIRECTORY < records
    install --help | --version

# DESCRIPTION

**install** copies files to a destination and, in the same step, sets their permissions, owner, group and (optionally) timestamps; with **-d** it creates directories with those attributes instead. It is what `make install` and packaging scripts use: unlike cp(1) the destination gets a defined mode (`rwxr-xr-x`, 0755, unless **-m** says otherwise) regardless of the source's mode or the umask, and an existing destination is first **removed** and then recreated, so replacing a running executable works (the running process keeps the old inode) and a hard link to the old file is not changed.

The destination form follows cp(1)/mv(1): with **-t** DIRECTORY all operands are sources; with **-T** exactly two operands and DEST is a file; with **-d** all operands are directories to create; otherwise a last operand that is an existing directory receives the others, and two operands that are not a directory mean SOURCE to DEST.

**install** sets its own umask to 0 so the modes it applies are exact. Directories it creates with **-d**, **-D** or **-t** + **-D** are made with the effective **-m** mode when one is given, else 0755. Each file is copied (data via the same engine as cp: sparse files, copy offload) and then chmod/chown/utime'd; if stripping fails the destination is removed.

# CONVENTIONS

SOURCE, DEST, DIRECTORY are paths; **--** ends options. MODE uses chmod(1) syntax and symbolic modes start from 0 (so `-m u=rwx,go=rx` or `-m a+x` mean what they say). OWNER and GROUP are names (looked up in the passwd and group databases) or numeric ids.

# OPTIONS

## Destination selection

-t, --target-directory=DIRECTORY
: Install all SOURCEs into DIRECTORY. It must exist, unless **-D** is also given, in which case it is created with its parents. Otherwise `install: failed to access 'DIRECTORY': No such file or directory`. Only once. Not with **-d** (`target directory not allowed when installing a directory`) or **-T**.

-T, --no-target-directory
: Treat DEST as a normal file; exactly two operands. Installing onto a directory name fails with `cannot overwrite directory 'dest' with non-directory 'prog'`.

-D
: Create all leading components of DEST (or, with **-t**, all components of DIRECTORY), then copy. The new directories get mode 0755, or **-m**'s directory form. `install -D file` with no destination still fails with `missing destination file operand after 'file'`.

-d, --directory
: Treat all operands as directory names and create them with all missing parents (`mkdir -p` semantics) with the **-m** mode (default 0755), and **-o**/**-g** ownership. Messages: `install: creating directory 'a/b'`. An existing directory is not an error; with **-m** its mode is set too (`install -d -m 755 ex` changes an existing 0700 `ex` to 0755). Not combinable with **-s** (`the strip option may not be used when installing a directory`) or **-t**.

## Attributes

-m, --mode=MODE
: Set the mode of installed files (default 0755 `rwxr-xr-x`, never reduced by the umask). Accepts set-ID bits (`-m 4755` gives -rwsr-xr-x). For directories created by **-d**/**-D** the same mode applies (symbolic forms are evaluated with directory rules). `install: invalid mode 'bogus'` for an unparsable mode. Using non-permission bits disables **-C** (warning).

-o, --owner=OWNER
: Set the owner. Name or numeric uid; an unknown name fails `invalid user 'x'`. Changing the owner requires root; as a normal user only your own uid works (otherwise the chown error is reported).

-g, --group=GROUP
: Set the group (name or gid, `invalid group 'x'`). Without privilege you may only choose groups you belong to.

-p, --preserve-timestamps
: Give each destination the access and modification times of its SOURCE (so `make`'s timestamp logic is not fooled). Not with **-C**.

-s, --strip
: Run the strip program on each installed file after copying. Failure is an error and the destination is removed (`strip: dest/s: file format not recognized` + `install: strip process terminated abnormally`, status 1). Not with **-d** or **-C**.

--strip-program=PROGRAM
: Program run by **-s** instead of `strip`; it is called with the installed file's path as its only argument. Without **-s**: `WARNING: ignoring --strip-program option as -s option was not specified`.

-C, --compare
: If the destination already exists and matches the source in content, ownership and permissions (as they would be set), do not touch it at all (mtime and inode are unchanged), so `make` does not rebuild dependents. Otherwise install normally. Not with **-p** or **-s** (`options --compare (-C) and --preserve-timestamps are mutually exclusive`). With a MODE with set-ID/sticky bits it is ignored with a warning.

-c
: Ignored (historical: copy).

## Backups and output

-b, --backup[=CONTROL]
: Rename an existing destination to a backup name before installing. **-b** takes no argument; CONTROL: **none**/**off**, **simple**/**never** (`NAME~`), **existing**/**nil**, **numbered**/**t**. Default control from `$VERSION_CONTROL`, else **existing**. With **-v**: `'conf' -> 'dest/conf' (backup: 'dest/conf~')`.

-S, --suffix=SUFFIX
: Backup suffix; implies **-b**. Default `$SIMPLE_BACKUP_SUFFIX`, else `~`. Empty or containing `/` means `~`.

-v, --verbose
: Print `'SRC' -> 'DEST'` for each file installed, `removed 'DEST'` when an existing file was replaced, and `install: creating directory 'D'` for each directory created. With **-C** nothing is printed for files left untouched.

--debug
: Implies **-v** and adds how data were copied (`copy offload: unknown, reflink: yes, sparse detection: unknown`).

-Z, --context[=CTX], --preserve-context
: SELinux options. **-Z** is accepted; **--context=CTX** warns `ignoring --context; it requires an SELinux-enabled kernel`; **--preserve-context** warns `WARNING: ignoring --preserve-context; this kernel is not SELinux-enabled`. No context is set.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. The names are the sources: give the destination with `-t DIRECTORY`. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

SOURCE should be a regular file; symbolic links are followed. A directory is refused with `install: omitting directory 'sd'` (status 1). Installing a file onto itself fails (`'conf' and 'conf' are the same file`). `-` is a plain file name. No operand: `missing file operand`; a source without a destination: `missing destination file operand after 'prog'` (both with the usage hint).

# DEFAULTS AND PRECEDENCE

    mode of installed file:      -m MODE        else 0755  (umask ignored)
    mode of created directory:   -m MODE        else 0755  (umask ignored)
    owner / group:               -o / -g        else the process's (or the
                                                 directory's group if setgid)
    -b / -S                      existing dest renamed first, else removed
    existing dest, no -b:        unlinked, then recreated  (new inode)
    -C and dest identical:       nothing done at all
    -p: dest times = source times; otherwise now

# INPUT, OUTPUT AND STREAMS

Only **-v**/**--debug** produce standard output (buffered, flushed before diagnostics). Errors, the strip program's own diagnostics and warnings go to standard error. If a fatal error occurs, buffered verbose output may not be written (as in GNU). The strip program inherits standard error.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Everything was installed (or left alone by **-C**). |
| 1 | A usage error, invalid mode, user or group, or any file/directory that could not be installed (later operands are still tried unless the error is fatal), or strip failure. |

# ENVIRONMENT

VERSION_CONTROL
: Default backup control for **-b**/**--backup** without argument.

SIMPLE_BACKUP_SUFFIX
: Default simple backup suffix.

PATH
: **-s** without **--strip-program** runs `strip` found through PATH. Locale variables are ignored.

# FILES

Reads the passwd and group databases for **-o**/**-g** name lookups. Needs read access to sources and write+search access to the destination directory.

# EXAMPLES

Install a program, replacing the old one safely:

    install -m 755 myprog /usr/local/bin/myprog

A config file, not world-readable, owned by root (needs privilege for -o/-g):

    install -m 640 -o root -g root app.conf /etc/app/app.conf

Create the destination directories on the way:

    install -D -m 644 data.txt /usr/share/myapp/data/data.txt

Create directories with a mode:

    $ install -d -m 750 -v x/y
    install: creating directory 'x'
    install: creating directory 'x/y'

Several files into a directory, showing what happens:

    $ install -v -m 644 prog conf dest/
    'prog' -> 'dest/prog'
    'conf' -> 'dest/conf'

Keep the build timestamps, or avoid touching unchanged files:

    install -p -m 644 lib.a /usr/lib/lib.a
    install -C -m 644 header.h /usr/include/header.h

Keep what was replaced:

    $ install -b -v -m 644 conf dest/conf
    'conf' -> 'dest/conf' (backup: 'dest/conf~')

Strip a binary while installing:

    install -s -m 755 myprog /usr/local/bin/

Install the files listed in JSON records (needs -t):

    ls --json *.so | install --json-in -m 644 -t /usr/local/lib

# TROUBLESHOOTING

`install: missing file operand` / `install: missing destination file operand after 'prog'`
: Too few operands. With **-d** every operand is a directory; otherwise give SOURCE and DEST (or **-t**).

`install: failed to access 'nonex': No such file or directory`
: The **-t** directory is missing; create it, or add **-D**.

`install: cannot create regular file 'dest/subdir/x': No such file or directory`
: A parent directory of DEST is missing. Use **-D** or `install -d` first.

`install: cannot overwrite directory 'dest' with non-directory 'prog'`
: DEST names a directory with **-T**; drop **-T** or choose another name.

`install: 'conf' and 'conf' are the same file`
: Source and destination are one inode.

`install: invalid mode 'bogus'`, `invalid user 'x'`, `invalid group 'y'`
: Fix the argument. Names are looked up in the system databases; numeric ids always work.

`install: cannot change ownership of 'o1': Operation not permitted`
: **-o**/**-g** need root (or membership of the group). Run with privilege, or leave them out.

`install: cannot create regular file '...': Permission denied` / `Text file busy`
: No write access to the directory. (A busy executable no longer blocks, since the old file is unlinked first.)

`strip: dest/s: file format not recognized` then `install: strip process terminated abnormally`
: **-s** was used on a file that is not an object file. The destination is removed again; drop **-s**.

`install: options --compare (-C) and --preserve-timestamps are mutually exclusive` (also `--compare (-C) and --strip`)
: Remove one.

`install: the strip option may not be used when installing a directory`, `install: target directory not allowed when installing a directory`
: Options that make no sense with **-d**.

`install: multiple target directories specified`, `install: cannot combine --target-directory (-t) and --no-target-directory (-T)`
: Repeated or contradictory **-t**/**-T**.

`install: WARNING: ignoring --strip-program option as -s option was not specified`
: Add **-s**.

# CAVEATS

The destination is unlinked before it is recreated, so a failed install can leave the destination missing (use **-b** if you need a fallback, or install to a temporary name and rename). A hard link or symlink at DEST is replaced, not written through. `-d` ignores the umask, so directories can be more permissive than `mkdir` would make them. A symbolic link put in place of an installed file or created directory before the mode, owner or times are set is not followed (see DIFFERENCES FROM GNU).

# DIFFERENCES FROM GNU

- A symbolic link put in place of an installed file or a created directory
  before install sets its mode, owner or times is not followed.

# OPTION REFERENCE

Every option as `install --help` lists it, with its long names. Descriptions follow the built-in help.

--backup[=CONTROL]
: make a backup of each existing destination file

-b
: like --backup but does not accept an argument

-c
: (ignored)

-C, --compare
: compare content of source and destination files, and if no change to content, ownership, and permissions, do not modify the destination at all

-d, --directory
: treat all arguments as directory names; create all components of the specified directories

-D
: create all leading components of DEST except the last, or all components of --target-directory, then copy SOURCE to DEST

--debug
: explain how a file is copied.  Implies -v

-g, --group=GROUP
: set group ownership, instead of process' current group

-m, --mode=MODE
: set permission mode (as in chmod), instead of rwxr-xr-x

-o, --owner=OWNER
: set ownership (super-user only)

-p, --preserve-timestamps
: apply access/modification times of SOURCE files to corresponding destination files

-s, --strip
: strip symbol tables

--strip-program=PROGRAM
: program used to strip binaries

-S, --suffix=SUFFIX
: override the usual backup suffix

-t, --target-directory=DIRECTORY
: copy all SOURCE arguments into DIRECTORY

-T, --no-target-directory
: treat DEST as a normal file

-v, --verbose
: print the name of each created file or directory

--preserve-context
: preserve SELinux security context

-Z
: set SELinux security context of destination file and each created directory to default type

--context[=CTX]
: like -Z, or if CTX is specified then set the SELinux or SMACK security context to CTX

--help
: display this help and exit

--version
: output version information and exit

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/install --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "install invocation" (`info '(coreutils) install invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/install-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), install, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/install.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_install.sh`).

See docs/compatibility/install.md for details.

# LIMITATIONS

- Only the C locale; SELinux options are accepted and ignored.
- `-o`/`-g` can only name the caller's own ids unless run as root.


# SEE ALSO

cp(1), mv(1), mkdir(1), chmod(1), chown(1), strip(1), docs/compatibility/install.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.

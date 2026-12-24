# NAME

updatedb - create or update a locate database

# SYNOPSIS

    updatedb [OPTION]...
    updatedb --help | --version

# DESCRIPTION

Create or update a locate database.

updatedb walks the file system and writes the list of path names it found into a compact database that `locate(1)` searches in a fraction of a second. Run it periodically (a nightly cron job or systemd timer is typical), after installing large amounts of software, or whenever you want a private index of one tree. It never changes any file except the output database.

updatedb is a program, not a daemon: it does one pass and exits. It has no `-x` style short options. Options are written `--name=value` (an equals sign is required) and every option has an environment variable counterpart (see ENVIRONMENT). The command line wins over the environment, and the environment wins over the built-in default.

```text
  SEARCHPATHS / --localpaths  --+
  NETPATHS    / --netpaths    --+--> walk (as LOCALUSER / NETUSER) --> names
  FINDOPTIONS / --findoptions --+        |         |
  PRUNEPATHS  / --prunepaths  -----------+ skip    |  directories in
  PRUNEFS     / --prunefs     -----------+ skip    |  these paths or on
                                                   |  these file systems
  names --> sort --> front-code --> DB.n.XXXXXXXX --rename--> DB
                                                      (LOCATE_DB / --output)
```

## Defaults

| Setting | Default |
|---|---|
| local paths | `/` |
| network paths | none |
| prune paths | `/afs /amd /proc /sfs /tmp /usr/tmp /var/tmp` |
| prune file system types | `9P NFS afs autofs cifs coda devfs devpts ftpfs fuse.s3fs iso9660 mfs ncpfs nfs nfs4 proc shfs smbfs sysfs` |
| output | `/usr/local/var/locatedb` |
| database format | LOCATE02 |
| network user | `daemon` |
| local user | the caller |

Lists are separated by white space (`--localpaths='/home /srv'`). Local paths undergo shell-style globbing; a path that does not exist is reported by the walk as `find: 'NAME': No such file or directory` and skipped, and the run still writes a database and exits 0 (observed). Pruned paths must not end in `/`.

Run as an ordinary user with `--output` in a writable place to index just your own files; run as root to index the whole machine. The default output directory usually needs root, so `updatedb` with no options as a normal user fails to write.

# OPTIONS

--localpaths=DIRS, --netpaths=DIRS
: Directories to index (shell-style globbing is applied).

--prunepaths=DIRS, --prunefs=TYPES
: Paths and file-system types to skip.

--output=FILE, --dbformat=FORMAT
: Output database and format (LOCATE02 or slocate).

--findoptions=OPTS
: Extra options for the file walk (-xdev, -depth, -maxdepth, -mindepth, -noleaf, ...).

--localuser=USER
: Search the local paths as USER, so that the database holds only the names USER
can find. Without it they are searched as the caller; a database built by root
then lists every file, and anyone can read it.

--netuser=USER
: When run by root, search the network paths as USER (default `daemon`).

--help, --version
: Print help or version and exit.

# OPTION DETAILS

--localpaths=DIRS
: Directories to walk, space separated; shell globs are expanded; relative paths are taken from `/` (or `--changecwd`). Default `/`. Environment: SEARCHPATHS.

--netpaths=DIRS
: Directories on network file systems to add to the database, walked as the **--netuser** user when run by root. Default none. Environment: NETPATHS. They are walked in addition to the local paths. The user switch applies only when updatedb runs as root; otherwise they are walked as the caller.

--prunepaths=DIRS
: Directories to leave out completely (the directory itself is kept, its contents are not). Each entry is anchored: it must equal the whole path (the list is turned into the regular expression `\(^A$\)\|\(^B$\)`, so regular expression characters such as `.` or `*` in an entry have their regex meaning). No trailing slash: `updatedb: PATH: pruned paths should not contain trailing slashes` (status 1). Setting it replaces the default list, so `--prunepaths=` (empty) prunes nothing, including `/tmp` and `/proc`. Environment: PRUNEPATHS.

--prunefs=TYPES
: File system types whose mounts are not entered, as shown in the type column of `/proc/self/mountinfo`. Replaces the default list. Types come from the mount table, so a sandbox that does not list a mount gives it type `unknown` and it cannot be pruned by type. Environment: PRUNEFS.

--findoptions=OPTS
: Extra options for the walk, as for `find(1)`: `-xdev` / `-mount` (stay on one file system), `-depth`, `-maxdepth N`, `-mindepth N`, `-noleaf` and others that do not change what is selected. An unknown option gives `find: unknown predicate `-bogus'` and the run continues. A bad number gives `find: Expected a positive decimal integer argument to -maxdepth, but got 'x'`. Environment: FINDOPTIONS.

--output=FILE
: Database to write. The file is replaced atomically (see CONCURRENCY AND ATOMICITY) and created readable by everyone (mode 0644 observed). Environment: LOCATE_DB. A database in a directory that does not exist or cannot be written gives `updatedb: DIR/FILE.n: No such file or directory` / `Permission denied` followed by `Failed to generate DIR/FILE.n` (status 2; the old database is untouched). If FILE is a directory, the database is moved into it under the name `FILE.n` would have, as the GNU script's `mv` does. `--output` with no file name is reported, no database is written and the status is 0, as GNU's status. Any other option given without `=VALUE` is taken as its own value, as by the script, so `--localpaths` alone reports `find: unknown predicate`.

--dbformat=FORMAT
: `LOCATE02` (default, GNU findutils) or `slocate`. Anything else: `Unsupported locate database format X: Supported formats are:` / `LOCATE02, slocate` (status 1). locate warns that an slocate database is read with `-e` forced on.

--localuser=USER
: Search the local paths as USER; see below. Environment: LOCALUSER.

--netuser=USER
: Search the network paths as USER when updatedb runs as root. Default `daemon`. Environment: NETUSER.

--changecwd=DIR
: Directory from which relative search paths are resolved (default `/`). Not documented by GNU's usage text.

--help, --version
: Usage text, or version `GNU updatedb (findutils) 4.10.0` style banner, on standard output.

Anything else, including a bare word or a short option, gives `updatedb: invalid option --bogus` and `Try 'updatedb --help' for more information.` (status 1). Repeating an option keeps the last value.

# OPERANDS

None. updatedb takes no file operands; every path is given through an option or environment variable.

# OUTPUT

Standard output
: Nothing in normal operation (`--help` and `--version` print there).

Standard error
: Walk errors in the form `find: 'PATH': REASON` (these do not stop the run or change the status), option errors, and failures to write the database.

File
: The database named by **--output**. Names are sorted bytewise and front-coded (each entry stores how many bytes it shares with the previous one), so a database is much smaller than the name list. Details of the byte layout are in locatedb(5). A database built for the same tree is byte-identical to GNU's in all tested cases.

# EXAMPLES

Index one directory tree into a private database (run as an ordinary user), then search it:

    updatedb --localpaths="$HOME/projects" --output="$HOME/.cache/projects.db"
    locate -d "$HOME/.cache/projects.db" Makefile

Index only one file system, skipping caches:

    updatedb --findoptions='-xdev' --prunepaths='/tmp /var/tmp /var/cache'

Equivalent with environment variables, useful in a cron job:

    SEARCHPATHS=/srv PRUNEPATHS='/srv/scratch' LOCATE_DB=/var/lib/srv.db updatedb

Prune nothing at all, even `/tmp` (the empty list replaces the defaults):

    updatedb --prunepaths= --localpaths=/srv --output=/tmp/srv.db

Limit the depth (the walk below `$HOME/projects` stops at two levels):

    updatedb --localpaths=$HOME/projects --findoptions='-maxdepth 2' --output=$HOME/p2.db

Build a database that only holds files a given user can see (run as root):

    updatedb --localuser=nobody --output=/var/lib/public.db

Write an slocate-format database:

    updatedb --dbformat=slocate --localpaths=$PWD --output=$PWD/db.slocate

Nightly job (crontab):

    17 3 * * *  /usr/bin/updatedb

# DIAGNOSTICS

updatedb: invalid option --bogus
: An unrecognised option or a word that is not `--name=value`. Status 1; the database is not touched.

find: 'PATH': No such file or directory (or Permission denied)
: The walk could not open a path or directory. updatedb carries on and the status stays 0. Fix the path in **--localpaths**, or run with enough rights if the directory should be indexed.

updatedb: DIR/FILE.n: Permission denied / No such file or directory, then Failed to generate DIR/FILE.n
: The temporary file next to the output could not be created. Check that the directory exists and is writable by the current user (`ls -ld DIR`), or point **--output** elsewhere. Status 1.

mv: cannot move 'DIR/FILE.n' to 'DIR/FILE': REASON
: The final rename failed (for example FILE is a directory, or the file system is read-only). The temporary file is removed and the old database is kept. Status 1.

updatedb: PATH: pruned paths should not contain trailing slashes
: Remove the final `/` from the **--prunepaths** entry.

updatedb: cannot search as user 'USER': only root can search as another user / no such user
: **--localuser**/**--netuser** needs root, or a user from `/etc/passwd`. Status 1, nothing written.

Unsupported locate database format X: Supported formats are: LOCATE02, slocate
: Bad **--dbformat**.

# TROUBLESHOOTING

`locate` does not see my new files
: updatedb was not run after they were created, or it wrote a different file. Check `locate -S` for the database path and age, and that `--output` / LOCATE_DB equals what locate reads (**-d**, LOCATE_PATH, or `/usr/local/var/locatedb`).

The database is huge or misses directories
: Look at **--prunepaths** and **--prunefs**. Defaults skip `/tmp`, `/proc` and network file systems. List what is mounted: `cat /proc/self/mountinfo`.

updatedb takes a long time
: It walks every file. Narrow **--localpaths**, add `--findoptions=-xdev`, or prune big trees of no interest (`/mnt`, build directories).

Database holds names of files that other users should not see
: A database made by root lists everything and is world readable. Build it with **--localuser=USER**, or choose a restrictive directory for **--output** and set permissions afterwards.

# SECURITY CONSIDERATIONS

A database made by root contains every path name on the machine and is readable by all users. Names reveal user names, project names and the existence of files that the reader cannot open. If that matters, use **--localuser=nobody** (root only), prune private directories, or keep per-user databases with `--output` in a private directory. Unlike GNU, updatedb does not use `su`; it switches effective user and group ids itself, and no login shell is involved.

# CONCURRENCY AND ATOMICITY

The new database is written to a unique temporary file `FILE.n.XXXXXXXX` created in the output directory, which must not already exist, and then renamed over FILE, so locate always sees either the old or the new complete database. Two concurrent updatedb runs do not corrupt each other; the later rename wins. A write or rename error removes the temporary file; a run that is killed (SIGINT, SIGTERM, power loss) while writing can leave `FILE.n.XXXXXXXX` behind, which you can delete by hand. A leftover plain `FILE.n` is removed at the start of the next run. Files created or deleted during the walk may or may not appear.

# RESOURCE USAGE

All names are collected and sorted in memory, and the whole database is built in memory, before it is written; so memory use grows with the number of names (roughly the total length of all paths). The walk reads every directory once; running time is dominated by directory reads and by the disk and network file systems. Run it at low priority from cron (`nice`, `ionice`) on large machines.

# DIFFERENCES FROM GNU

- GNU runs the search through `su`. Here updatedb itself takes the user's
  effective user id, group id and supplementary groups (from /etc/passwd and
  /etc/group, or the name service cache daemon; without one, users known only
  through NSS, such as LDAP, are not found) while
  it searches, then takes its own back to write the database. No login shell is
  involved.
- If the search cannot be done as the named user (unknown user, or the caller
  is neither root nor that user) updatedb says so, writes nothing and exits 1.
  GNU's `su` asks for a password, also when USER is the caller. Naming
  yourself here changes nothing.
- GNU writes the new database through the fixed name FILE.n. Here each run
  creates its own file, FILE.n.XXXXXXXX, which must not exist yet, and renames
  it to FILE. A symbolic link put in that directory by someone else is never
  written through, and two runs cannot damage each other's file. A run that is
  killed while writing leaves its temporary file behind. Messages say FILE.n,
  as GNU's do.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error occurred (or, for check-style modes, a check failed). |
| 2 | updatedb only: the new database could not be created. |


# ENVIRONMENT

LOCATE_PATH (locate); FINDOPTIONS, SEARCHPATHS, NETPATHS, PRUNEPATHS, PRUNEFS, LOCALUSER, NETUSER, LOCATE_DB (updatedb). Locale variables are ignored.

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU findutils 4.10.0 (`locate`/`updatedb`). The oracle binaries are built from the findutils-4.10.0 source tarball by `tools/build-gnu-findutils.sh` into `~/.cache/util-core/findutils`; the suites skip if that is absent. Behaviour was checked against the GNU binaries run with LC_ALL=C.

See docs/compatibility/updatedb.md for details.

# LIMITATIONS

- --localuser/--netuser work on Linux only; elsewhere a request to change user fails.
- Databases are byte-identical to GNU's in all tested cases.

# SEE ALSO

locate(1), find(1), nice(1), locatedb(5), docs/compatibility/updatedb.md

# VERSION

This manual describes util-core 0.6.3.


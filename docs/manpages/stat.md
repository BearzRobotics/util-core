# NAME

stat - display file or file system status

# SYNOPSIS

    stat [OPTION]... FILE...
    stat --help | --version

# DESCRIPTION

Display file or file system status.

stat prints the metadata the kernel keeps about a file, taken from the inode rather than from the file's contents: size, allocated blocks, type, permission bits, owner, group, link count, inode number, device, and four timestamps (access, modify, change, birth). With **-f** it reports on the file system that holds the file (block counts, inodes, type). Use it to see exact timestamps with nanoseconds, to read permissions in octal, to find a file's inode, to see where a symbolic link points, or to extract one field in a script with **-c**.

Without **-c**/**-t**/**--printf** the output is a fixed multi-line report:

```text
  File: a.txt                          <- name (links show  'link' -> 'target')
  Size: 6         Blocks: 8          IO Block: 4096   regular file
Device: 0,57      Inode: 257620110   Links: 1
Access: (0664/-rw-rw-r--)  Uid: ( 1000/  dakota)   Gid: ( 1000/  dakota)
Access: 2024-03-05 10:11:12.000000000 -0500   <- atime  (last read)
Modify: 2024-03-05 10:11:12.000000000 -0500   <- mtime  (content changed)
Change: 2026-12-13 23:27:55.666762556 -0500   <- ctime  (inode changed)
 Birth: 2026-12-13 23:27:55.651762643 -0500   <- creation, "-" if unknown
```

Symbolic links are not followed unless **-L**: `stat link` describes the link itself. Each operand is processed independently; the exit status is 1 if any failed.

# OPTIONS

-L, --dereference
: Follow symbolic links.

-f, --file-system
: Show file system status.

-c, --format=FORMAT / --printf=FORMAT
: Custom format (--printf interprets backslash escapes and prints no trailing newline).

-t, --terse
: Terse form.

--cached=MODE
: Accepted (statx sync flags are not passed on).

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per operand, one per line (file-system fields with `-f`). `path` is the operand (null for `-`); a name that is not valid UTF-8 comes with `name_bytes` and `path_bytes`, its bytes in hexadecimal. Cannot be combined with `-c`, `--printf` or `-t`. Not in GNU stat.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU stat.

# OPTION DETAILS

-L, --dereference
: Follow symbolic links: report on the target. A dangling link then fails: `stat: cannot statx 'broken': No such file or directory`.

-f, --file-system
: Report on the file system containing each operand instead of the file. The report shows `ID`, name length, type, block sizes and block/inode counts:

```text
  File: "."
    ID: dd87e58735446a0c Namelen: 255     Type: btrfs
Block size: 4096       Fundamental block size: 4096
Blocks: Total: 976754176  Free: 412309465  Available: 405113961
Inodes: Total: 0          Free: 0
```

Standard input (`-`) does not work here: `stat: using '-' to denote standard input does not work in file system mode`.

-c FORMAT, --format=FORMAT
: Print FORMAT for each operand, followed by a newline. `%` sequences are replaced; backslash escapes are not interpreted (use the shell's `$'...'` or **--printf**).

--printf=FORMAT
: Like **-c** but interprets backslash escapes (`\n \t \\ \" \a \b \e \f \r \v \NNN \xHH`) and adds no newline. An unknown escape: `stat: warning: unrecognized escape '\q'` (the character is printed).

-t, --terse
: One line, fields in a fixed order: `name size blocks rawmode uid gid device inode links major minor atime mtime ctime btime blksize` (for **-f**: `name id namelen type blocksize frag-size blocks free avail inodes ifree`). Good for parsing but **-c** is more robust.

--cached=MODE
: `default`, `never`, `always`; accepted for GNU compatibility. This stat always asks the kernel for fresh data. A bad value lists the valid ones.

--json
: One JSON object per operand, one per line; cannot be combined with **-c**, **--printf**, **-t** (`stat: --json cannot be combined with --format, --printf or --terse`). With **-f**: file-system fields (`id`, `name_length`, `type`, `type_name`, `block_size`, `fundamental_block_size`, `blocks_total`, `blocks_free`, `blocks_available`, `inodes_total`, `inodes_free`). Without: `name`, `path`, `type`, `type_desc`, `size`, `blocks`, `block_size`, `mode`, `mode_octal`, `mode_string`, `nlink`, `inode`, `uid`, `user`, `gid`, `group`, `dev`, `dev_major`, `dev_minor`, `rdev_major`, `rdev_minor`, `atime`, `mtime`, `ctime`, `birth` with `_nsec` companions, and `link_target`.

--json-in
: Operands come from JSON records on standard input (as written by `ls --json`/`find -json`). Not combinable with file operands.

## Format directives for files

Each directive is `%` followed by an optional flag (`-` left-align, `+` sign, ` ` space, `0` zero pad, `#` alternate), width, optional `.precision`, and a letter. `%%` is a percent sign. An unknown letter gives `?` (and, for `%C` without SELinux, a diagnostic). Examples: `%10s`, `%-10s`, `%010s`, `%.3Y`.

```text
 %a  access rights, octal              %A  access rights, ls style (drwxr-xr-x)
 %b  blocks allocated (units of %B)    %B  size in bytes of each block (512)
 %C  SELinux security context          %d  device number, decimal
 %D  device number, hex                %f  raw mode, hex
 %F  file type (regular file, ...)     %g  group id        %G  group name
 %h  number of hard links              %i  inode number
 %m  mount point                       %n  file name as given
 %N  quoted name, link as 'a' -> 'b'   %o  optimal I/O block size
 %r  device type, decimal (%Hr %Lr = major, minor)   %R  device type, hex
 %s  size in bytes                     %t  major device type, hex
 %T  minor device type, hex            %u  user id         %U  user name
 %w  birth time, or "-"                %W  birth, epoch seconds (0 = unknown)
 %x  access time (human)  %X  seconds  %y  modify time  %Y  seconds
 %z  change time          %Z  seconds
 %Hd %Ld  major and minor of the device (also %Hr %Lr for rdev)
```

Time directives accept a precision: `%.3Y` gives seconds with 3 decimals (`1709651472.000`). Human times are `YYYY-MM-DD HH:MM:SS.NNNNNNNNN +ZZZZ` in the TZ time zone.

## Format directives with -f

```text
 %a free blocks for unprivileged users   %b total blocks
 %c total file nodes (inodes)            %d free file nodes
 %f free blocks                          %i file system id, hex
 %l maximum file name length             %n file name
 %s block size (for transfers)           %S fundamental block size (for counts)
 %t type in hex                          %T type in words (btrfs, ext4, ...)
```

# OPERANDS

FILE
: One or more names (required: `stat: missing operand`, status 1). `-` means standard input (the descriptor, so `echo hi | stat -` reports `fifo`), not in **-f** mode. A name starting with `-` needs `--` or `./`. A missing file: `stat: cannot statx 'NAME': No such file or directory` (status 1); the others are still reported.

# INPUT

File metadata only (`statx`), plus `/etc/passwd`, `/etc/group` or an nscd socket for names, and the `security.selinux` attribute for `%C`. Standard input is used only for the operand `-` and **--json-in**.

# OUTPUT

Standard output
: The report or the formatted text. Output of earlier operands is kept when a later one fails.

Standard error
: Diagnostics prefixed `stat: `.

# EXAMPLES

All run in a scratch directory.

Full report:

    stat a.txt

Size and permissions for scripts:

    stat -c '%n %s %a' a.txt
    a.txt 6 664

Human and numeric permissions with owner:

    stat -c '%A %a %U:%G %n' b.bin a.txt
    -rwxrwxr-x 775 dakota:dakota b.bin
    -rw-rw-r-- 664 dakota:dakota a.txt

Modification time as seconds since 1970, and with milliseconds:

    stat -c '%Y' a.txt
    stat -c '%.3Y' a.txt

Where a link points, and what a dangling link is:

    stat -c %N link broken
    'link' -> 'a.txt'
    'broken' -> 'nothing'
    stat -L broken
    stat: cannot statx 'broken': No such file or directory

File type, raw mode and device numbers of special files:

    stat -c '%F|%f|%t,%T' /dev/null
    character special file|21b6|1,3

Quoted names with odd characters:

    stat -c '%N' 'sp ace' $'nl\nname'
    'sp ace'
    'nl'$'\n''name'

A tab-separated line, no trailing surprises (**--printf** needs `\n`):

    stat --printf='%n\t%s\n' a.txt

File system information:

    stat -f .
    stat -f -c '%T %S %b %a' .
    btrfs 4096 976754176 405113961

Aligned columns with width and zero padding:

    stat -c '%10s|%-10s|%010s' a.txt
             6|6         |0000000006

JSON:

    stat --json a.txt
    ls --json | stat --json-in

Which mount point holds a file:

    stat -c %m a.txt

# DIAGNOSTICS

stat: cannot statx 'NAME': REASON
: The file does not exist, a directory on the path cannot be searched (`Permission denied`), or a link is dangling with **-L**. Status 1. Check with `ls -ld NAME`.

stat: missing operand / Try 'stat --help' for more information.
: No FILE given.

stat: cannot read file system information for 'NAME': REASON
: **-f** failed.

stat: using '-' to denote standard input does not work in file system mode
: **-f -**.

stat: cannot stat standard input
: `-` with a closed standard input.

stat: failed to get security context of 'NAME': No data available
: `%C` on a file without the `security.selinux` attribute (no SELinux). The directive prints `?`.

stat: warning: unrecognized escape '\q' / backslash at end of format
: **--printf** escapes.

stat: 'X': invalid directive
: A malformed `%` in the format.

stat: invalid argument 'x' for '--cached'
: Bad MODE; the list follows.

stat: --json cannot be combined with --format, --printf or --terse

# TROUBLESHOOTING

`\n` prints literally with **-c**
: **-c** does not interpret escapes and already adds a newline. Use **--printf** or `$'\n'`.

`%U` prints `UNKNOWN`
: The id has no entry in `/etc/passwd` / `/etc/group` and no name service cache daemon knows it (LDAP, SSSD, systemd-homed). Use `%u`/`%g`.

Birth time shows `-` or `0`
: The file system or kernel does not record creation time.

`stat` shows `Change` newer than `Modify`
: Normal: ctime changes with chmod, chown, rename, link; mtime with content writes.

Permissions look different from `ls -l`
: `%a` is octal without the file type; `%A` equals the `ls -l` first column.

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

Reference: GNU coreutils 9.7 (`/usr/bin/stat --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "stat invocation" (`info '(coreutils) stat invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/stat-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), stat, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/stat.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_stat.sh`).

See docs/compatibility/stat.md for details.

# LIMITATIONS

- User and group names come from `/etc/passwd` and `/etc/group`, then from the name service cache daemon (nscd, nsncd or unscd) if one is running; no NSS module is loaded. GNU asks the C library, which knows more sources. With no such daemon, for accounts that exist only in LDAP, SSSD, systemd-homed or as systemd dynamic users, `%U` and `%G` print `UNKNOWN`, and the JSON `user` and `group` fields are null.
- `%C` reads the `security.selinux` attribute; without it GNU's `failed to get security context` diagnostic is reproduced.
- `%m` walks up the directory tree looking for a device change; bind mounts are not resolved through the mount table.
- With `-L`, `%m` of a link to a file is the mount point of the target. GNU 9.7 gives the mount point of the directory holding the link.
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

ls(1), find(1), df(1), du(1), readlink(1), realpath(1), chmod(1), touch(1), statx(2), docs/compatibility/stat.md

# VERSION

This manual describes util-core 0.6.3.


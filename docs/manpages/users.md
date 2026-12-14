# NAME

users - print the login names of the users currently logged in

# SYNOPSIS

    users [FILE]
    users --json [FILE]
    users --help
    users --version

# DESCRIPTION

**users** prints one line with the names of everyone who has a login session open on this machine, separated by single spaces and sorted alphabetically. A user with several sessions (several terminals, ssh connections, tmux panes with a login shell) appears once per session, so `amy amy zed` means amy has two sessions. It answers "who is logged in right now?" in the shortest possible form; for terminals, idle time and login times use `who`, for just a count use `who -q`.

The data comes from a utmp-format accounting file, by default `/var/run/utmp`. util-core reads the file directly as a sequence of fixed 384-byte records (the layout of Linux glibc `struct utmp` on 64-bit systems, little-endian). Only records of type USER_PROCESS (type code 7, an interactive login) are counted, so dead sessions, boot records, run-level and login-prompt records are ignored, as are records with an empty user field. The user field is the 32 bytes at offset 44.

```text
 FILE (default /var/run/utmp)
   |  read whole file, 384-byte records
   v
 keep type == 7 (USER_PROCESS), non-empty ut_user   (offset 0 type, 44 name)
   |
   v
 sort names bytewise --> join with " " --> one line --> stdout
                    `--> --json: {"users":[...],"count":N}
```

# OPTIONS

--json
: Write `{"users":[...],"count":N}` instead of the plain line. Names are in the same sorted order, repeated once per session, JSON-escaped; `count` is the number of entries. The object is always written, even if nobody is logged in or the file cannot be read (then `{"users":[],"count":0}`). It takes no value (`--json=1` is an error). Not in GNU users.

--help
: Print usage to standard output and exit 0.

--version
: Print version information and exit 0.

--
: End option processing, so a file name that begins with a dash can be given.

Unique prefixes of long options are accepted (`--js`). Options may follow the file operand. Of **--help** and **--version**, the first met wins.

# OPERANDS

FILE
: Optional; a utmp-format file to read instead of /var/run/utmp. `/var/log/wtmp` is the traditional alternative, but a wtmp file holds history rather than current state, so it lists every login record still of type 7 that was ever written. A single dash `-` is not standard input; it is treated as a file named `-`. At most one FILE may be given; a second operand is an error.

# INPUT

The file is read completely into memory before anything is printed. A trailing partial record is ignored. The record layout is that of Linux glibc on 64-bit systems; files in other formats (32-bit time_t layouts, BSD utmpx, systemd-only systems without a utmp file) are not understood and give no or wrong names.

# OUTPUT

Plain mode: names joined by one space, then a newline. If there are no users the output is empty (not even a newline). With **--json**, a single line of JSON ending in a newline. Standard error carries only usage diagnostics.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success, including "nobody logged in" and including a file that does not exist or cannot be read (see CAVEATS). |
| 1 | Invalid option, extra operand, or write error. |

# ENVIRONMENT

No environment variable is consulted.

# FILES

/var/run/utmp
: Default input; on most systems /var/run is a link to /run, so this is /run/utmp. It is maintained by login programs (login, sshd, getty, display managers). Some minimal or systemd-only systems do not keep it, in which case **users** prints nothing.

# EXAMPLES

Make a test file with three user processes (amy twice, zed once) and one dead record (type 8), then read it:

    python3 -c '
    import struct
    def rec(t,u):
        r=bytearray(384); struct.pack_into("<h",r,0,t); r[44:44+len(u)]=u.encode(); return bytes(r)
    open("utmp-sample","wb").write(rec(7,"zed")+rec(7,"amy")+rec(7,"amy")+rec(8,"old"))'
    $ users utmp-sample
    amy amy zed

The same data as JSON for a script:

    $ users --json utmp-sample
    {"users":["amy","amy","zed"],"count":3}

How many sessions are open:

    users --json | sed 's/.*"count":\([0-9]*\).*/\1/'

Unique names only:

    users | tr ' ' '\n' | sort -u

A file name beginning with a dash:

    users -- -odd-name

# DIAGNOSTICS

users: extra operand 'b'
: More than one file was given; keep one. Status 1.

users: unrecognized option '--json=1'
: **--json** takes no value. Status 1.

users: invalid option -- 'x'
: The command has no short options. Status 1.

There is no "cannot open FILE" message: see below.

# TROUBLESHOOTING

"users prints nothing but I am logged in."
: Check `ls -l /var/run/utmp`. If it is missing or empty, your login method does not record sessions there (many Wayland/terminal-emulator sessions on systemd systems use logind only). Try `loginctl list-sessions`. A mistyped FILE also prints nothing and exits 0, so check the spelling.

"The same name appears several times."
: One entry per session is by design. Filter with `sort -u`.

"Garbage or names that look cut off."
: The file is not in the 384-byte glibc layout.

# CAVEATS

An unreadable or non-existent FILE is not reported. The output is empty (or the empty JSON object) and the exit status is 0, unlike GNU users which prints a diagnostic and fails. Scripts that need to tell "nobody" from "cannot read" should test the file first with `test -r FILE`.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/users --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "users invocation" (`info '(coreutils) users invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/users-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_users.sh`).

See docs/compatibility/users.md for details.

# LIMITATIONS

- GNU 9.7 is built with systemd and falls back to systemd-logind sessions when /var/run/utmp is absent (as on this WSL machine, where it prints the session user). logind's session files are private data and are not read, so without a utmp file this prints nothing.

# SEE ALSO

logname(1), whoami(1), who(1), id(1), utmp(5), docs/compatibility/users.md

# VERSION

This manual describes util-core 0.6.3.

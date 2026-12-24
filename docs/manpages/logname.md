# NAME

logname - print the name of the user who logged in to this session

# SYNOPSIS

    logname
    logname --help
    logname --version

# DESCRIPTION

**logname** prints the login name: the account the session was originally authenticated as, even after `su`, `sudo -s` or `setuid` changed the effective user. Compare with whoami(1), which reports the current effective user. After `su root`, **logname** still shows the original user while **whoami** shows `root`.

On Linux the session owner is recorded by the kernel in /proc/self/loginuid, set by the login program (PAM `pam_loginuid`) at login. **logname** reads that number and maps it to a name through /etc/passwd (and, for accounts not found there, the name service cache daemon nscd). It does not use the `LOGNAME` or `USER` variables, which any process can set to anything, and it does not use utmp or `getlogin(3)`.

```text
 /proc/self/loginuid --> number --> /etc/passwd (+ nscd) --> name
        |
        `-- missing, unreadable, unparsable or 4294967295 ("unset")
              --> "logname: no login name", status 1
```

# OPTIONS

--help
: Print usage and exit 0.

--version
: Print version and exit 0.

--
: Accepted, ignored.

Unique prefixes of long options work. There are no other options.

# OPERANDS

None; any operand is an "extra operand" error.

# OUTPUT

The login name and a newline on standard output. Standard input is not read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Name printed. |
| 1 | No login name could be determined, invalid option, extra operand or write failure. |

# ENVIRONMENT

LOGNAME, USER
: Not consulted. Changing them does not change the answer.

# FILES

/proc/self/loginuid
: The audit login uid of this process. The value 4294967295 (-1) means "never set". Linux only.

/etc/passwd
: Maps the uid to a name. The first line with that uid wins.

# EXAMPLES

    $ logname
    dakota

After `su` or `sudo -s`, logname keeps naming the user who logged in, while
whoami(1) names the new effective user.

Use the real operator in an audit log line from a script run by sudo:

    echo "$(date +%FT%T) $(logname) ran deploy as $(whoami)" >> /var/log/deploy.log

# DIAGNOSTICS

logname: no login name
: The process has no login session recorded. Common in containers, cron jobs, systemd services, `sshd` privilege-separated children, and user namespaces (reproduced with `bwrap --unshare-user --uid 4242 logname`). Fix: use whoami(1) or `id -un` if the effective user is what you want, or `${SUDO_USER:-$USER}` where you accept a spoofable variable. Status 1.

logname: extra operand 'x', logname: invalid option -- 'x'
: Usage errors; the command takes no operands. Status 1.

# TROUBLESHOOTING

"logname fails in my cron job or Docker container."
: No login session exists there, so /proc/self/loginuid is unset. This is expected; scripts must handle status 1.

"logname prints the wrong user after sudo."
: It prints who logged in, not who sudo ran as. Use whoami(1) for the effective user.

"logname prints a uid-based name that does not exist in /etc/passwd."
: Names that only exist in LDAP/NIS are found only if nscd answers; there is no NSS module support. Run `nscd` or add a local passwd entry.

# DIFFERENCES FROM GNU

GNU logname calls `getlogin()`, which can consult utmp and the controlling terminal. This implementation uses only /proc/self/loginuid (Linux) and will report "no login name" wherever that file does not exist.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/logname --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "logname invocation" (`info '(coreutils) logname invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/logname-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), logname, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/logname.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_logname.sh`).

See docs/compatibility/logname.md for details.

# LIMITATIONS

- The utmp fallback of getlogin() is not implemented, so a login known only to utmp is reported as `no login name`.

# SEE ALSO

whoami(1), users(1), id(1), docs/compatibility/logname.md

# VERSION

This manual describes util-core 0.7.0.

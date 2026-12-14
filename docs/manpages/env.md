# NAME

env - run a program in a modified environment, or print the environment

# SYNOPSIS

    env [OPTION]... [-] [NAME=VALUE]... [COMMAND [ARG]...]
    env [OPTION]...                         (print the environment)
    env --help
    env --version

# DESCRIPTION

Every Unix process carries an **environment**: a list of `NAME=value` strings (`PATH`, `HOME`, `LANG`, `TERM`, `http_proxy`, ...) that it inherits from its parent and passes on to its children. **env** builds a modified copy of its own environment and then runs COMMAND with it, or, when no COMMAND is given, prints the resulting environment.

Typical uses:

* run a program with an extra or changed variable for one invocation only: `env LANG=C sort file`;
* run a program with a cleaned environment to make a build or test reproducible: `env -i PATH=/usr/bin make`;
* remove a variable: `env -u http_proxy curl ...`;
* print what the environment looks like, with `NUL` separators if needed (**-0**) or as JSON (**--json**);
* run a command in another directory (**-C**), under another `argv[0]` name (**-a**), or with changed signal handling (**--ignore-signal**, **--block-signal**, **--default-signal**);
* write portable `#!` lines that pass several arguments: `#!/usr/bin/env -S python3 -u` (**-S**).

COMMAND is looked up using the PATH of the modified environment, the one COMMAND will receive: after `env -i`, with PATH unset, the default `/bin:/usr/bin` is searched. COMMAND replaces env in the same process (exec), so the PID is the same and signals go straight to COMMAND. A shell built-in or function cannot be run; use `env sh -c '...'`.

```text
 inherited environment
        |
        |-- "-" or -i ........ discard everything
        |-- --env0-from=FILE . add NUL-separated NAME=VALUE entries
        |-- -u NAME .......... remove NAME  (skipped after -i, unless
        |                      --env0-from adds entries)
        |-- NAME=VALUE ....... set operands, in order, before COMMAND
        v
 modified environment --> no COMMAND ? print it (-0 / --json) : exec COMMAND
```

# OPTIONS

-i, --ignore-environment
: Start with an empty environment: every inherited variable is dropped. Later **NAME=VALUE** operands and **--env0-from** entries are still added.

-
: A lone `-` as the first operand (after the options) means **-i**. Obsolete but widely used: `env - A=1 cmd`.

-u NAME, --unset=NAME
: Remove NAME from the environment. May be repeated. NAME must be non-empty and contain no `=`: otherwise `env: cannot unset 'A=B': Invalid argument`, status 125. Unsetting a variable that is not set is not an error. With **-i**, unsets are redundant (they are skipped unless **--env0-from** adds entries first, which then they remove).

NAME=VALUE
: (operand, not an option) Set NAME for COMMAND. Any number, in order, before the command; the first operand that does not contain `=` is the command. A later assignment overrides an earlier one. An empty NAME (`=x`) is ignored silently (this implementation cannot store it; GNU stores it).

--env0-from=FILE
: Add the entries of FILE, each `NAME=VALUE` terminated by a NUL byte. `-` is standard input. The file must be empty or end with NUL (`env: FILE: file must end with a NUL byte`). An entry without `=` or with an empty name is refused (`invalid variable specification`), whereas GNU on Unix passes it through. Typical source: `/proc/PID/environ` of another process, or `env -0` of another env. Applied after **-i** and before **-u** and the NAME=VALUE operands.

-0, --null
: When printing, end each `NAME=VALUE` with a NUL byte instead of a newline (safe for values with newlines). Not allowed with a COMMAND: `env: cannot specify --null (-0) with command`, status 125. Cannot be combined with **--json**.

--json
: With no COMMAND, print the resulting environment as one JSON object `{"NAME":"value",...}` (like `printenv --json`), after all changes have been applied. With a COMMAND, or with **-0**, it is a usage error (status 125). Not in GNU env.

-C DIR, --chdir=DIR
: Change the working directory to DIR before running COMMAND. Only the last **-C** counts, and it is applied after the environment is built. Requires a COMMAND (`must specify command with --chdir (-C)`). Failure: `env: cannot change directory to 'DIR': No such file or directory`, status 125. Relative COMMAND names containing `/` are then resolved against the new directory.

-a ARG, --argv0=ARG
: Run COMMAND with ARG as its `argv[0]` (the name it believes it was started as, used by multi-call programs and for `ps`). The program file looked up is still COMMAND. Requires a COMMAND.

-S STRING, --split-string=STRING
: Split STRING into separate arguments and insert them in place, then continue option parsing, so `env -S 'FOO=1 sh -c "echo $FOO"'` works as if typed out. This exists because a `#!` line passes everything after the interpreter as **one** word. Rules: blanks (space, tab, newline...) separate words; `'...'` is literal except `\\` and `\'`; `"..."` allows backslash escapes and `${NAME}` expansion; outside quotes `\_` is a separator and `\c` ends processing; escapes `\n \t \r \f \v`, `\\`, `\"`, `\'`, `\#`, `\$`; `#` at the start of a word begins a comment to the end of the string; `${NAME}` is replaced from the environment as built so far (an unset variable gives empty; only the braced form is supported, otherwise `only ${VARNAME} expansion is supported`). Errors (status 125): `no terminating quote in -S string`, `invalid backslash at end of string in -S`, `invalid sequence '\z' in -S`. In bash, single-quote the string so the shell does not expand `$`.

-v, --debug
: Print each processing step to standard error: `cleaning environ`, `setenv:   A=1`, `unset:    NAME`, `split -S:`, `chdir:`, `argv0:`, `executing: PROG` and each `arg[N]=`. Does not change behaviour. Repeating is accepted.

--block-signal[=SIG], --default-signal[=SIG], --ignore-signal[=SIG]
: Change how COMMAND starts: **block** adds the signal to its blocked mask, **default** resets to the default action, **ignore** sets it to be ignored (SIG_IGN, inherited through exec). SIG is a name (`INT`, `SIGINT`, `PIPE`) or a number; several may be separated by commas; an empty argument does nothing; with no `=SIG`, all signals that can be changed are affected. SIGKILL and SIGSTOP cannot be ignored or defaulted; real-time numbers 32 and 33 are reserved by libc (`failed to block signal 32: Invalid argument`). An unknown signal: `env: 'BOGUS': invalid signal`, status 125. The argument must be attached with `=`.

--list-signal-handling
: Print to standard error every signal whose handling is not the default, such as `PIPE (13): IGNORE`, as seen after applying the signal options. Output is stderr only; COMMAND still runs.

--help, --version
: Print usage or version to standard output, exit 0.

Options end at the first operand: after `COMMAND`, everything is its arguments. `--` ends options explicitly. Short options bundle (`-iv`). Long options may be abbreviated when unambiguous (`--ignore-e`).

# OPERANDS

[-] [NAME=VALUE]... [COMMAND [ARG]...]
: See above. A NAME=VALUE operand after COMMAND has begun is part of COMMAND's arguments. The first word that does not contain `=` starts the command. A command whose own name contains `=` cannot be run directly, because env reads it as an assignment (`env ./a=b` just sets a variable named `./a`); run it through `sh -c` or rename it.

# OUTPUT

With no COMMAND: the resulting environment, one `NAME=VALUE` per line (or NUL-terminated with **-0**, or JSON with **--json**), in the order the variables were stored, to standard output. With a COMMAND: nothing from env itself, except **-v** and **--list-signal-handling** lines on standard error; the command's own output follows.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Environment printed (no COMMAND) or help/version, or COMMAND exited 0. |
| 125 | env itself failed: invalid option, bad **-u** name, bad **-S** string, unreadable **--env0-from**, **-C** failure, option conflicts, write error. |
| 126 | COMMAND was found but could not be invoked (permission denied, not executable, directory). |
| 127 | COMMAND was not found. |
| other | The exit status of COMMAND (env is replaced by it). |

# ENVIRONMENT

env is about the environment; the only variable it uses itself is PATH (of the modified environment) to find COMMAND, default `/bin:/usr/bin` if PATH is not set.

# EXAMPLES

Print selected effects (using printenv(1) as the program):

    $ env FOO=baz printenv FOO
    baz
    $ env -u FOO printenv FOO; echo $?
    1

Clean room:

    $ env -i A=1 B=2 printenv
    A=1
    B=2
    $ env - A=1 printenv         # same as -i

Reproducible build and test runs:

    env -i HOME="$HOME" PATH=/usr/bin:/bin LANG=C make test

NUL-separated listing, safe in pipelines:

    env -0 | sort -z | tr '\0' '\n'

JSON:

    $ env -i A=1 --json
    {"A":"1"}

Change directory and `argv[0]`:

    $ env -C /tmp pwd
    /tmp
    $ env -a myname sh -c 'echo $0'
    myname

Environment from a file (e.g. saved with `env -0 > saved.env0`):

    printf 'X=1\0Y=two words\0' > e0
    env -i --env0-from=e0 printenv

Signals:

    $ env --ignore-signal=INT sh -c 'grep SigIgn /proc/self/status'
    SigIgn:	0000000000000002
    $ env --list-signal-handling --ignore-signal=PIPE true
    PIPE       (13): IGNORE

Split string and shebang scripts (the file ./hello below must be executable):

    $ env -S 'echo ${HOME} "x  y" z # comment'
    /home/me x  y z
    #!/usr/bin/env -S sh -c 'echo "script: $0, args: $@"' --

Trace:

    $ env -v -i A=1 true
    cleaning environ
    setenv:   A=1
    executing: true
       arg[0]= 'true'

# DIAGNOSTICS

env: 'nonexistent': No such file or directory
: COMMAND not found in PATH. Status 127. If the name contains spaces (`env 'echo x'`) the extra hint `env: use -[v]S to pass options in shebang lines` is printed: the whole string was taken as one name. Use `env -S 'echo x'`.

env: '/etc/passwd': Permission denied
: Not executable. Status 126.

env: cannot specify --null (-0) with command / cannot specify --json with command
: These print the environment, so they conflict with running a command. Status 125.

env: must specify command with --chdir (-C) / with --argv0 (-a)
: Add a COMMAND. Status 125.

env: cannot unset 'A=B': Invalid argument
: **-u** takes a bare name. Status 125.

env: cannot change directory to '/nonexist': No such file or directory
: **-C** target missing or not accessible. Status 125.

env: cannot read 'FILE': No such file or directory; env: FILE: file must end with a NUL byte
: **--env0-from** problems. Status 125.

env: no terminating quote in -S string; invalid sequence '\z' in -S; only ${VARNAME} expansion is supported, error at: ${
: **-S** syntax. Status 125.

env: 'BOGUS': invalid signal
: Bad name for a signal option. Status 125.

# TROUBLESHOOTING

"The variable I set is not seen by the command."
: `FOO=1 env cmd` and `env FOO=1 cmd` are equivalent, but `env cmd FOO=1` passes FOO=1 as an argument. NAME=VALUE must precede COMMAND.

"After env -i the program cannot find libraries or says 'command not found'."
: PATH, HOME, LD_LIBRARY_PATH and others were removed. Re-add what is needed: `env -i PATH="$PATH" HOME="$HOME" cmd`.

"My shebang line `#!/usr/bin/env python3 -u` fails."
: Linux hands `python3 -u` to env as a single word. Use `#!/usr/bin/env -S python3 -u`.

"Variable has no effect inside sh -c."
: Quote correctly; in `env A=1 sh -c "echo $A"` the calling shell expands `$A` first. Use single quotes.

# SECURITY CONSIDERATIONS

Variables such as LD_PRELOAD, LD_LIBRARY_PATH and PATH decide which code a program loads. Use `env -i` with an explicit PATH to run helpers from a controlled environment. The printed environment may include secrets (tokens, passwords); avoid logging it. `--env0-from` trusts its file: do not read it from untrusted locations.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/env --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "env invocation" (`info '(coreutils) env invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/env-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), env, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/env.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_env.sh`).

See docs/compatibility/env.md for details.

# LIMITATIONS

- `NAME=VALUE` with an empty NAME is ignored (the environment map cannot hold it); GNU stores it.
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

printenv(1), nice(1), nohup(1), timeout(1), stdbuf(1), execve(2), environ(7), docs/compatibility/env.md

# VERSION

This manual describes util-core 0.6.3.

# NAME

printenv - print all or part of the environment

# SYNOPSIS

    printenv [OPTION]... [VARIABLE]...
    printenv --json [VARIABLE]...
    printenv --help
    printenv --version

# DESCRIPTION

**printenv** shows the environment variables that were handed to it by its parent process. With no operands it lists every variable as `NAME=value`. With one or more VARIABLE operands it prints only the **values** of those variables, one per line, without the name. This is the right tool for shell scripts that need to read a variable's value from a program that cannot use shell syntax (for example from `env -i`, `xargs`, `find -exec`, a makefile) and for debugging what a process actually inherited: `PATH`, `HOME`, `LANG`, `LD_LIBRARY_PATH`, proxy settings and so on.

Only variables in the inherited environment are known. Unexported shell variables are invisible to **printenv**; they must be `export`ed first. An empty value is printed as an empty line, and a variable that is set but empty counts as found.

# OPTIONS

-0, --null
: End each output line with a NUL byte instead of a newline. Needed when values or names may contain newlines. Pairs with `xargs -0`, `sort -z`, `while IFS= read -r -d ''`. Cannot be combined with **--json**.

--json
: Print one JSON object instead of text. With no operands: every variable (`{"NAME":"value",...}`). With operands: only those variables that exist, as `"NAME":"value"` members, in operand order. Missing names are omitted (but still make the exit status 1). The object is followed by a newline. Strings are JSON-escaped. Not in GNU printenv.

--help
: Print usage and exit 0.

--version
: Print version and exit 0.

--
: End of options; the remaining words are variable names even if they start with `-`.

Short options can be combined (only -0 exists). Long options accept unique prefixes (`--nu`, `--js`). Option parsing stops at the first word that does not start with `-`; options after the first variable name are treated as names.

# OPERANDS

VARIABLE
: Name of a variable. It is matched exactly and case-sensitively. An operand containing `=` never matches (so `printenv A=1` reports a miss even if A is 1), as in GNU. The same name given twice prints twice.

# OUTPUT

Without operands, one `NAME=value` per line, in the order the environment was received (observed: `Z=1 A=2 M=3` is listed in that order, not sorted). With operands, values only, in operand order, skipping names that are not set. Values are written as raw bytes without escaping.

Standard output is flushed at exit; a write error is status 2.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | No operands, or all named variables were set. |
| 1 | At least one named variable is not set. The found ones are still printed. |
| 2 | Invalid option, **--json** combined with **-0**, or a write error. |

# ENVIRONMENT

This command reports the environment; it does not change its own behaviour from any variable.

# EXAMPLES

All variables of a clean environment, to see what `env -i` leaves:

    $ env -i A=1 B='x y' EMPTY= printenv
    A=1
    B=x y
    EMPTY=

Read single values and check for missing ones:

    $ env -i A=1 printenv A B; echo $?
    1
    1

NUL-terminated for safe parsing:

    env -i A=1 B=2 printenv -0 A B | od -c      # 1 \0 2 \0

JSON for programs:

    $ env -i A=1 'Q=a"b' printenv --json
    {"A":"1","Q":"a\"b"}
    $ env -i A=1 printenv --json A Z; echo $?
    {"A":"1"}
    1

Test whether a variable is set, even if empty:

    if printenv EDITOR >/dev/null; then echo "EDITOR is set"; fi

Option-looking variable name:

    printenv -- -weird

# DIAGNOSTICS

printenv: --json cannot be combined with -0
: Choose one. Status 2.

printenv: invalid option -- 'x'
: Only -0 exists. Status 2. Use `--` before names that begin with a dash.

printenv: unrecognized option '--foo'
: See **OPTIONS**. Status 2.

There is no message for unset variables: only the exit status 1 reports them.

# TROUBLESHOOTING

"printenv NAME prints nothing and returns 1."
: NAME is not exported to this process. In a shell, `export NAME`. If the name was typed `NAME=value` drop the `=value`. Check spelling and case.

"I get the whole environment when I wanted one variable."
: No operand reached the command, for example because a shell variable that holds the name was empty. Quote and check.

"printenv shows a variable that my shell does not."
: Variables inherited from the parent can have names a shell cannot use (with dots or dashes). They are shown but cannot be read as `$name`.

# DIFFERENCES FROM GNU

Output order of the full listing follows the received environment as observed; GNU prints the raw environ block in order too. **--json** is an extension. Errors use status 2 as in GNU printenv.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/printenv --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "printenv invocation" (`info '(coreutils) printenv invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/printenv-invocation.html). POSIX does not specify `printenv`. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_printenv.sh`).

See docs/compatibility/printenv.md for details.

# LIMITATIONS

- Environment order is the order given by the process environment map (insertion order); verified identical to GNU for `env -i A=1 B=2`.
- --help text is shorter than GNU's.

# SEE ALSO

env(1), pwd(1), xargs(1), docs/compatibility/printenv.md

# VERSION

This manual describes util-core 0.6.3.

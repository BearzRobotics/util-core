# NAME

test, [ - check file types and compare values (conditional expressions)

# SYNOPSIS

    test EXPRESSION
    test
    [ EXPRESSION ]
    [ ]
    [ --help | --version ]

# DESCRIPTION

**test** evaluates a conditional expression and reports the result only through its **exit status**: 0 for true, 1 for false, 2 for a malformed expression. It prints nothing for a result. It is the basis of `if`, `while` and `&&` / `||` tests in shell scripts: does a file exist, is it a directory, is a string empty, are two numbers equal, is one file newer than another.

The same program is installed under two names. Called as `[`, it requires a final argument `]` (which is only decoration, so that `[ -f x ]` reads like syntax) and, unlike `test`, treats `--help` and `--version` as options when they are the only argument. As `test`, those words are ordinary strings (and `test --help` is true because the string is non-empty). Shells normally provide `test` and `[` as built-ins, which behave slightly differently (for example `-v`, `==`, `[[ ]]` are shell extensions); this page describes the program that runs when called by path (`/usr/bin/test`), through `env`, `find -exec`, `xargs`, `timeout`, or in `make` recipes.

**All words are arguments.** Operators and operands must be separate words (`test a = b`, not `test a=b`, which is the one-word string `a=b` and is true). Characters special to the shell (`( ) < > ! &`) must be quoted or escaped.

# EXPRESSIONS

Evaluation depends on the number of arguments, following POSIX for up to four arguments and the full grammar for more.

## Strings

| Expression | True if |
|---|---|
| `-n STRING` | the length of STRING is non-zero |
| `-z STRING` | the length of STRING is zero |
| `STRING` | STRING is not empty (same as `-n STRING`) |
| `S1 = S2`, `S1 == S2` | the strings are equal (bytewise) |
| `S1 != S2` | the strings differ |
| `S1 < S2`, `S1 > S2` | S1 sorts before / after S2, compared bytewise (C locale rules). Quote the `<` and `>` from the shell. |

## Integers

`INT1 -eq INT2`, `-ne`, `-lt`, `-le`, `-gt`, `-ge`. Operands are decimal integers of any size with an optional sign (`007` equals `7`, `99999999999999999999 -gt 1` is true). Non-integers give `test: invalid integer 'x'` and status 2. `-l STRING` may be used in place of an integer and stands for the length of STRING (`test -l abc -eq 3`).

## Files

| Expression | True if |
|---|---|
| `-e FILE` | FILE exists (any type) |
| `-f FILE` | FILE exists and is a regular file |
| `-d FILE` | FILE exists and is a directory |
| `-L FILE`, `-h FILE` | FILE exists and is a symbolic link (not followed; a dangling link is true) |
| `-b FILE`, `-c FILE` | block special, character special device |
| `-p FILE`, `-S FILE` | named pipe (FIFO), socket |
| `-s FILE` | exists and has size greater than zero |
| `-r FILE`, `-w FILE`, `-x FILE` | the current user may read, write, execute (or search a directory); uses the effective user ID's access check |
| `-O FILE`, `-G FILE` | owned by the effective user ID, effective group ID |
| `-u FILE`, `-g FILE`, `-k FILE` | set-user-ID, set-group-ID, sticky bit set |
| `-N FILE` | modified since it was last read (access time not later than modification time) |
| `-t FD` | file descriptor number FD is open on a terminal (`test -t 1` is true when standard output is a terminal). A non-numeric FD is "invalid integer". |
| `F1 -nt F2` | F1 is newer than F2 (modification time); true if F1 exists and F2 does not |
| `F1 -ot F2` | F1 is older than F2; true if F2 exists and F1 does not |
| `F1 -ef F2` | same device and inode, that is, the same file (hard links, or a symlink to it) |

Except for `-L` and `-h`, file tests follow symbolic links. A missing file makes every test false (not an error).

## Combining

| Expression | Meaning |
|---|---|
| `( EXPR )` | grouping; quote the parentheses |
| `! EXPR` | negation |
| `EXPR1 -a EXPR2` | and |
| `EXPR1 -o EXPR2` | or |

`-a` has higher precedence than `-o`; `!` binds tighter than both. The binary `-a`/`-o` forms are ambiguous (`test ! -f a -a b` and the like depend on argument counts), and are marked obsolescent by POSIX. Prefer `test EXPR1 && test EXPR2` and `test EXPR1 || test EXPR2`.

## Argument-count rules

```text
 0 args:  false
 1 arg:   true if the string is non-empty        (even "-f", "(" or "!")
 2 args:  "! X" is true if X is empty; "-op X" is a unary test;
          otherwise "missing argument" error
 3 args:  "A op B" binary test, else "! two-arg-expr", else "( A )",
          else "-a"/"-o" expression, else "binary operator expected"
 4 args:  "! three-arg", "( two-arg )", else the general grammar
 5+ args: general grammar: -o  >  -a  >  !  >  ( )  >  primaries
```

Consequences: `test -f` is true (a one-word string); `test ! x` is false; `test 1 -a 0` is true because both are non-empty strings; `test = = =` is true (string equality of "=" and "="). Always quote variables: `[ -n "$v" ]`, never `[ -n $v ]`, because an empty unquoted `$v` disappears and changes the argument count.

# OPTIONS

--help
: Print usage to standard output and exit 0. Recognised only for `[`, and only as the sole argument. (`test --help` is true because the word is a non-empty string.)

--version
: Print version information, exit 0. Same rules as **--help**.

There are no other options. Every other argument is part of the expression, even ones starting with a dash.

# OPERANDS

Words of the expression (and, for `[`, the closing `]`). Words are not subject to globbing or word splitting by the program. `-` is not stdin.

# OUTPUT

None. The result is only the exit status. Syntax errors print a diagnostic on standard error. Standard input is not read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | EXPRESSION is true. |
| 1 | EXPRESSION is false, or there is no expression. |
| 2 | Syntax error or invalid integer; also `[` without closing `]`. |

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

Strings and numbers:

    test -n "$name" && echo "name is set"
    [ "$a" = "$b" ] || echo "different"
    [ "$count" -ge 10 ] && echo "ten or more"

Files:

    [ -f /etc/passwd ] && echo "regular file"
    [ -d "$dir" ] || mkdir -- "$dir"
    [ -s log.txt ] || echo "log is empty or missing"
    [ -L "$p" ] && echo "symbolic link (even if dangling)"
    [ -x ./script.sh ] && ./script.sh

Compare files:

    [ build/app -nt src/main.c ] || make
    [ a/file -ef b/file ] && echo "same file"

Combinations (the first is preferred):

    [ -r "$f" ] && [ -w "$f" ]
    [ -r "$f" -a -w "$f" ]
    [ ! -e "$f" ]

Is standard output a terminal?

    [ -t 1 ] && echo "interactive"

Examples whose results come from the argument-count rules:

    $ test -f; echo $?              # one argument: non-empty string
    0
    $ test 007 -eq 7; echo $?
    0
    $ test x -eq 1; echo $?
    test: invalid integer 'x'
    2

Used as `[`:

    $ [ 1 -eq 1 ]; echo $?
    0
    $ [ 1 -eq 1; echo $?
    [: missing ']'
    2

# DIAGNOSTICS

test: invalid integer 'x'
: A numeric operator got something that is not a decimal integer (or `-t` got a non-number). Check variables are set and numeric; use `[ "${n:-0}" -gt 5 ]`. Status 2.

test: 'a': binary operator expected
: Three or more arguments where the middle word is not an operator, for example from an unquoted variable that expanded to several words, or `=` forgotten. Quote variables. Status 2.

test: '-v': unary operator expected
: An unknown unary operator such as bash's `-v`, `-R`. Not supported here. Status 2.

test: missing argument after '='
: An operator at the end (`test a =`) or a variable that expanded to nothing. Status 2.

test: extra argument 'x'
: The expression ended but words remain. Status 2.

test: ')' expected, found 'x' / test: ')' expected
: Unbalanced parentheses. Status 2.

[: missing ']'
: The program was called as `[` without the final `]`. The prefix is the program name (`[`). Status 2.

# TROUBLESHOOTING

"[ $x = y ] says 'unary operator expected' or 'binary operator expected'."
: `$x` was empty or had spaces and was not quoted. Write `[ "$x" = y ]`.

"[ -f $file ] is always true when $file is empty."
: With an empty unquoted `$file` the command is `[ -f ]`, the one-argument form, true. Quote it.

"test -e does not see a broken symlink."
: `-e` follows links; use `-L` for the link itself.

"-a and -o do strange things with variables that look like operators."
: Use `&&` and `||` between separate tests.

"[ a == b ] works in bash but fails elsewhere."
: `==` works here too, but POSIX only defines `=`; prefer `=`.

"-r and -w say yes but writing fails."
: These check permission bits and ownership for the effective user; read-only file systems, ACLs, and attributes such as immutable are not taken into account.

# DIFFERENCES FROM GNU

Follows GNU test 9.7. `-v` and `-R` (bash extensions) are rejected as GNU does. `[ --version` prints the util-core banner.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/test --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "test invocation" (`info '(coreutils) test invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/test-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), test, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/test.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_test.sh`).

See docs/compatibility/test.md for details.

# LIMITATIONS

- `-v` and `-R` (bash extensions) are not GNU test operators and are rejected as GNU does.
- `[ --version` prints a util-core banner instead of GNU's.

# SEE ALSO

expr(1), find(1), true(1), false(1), sh(1), docs/compatibility/test.md

# VERSION

This manual describes util-core 0.7.0.

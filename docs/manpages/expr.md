# NAME

expr - evaluate expressions (arithmetic, comparison, string and regular-expression operations)

# SYNOPSIS

    expr EXPRESSION
    expr --help
    expr --version

# DESCRIPTION

**expr** evaluates one expression that is made up of its command-line arguments and prints the result on standard output. Each operator, operand and parenthesis is a **separate argument**, so `expr 2 + 3` works and `expr 2+3` just prints `2+3`. It is an old tool of Bourne-shell scripts for integer arithmetic (`expr $i + 1`), string length and substring operations, and matching a string against a regular expression (`expr "$file" : '.*\.txt$'`). Modern shells have `$((...))` and `${#var}` built in, but expr remains in use in portable scripts and Makefiles.

Properties worth knowing:

* Integers have arbitrary size: `expr 99999999999999999999 + 1` prints `100000000000000000000`.
* Comparisons are numeric when both sides look like integers (an optional minus sign and digits), otherwise they are string comparisons by bytes.
* The result is "null" if it is an empty string or the number `0`, which makes the exit status 1 (see EXIT STATUS), so `expr` can be used directly as a test in `if`.
* Characters special to the shell (`* ( ) | & < > =` and `\`) must be quoted or escaped: `expr 2 '*' 3`, `expr '(' 1 + 2 ')' '*' 3`.

# EXPRESSIONS

Operators, in increasing order of precedence (lowest first); operators of equal precedence group left to right:

| Expression | Value |
|---|---|
| `ARG1 \| ARG2` | ARG1 if it is neither null nor 0, otherwise ARG2 |
| `ARG1 & ARG2` | ARG1 if neither argument is null or 0, otherwise 0 |
| `ARG1 < ARG2` `<=` `=` `==` `!=` `>=` `>` | 1 if the comparison is true, else 0. `==` is a synonym for `=`. |
| `ARG1 + ARG2` `ARG1 - ARG2` | integer sum, difference |
| `ARG1 * ARG2` `ARG1 / ARG2` `ARG1 % ARG2` | integer product, quotient (truncated toward zero), remainder |
| `STRING : REGEXP` | anchored match, see below |
| `match STRING REGEXP` | same as `STRING : REGEXP` |
| `substr STRING POS LENGTH` | substring of STRING starting at POS (counted from 1) of at most LENGTH characters; empty if POS is 0 or beyond the end |
| `index STRING CHARS` | position in STRING of the first character that is any of CHARS, or 0 |
| `length STRING` | number of characters in STRING |
| `+ TOKEN` | TOKEN as a plain string, even if it is a keyword (`match`, `length`) or operator |
| `( EXPRESSION )` | the value of EXPRESSION |

```text
 low   |    &          (and, or: value of one argument or 0)
  ^    |  < <= = == != >= >
  |    |  + -
  |    |  * / %
 high  |  :  match  substr  index  length  +TOKEN  ( )
```

A negative number such as `-5` works as an operand (`expr -5 + 3` prints `-2`).

## Pattern matching (STRING : REGEXP)

REGEXP is a POSIX **basic** regular expression (BRE) that is **anchored at the start of STRING**, as if it began with `^`; it need not match the whole string. Use `.*` to skip a prefix. In BRE, groups are `\( \)`, repetition intervals `\{m,n\}`, alternation is not available as `|` but GNU's `\|` is accepted; `*`, `.`, `[...]` and back-references (`\1`) work. A `*` at the start of the expression is a literal star.

* If REGEXP contains a `\( \)` group, the value is the text matched by the first group, or an empty string when there is no match.
* Without a group the value is the number of characters matched, or 0 when there is no match.

The comparison of characters uses the locale: in a UTF-8 locale (LC_ALL, LC_CTYPE or LANG naming UTF-8) `.` matches one character, `length` counts characters, and `substr` counts characters; in the C locale it counts bytes. Byte-wise order is used for string comparison.

# OPTIONS

--help
: Print usage to standard output and exit 0. Only when it is the sole argument.

--version
: Print version, exit 0. Only when it is the sole argument.

--
: If first, ignored, so that `expr -- -5 + 3` can start with an operand beginning with `-`.

There are no other options. Every other argument, including those starting with a dash, is part of the expression. Note that `expr --help` is special only alone: `expr 1 --help` is a syntax error.

# OPERANDS

EXPRESSION
: One or more arguments forming the expression. At least one is required (`expr: missing operand`, status 2). Whitespace inside an argument is kept (`expr 'a b' : 'a b'` is 3). An empty argument is the empty string.

# OUTPUT

The value and a newline on standard output. For a null result this is `0` or an empty line. Diagnostics go to standard error. Standard input is never read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The expression is neither null nor 0. |
| 1 | The expression is null or 0 (the value is still printed). |
| 2 | Invalid expression: syntax error, non-integer argument to an arithmetic operator, division by zero, invalid regular expression, missing operand. |
| 3 | Write error on standard output (the GNU "internal error" status). |

A status of 1 is not an error. In `set -e` scripts, use `expr ... || true` or `if expr ...; then`.

# ENVIRONMENT

LC_ALL, LC_CTYPE, LANG
: Searched in this order. If UTF-8 is named, `length`, `substr`, `index`, and the regular-expression `.` and bracket expressions work on characters; otherwise on bytes.

# EXAMPLES

Arithmetic (all separate arguments, `*` quoted):

    $ expr 2 + 3
    5
    $ expr 7 / 2
    3
    $ expr 7 % 3
    1
    $ expr 7 - 10
    -3
    $ expr 2 '*' 3
    6
    $ expr '(' 1 + 2 ')' '*' 3
    9

Counter in a shell loop:

    i=0; while [ "$i" -lt 3 ]; do i=$(expr "$i" + 1); echo "$i"; done

Comparison, then use in `if` (status 0 when true):

    $ expr 10 '<' 9
    0
    $ if expr "$a" '>' "$b" >/dev/null; then echo bigger; fi

Strings:

    $ expr length hello
    5
    $ expr substr hello 2 3
    ell
    $ expr index hello lo
    3
    $ expr match hello 'hel'
    3

Regular expressions:

    $ expr hello : 'h.*o'
    5
    $ expr hello : '\(h.\)l'
    he
    $ expr hello : 'e'
    0
    $ expr "report.txt" : '.*\.\(.*\)$'
    txt

Default values with `|`:

    name=$(expr "$1" '|' "unnamed")

Quote a word that could be an operator:

    $ expr + match
    match

Big numbers:

    $ expr 99999999999999999999 + 1
    100000000000000000000

# DIAGNOSTICS

expr: missing operand
: Called with no arguments. Status 2.

expr: syntax error: missing argument after '+'
: The expression ends after an operator, or the keyword `length` has no operand. Add the operand. Status 2.

expr: syntax error: unexpected argument '2'
: Two operands in a row (`expr 1 2`), or operands left over. Typical when a shell expanded `*` to file names (always quote it) or when `+ TOKEN` is followed by more words. Status 2.

expr: syntax error: expecting ')' after '1'
: Unbalanced parenthesis. Also `expecting ')' instead of ...`, and `unexpected ')'`. Status 2.

expr: non-integer argument
: An arithmetic operator (`+ - * / %`) got text, such as `expr abc + 1`, or `1.5 + 1` (decimals are not supported). Status 2.

expr: division by zero
: `/` or `%` with 0 on the right. Status 2.

expr: Unmatched ( or \(   /   expr: Unmatched \{
: Invalid regular expression on the right of `:`. Status 2.

# TROUBLESHOOTING

"expr 2+3 prints 2+3."
: One argument is a string, not an expression. Write `expr 2 + 3`.

"expr 2 * 3 gives a syntax error."
: The shell expanded `*`. Write `expr 2 '*' 3` or `expr 2 \* 3`.

"My script stops after a null expr result."
: Status 1 for `0` or empty. Use `|| true`, or use `$(( ))` where portable.

"expr 1 = 1.0 prints 0."
: `1.0` is not an integer, so the comparison is on strings and they differ. Compare numbers as integers.

"Match always prints 0."
: The regular expression is anchored at the start, so `expr hello : 'ell'` is 0. Use `'.*ell'`.

# DIFFERENCES FROM GNU

Results and exit statuses follow GNU expr 9.7. Arguments of arbitrary size and the locale behaviour work as described above; regular expressions use the library's own POSIX engine rather than glibc's (see LIMITATIONS).

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/expr --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "expr invocation" (`info '(coreutils) expr invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/expr-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), expr, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/expr.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_expr.sh`).

See docs/compatibility/expr.md for details.

# LIMITATIONS

- Regex errors are classified into glibc's common messages (unmatched parenthesis, bracket, brace; bad range end; invalid back reference; trailing backslash); other bad patterns say `Invalid regular expression`. A range written with a collating symbol that runs backwards (`[[.z.]-a]`) is refused; GNU takes it as empty.
- Matching is leftmost-longest, but a repeated group that can match nothing (`\(a*\)*`, `\(a*\)\+`, `\(a*\)\{1,2\}`) captures that last empty repetition; GNU reports the last non-empty one. This is the regex package's doing.
- Locale is C only: lengths and indexes count bytes.

# SEE ALSO

test(1), printf(1), sed(1), grep(1), docs/compatibility/expr.md

# VERSION

This manual describes util-core 0.6.3.

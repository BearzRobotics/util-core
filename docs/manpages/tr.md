# NAME

tr - translate, squeeze or delete characters

# SYNOPSIS

    tr [-cCdst] STRING1 [STRING2]
    tr --help | --version

# DESCRIPTION

**tr** copies standard input to standard output while changing bytes. It has three jobs, which can be combined:

* **translate** (map) each byte of STRING1 to the corresponding byte of STRING2: lowercase to uppercase, ROT13, `\n` to space, "replace characters";
* **delete** (-d) the bytes of STRING1: strip digits, remove carriage returns, "remove characters";
* **squeeze** (-s) runs of the same byte down to a single copy: collapse repeated spaces, "squeeze blanks".

tr reads only standard input and always writes standard output; it takes no file names. To transform a file write `tr ... < file > new`.

    stdin --> [ delete (-d) ] --> [ translate STRING1 -> STRING2 ] --> [ squeeze (-s) ] --> stdout
               bytes in SET1        mapping, last byte pads            runs of bytes in
               (complemented if -c) short STRING2                      the *last* set

Characters are bytes: this implementation works in the C locale. Ranges, classes and the complement are defined over byte values 0-255 in ascending order. Multibyte characters (UTF-8) are treated as separate bytes, so `tr é e` does not do what it says.

# CONVENTIONS

STRING1 and STRING2 are *sets* described by these constructs, which may be mixed:

| Syntax | Meaning |
|---|---|
| `abc` | the literal bytes a, b, c |
| `a-z` | range (ascending byte values); a reversed range `z-a` is an error |
| `[:alpha:]` ... | class: alnum alpha blank cntrl digit graph lower print punct space upper xdigit |
| `[=c=]` | equivalence class of the single byte c (just c in the C locale) |
| `[c*N]` | N copies of c (N is a decimal count); `[c*]` fills (STRING2 only) |
| `\NNN` | byte with octal value NNN (1 to 3 digits) |
| `\a \b \f \n \r \t \v \\` | bell, backspace, form feed, newline, CR, TAB, VT, backslash |

Always quote operands in the shell: `'[:lower:]'`, `'a-z'`, `'\n'`. A leading `-` in an operand must be preceded by `--` (`tr -- '-' _`). A trailing unescaped backslash is taken literally with the warning `an unescaped backslash at end of string is not portable`. Options must come before the operands (`tr -s a-z -d` treats `-d` as STRING2).

# OPTIONS

-c, -C, --complement
: Use the complement of STRING1: every byte value not in STRING1, in ascending order. With translation, STRING2 maps the complement set in that order, usually padded with its last byte (`tr -c a-z _`).

-d, --delete
: Delete the bytes of STRING1 instead of translating. Takes one operand, unless **-s** is also given (then STRING2 names the bytes to squeeze).

-s, --squeeze-repeats
: Replace each run of a repeated byte by one occurrence. The set squeezed is the *last* operand: STRING2 if given (after translation), else STRING1.

-t, --truncate-set1
: When translating, first cut STRING1 to the length of STRING2, instead of padding STRING2 with its last byte. `tr -t abc xy` maps a to x, b to y and leaves c alone.

--help, --version
: Print help or version, exit 0, to standard output.

## Option interactions and precedence

| Operands | Options | Behavior |
|---|---|---|
| 2 | none | translate STRING1 to STRING2 (a short STRING2 is padded with its last byte; an empty STRING2 is an error) |
| 2 | -t | like above, but STRING1 is truncated to STRING2's length |
| 1 | -d | delete bytes in STRING1 |
| 1 | -s | squeeze bytes in STRING1 |
| 2 | -s | translate, then squeeze bytes in STRING2 |
| 2 | -d -s | delete bytes in STRING1, then squeeze bytes in STRING2 |
| 1 | none | error: two strings must be given |
| 2 | -d | error: extra operand |

* **-c** applies to STRING1 only (and to STRING1 for **-d** and **-s**-only forms).
* **-t** has no effect unless translating.
* Short options may be combined (`-cd`, `-cs`, `-ds`).

# OPERANDS

STRING1
: The first set; always required.

STRING2
: The second set; required when translating and when both deleting and squeezing; not allowed with **-d** alone. `[:upper:]`/`[:lower:]` are the only classes allowed in STRING2 when translating, and they must line up with a matching class in STRING1. `[=c=]` may not appear in STRING2. At most one `[c*]` fill construct may appear, and not in STRING1.

# INPUT

Standard input only, as raw bytes: no line orientation, NUL bytes are ordinary data. When there is no input, nothing is written. A read error stops processing: `tr: read error: ...`.

# OUTPUT

Standard output
: The transformed bytes, streamed as they are read; same length as input except for **-d** and **-s**.

Standard error
: `tr:` diagnostics and the two warnings (trailing backslash, ambiguous octal escape).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage or operands, read error, or write error. |

# ENVIRONMENT

None. Locale variables are ignored; classes and ranges are byte-based.

# EXAMPLES

Run with `h` = `Hello, World 123`:

    $ tr a-z A-Z < h
    HELLO, WORLD 123
    $ tr '[:lower:]' '[:upper:]' < h
    HELLO, WORLD 123

Delete digits; keep only digits (complement + delete):

    $ tr -d '0-9' < h
    Hello, World
    $ tr -cd '0-9\n' < h
    123

Squeeze runs of spaces:

    $ echo 'a   b    c' | tr -s ' '
    a b c

One word per line (translate every non-letter into newline, squeezed):

    $ echo 'foo, bar; baz' | tr -cs 'a-z' '\n'
    foo
    bar
    baz

ROT13, and padding of a short STRING2:

    $ echo hello | tr a-z n-za-m
    uryyb
    $ echo abcd | tr a-c x
    xxxd

Truncate STRING1 instead of padding:

    $ echo aabbcc | tr abc xy
    xxyyyy
    $ echo aabbcc | tr -t abc xy
    xxyycc

Repeat construct (`[c*N]`):

    $ echo abcd | tr abc '[x*]'      # fill: pad STRING2 with x
    xxxd
    $ echo cccxx | tr '[c*3]x' y     # [c*3] in STRING1 = ccc
    yyyyy

Convert DOS line endings, join lines, remove non-printable bytes:

    tr -d '\r' < dos.txt > unix.txt
    tr '\n' ' ' < list.txt
    tr -cd '[:print:]\n' < messy.txt

A dash as a literal:

    tr -- '-' '_' <<< 'a-b'        # a_b

# DIAGNOSTICS

tr: missing operand
: No strings given. Followed by `Try 'tr --help' for more information.` Exit 1.

tr: missing operand after 'a'
: Translation needs two strings (`Two strings must be given when translating.`), and **-d -s** also needs two (`... when both deleting and squeezing repeats.`).

tr: extra operand 'b'
: Too many operands. With **-d** alone the message adds `Only one string may be given when deleting without squeezing repeats.`

tr: range-endpoints of 'z-a' are in reverse collating sequence order
: Write ranges low to high.

tr: invalid character class 'foo'
: Use one of the class names in CONVENTIONS, inside `[: :]`.

tr: misaligned [:upper:] and/or [:lower:] construct
: In translation, `[:upper:]` and `[:lower:]` must be paired in the same positions of both strings; `tr a-c '[:upper:]'` fails, and so does `tr '[:digit:]' '[:upper:]'`.

tr: when translating, the only character classes that may appear in string2 are 'upper' and 'lower'
: Spell out the target characters instead.

tr: when not truncating set1, string2 must be non-empty
: `tr abc ''` is an error (but allowed with **-t**).

tr: the [c*] repeat construct may not appear in string1; only one [c*] repeat construct may appear in string2; invalid repeat count 'x' in [c*n] construct; [=c=] expressions may not appear in string2 when translating
: Operand syntax errors.

tr: warning: an unescaped backslash at end of string is not portable
: Not fatal. Write `\\` for a literal backslash.

tr: warning: the ambiguous octal escape \NNN is being interpreted as the 2-byte sequence ...
: Not fatal. A three-digit octal escape above 377 is read as a two-digit escape followed by a literal digit; keep the value at or below `\377`.

# CAVEATS

* There is no way to name a file: always use shell redirection or a pipe.
* UTF-8 text is processed bytewise, so classes such as `[:alpha:]` match only ASCII letters and multibyte characters are not kept together.
* `-s` after translation squeezes by the *translated* bytes, which are what STRING2 lists.
* Quote brackets and ranges; unquoted `[a-z]` may be expanded by the shell glob.

# TROUBLESHOOTING

`tr: missing operand after ...`
: You gave one string but no **-d**/**-s**. Add **-d**, or a second string.

Output unchanged
: STRING1 does not contain the bytes present, or the shell consumed your escapes. Use single quotes: `'\n'`, not `\n`.

Accented characters not converted
: Use `sed`, `iconv`, or a Unicode-aware tool.

`tr -s a-z -d` does not delete
: Options must precede the operands.

# SEE ALSO

sed(1), cut(1), expand(1), iconv(1), docs/compatibility/tr.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/tr --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "tr invocation" (`info '(coreutils) tr invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tr-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), tr, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/tr.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_tr.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/tr.md for details.

# LIMITATIONS

- Bytes only (C locale): no multibyte characters, no collation order, equivalence classes contain just their one character.
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.


# VERSION

This manual describes util-core 0.6.3.

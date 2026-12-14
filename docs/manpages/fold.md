# NAME

fold - wrap each input line to fit in specified width (break long lines)

# SYNOPSIS

    fold [-bs] [-w WIDTH] [FILE]...
    fold --json-in [OPTION]... < RECORDS
    fold --help | --version

# DESCRIPTION

fold copies its input, inserting a newline wherever a line would exceed the width (default 80). It does this on every input line independently: it breaks lines but never joins them, so it does not reflow paragraphs (use fmt(1) for that). Typical uses are making long log lines or base64 text fit a terminal or a mail, and enforcing a column limit.

By default width means display columns: a TAB advances to the next multiple of 8, backspace moves back one column, carriage return returns to column 0, and every other byte is one column. With `-b` every byte counts as one column and tabs, backspaces and carriage returns are ordinary bytes.

# CONVENTIONS

WIDTH is a positive decimal integer. The obsolete form `-WIDTH` (`fold -5`) is the same as `-w 5`. FILE `-` is standard input. `--` ends options.

```text
 input line:   The quick brown fox jumps over the lazy dog      (-w 15)
 plain:        The quick brown | fox jumps over | the lazy dog   (cut at 15)
 with -s:      The quick |brown fox |jumps over the |lazy dog    (after blanks)
```

# OPTIONS

-c, --characters
: Count characters; they are bytes here, so this is the same as columns.

-b, --bytes
: Count bytes instead of columns. Every byte is one unit, tabs are not expanded.

-s, --spaces
: Break after the last blank (space or tab) that fits, if any. The blank stays at the end of the line it ends (trailing blanks are kept). If there is no blank in the first WIDTH positions the line is cut at WIDTH as without -s.

-w, --width=WIDTH
: Maximum line width (default 80); `-WIDTH` is the obsolete spelling. 0, negative and non-numeric values are errors: `fold: invalid number of columns: '0': Numerical result out of range`.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

`-b` and `-c` select how width is counted (-b bytes, otherwise columns; characters are bytes anyway). `-s` combines with either. The last -w wins.

# OPERANDS

FILE
: Files to read; none or `-` is standard input. Missing files are reported and the others are still folded.

# INPUT

Lines end at newline. A last line without a newline is folded and output without a final newline. The text is treated as single-byte: a UTF-8 character is several bytes, so it can be split in the middle and a wide character counts as several columns (`printf 'ééééé\n' | fold -w 4` breaks after two characters = 4 bytes, but at odd widths it cuts inside a character).

# OUTPUT

Standard output
: The folded text; newlines inserted after exactly WIDTH columns (or at the last blank with -s).

Standard error
: Diagnostics prefixed `fold: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, or a file error. |

# ENVIRONMENT

None. Locale variables are ignored (C locale behavior).

# EXAMPLES

Hard wrap at 15:

    $ fold -w 15 fx.txt
    The quick brown
     fox jumps over
     the lazy dog

Wrap at blanks:

    $ fold -s -w 15 fx.txt
    The quick 
    brown fox 
    jumps over the 
    lazy dog

Tabs count as columns unless -b is used (`a<TAB>bcdefghij`, width 10):

    $ printf 'a\tbcdefghij\n' | fold -w 10
    a	bc
    defghij
    $ printf 'a\tbcdefghij\n' | fold -b -w 10
    a	bcdefghi
    j

Short form, wrap base64 output at 76 columns:

    base64 file | fold -w 76

Wrap a long line without adding a newline at the end of input:

    $ printf 'abc' | fold -w 2
    ab
    c

# DIAGNOSTICS

fold: invalid number of columns: 'x'
: -w needs a positive integer. Also for `-w 0` (`Numerical result out of range`) and `-w -3`. Status 1.

fold: FILE: No such file or directory
: Missing file or other open error. Status 1; other files are done.

# TROUBLESHOOTING

Lines are cut in the middle of words
: Add -s. Words longer than the width are always cut.

Trailing spaces appear at the end of lines with -s
: The blank is kept on the line it ended. Strip with `sed 's/ *$//'`.

UTF-8 text is damaged
: fold counts bytes. Choose a width that avoids splitting, or use fmt or a Unicode-aware tool.

Short lines are not joined
: fold never joins lines. Use fmt(1).

# SEE ALSO

fmt(1), expand(1), cut(1), pr(1), docs/compatibility/fold.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/fold --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "fold invocation" (`info '(coreutils) fold invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/fold-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), fold, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/fold.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_fold.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/fold.md for details.

# LIMITATIONS

- Characters are bytes (C locale): wide and multibyte characters are not measured or kept whole.
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# VERSION

This manual describes util-core 0.6.3.

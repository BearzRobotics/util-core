# NAME

fmt - simple optimal text formatter (reflow paragraphs, rewrap text to a width)

# SYNOPSIS

    fmt [-WIDTH] [OPTION]... [FILE]...
    fmt --json-in [OPTION]... < RECORDS
    fmt --help | --version

# DESCRIPTION

fmt reads text, joins the lines of each paragraph and breaks them again so that no output line is longer than the maximum width, choosing the breaks so that the lines come out as even as possible (the algorithm of GNU fmt, a variant of Knuth-Plass minimising raggedness with a penalty for a short last line and for a break after a sentence). Use it to tidy plain text, e-mail replies and comments. Unlike fold(1), which cuts lines blindly, fmt keeps words whole and rebuilds paragraphs.

Paragraphs are separated by blank lines (blank lines are copied unchanged) and by a change of indentation. The indentation of a paragraph is kept: the first line uses the indentation of the first input line and the following lines that of the second (crown or tagged modes change this). Sentences ending in `.`, `?` or `!` followed by two spaces (or a line end) keep two spaces after them; other runs of spaces are kept as they are unless -u is used.

# CONVENTIONS

WIDTH counts bytes (C locale). `-WIDTH` as the first option is a short form of `-w WIDTH` (`fmt -30`). `--` ends options. FILE `-` is standard input.

```text
 input lines --> split into paragraphs --> words --> choose breaks
                 (blank line or indent        (cost: raggedness, short last
                  change)                      line, break after sentence end)
                                                    --> output lines
```

# OPTIONS

-w, --width=WIDTH
: Maximum line width (default 75, at most 2500). A larger value is an error: `fmt: invalid width: '3000': Numerical result out of range`. With `-w 0` every word is put on its own line (words longer than the width are never split).

-g, --goal=WIDTH
: Goal width (default 93% of the width). fmt aims for this width and only exceeds it, up to the maximum, to avoid a bad break. The goal may not exceed the width (otherwise `fmt: invalid width: '99'` is printed, with a different reason text).

-c, --crown-margin
: Preserve the indentation of the first two lines of a paragraph: the first line keeps its own indent, the other lines take the indent of the second line.

-t, --tagged-paragraph
: First line indent differs from the second: the first line is a "tag"; a paragraph is started when the indentation of the first and second line differ.

-s, --split-only
: Split long lines, do not refill: lines are only broken, short lines are never joined to the next one.

-u, --uniform-spacing
: One space between words, two after sentences: spacing inside a line is normalised.

-p, --prefix=STRING
: Only reformat lines beginning with STRING; the prefix is removed while formatting and put back on every output line. Lines without the prefix are copied unchanged. Use `-p '> '` for quoted mail and `-p '# '` or `-p '//'` for comments.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

-c and -t both change how the indentation of a paragraph is derived and are mutually compatible with -s and -u. -s turns off joining. -g must not be greater than -w. The last of repeated options wins. With -p, a blank line or a line without the prefix ends a paragraph.

# OPERANDS

FILE
: Files to read; none or `-` means standard input. Each file is formatted separately; paragraphs do not span files. A missing file is reported and the others are formatted.

# INPUT

Text lines; a last line without newline is accepted and the output always ends with a newline. Tabs count as moving to the next multiple of 8 for width and indentation. Characters are bytes.

# OUTPUT

Standard output
: The reformatted text. If the input used TABs in the spacing of a line, the output uses TABs again (to multiples of 8) for runs of spaces where it can.

Standard error
: Diagnostics prefixed `fmt: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error occurred: a bad option value, or a file that could not be read (the other files are still done). |

# ENVIRONMENT

None. Locale variables are ignored; behaviour is that of the C locale.

# EXAMPLES

Reflow with the default 75 columns (`p.txt` holds a long paragraph, a blank line and an indented paragraph):

    $ fmt p.txt
    This is   a long paragraph of text that should be refilled.  It has two
    spaces after sentences. And more words follow here to make it wrap.

       Indented para line one is here and continues with more words in it.

Narrower; the indentation of the second paragraph is kept:

    $ fmt -w 30 p.txt
    This is   a long paragraph of
    text that should be refilled.
    It has two spaces after
    sentences. And more words
    follow here to make it wrap.

       Indented para line one is
       here and continues with
       more words in it.

Normalise spaces (`This is   a` becomes `This is a`):

    $ fmt -w 30 -u p.txt | head -2
    This is a long paragraph of
    text that should be refilled.

Only break the long lines, never join the short ones:

    fmt -s -w 30 p.txt

Format quoted mail text only (the plain line is untouched):

    $ printf '> aaa bbb ccc ddd eee\n> fff ggg hhh iii jjj\nplain text line stays\n' | fmt -p '> ' -w 20
    > aaa bbb ccc ddd
    > eee fff ggg hhh
    > iii jjj
    plain text line stays

Short form:

    fmt -72 README.txt > README.new

Use inside an editor: select a paragraph and filter it through `fmt -w 72` (in vi, `!}fmt -w 72`).

# DIAGNOSTICS

fmt: invalid width: 'W': Numerical result out of range
: The -w value is above 2500, below 0 or not a number (`fmt: invalid width: 'x'`). Status 1.

fmt: invalid width: 'W': Value too large for defined data type
: The goal given with -g is larger than the maximum width; the wording of the reason is not exact but the cause is the goal exceeding the width.

fmt: cannot open 'FILE' for reading: No such file or directory
: Missing or unreadable file. Status 1; the other files are formatted.

# TROUBLESHOOTING

Short lines are joined together and a list loses its layout
: fmt reflows everything that has the same indentation. Put a blank line between items, use `-s`, or restrict with `-p`.

Indentation is lost or wrong on the first line
: Use `-c` (crown margin) for a paragraph whose first line is indented differently, `-t` for a tag line.

Lines come out longer than expected
: The width is a maximum for the optimal break, but a single word longer than the width is never split.

Two spaces after periods appear
: By design after a sentence end; `-u` normalises, and an abbreviation followed by two spaces is also treated as a sentence end.

# SEE ALSO

fold(1), pr(1), nl(1), par(1), docs/compatibility/fmt.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/fmt --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "fmt invocation" (`info '(coreutils) fmt invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/fmt-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), fmt, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/fmt.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_fmt.sh`).

See docs/compatibility/fmt.md for details.

# LIMITATIONS

- Widths count bytes (C locale).
- `--help` omits the "GNU coreutils online help" footer.

# VERSION

This manual describes util-core 0.6.3.

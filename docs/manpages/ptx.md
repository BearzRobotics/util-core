# NAME

ptx - produce a permuted index (keyword in context, KWIC) of file contents

# SYNOPSIS

    ptx [OPTION]... [INPUT]...
    ptx -G [OPTION]... [INPUT [OUTPUT]]
    ptx --help | --version

# DESCRIPTION

**ptx** builds a *permuted index*, also called a KWIC ("keyword in context") index or concordance. For every word in the input it prints one output line in which that word is lined up in a central column, with the text that comes before and after it on either side, and the lines are sorted alphabetically by keyword. Use it to "find every place a word occurs", to build a concordance of a document, or to produce typeset index material for roff or TeX.

    input line:  the quick brown fox jumps over the lazy dog

    output lines (default, plain text, width 72, gap 3):

                              the quick   brown fox jumps over the lazy dog
           brown fox jumps over the lazy   dog                        the quick
                         the quick brown   fox jumps over the lazy dog
    |-------- before / tail ------------|gap|--- keyword + after / head -----|

Each output line has up to four fields: *before* (text preceding the keyword, right-aligned to the middle), *keyword and after* (left-aligned), and, when the line is too long for the width, the cut-off text is shown wrapped to the other side (*tail* and *head*) or marked with the truncation flag `/`. An optional *reference* (file name and line number, or a field from the input) may be added.

Which words are keywords: by default every run of letters is a word. Words listed in an *ignore file* (**-i**) are never keywords (stop words such as "the"); with an *only file* (**-o**) only the listed words are keywords. Sorting is bytewise unless **-f** folds case.

# CONVENTIONS

NUMBER is a decimal number (also accepts a leading `0x` or `0` base prefix as in C). Input lines are processed as bytes, one line = one context unless **-S** is used. `-` as an INPUT means standard input; with no INPUT standard input is read. `--` ends options. Long options may be abbreviated to a unique prefix.

# OPTIONS

## Output format

-w, --width=NUMBER
: Total output line width in columns (default 72). With **-A**, **-r** references the reference is not counted in a right-side layout (**-R**) but is counted otherwise. 0 or non-numeric: `ptx: invalid line width: 'x'`.

-g, --gap-size=NUMBER
: Columns between the left and right halves (default 3). Must be positive: `ptx: invalid gap width: '0'`.

-F, --flag-truncation=STRING
: Text used to mark a truncated side (default `/`). Backslash escapes such as `\n`, `\t`, `\NNN` (octal) are interpreted.

-O, --format=roff
: Emit roff macro calls instead of aligned text: `.xx "tail" "before" "keyword and after" "head" "reference"`; typeset them with your own `xx` macro (see **-M**). Only the macro name and four or five quoted arguments are produced.

-T, --format=tex
: Emit TeX macro calls: `\xx {tail}{before}{keyword}{after}{head}`. **--format** also accepts any unique prefix of `roff` or `tex`; anything else gives `invalid argument 'bad' for '--format'` and the valid list.

-M, --macro-name=STRING
: Name of the roff/TeX macro (default `xx`).

-t, --typeset-mode
: Accepted for compatibility; has no effect ("not implemented").

-G, --traditional
: Behave like System V ptx: no GNU extensions, roff output by default (as the macro lines in the example show), at most two operands: INPUT and an OUTPUT file that is created or truncated. A third operand is an error.

## References

-A, --auto-reference
: Prefix each line with an automatic reference `FILE:LINE:` (standard input uses the number only).

-r, --references
: The first whitespace-delimited field of each input line is its reference. That field is removed from the text being indexed.

-R, --right-side-refs
: Print references at the right edge instead of the left, outside the **-w** width. It only has an effect when references exist (**-A** or **-r**).

## Choosing the keywords

-f, --ignore-case
: Fold case for sorting only; lines print as written.

-i, --ignore-file=FILE
: FILE holds words, one per line, that are never keywords (stop words).

-o, --only-file=FILE
: FILE holds the only words that are keywords. Cannot be meaningfully combined with **-i** (the ignore list is used when no only file is given).

-b, --break-file=FILE
: Characters that separate words, listed in FILE, replacing the default (non-letters). Whitespace always separates words.

-S, --sentence-regexp=REGEXP
: Regular expression for the end of a sentence/context; context lines are cut at matches. Backslash escapes are interpreted. GNU Emacs-style syntax (`\(`, `\|`) is translated to extended syntax.

-W, --word-regexp=REGEXP
: Regular expression that matches each keyword. An empty argument restores the default. A pattern that can match the empty string never terminates (as in GNU); an invalid one gives `Invalid regular expression (for regexp '...')`.

--help, --version
: Print help or version, exit 0, to standard output.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

## Option interactions and precedence

* **-O** and **-T** select the format; the last given (including **--format**) wins. **-G** without a format selects roff.
* **-A** and **-r** both provide references; with both, the automatic reference is used.
* **-o** (only list) restricts keywords first; **-i** excludes from what remains.
* Width applies to the text columns; with **-R** the reference sits outside it.

# OPERANDS

INPUT
: File(s) to index; `-` or empty is standard input. With several files, **-A** reference shows the file name and line number. In **-G** mode only the first operand is input.

OUTPUT
: Only with **-G**: file to create instead of standard output.

# INPUT

Text, one line per context. A missing final newline is accepted. Bytes are not decoded; non-ASCII bytes are never part of a word in the default pattern. The ignore, only and break files are plain text.

# OUTPUT

Standard output (or the **-G** OUTPUT file)
: One line per keyword occurrence, sorted by keyword (then by position). Default plain-text layout is described above; roff and TeX lines are produced with **-O/-T**.

Standard error
: `ptx:` diagnostics.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Usage error, unreadable input/ignore/only/break file, invalid regular expression, cannot create the output file. |

# ENVIRONMENT

None. Locale variables are ignored (C locale).

# EXAMPLES

Create `t1` with two lines (`the quick brown fox`, `jumps over the lazy dog`):

    $ ptx t1
                               the quick   brown fox jumps over the lazy dog
           brown fox jumps over the lazy   dog                        the quick
                         the quick brown   fox jumps over the lazy dog
                     the quick brown fox   jumps over the lazy dog
          quick brown fox jumps over the   lazy dog                         the
               the quick brown fox jumps   over the lazy dog
       lazy dog                      the   quick brown fox jumps over the
       lazy dog                            the quick brown fox jumps over the
          the quick brown fox jumps over   the lazy dog

Drop stop words (`ign` contains `the` and `over`) and add file:line references:

    $ ptx -A -i ign t1

Index only chosen words (`only` contains `fox` and `dog`):

    $ ptx -o only t1

Use the first field as reference:

    $ printf 'ref1 the quick\nref2 lazy dog\n' | ptx -r
    ref2                            lazy   dog
    ref2                                   lazy dog
    ref1                             the   quick
    ref1                                   the quick

Narrow output with a custom truncation mark:

    ptx -w 40 -g 2 t1
    ptx -F '...' -w 20 t1

roff and TeX output:

    $ ptx -O t1 | head -1
    .xx "" "the quick" "brown fox jumps over the lazy dog" ""
    $ ptx -T t1 | head -1
    \xx {}{the quick}{brown}{ fox jumps over the lazy dog}{}

Concordance of several files, case-folded:

    ptx -f -A chapter1.txt chapter2.txt | sort -f -k1,1 | less

# DIAGNOSTICS

ptx: nosuch: No such file or directory
: Input, ignore, only or break file cannot be opened. Exit 1.

ptx: invalid line width: 'x' / ptx: invalid gap width: '0'
: **-w** and **-g** need a positive number.

ptx: invalid argument 'bad' for '--format'
: Followed by the valid list (roff, tex). `ambiguous argument` for a prefix matching both.

ptx: Invalid regular expression (for regexp 'PATTERN')
: **-S** or **-W** did not compile; check Emacs-style versus extended syntax.

ptx: error: regular expression has a match of length zero: 'PATTERN'
: The context expression matched an empty string.

ptx: extra operand 'c'
: More than two operands with **-G**.

# CAVEATS

* Without **-A/-r**, there is no way to tell which file a line came from.
* Very narrow **-w** values truncate both sides; the truncation flag shows where. At `-w 5` only slivers of text remain.
* `-W` patterns that can match nothing loop forever.
* Output is all in memory before sorting.

# TROUBLESHOOTING

A common word floods the index
: Put it in an ignore file and pass **-i**.

Words with digits or underscores are split
: The default word is a run of ASCII letters only (`foo2bar` is two words). Override it with **-W** (for example `-W '[a-z]*'`) or change the break characters with **-b**.

Output is too wide for the screen
: Lower **-w** (it is a total, default 72), or move references right with **-R**.

# OPTION REFERENCE

Every option as `ptx --help` lists it, with its long names. Descriptions follow the built-in help.

-A, --auto-reference
: output automatically generated references

-G, --traditional
: behave more like System V 'ptx'

-F, --flag-truncation=STRING
: use STRING for flagging line truncations. The default is '/'

-M, --macro-name=STRING
: macro name to use instead of 'xx'

-O, --format=roff
: generate output as roff directives

-R, --right-side-refs
: put references at right, not counted in -w

-S, --sentence-regexp=REGEXP
: for end of lines or end of sentences

-T, --format=tex
: generate output as TeX directives

-W, --word-regexp=REGEXP
: use REGEXP to match each keyword

-b, --break-file=FILE
: word break characters in this FILE

-f, --ignore-case
: fold lower case to upper case for sorting

-g, --gap-size=NUMBER
: gap size in columns between output fields

-i, --ignore-file=FILE
: read ignore word list from FILE

-o, --only-file=FILE
: read only word list from this FILE

-r, --references
: first field of each line is a reference

-t, --typeset-mode
: - not implemented -

-w, --width=NUMBER
: output width in columns, reference excluded

--help
: display this help and exit

--version
: output version information and exit


# SEE ALSO

sort(1), grep(1), fmt(1), docs/compatibility/ptx.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/ptx --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "ptx invocation" (`info '(coreutils) ptx invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/ptx-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), ptx, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/ptx.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_ptx.sh`).

See docs/compatibility/ptx.md for details.

# LIMITATIONS

- `-S`/`-W` expressions are translated from GNU's Emacs-style syntax to extended syntax and use the project's regex engine; POSIX character classes such as `[[:alpha:]]` behave differently from glibc in this syntax and are not tested.
- With `-W` patterns that can match the empty string GNU loops forever; so do we.
- `--help` omits the "GNU coreutils online help" footer.


# VERSION

This manual describes util-core 0.7.0.

# NAME

cat - concatenate files and print on the standard output (also: show a file, number lines, make tabs and line ends visible, view source with syntax highlighting)

# SYNOPSIS

    cat [OPTION]... [FILE]...
    cat --json-in [OPTION]... < RECORDS
    cat --list-languages | --list-themes
    cat --help | --version

# DESCRIPTION

Copy each FILE (or standard input when none is given, or for the name -) to standard output in order. Without formatting options the data is copied unchanged in 64 KiB chunks. When standard output is a terminal and no GNU formatting option (-A -b -e -E -n -s -t -T -v) is given, cat shows a bat-style view instead: file header, grid and line numbers. In pipes and redirects the output is always the GNU-compatible bytes. With color on and a matching grammar, the text is syntax-highlighted; grammars for about 70 common languages and formats are built in (see `--list-languages`). When the view is longer than the screen it is paged, as bat does: through the program in `$BAT_PAGER` or `$PAGER` (or `--pager`), and otherwise through the built-in pager, which has the keys of less(1) (see less(1) in this package), scrolls while cat is still writing and prints at once, without taking over the screen, when everything fits on one screen. The built-in pager does not touch the terminal until the output no longer fits: until then the keyboard belongs to the shell or to another program of the pipeline (a password prompt, say). When any input is a terminal, cat is the plain one: no view and no paging. What has been read is written before cat reads on. Git change markers (`changes` style, default) need `git` in an absolute directory of PATH: a file with differences from the git index gets a marker column (`+` added, `~` modified, `‾`/`_` lines removed above/below). The repository next to a displayed file is not trusted and cannot make cat run a program. cat does not run `git diff`; it runs only `git cat-file blob`, `git check-attr` and `git config --get core.autocrlf`, with `core.fsmonitor` and hooks turned off, lazy fetching and all transports forbidden, and optional locks off, and compares the file with the index copy itself. A file with a `filter` (git-lfs, for example), `ident` or `working-tree-encoding` attribute gets no markers, because only git running those conversions could compare it; symbolic links and files over 64 MiB get none either. A CRLF checkout of a file stored with LF is not marked as changed when git's attributes or `core.autocrlf` convert it.

The same command therefore has two personalities. In a script, a pipe or a redirect it is the classic GNU cat: the bytes in, the bytes out, plus the optional GNU decorations. On an interactive terminal it is a file viewer. Choose explicitly with the GNU options (always the byte path) or `--decorations=always` (always the viewer).

# CONVENTIONS

FILE is a path; `-` means standard input and may be given several times (the second read sees end-of-file unless the input is a terminal that you keep typing into). `--` ends option processing, so `cat -- -n` reads a file called `-n`. A line is the bytes up to and including a newline; the last line may lack one and is then copied exactly as it is (cat never adds a missing final newline, except that `-E`/`-A`/`-e` show `$` only at real line ends). Numbers in `--style` and similar lists are comma-separated words without spaces.

# OPTIONS

The options fall into three groups: the GNU formatting options (byte path), the bat view options, and `--json-in`.

GNU formatting options

-A, --show-all
: Equivalent to -vET: show line ends as `$`, tabs as `^I` and control or high bytes in `^X` / `M-` notation.

-b, --number-nonblank
: Number non-empty lines; overrides -n. The counter is not advanced by blank lines. Numbering continues across all FILE operands in one run (`cat -n a b` gives 1..5, then 6..7), it does not restart per file.

-e
: Equivalent to -vE.

-E, --show-ends
: Print $ at the end of each line. A last line without a newline gets no `$`.

-n, --number
: Number all lines (width 6, then a tab). Ignored when -b is also given, in either order.

-s, --squeeze-blank
: Collapse runs of empty lines into one. Combined with -n the surviving blank line gets one number.

-t
: Equivalent to -vT.

-T, --show-tabs
: Show TAB as ^I.

-u
: Ignored (GNU compatibility; cat is always unbuffered in the sense that what was read is written before it reads on).

-v, --show-nonprinting
: Use ^ and M- notation except for LF and TAB: byte 0x01 is `^A`, ESC is `^[`, DEL is `^?`, 0xFF is `M-^?`. Bytes are not interpreted as UTF-8, so a multibyte character is shown as `M-` sequences.

bat view options (terminal use)

-p, --plain
: bat view without header, grid or line numbers.

--style=LIST
: Comma-separated bat view components: full, plain, header, header-filesize, grid, numbers, changes, snip, rule. The default is bat's: header (file name), grid and line numbers, without the `Size:` line; `full` adds the size; `snip` (part of the default) draws a `8<` line where --line-range leaves lines out; `rule` draws a line between files and has an effect only without `grid`. Long lines, and a long file name in the header, wrap at the terminal width under a blank line-number column, as in bat. Widths are terminal columns of UTF-8 text: a wide (East Asian) character takes two and is never split, a combining mark none; a byte that is not UTF-8 takes one. Tabs go to the next multiple of 4 columns of the line.

-r, --line-range=RANGE
: Print only these lines of each FILE, counted from 1. May be repeated; a line in any range is printed once, in file order. RANGE is `N` (that line), `N:M`, `:M` (from the start), `N:` (to the end), `N:+K` (N and the K lines after it), `-K:` (the last K lines), `N::C` (C lines either side of N) or `N:M:C` (the range with C lines either side). Zero, an end before the start and anything else are errors: `cat: invalid argument '4:3' for '--line-range'`. Works in pipes too, where only the selected bytes are written; GNU formatting options then apply to the selection, so `cat -n -r 5:6` numbers them 1 and 2 (the view shows 5 and 6). Reading stops after the last wanted line, so `yes | cat -r 1:3` ends. `-K:` keeps the last lines in memory until the input ends: at most 1048576 lines and 64 MiB; if the lines asked for do not fit, cat says so and exits 1. Lines skipped before a range are still read by the highlighter, so a range inside a comment is colored as a comment. Also `-rN:M`. Not in GNU.

-H, --highlight-line=RANGE
: Mark these lines in the view. Same forms as --line-range except `-K:` (the end is not known when the line is drawn); may be repeated. A built-in color theme paints the line's background across the row (the theme's `line.highlight`); the `ansi` theme, a 16-color terminal with a 24-bit theme, and NO_COLOR underline the text instead. With `--color=never` there is no mark. No effect outside the view. Not in GNU.

--color=WHEN
: auto (terminal only), always or never. Colors header, grid and numbers. Any other value is an error: `cat: invalid argument 'x' for '--color'` (status 1).

--decorations=WHEN
: auto (terminal only), always or never. always forces the bat view in pipes. A GNU formatting option always selects the GNU path.

--paging=WHEN
: auto (default: page the bat view on a terminal), always (page whenever standard output is a terminal) or never. Another value gives `cat: invalid argument 'bogus' for '--paging'`.

-P, --no-paging
: Same as `--paging=never`.

--pager=CMD
: The pager program, with its arguments; words are quoted as for a shell (on Windows a backslash stands for itself). A pager that exits with a failure is reported and cat exits with status 1. Default: `$BAT_PAGER`, then `$PAGER`, then the built-in pager. A bare `less` gets `-FRX`. A pager that is just `cat` means no paging. cat starts the pager with `UTIL_CORE_CAT_PAGER` set, and a cat that finds it set never starts a pager (one reached through a script, say); given only the pager's standard input, it also passes it on undecorated.

-l, --language=NAME
: Highlight with the grammar NAME: its full name, scope (`source.rust`), the last part of the scope (`rust`) or a file extension (`rs`). Without this option the grammar is chosen from the file name, then from the grammar's first-line pattern. Unknown names are an error. Only used in the bat view with color on.

--syntax-dir=DIR
: Also load `*.sublime-syntax` files from DIR and its subdirectories (Sublime keeps a directory per package), up to four deep; links to directories are not followed. May be repeated. See SYNTAX DEFINITIONS.

--list-languages
: Print the loaded grammars (name, tab, extensions) and exit.

--theme=NAME
: Color theme: `auto` (default: dark or light by the terminal background), `dark`, `light`, or a name from `--list-themes`. Also `$BAT_THEME`.

--theme-dark=NAME, --theme-light=NAME
: The themes `auto`/`dark`/`light` choose (defaults `night` and `day`; also `$BAT_THEME_DARK`, `$BAT_THEME_LIGHT`).

--list-themes
: Print the themes (built in and in `~/.config/cat/themes`) and exit.

Other

--help, --version
: Sole-argument handling is not required; either may appear anywhere. Help goes to standard output with status 0.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

```text
 GNU option present (-A -b -e -E -n -s -t -T -v)?
        |                         |
       yes                        no
        |                         |
   byte path (GNU)        stdout is a terminal, or --decorations=always,
   never paged,           and no input is a terminal?
   never colored                 |                 |
                                yes                no
                                 |                 |
                          bat view (+ pager)   plain copy
```

-b beats -n. -A = -v -E -T; -e = -v -E; -t = -v -T. Short options may be clustered (`-sn`) and a repeated option is harmless. Abbreviated long options are not accepted. `--decorations=never` or redirecting output gives the plain copy even without a GNU option. NO_COLOR and `--color` only affect the bat view.

# OPERANDS

FILE
: A path to read; `-` is standard input; none at all means standard input. A directory is an error (`cat: d: Is a directory`). The same file may be named twice and is then copied twice. Names that begin with `-` need `--` or `./`.

# INPUT

Binary data is fine: bytes are copied unchanged on the plain path. Standard input is read until end-of-file; on a terminal that is Ctrl-D. When any input is a terminal, cat does not use the view or the pager and writes each chunk as soon as it has it, so typing a line echoes it back. Nothing is read as JSON unless `--json-in` is given.

# OUTPUT

Standard output
: The concatenated bytes, with the GNU decorations when requested. In the bat view the output is text with UTF-8 box-drawing characters and, with color, ANSI escape sequences.

Standard error
: Diagnostics prefixed `cat: `. Output already written stays written when a later file fails; the remaining files are still processed.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All inputs copied. |
| 1 | A file could not be opened or read, an option was invalid, or writing failed. Remaining files are still processed. |

There is no separate status for usage errors: an unknown option prints `cat: unrecognized option '--bogus'` plus `Try 'cat --help' for more information.` and exits 1.

# ENVIRONMENT

NO_COLOR
: When set to a non-empty string, no color is used (no syntax colors, the gutter is drawn faint instead of gray) unless `--color=always` is given. Bold and faint styles remain, as the no-color.org convention allows. An empty value is ignored. `--color=never` removes every escape sequence. The grid, line numbers and header are not affected. (SPEC section 5.4.)

TERM
: With `TERM=dumb`, `--color=auto` emits no escape sequences at all.

XDG_CONFIG_HOME, HOME
: Locate the grammar directory `cat/syntaxes` and the theme directory `cat/themes`. A variable that is empty or not an absolute path is ignored.

BAT_PAGER, PAGER
: The pager command (first one set wins, `--pager` beats both).

BAT_THEME, BAT_THEME_DARK, BAT_THEME_LIGHT
: Theme defaults for `--theme`, `--theme-dark`, `--theme-light`.

COLORTERM, WT_SESSION, COLORFGBG
: Hints about 24-bit color support and the terminal background.

UTIL_CORE_CAT_PAGER
: Set by cat in the pager's environment; a cat that finds it set never starts another pager (prevents loops when the pager is a script that calls cat).

PATH
: `git` is only used when found in an absolute PATH directory.

# FILES

`$XDG_CONFIG_HOME/cat/syntaxes` or `~/.config/cat/syntaxes`: Sublime Text `.sublime-syntax` grammars, subdirectories included. Your grammars are found before the built-in ones. Grammars are loaded only when a highlighted view is possible (terminal output, color on), so plain use pays nothing.

`$XDG_CONFIG_HOME/cat/themes/NAME.theme` or `~/.config/cat/themes/NAME.theme`: your themes, one rule per line (`comment = #6c7a8c italic`, `keyword = 5 bold`, `string = #9ece6a on 0`, `extends = night`; `line.highlight = on #303040` sets the --highlight-line background). Built-in themes: ansi (the terminal's 16 palette colors), night, ember, day, paper. With 24-bit colors the terminal is recognised from `$COLORTERM`, `$WT_SESSION` and similar; otherwise colors are reduced to 256 or 16. `auto` queries the terminal for its background color (OSC 11); terminals that do not answer are treated as dark unless `$COLORFGBG` says otherwise.

# SYNTAX DEFINITIONS

Highlighting uses `.sublime-syntax` files (https://www.sublimetext.com/docs/syntax.html). Supported: variables, contexts, include (with apply_prototype), push, set, pop (also with push), meta_scope, meta_content_scope, clear_scopes, meta_include_prototype, the prototype context, with_prototype, embed with escape, embed_scope and escape_captures, backreferences in pop and escape patterns to the match that pushed the context, extends with meta_prepend and meta_append, version, file_extensions, hidden_file_extensions, first_line_match, and references to other grammars by `scope:` or `Packages/` path. Not supported: branch_point, branch and fail; such a rule is skipped. Patterns are Oniguruma-style. A line that is valid UTF-8 and not pure ASCII is matched as characters, with Unicode `\w`, `\b` and `\p{..}`; other lines are matched as bytes. Limits that keep a hostile file or grammar harmless: lines over 1 MiB are not highlighted, the context stack is 256 deep, a push names at most 16 contexts, and a captured closer is cut at 128 bytes.

The built-in grammars highlight JavaScript and CSS inside HTML, the code in Markdown fences that name a language, and strings that begin like an SQL statement; docs/compatibility/builtin-grammars.md says what they approximate.

# EXAMPLES

Show files one after another (the original purpose of cat):

    cat part1.txt part2.txt > whole.txt

Show tabs and line ends to find a stray tab or trailing blank (here `three<TAB>x`):

    $ cat -A a.txt
    one$
    two$
    $
    $
    three^Ix$

Number lines, then number only non-blank lines and squeeze runs of blank lines:

    $ cat -n a.txt
         1	one
         2	two
         3
         4
         5	three	x
    $ cat -s a.txt | cat -b
         1	one
         2	two

         3	three	x

Combine a file with standard input (here the text `hi` is printed first):

    $ echo hi | cat - b.txt
    hi
    alpha
    beta

A file whose name starts with a dash:

    cat -- -n

Force the bat-style view into a pipe (useful for screenshots and tests):

    $ cat --decorations=always a.txt | head -4
    -----+---------------------------------------------   (real output uses
         | File: a.txt                                      box-drawing lines)
    -----+---------------------------------------------
       1 | one

Show lines 40 to 60 of a source file, with line 50 marked:

    cat -r 40:60 -H 50 main.zig

The last ten lines, then a line with three lines of context around it:

    cat -r -10: log.txt
    cat -r 120::3 parser.c

Feed names from `ls --json` instead of operands (no quoting problems with odd file names):

    ls --json *.txt | cat --json-in > all.txt

Detect failure in a script. A missing file does not stop the others, but the status is 1:

    $ cat nonexist a.txt >/dev/null; echo $?
    cat: nonexist: No such file or directory
    1

Do not write the output to one of the input files (`cat a b > a` truncates `a` before it is read; cat does not detect this):

    cat a b > c && mv c a

# DIAGNOSTICS

cat: FILE: No such file or directory
: The operand does not exist. Check spelling with `ls`. Other files are still copied; status 1.

cat: FILE: Permission denied
: No read permission. Check `ls -l`, your user and group; status 1.

cat: FILE: Is a directory
: A directory was named. Use `ls`, or `cat DIR/*` (directories inside are reported again). Status 1.

cat: invalid option -- 'x' / cat: unrecognized option '--bogus'
: A mistyped option; followed by `Try 'cat --help' for more information.` on standard error. Abbreviated long options are not accepted. Status 1.

cat: invalid argument 'X' for '--color' (or '--paging', '--decorations')
: The value must be auto, always or never.

cat: invalid argument 'X' for '--line-range' (or '--highlight-line')
: The value is not one of the forms listed under --line-range.

cat: FILE: --line-range: the last lines asked for do not fit in 64 MiB
: `-K:` asked for more than cat keeps. Use `tail -n K`, or a smaller K. Status 1.

cat: N syntax file(s) could not be loaded
: A grammar in a syntax directory is not valid YAML or not a grammar. The others are used.

cat: write error: No space left on device
: Standard output failed (full disk, or `> /dev/full`). Status 1; what was written before may be incomplete.

# TROUBLESHOOTING

Output has box lines and numbers I did not ask for
: Standard output is a terminal and no GNU option was given, so cat showed the bat view. Add `-P` for no pager, `-p` for no decoration, `--decorations=never`, or pipe the output (`cat file | other`).

Colors are wrong or garbled
: Set `--color=never`, or `NO_COLOR=1`. With `TERM=dumb` there are no escapes. Pick another theme with `--theme=ansi`.

The pager shows "less" keys and I want it gone
: `cat --paging=never file` or `-P`, or set `PAGER=cat`.

`cat a > a` made `a` empty
: The shell truncates `a` before cat starts. Write to a new file and move it.

A pipeline `cat file | head` ends early?
: The reader closed early; this is normal and harmless. cat is killed by SIGPIPE (status 141 as seen by the shell's PIPESTATUS) and prints nothing; the pipeline's status is that of the last command.

# SEE ALSO

tac(1), head(1), tail(1), tee(1), nl(1), less(1), od(1), wc(1), docs/compatibility/cat.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/cat --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "cat invocation" (`info '(coreutils) cat invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/cat-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), cat, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/cat.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_cat.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/cat.md for details.

# LIMITATIONS

- The built-in grammars are our own, basic ones; their heuristics are documented in docs/compatibility/builtin-grammars.md. No branch_point/fail in grammars, and no tmTheme theme files.
- Windows: the console is switched to ANSI escape processing and UTF-8 output before the view is drawn; if that fails, color and style escapes are left off. Verified only under wine and by compiling.
- Does not detect 'input file is output file'.
- Short options must be separate or clustered; abbreviated long options are not accepted.

# VERSION

This manual describes util-core 0.6.3.

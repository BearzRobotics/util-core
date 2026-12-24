# NAME

grep - print lines that match patterns (search files for text, regular expressions, fixed strings)

# SYNOPSIS

    grep [OPTION]... PATTERNS [FILE]...
    grep [OPTION]... -e PATTERNS ... [FILE]...
    grep [OPTION]... -f PATTERN-FILE ... [FILE]...
    grep --json-in [OPTION]... PATTERNS
    grep --help | -V | --version

# DESCRIPTION

grep searches each FILE (or standard input) for lines that match one or more patterns and prints the matching lines. It is the standard tool for finding text in files, filtering command output, counting occurrences, listing the files that mention something (`-l`), and searching whole source trees (`-r`). Patterns may be basic regular expressions (the default, `-G`), extended regular expressions (`-E`), fixed strings (`-F`), or Perl-style regular expressions (`-P`).

A line is "selected" when it matches at least one pattern (or, with `-v`, none). By default selected lines are printed whole, prefixed by the file name when more than one file is searched. Options change what is printed (counts, file names, only the matching part, context lines, byte offsets, JSON), how patterns are interpreted (case, whole words, whole lines), and which files are visited (directories, recursion, include and exclude globs, binary files).

The first non-option operand is the PATTERN unless `-e` or `-f` supplies the patterns, in which case all operands are files. A PATTERN may contain several patterns separated by newlines; a line matches if any of them matches. An empty pattern matches every line. If no FILE is given, grep reads standard input, or with `-r` searches the current directory. A FILE of `-` is standard input.

This is a rewrite of GNU grep 3.12 behaviour, with opt-in extensions from ripgrep, ugrep and FreeBSD grep (see EXTENSIONS).

```text
 PATTERNS (-e, -f, operand) --> compile (-G -E -F -P, -i -w -x, --bool)
                                          |
 FILE... / stdin / -r tree  --> filter files (--include --exclude --type ...)
                                          |
                           read bytes --> binary file? (NUL byte, bad UTF-8)
                                          |            |
                                          |            +--> "binary file
                                          |                 matches" (stderr)
                                          v
                                  match each line --> -v inverts
                                          |
         -m NUM stops here <--------------+
                                          v
        -c count | -l/-L names | -o parts | -A/-B/-C context | plain lines
                                          |
                                      stdout   (diagnostics on stderr)
```

# CONVENTIONS

Patterns are matched against one line at a time without its terminating newline (with `-z`, a NUL-terminated record). Basic regular expressions use `\(` `\)` `\{` `\}` `\|` as operators; extended ones use `(` `)` `{` `}` `|`. Paths with a leading `-` need `--` or `./`. Inside a pattern, quote shell metacharacters with single quotes. Case, word and line options are described below; "word" means letters, digits and underscore.

# OPTIONS

Pattern syntax

-E, -F, -G, -P
: Extended, fixed-string, basic (default) or Perl-style patterns; naming two different matchers is an error (`grep: conflicting matchers specified`, status 2). `-P` takes PCRE syntax, with regex-zig as the engine: see PERL PATTERNS.

-e PATTERNS, -f FILE
: Add patterns (newline separates several); an empty `-f` file matches nothing (and, with `-v`, everything). `-e` and `-f` may be repeated and mixed. `-f -` reads patterns from standard input.

-i, -y, --no-ignore-case
: Ignore case (also for non-ASCII letters in a UTF-8 locale). `--no-ignore-case` undoes an earlier `-i` (the default).

-v, -w, -x
: Invert the match (select non-matching lines); whole words only (the match must be surrounded by non-word characters or the line ends); whole lines only. 

Counting, listing, quiet

-c, -l, -L, -q, -s, -m NUM
: `-c`: print only the number of selected lines per file. `-l` / `-L`: print only the names of files with / without selected lines. `-q`: print nothing and stop at the first selected line, exit 0 even if an error occurred on another file. `-s`: silence messages about missing or unreadable files (the status is still 2). `-m NUM`: stop reading a file after NUM selected lines (context lines after the last one are still printed; `-m 0` selects nothing).

Output line control

-o, -b, -n, -H, -h, --label, -T, -Z, -z
: `-o` print only the (non-empty) matching parts, one per line; `-b` byte offset (of the line, or of the match with -o); `-n` line number; `-H` always show the file name, `-h` never; `--label=NAME` name used for standard input; `-T` align with a tab after the prefixes; `-Z` NUL byte after file names instead of `:` or newline (use with `-l` and `xargs -0`); `-z` input and output records end in NUL instead of newline.

Context

-A, -B, -C, -NUM, --group-separator, --no-group-separator
: `-A NUM` lines after each match, `-B NUM` lines before, `-C NUM` or `-NUM` both. Non-adjacent groups are separated by `--` (or the given separator); lines before the match start with `-` instead of `:` after the file name and line number. Overlapping contexts are merged. Bad value: `grep: x: invalid context length argument`.

Colour

--color[=WHEN], GREP_COLORS
: Highlighting with the sl/cx/mt/ms/mc/fn/ln/bn/se/rv/ne capabilities. WHEN is `always`, `never` or `auto` (also `yes`/`force`, `no`/`none`, `tty`/`if-tty`); without WHEN it means `auto`, which colours only when standard output is a terminal and TERM is set and not `dumb`. Default colours: match `01;31`, file name `35`, line number `32`, byte offset `32`, separators `36`. See ENVIRONMENT.

Binary files

-a, -I, --binary-files, -U
: Binary file handling: NUL bytes and, in UTF-8 locales, invalid encodings make a file binary. The default `--binary-files=binary` prints `grep: FILE: binary file matches` to standard error instead of the lines. `-a` (`text`) prints them anyway; `-I` (`without-match`) treats the file as having no match. `-U` (`--binary`) is accepted and does not strip CR (there is no CR stripping on Linux).

Files and directories

-r, -R, -d, -D, --include, --exclude, --exclude-from, --exclude-dir
: `-r` recurse into directories, following symbolic links only on the command line (links met inside the tree are skipped); `-R` follow all links. `-d ACTION` is `read` (default: a directory operand is an error `grep: DIR: Is a directory`), `skip`, or `recurse`; `-D ACTION` is `read` or `skip` for devices, FIFOs and sockets. Globs match file names (`--include='*.c'`); `--exclude-dir=GLOB` skips directories; `--include` and `--exclude` also apply to files named on the command line. With `-r` and no FILE, grep searches `.` and omits the `./` prefix from names.

Buffering

--line-buffered, -u
: Flush every line (useful in a pipeline such as `tail -f log | grep --line-buffered x | other`); obsolete -u accepted.

Help

--help, --version
: Print help (standard output, status 0) or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. The pattern still comes from the command line unless `-e` or `-f` gives it. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

- Matcher letters: one of `-E -F -G -P`; repeating the same one is fine, two different ones is an error.
- Output mode precedence: `-q` (nothing) beats `-l`/`-L` (names only), which beat `-c` (counts; with both `-l` and `-c`, each file gets its count line and its name line), which beat `-o`, which beats whole-line output. `-c -o` counts lines, not matches (use `--count-matches` for matches).
- `-m NUM` stops after NUM selected lines per file. With `-c` the count never exceeds NUM.
- `-v` with `-o` prints nothing (a non-matching line has no matching part), but the status is 0 when lines were selected.
- `-H` / `-h`: the last wins. By default the file name is shown when there are several files or with `-r` on a directory.
- `-r` and `-R`: `-R` follows all symbolic links, `-r` only those named on the command line.
- Equivalent short forms: `-NUM` is `-C NUM`; `-y` is `-i`.

# OPERANDS

PATTERNS
: The first operand unless `-e`/`-f` is used. Newline-separated list. Quote it so the shell does not expand it. A leading `-` needs `-e` or `--`.

FILE
: Files, directories (with `-r`/`-d`), `-` for standard input. With no FILE: standard input, or `.` with `-r`. Named files that do not exist are reported as `grep: FILE: No such file or directory` and make the status 2, but the other files are still searched.

# INPUT

Input is read as bytes in blocks; lines end at newline (or NUL with `-z`). A last line without a newline is matched and printed, and grep adds a newline to it. Encoding: if the locale (`LC_ALL`, `LC_CTYPE` or `LANG`) names UTF-8, patterns and `-i`, `-w`, `.` and classes work on characters, and invalid UTF-8 makes a file binary; in any other locale each byte is a character. Very long lines are read whole (memory grows with the longest line). Standard input is read as a stream.

# OUTPUT

Standard output

Selected lines, or counts (`-c`), or file names (`-l`/`-L`, one per line or NUL-terminated with `-Z`), or JSON (`--json`). Line prefix order is `FILE`, `LINE`, `BYTE` followed by `:` for a selected line or `-` for a context line; `-T` adds a tab after the prefixes. Group separators `--` appear between non-contiguous context groups. With `-c` and several files the form is `FILE:COUNT`.

Standard error

`grep: FILE: binary file matches`, errors for unreadable files, regex errors, warnings (deprecated GREP_COLOR). `-s` omits the messages about unreadable files.

# PERL PATTERNS

`-P` takes the pattern syntax of PCRE2 10.46, described in pcre2pattern(3), as GNU grep 3.12 sets it up:

- One pattern only.
- `\d` matches ASCII digits in every locale, until `(?-aD)`.
- `$` matches only at the end of the line (with `-z`, of the record), and `.` does not match a newline within a `-z` record.
- In a UTF-8 locale the pattern and the text are characters, with Unicode properties behind `\w`, `\s`, `\b` and the POSIX classes. In other locales they are bytes and those are ASCII.
- `-w` and `-x` wrap the pattern, so a recursion `(?R)` takes the wrapping with it. With `-w` the settings at the start of a pattern, such as `(*UCP)`, are refused.

Back-references, recursion, conditionals, `\K`, `\R`, `\X`, look-around of fixed and variable width, script runs and the backtracking verbs all work.

Known differences from GNU grep:

- The Unicode data is 18.0.0, PCRE2 10.46 has 16.0.0.
- `\X` breaks a run of regional indicators into flags of two, as Unicode says; PCRE2 10.46 keeps the run together.
- PCRE2 finds some matches, and gives up on some searches, by optimisations this engine does not have: with `a*(?:x)?+a` it finds nothing in `a` (it makes `a*` possessive), and a recursion that consumes nothing may end here in the limit message where GNU reports no match, or the reverse. The same holds for where the backtracking verbs act when the pattern does not start with one fixed character.
- A search that gives up is reported as in DIFFERENCES FROM GNU.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | A line was selected. |
| 1 | No line was selected. |
| 2 | An error occurred (unless -q found a match). |

For `-L` the status still reports whether a line was selected, not whether a file was listed: `grep -L apple fruit f2` lists nothing and exits 0 when both files contain "apple". With several files and an error on one (a missing file) the status is 2 even if other files matched, except under `-q`, where finding a match ends the search and the status is 0.

# ENVIRONMENT

LC_ALL, LC_CTYPE, LANG
: Searched in this order, the first non-empty one counts; a value containing `UTF-8` or `utf8` (any case) selects UTF-8 matching, anything else is treated as the C locale (bytes). Collation and message translation are not supported.

GREP_COLORS
: Colon-separated capabilities, `NAME=SGR` or flags: `mt=` (match, both selected and context), `ms=` and `mc=` (match in selected / context line), `sl=`, `cx=` (whole selected / context lines), `fn=` (file name), `ln=` (line number), `bn=` (byte offset), `se=` (separators), `rv` (swap sl and cx with -v), `ne` (omit the erase-to-end-of-line sequence `\33[K`). Default: `ms=01;31:mc=01;31:sl=:cx=:fn=35:ln=32:bn=32:se=36`.

GREP_COLOR
: Deprecated; sets the match colour but prints `grep: warning: GREP_COLOR='...' is deprecated; use GREP_COLORS='mt=...'`. GREP_COLORS wins.

TERM
: With `--color=auto`, colour is used only if TERM is set, not `dumb`, and stdout is a terminal.

# FILES

Files named on the command line, files found by `-r`, the pattern files of `-f`, the exclusion file of `--exclude-from`, `.gitignore` and `.ignore` with `--ignore-vcs`. grep never modifies anything.

# EXTENSIONS (NOT IN GNU)

Every option below is opt-in; without it grep behaves as GNU grep 3.12 (decision 0006). The long names are listed in `--help` on lines ending in "(not in GNU)". Where an extension's short letter would clash with GNU's, only the long form exists. Where ripgrep, ugrep and FreeBSD grep disagree with GNU on what an option means, GNU wins.

From ripgrep (tested against `rg` 15):

--json
: Print JSON Lines in ripgrep's message schema (`begin`, `match`, `context`, `end`, `summary`); text that is not UTF-8 is `{"bytes": base64}`. Binary detection is off (every file is searched as text), `-o` is ignored. Nothing but JSON is written: there are no group separators, `--stats` adds nothing (the `end` and `summary` messages carry the numbers), and `-c`, `-l`, `-L` and `--count-matches` are refused (status 2; ripgrep instead lets whichever of the two comes last win).

--smart-case
: Ignore case unless a pattern has an uppercase letter (an escaped letter such as `\S` does not count). `-i` wins.

--glob=GLOB
: With `-r`: include files matching GLOB; `!GLOB` excludes. Later globs win; a file matching no glob is excluded when any include glob exists. A pattern without a slash matches the file name at any depth, otherwise the path; `**` spans directories. Files named on the command line are never filtered.

--type=NAME, --type-not=NAME, --type-list
: With `-r`: only (or never) files of a built-in type such as `c`, `py`, `rust`, `zig`, `md`. `--type-list` prints the table (a subset of ripgrep's, same names and globs).

--hidden, --no-hidden
: GNU `-r` searches hidden files; `--hidden` says so explicitly and `--no-hidden` skips names starting with a dot.

--ignore-vcs, --no-ignore
: With `-r`, honour `.gitignore` and `.ignore` files found in the searched directories (negation, `dir/`, anchored and `**` patterns). Off by default, so recursion stays GNU. `--no-ignore` turns it off again. An ignore file is used only if it is a regular file of at most 4 MiB, and a `.gitignore` only if it is not a symbolic link (as in git); otherwise a warning says so (`-s` silences it) and nothing is hidden on its account.

--replace=TEXT
: Print each selected line with every match replaced by TEXT, or with `-o` only the replaced matches. TEXT may use `$1`, `${name}`, `$name` (longest word) and `$$`; an unknown group is empty.

--count-matches
: Per file, the number of matches (not lines); files without matches are not listed.

--stats
: After the results print the number of matches, lines, files, bytes and the time spent.

--max-columns=NUM, --max-columns-preview
: Lines (or with `-o`, matches) longer than NUM are replaced by `[Omitted long matching line]`; with the preview option the first NUM bytes are shown.

--sort=KEY, --sortr=KEY
: With `-r`, visit directory entries in order: `path` (also `name`), `modified`, `accessed`, `created`, `size`, `none`. `--sortr` reverses; ugrep's `rname`, `rsize`, ... spelling is accepted.

From ugrep:

--and=PATTERN, --andnot=PATTERN, --not=PATTERN, --bool
: Boolean queries. `-e A -e B --and -e C` selects lines with (A or B) and C; `--andnot P` is `--and --not P`; `--not P` alone adds "or not P" to the current group. `--bool` reads PATTERN as a query: spaces mean AND, `|` or OR, `-` or NOT, parentheses group, "quoted" is a literal. The pattern syntax is the one chosen with -E/-F/-G/-P (GNU's default -G, not ugrep's -E).

From FreeBSD grep (tested against the FreeBSD grep of the Chimera Linux sysroot):

-O, -p, -S
: With `-r`: follow directory links on the command line only (`-O`), never (`-p`), or everywhere (`-S`). Links to files met while walking are read with `-O` and `-p`, unlike GNU `-r`.

--include-dir=GLOB
: With `-r`, search only directories whose name matches GLOB (the starting directory included).

--mmap
: Accepted and ignored.

--decompress
: Search inside gzip, zlib, xz and zstd files (recognised by their magic number) and, otherwise, the file as it is. All gzip members, xz streams and zstd frames of a file are searched; if anything else follows gzip, zlib or xz data (zero padding aside), what could be decompressed is searched, the rest is reported and the status is 2. bzip2, lzma and lz4 are not supported (a diagnostic is printed and the file is searched as is). Standard input is not decompressed. FreeBSD's `-J`, `-Z`, `-X`, `-M` and `-z` conflict with GNU and are not provided. A file is checked before any of it is shown. Gzip, zlib and zstd data that decodes to more than 32 MB is read twice for that and not held in memory; xz data is always held whole.

Abbreviations of long options keep GNU's meaning: `--cou` is `--count` although `--count-matches` also starts that way.

# EXAMPLES

The examples use these files:

    $ printf 'apple pie\nbanana split\nCherry tart\napple crumble\nfig\n' > fruit
    $ printf 'apple\nzzz\n' > f2

Basic search, line numbers, counting, inverting

    $ grep apple fruit
    apple pie
    apple crumble
    $ grep -n apple fruit
    1:apple pie
    4:apple crumble
    $ grep -c apple fruit
    2
    $ grep -v apple fruit
    banana split
    Cherry tart
    fig

Case-insensitive, whole word, whole line

    $ grep -i cherry fruit
    Cherry tart
    $ grep -w fig fruit
    fig
    $ grep -x fig fruit
    fig

Only the matching part, with byte offsets

    $ grep -o 'a[a-z]*' fruit
    apple
    anana
    art
    apple
    $ grep -ob an fruit
    11:an
    13:an

Extended regular expressions, fixed strings, Perl syntax

    $ grep -E 'pie|tart' fruit
    apple pie
    Cherry tart
    $ grep -F 'a.b' fruit          # a literal dot, no match here
    $ grep -P '^\w+ \w+$' fruit
    apple pie
    banana split
    Cherry tart
    apple crumble

Context around a match

    $ grep -C1 -n -e pie -e fig fruit
    1:apple pie
    2-banana split
    --
    4-apple crumble
    5:fig

Several files, listing names

    $ grep -c apple fruit f2
    fruit:2
    f2:1
    $ grep -l apple fruit f2
    fruit
    f2
    $ grep -L zzz fruit f2
    fruit

Recursive search in a source tree

    $ grep -rn 'TODO' src/
    $ grep -r --include='*.c' --include='*.h' apple .
    $ grep -r --exclude-dir=.git --exclude-dir=node_modules foo .
    $ grep -rl apple tree | sort          # file names only

Safe use with xargs (names with spaces)

    grep -rlZ 'old_name' . | xargs -0 sed -i 's/old_name/new_name/'

(`-Z` ends each name with NUL; `xargs -0` reads that. The `sed -i` edits files in place: try without `-i` first.)

Reading standard input, pipelines

    $ echo apple | grep -H apple
    (standard input):apple
    $ echo apple | grep --label=IN -H apple
    IN:apple
    ps aux | grep '[s]shd'        # the bracket keeps grep from matching itself
    tail -f app.log | grep --line-buffered ERROR | cat

Several patterns, patterns from a file

    grep -e apple -e fig fruit
    grep -F -f words.txt fruit      # every line of words.txt is a fixed string

Status in scripts

    if grep -q apple fruit; then echo found; fi
    grep -q apple fruit f2 nofile; echo $?     # 0: -q stops at the first match

Patterns that start with a dash

    grep -e '-x' fruit
    grep -- '-x' fruit

Binary files

    $ grep apple bin.dat
    grep: bin.dat: binary file matches
    $ grep -a apple bin.dat          # print the lines anyway
    $ grep -I apple bin.dat          # skip binary files silently

Colour

    $ grep --color=always -n apple fruit
    (match in bold red, line number green, colon cyan)
    GREP_COLORS='mt=01;34:ln=33' grep --color=always -n apple fruit

Extensions

    grep --json fig fruit                 # JSON Lines
    grep --count-matches a fruit          # 6 matches in 4 lines
    grep --bool 'apple -pie' fruit        # apple but not pie
    grep -r --type=c --smart-case todo .

Names from another command

    ls --json fruit f2 | grep --json-in apple

# DIAGNOSTICS

grep: FILE: No such file or directory
: The file does not exist. Status 2 (other files are still searched). Silenced by `-s`, status unchanged.

grep: FILE: Permission denied
: No read permission. Status 2.

grep: DIR: Is a directory
: A directory was named without `-r` (or `-d recurse`). Use `-r`, or `-d skip` to ignore it. Status 2.

grep: FILE: binary file matches
: The file contains a NUL byte (or, in a UTF-8 locale, invalid UTF-8) and a line matched; the lines are not shown. Use `-a` to see them, `-I` to skip such files, or `--binary-files=without-match`. Printed to standard error; status 0.

grep: Unmatched ( or \(
: A bracket in a basic or extended pattern is not closed. Escape it, use `-F` for a literal string, or fix the pattern. Status 2.

grep: invalid Perl regular expression: missing closing parenthesis (at offset 0 in '(')
: A `-P` pattern error with the offset. Status 2.

grep: the -P option only supports a single pattern
: Two different patterns were given to `-P` (by `-e`, `-f` or a newline in the pattern). Join them with `|`. A pattern repeated word for word counts once. Status 2.

grep: conflicting matchers specified
: Two of -E -F -G -P. Status 2.

grep: x: invalid context length argument
: `-A`, `-B` or `-C` needs a number. Status 2.

grep: invalid max count, grep: unknown binary-files type
: A bad `-m` value or `--binary-files=` type. Status 2.

Usage: grep [OPTION]... PATTERNS [FILE]...
: No pattern given. Followed by `Try 'grep --help' for more information.` Status 2.

grep: warning: GREP_COLOR='1;32' is deprecated; use GREP_COLORS='mt=1;32'
: The deprecated variable is set. Not fatal.

grep: --json cannot be used with -c (--count); the JSON messages carry the file names and counts
: JSON mode refuses `-c`, `-l`, `-L` and `--count-matches`. Status 2.

# SECURITY CONSIDERATIONS

Patterns and files are untrusted data. Regular expression matching can take a long time on adversarial patterns and inputs; grep's matcher gives up on a line that exceeds its limits (the error `regular expression search exceeded its limits` and status 2 are reported rather than hanging). With `-r`, symbolic links are not followed inside the tree (`-R` follows them, `-S` follows all), so a link cannot point a search at unrelated files unless you ask. Terminal control characters in matching lines are printed as they are; view untrusted data with `grep ... | cat -v`. `--decompress` and `--json` read data only; no program is run. Names that start with `-` need `--` or `./`.

# RESOURCE USAGE

grep reads a block at a time and keeps the current line and, for context, a few lines; memory is proportional to the longest line (and to `-B`/`-A` context). With many patterns grep builds a lazily constructed DFA, so the first lines can cost more. `--decompress` of xz data and `--bool` queries can use more memory. Use `-m` to stop early, `-q` to stop at the first match, and `-F` for the fastest literal search.

# SIGNALS

No special handling; SIGINT or SIGTERM ends grep. SIGPIPE (the reader of the pipe has exited, for example `grep x big | head -1`) ends grep silently.

# TROUBLESHOOTING

No output, status 1

Nothing matched: check case (`-i`), regular-expression syntax (`-E` for `|` `+` `?` `()` `{}`; in basic syntax write `\|`), special characters (`.` and `*` are not literal; use `-F`), and trailing carriage returns in Windows files (`$` does not match before CR on Linux). `grep -c PATTERN FILE` shows quickly whether anything matched.

"binary file matches" instead of lines

Add `-a`; if the file is text in another encoding (Latin-1, UTF-16), convert it first, or use `LC_ALL=C grep ...` so bytes are not validated as UTF-8.

Matches missing with non-ASCII text

Set a UTF-8 locale (`LANG=en_US.UTF-8`); in other locales `-i`, `.` and `\w` work on bytes only.

Status 2 although lines were printed

At least one file could not be read; see the messages on standard error. `-s` hides messages but not the status; `-q` returns 0 as soon as there is a match.

Different results from GNU grep with `-P`

The engine is regex-zig, not PCRE2; PERL PATTERNS lists the known differences.

Recursive search is slow or too wide

Narrow it with `--include`, `--exclude-dir`, `--type`, or `--ignore-vcs`; hidden files are searched by default with `-r` (`--no-hidden` to skip).

Output has `--` lines

These separate non-adjacent context groups; remove with `--no-group-separator`.

# CAVEATS

`grep -r PATTERN` without a directory searches the current directory, not standard input; use `-` to read standard input. `-L` exits 0 when some line was selected anywhere, not when a file was listed. `-o -v` prints nothing but the status can still be 0. `-c` counts lines; `--count-matches` counts matches. A missing newline at the end of the last line is added in the output. Hidden directories (such as `.git`) are searched by `-r` unless excluded.

# DIFFERENCES FROM GNU

Diagnostics are clearer than GNU's where GNU is silent or uninformative (decision 0005 update). Standard output and the exit status are GNU's; only the text on standard error differs.

- An invalid `-P` pattern: GNU prints PCRE's message; we print `invalid Perl regular expression: REASON (at offset N in 'PATTERN')`.
- A regular expression search that gives up (the backtracking or stack limit of regex-zig on a line): GNU -P prints `exceeded PCRE's backtracking limit` and exits 2; we print `FILE: regular expression search exceeded its limits near line N; lines it gave up on were treated as not matching`, exit status 2.
- Out of memory: GNU prints `memory exhausted`; we add what usually causes it (a huge pattern list or a line larger than memory).
- `--decompress` problems: damaged data and unsupported formats are named.
- An invalid `--bool` query, `--type` name or `--sort` key says what is wrong; GNU has no such options.

One limit: with `-i` in a UTF-8 locale and a list of more than 1000 plain strings, ASCII `i` and `s` do not match the dotless i (U+0131) and the long s (U+017F); GNU matches them.

# OPTION REFERENCE

Every option as `grep --help` lists it, with its long names. Descriptions follow the built-in help.

-E, --extended-regexp
: PATTERNS are extended regular expressions

-F, --fixed-strings
: PATTERNS are strings

-G, --basic-regexp
: PATTERNS are basic regular expressions

-P, --perl-regexp
: PATTERNS are Perl regular expressions

-e, --regexp=PATTERNS
: use PATTERNS for matching

-f, --file=FILE
: take PATTERNS from FILE

-i, --ignore-case
: ignore case distinctions in patterns and data

--no-ignore-case
: do not ignore case distinctions (default)

-w, --word-regexp
: match only whole words

-x, --line-regexp
: match only whole lines

-z, --null-data
: a data line ends in 0 byte, not newline

--smart-case
: ignore case unless a pattern has an uppercase letter (not in GNU)

--and=PATTERN, --andnot=PATTERN, --not=PATTERN
: boolean query terms (not in GNU)

--bool
: PATTERN is a Boolean query: A B, A|B, -A, (A B) (not in GNU)

-s, --no-messages
: suppress error messages

-v, --invert-match
: select non-matching lines

-V, --version
: display version information and exit

--help
: display this help text and exit

--json
: print results as JSON Lines (ripgrep schema) (not in GNU)

--stats
: print search statistics after the results (not in GNU)

--decompress
: search inside gzip, zlib, xz and zstd files (not in GNU)

--mmap
: accepted and ignored (FreeBSD) (not in GNU)

-m, --max-count=NUM
: stop after NUM selected lines

-b, --byte-offset
: print the byte offset with output lines

-n, --line-number
: print line number with output lines

--line-buffered
: flush output on every line

-H, --with-filename
: print file name with output lines

-h, --no-filename
: suppress the file name prefix on output

--label=LABEL
: use LABEL as the standard input file name prefix

-o, --only-matching
: show only nonempty parts of lines that match

-q, --quiet, --silent
: suppress all normal output

--binary-files=TYPE
: assume that binary files are TYPE; TYPE is 'binary', 'text', or 'without-match'

-a, --text
: equivalent to --binary-files=text

-I
: equivalent to --binary-files=without-match

-d, --directories=ACTION
: how to handle directories; ACTION is 'read', 'recurse', or 'skip'

-D, --devices=ACTION
: how to handle devices, FIFOs and sockets; ACTION is 'read' or 'skip'

-r, --recursive
: like --directories=recurse

-R, --dereference-recursive
: likewise, but follow all symlinks

--include=GLOB
: search only files that match GLOB (a file pattern)

--exclude=GLOB
: skip files that match GLOB

--exclude-from=FILE
: skip files that match any file pattern from FILE

--exclude-dir=GLOB
: skip directories that match GLOB

-L, --files-without-match
: print only names of FILEs with no selected lines

-l, --files-with-matches
: print only names of FILEs with selected lines

-c, --count
: print only a count of selected lines per FILE

-T, --initial-tab
: make tabs line up (if needed)

-Z, --null
: print 0 byte after FILE name

--count-matches
: print the number of matches per FILE, not lines (not in GNU)

--replace=TEXT
: replace each match with TEXT ($1, ${name}) (not in GNU)

--max-columns=NUM
: omit lines longer than NUM bytes (not in GNU)

--max-columns-preview
: show the start of omitted lines (not in GNU)

--glob=GLOB
: include FILEs matching GLOB; '!GLOB' excludes (not in GNU)

--type=NAME, --type-not=NAME
: search only (or not) files of a type (not in GNU)

--type-list
: list the built-in file types and exit (not in GNU)

--hidden, --no-hidden
: search (default) or skip hidden files with -r (not in GNU)

--ignore-vcs
: with -r, honour .gitignore and .ignore files (not in GNU)

--no-ignore
: do not honour ignore files (default) (not in GNU)

--sort=KEY, --sortr=KEY
: order files with -r: path, modified, accessed, created, size (not in GNU)

--include-dir=GLOB
: with -r, search only directories matching GLOB (not in GNU)

-O, -p, -S
: with -r: follow links on the command line only, never, or all (not in GNU)

-B, --before-context=NUM
: print NUM lines of leading context

-A, --after-context=NUM
: print NUM lines of trailing context

-C, --context=NUM
: print NUM lines of output context

-NUM
: same as --context=NUM

--group-separator=SEP
: print SEP on line between matches with context

--no-group-separator
: do not print separator for matches with context

--color[=WHEN], --colour[=WHEN]
: use markers to highlight the matching strings; WHEN is 'always', 'never', or 'auto'

-U, --binary
: do not strip CR characters at EOL (MSDOS/Windows)

# COMPATIBILITY

Reference: GNU grep 3.12 (`/usr/bin/grep --version` on the development machine). Consulted 2026-11-07: the GNU grep manual (https://www.gnu.org/software/grep/manual/grep.html) and POSIX.1-2024 grep, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/grep.html. Behaviour was checked by differential tests against the GNU binary (`sh test/test_grep.sh`).

See docs/compatibility/grep.md for details.

# LIMITATIONS

- With four or more patterns the lines are selected by one lazily built DFA over all of them; `-o`, colours and `--replace` still try each pattern, and the first such use compiles every pattern separately. Patterns with back-references fall back to one search per pattern.
- Binary detection looks at each 96 KiB read rather than at GNU's buffer boundaries, so a NUL byte appearing far into a large file may switch to binary mode at a slightly different line.
- UTF-8 character classes use Unicode 16 tables and may differ from glibc's C.UTF-8 for rare code points; other locales are treated as C.

# SEE ALSO

egrep(1), fgrep(1), find(1), xargs(1), sed(1), diff(1), docs/compatibility/grep.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.


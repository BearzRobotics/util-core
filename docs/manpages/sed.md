# NAME

sed - stream editor for filtering and transforming text

# SYNOPSIS

    sed [OPTION]... SCRIPT [INPUT-FILE]...
    sed [OPTION]... -e SCRIPT [-e SCRIPT]... [-f SCRIPT-FILE]... [INPUT-FILE]...
    sed -i[SUFFIX] [OPTION]... SCRIPT FILE...
    sed --help | --version

# DESCRIPTION

**sed** reads text line by line, applies a small *script* of editing commands to every line, and writes the result. It is the standard tool for "find and replace in a file", "delete lines matching a pattern", "print line range", "insert a line", "edit file in place", "strip trailing whitespace", "rename text in many files", and other non-interactive edits. The script language and behaviour follow GNU sed 4.9.

How it works: sed keeps a buffer called the *pattern space*. For each input line (the *cycle*) it copies the line into the pattern space (without its newline), runs every script command whose *address* matches, then prints the pattern space (unless **-n**) and starts the next cycle. A second buffer, the *hold space*, survives between cycles and lets scripts remember text.

    input line --> pattern space --> [ command 1 ][ command 2 ]... --> print
                        ^   |                                          |
                        |   +-- h H g G x --> hold space (kept)        v
                        +------------------ next cycle <---------- stdout

Input comes from the INPUT-FILEs in order, as one continuous stream (line numbers and `$` span files) unless **-s** or **-i** is given, or from standard input when there is no file or the file is `-`.

If no **-e**/**-f** is given, the first non-option operand is the script. Several **-e**/**-f** pieces are joined, one per line, in the order given.

# CONVENTIONS

SCRIPT is a sequence of commands separated by newlines or semicolons: `[ADDRESS[,ADDRESS]][!]COMMAND`. Whitespace before a command or address is ignored. The commands `a i c r R w W : b t T e s y` read to the end of line (or to `}`/`;` in some GNU one-liner forms), so `-e` pieces are useful to end them. In regular expressions the default syntax is POSIX *basic* (BRE: `\(` `\)` `\{` `\}` `\|` `\+` `\?`); **-E** or **-r** selects *extended* (ERE: `(` `)` `{` `}` `|` `+` `?`).

# OPTIONS

-n, --quiet, --silent
: Do not print the pattern space at the end of each cycle; only `p`, `P`, `w` and the `s///p` flag print. The usual companion of `p`.

-e SCRIPT, --expression=SCRIPT
: Append SCRIPT to the program. May be repeated, and mixed with **-f**. Error messages count these as `-e expression #N`.

-f FILE, --file=FILE
: Append the commands in FILE (`-` means standard input). A first line `#n` (exactly) acts like **-n**. An unreadable FILE: `sed: couldn't open file FILE: ...`, exit 4. A read error partway also ends with 4 (GNU would run the part it read).

-E, -r, --regexp-extended
: Use extended regular expressions in the script and in addresses. Both letters are synonyms. In ERE grouping parentheses are not escaped; use `\(` for literal ones.

-i[SUFFIX], --in-place[=SUFFIX]
: Edit each FILE in place. sed writes a new file next to the original and renames it over the old one, so output goes to the files, not to standard output. With SUFFIX the original is kept as a backup: a `*` in SUFFIX stands for the file's base name, and a `/` in SUFFIX makes it a path (`-i'bk/*.orig'` stores `bk/NAME.orig`). `-i.bak` and `-i .bak` differ: the suffix must be attached to **-i**. The new file keeps the owner, group, permissions and POSIX access ACL of the old one as far as the user may set them. Implies **-s**. If the backup cannot be made sed stops with status 4 and leaves the file unchanged. Targets that are not regular files give `couldn't edit NAME: not a regular file` (status 4, other files still processed).

--follow-symlinks
: With **-i**, edit the file a symbolic link points to and keep the link. Without it, the link itself is replaced by a regular file holding the result.

-s, --separate
: Treat each file as a separate stream: line numbers restart, `$` means each file's last line, and `F`, `0,/re/`, ranges and `w` act per file.

-l N, --line-length=N
: Line wrap length for the `l` command (default 70; 0 means never wrap; `l N` in the script overrides it).

-z, --null-data
: Separate lines by NUL instead of newline (for use with `find -print0`, `sort -z`). `\n` inside the script then matches a real newline in the data.

-u, --unbuffered
: Flush output after every line and take no more from a pipe than is used, so sed can sit in the middle of an interactive pipeline.

--posix
: Disable GNU extensions that conflict with POSIX; in particular `N` on the last line quits without printing the pattern space (GNU prints it).

--sandbox
: Reject the `e`, `r` and `w` commands (and the `e` and `w` flags of `s`): `sed: -e expression #1, char 1: e/r/w commands disabled in sandbox mode`. Use when running scripts from untrusted sources.

--debug
: Print the canonical program, then each input line, the pattern space and each command executed, to standard output.

-b, --binary
: Accepted and ignored (no text/binary difference on this platform).

--help, --version
: Print help or version, exit 0, to standard output. Bare `sed` with no arguments prints the usage text and exits 1.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. The script still comes from the command line unless `-e` or `-f` gives it. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

## Option interactions and precedence

* **-n** versus `#n`: either suppresses automatic printing.
* **-i** implies **-s**; **-n -i** writes only what `p`/`w` print into the file.
* **-i** with no script prints the usage text and exits 1.
* **-z** changes the line terminator of input and output; newlines inside the data are then ordinary characters (`l` shows them as `\n`).
* **--posix** and **--sandbox** only restrict; they never add features.

# OPERANDS

SCRIPT
: Required unless **-e** or **-f** gives it.

INPUT-FILE
: Files to read; `-` is standard input. A missing file: `sed: can't read nosuch: No such file or directory`; processing continues with the other files and the exit status becomes 2.

# SCRIPT LANGUAGE

## Addresses

| Form | Selects |
|---|---|
| `N` | line number N (first line is 1; continuous across files unless **-s/-i**) |
| `$` | the last line (of the last file, or of each file with **-s/-i**) |
| `/RE/` | lines matching the regular expression; `\cREc` uses another delimiter c; flags `I` (ignore case) and `M` (multi-line) may follow |
| `FIRST~STEP` | every STEP-th line starting at FIRST (`0~2` even lines, `1~2` odd) |
| `ADDR1,ADDR2` | a range, inclusive; if ADDR2 is a number not above ADDR1's line, only one line |
| `ADDR1,+N` | ADDR1 and the N lines after it |
| `ADDR1,~N` | ADDR1 up to the next line whose number is a multiple of N |
| `0,/RE/` | like `1,/RE/` but RE may match the very first line |
| `ADDR!` | lines NOT selected (spaces before the command are allowed) |

An empty regex (`//`) reuses the last regex used at run time; with none: `no previous regular expression`.

## Commands

| Command | Action |
|---|---|
| `{ ... }` | group commands under one address |
| `s/RE/REPL/FLAGS` | substitute (see below) |
| `y/SRC/DST/` | transliterate characters, like tr(1); strings must have equal length |
| `p` | print the pattern space |
| `P` | print up to the first newline |
| `d` | delete the pattern space, start next cycle |
| `D` | delete up to the first newline and restart the cycle without reading input if any text remains |
| `n` / `N` | replace / append the next input line (`N` joins with newline); at end of input GNU prints the pattern space, **--posix** does not |
| `g` / `G` | copy / append the hold space into the pattern space |
| `h` / `H` | copy / append the pattern space into the hold space |
| `x` | exchange pattern space and hold space |
| `a TEXT` | queue TEXT to print at the end of the cycle (`a\` followed by lines for multi-line text) |
| `i TEXT` | print TEXT immediately |
| `c TEXT` | replace the selected line (range: at the range end) with TEXT |
| `=` | print the current line number |
| `l [N]` | print the pattern space unambiguously (`\t`, `\\`, octal escapes, `$` at end), wrapping at N or **-l** |
| `r FILE` | queue the contents of FILE for the end of the cycle (a missing file is silent) |
| `R FILE` | queue one line of FILE per execution |
| `w FILE` | write the pattern space to FILE (created or truncated; `/dev/stdout`, `/dev/stderr` are special) |
| `W FILE` | write the first line of the pattern space to FILE |
| `b [LABEL]` | branch to `:LABEL` (end of script when omitted) |
| `t [LABEL]` / `T [LABEL]` | branch if a substitution succeeded since the last input line or `t`/`T` / if none did |
| `:LABEL` | define a label |
| `q [CODE]` / `Q [CODE]` | quit after printing / quit without printing; exit status CODE |
| `e [CMD]` | execute CMD (or the pattern space) with `/bin/sh -c` and use its output |
| `F` | print the current input file name (`-` for standard input) |
| `z` | empty the pattern space |
| `v [VERSION]` | require at least this sed version; asks for a newer one than 4.9 give `expected newer version of sed` |
| `#` | comment to end of line |

## The `s` command

`s/REGEXP/REPLACEMENT/FLAGS` finds REGEXP in the pattern space and replaces the match. Any character can be the delimiter (`s|/usr|/opt|`). In REPLACEMENT: `&` is the whole match, `\1` to `\9` are groups, `\n` newline, `\t` TAB, `\xHH`, `\L \U \l \u \E` change case, `\&` a literal ampersand.

FLAGS (combinable):

| Flag | Meaning |
|---|---|
| `g` | replace every match in the line |
| `N` | replace only the Nth match; `Ng` replaces the Nth and all after |
| `p` | print the pattern space if a replacement was made (use with **-n**) |
| `w FILE` | write the pattern space to FILE if a replacement was made |
| `I`, `i` | ignore case |
| `M`, `m` | multi-line mode: `^`/`$` match at embedded newlines |
| `e` | execute the pattern space as a command and use its output |

A reference to a group the regex does not have is an error (`invalid reference \1 on `s' command's RHS`).

# INPUT

Text, split at newlines (or NUL with **-z**). Bytes are not decoded (C locale), so `.` matches one byte. A missing newline on the last line is preserved on output. Standard input is read when no FILE is named. With **-i**, each file is read completely and the new version is installed when its end is reached.

# OUTPUT

Standard output
: The edited stream (unless **-i**, where it is the files). `i`, `a`, `r`, `=` and `l` output goes there too, interleaved in cycle order. `w /dev/stdout` shares the same stream.

Standard error
: Script errors, `can't read` messages, `w /dev/stderr` text, warnings for **-i** permission issues.

Files
: `w` and `s///w` files are created or truncated when the script is loaded, even if never written.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid command, option or script (including the usage text printed when called without a script). |
| 2 | An input file could not be read; the others were processed. |
| 4 | I/O error or other fatal error (cannot open a script file, cannot rename, cannot edit a non-regular file, ...). |
| N | From `q N` or `Q N`. |

# ENVIRONMENT

None. Locale variables are ignored; behaviour is that of the C locale. The `e` command and `s///e` run `/bin/sh -c`.

# FILES

SCRIPT-FILE (**-f**), `w`/`r`/`R` files, backup files made by **-i** SUFFIX. Temporary files for **-i** are created in the directory of the edited file and renamed over it.

# EXAMPLES

Run in a scratch directory with `n` containing the lines `one`, `two`, `three`, `four`.

Replace text, first match per line, all matches:

    $ sed 's/o/0/' n | head -2
    0ne
    tw0
    $ sed 's/o/0/g;2q' n        # substitute everywhere, stop after line 2
    0ne
    tw0

Print only selected lines:

    $ sed -n '2,3p' n           # lines 2 to 3
    two
    three
    $ sed -n '$p' n             # last line
    four
    $ sed -n '/t/p' n           # lines containing t
    two
    three

Delete lines:

    sed '2d' n                  # line 2
    sed '/two/,/three/d' n      # a range between two patterns
    sed '/^$/d' file            # empty lines
    sed '0~2d' n                # even-numbered lines

Insert, append and change text:

    $ sed '2i INS' n | head -3
    one
    INS
    two
    $ sed '2c CHG' n | head -3
    one
    CHG
    three

Extended regex and groups (swap two characters):

    $ sed -E 's/(o)(n)/\2\1/' n | head -1
    noe

Reverse the order of lines (tac), join pairs of lines:

    $ sed '1!G;h;$!d' n | tr '\n' ' '
    four three two one
    $ sed 'N;s/\n/+/' n
    one+two
    three+four

Number lines, count lines:

    $ sed -n '$=' n
    4

Trim trailing blanks and upper-case a line:

    sed 's/[ \t]*$//' file
    sed 's/.*/\U&/' file

Edit files in place, keeping a backup, then many files:

    sed -i.bak 's/old/new/g' config.txt
    sed -i'bk/*.orig' 's/one/1/' t3          # backup goes to bk/t3.orig
    find . -name '*.txt' -exec sed -i 's/foo/bar/g' {} +
    find . -type f -print0 | xargs -0 sed -i 's/foo/bar/g'

Edit through a symbolic link without replacing it:

    sed --follow-symlinks -i 's/two/TWO/' lnk

Exit status from a script (grep-like test):

    sed -n '/two/{p;q}' n; echo $?          # 0
    sed -n '/two/q5' n; echo $?             # 5

Case-insensitive address, multi-command script file:

    sed -n '/ONE/I p' n
    cat > prog.sed <<'S'
    /one/,/two/ {
        s/o/0/
    }
    S
    sed -f prog.sed n

# DIAGNOSTICS

sed: -e expression #1, char 1: unknown command: `k'
: A letter that is not a sed command. `char N` is the position in the whole `-e` string; `expression #N` counts the **-e** pieces (`file F line N` for **-f**).

sed: -e expression #1, char 5: unterminated `s' command
: Missing closing delimiter, e.g. `s/a/b`. Check quoting and delimiters.

sed: -e expression #1, char 2: unterminated address regex
: `/x` without the closing slash.

sed: -e expression #1, char 0: unmatched `{'; sed: -e expression #1, char 2: unexpected `}'
: Unbalanced braces. Each `{` needs a `}` .

sed: can't find label for jump to `nolabel'
: `b`/`t`/`T` names a label without `:nolabel`. Exit status 4.

sed: -e expression #1, char 7: Unmatched ( or \(
: In BRE, use `\(`; in ERE with **-E**, `(`. Escape literal parentheses accordingly.

sed: -e expression #1, char 7: invalid reference \1 on `s' command's RHS
: The replacement uses a group the pattern lacks.

sed: -e expression #1, char 9: strings for `y' command are different lengths
: `y` needs equal-length (after escapes) strings.

sed: -e expression #1, char 7: unknown option to `s'
: A bad flag after the last delimiter, often an unescaped `/` inside the regex or replacement. Use another delimiter: `s|/a|/b|`.

sed: -e expression #1, char 2: invalid usage of line address 0
: Only `0,/RE/` is allowed.

sed: -e expression #1, char 1: e/r/w commands disabled in sandbox mode
: Remove **--sandbox** or the command.

sed: can't read nosuch: No such file or directory
: Input file missing or unreadable; other files continue, exit status 2.

sed: couldn't open file nosuch: No such file or directory
: The **-f** script file could not be opened. Exit 4.

sed: couldn't edit NAME: not a regular file
: **-i** on a directory, device or pipe. Exit 4.

sed: -e expression #1, char 5: expected newer version of sed
: The `v` command asked for a version above 4.9.

sed: warning: FILE: could not keep the group (...); the new group gets only the permissions of others
: **-i** could not preserve the group; see DIFFERENCES FROM GNU.

sed: couldn't write N items to stdout: ...; sed: cannot rename FILE: ...; sed: couldn't close FILE: ...
: Fatal I/O errors (disk full, read-only directory). With **-i** the original is left unchanged. Exit 4.

# CAVEATS

* **-i** is destructive: the original is replaced as soon as the edit of that file is complete, and without a SUFFIX there is no backup. Test the script on a copy first, or use `-i.bak`. If sed fails while writing or closing, the original file is left unchanged.
* A symbolic link edited with **-i** is replaced by a regular file unless **--follow-symlinks** is given. Hard links to the file are broken.
* `w FILE` truncates FILE even if no line matches.
* `$` with several files and no **-s** is the end of the last file only.
* `N` on the last line prints the pattern space (GNU behaviour); **--posix** discards it.
* `s/.../.../` on a regex containing `/` needs a different delimiter or `\/`.
* Shell quoting matters: use single quotes around scripts, and `"` only if you want the shell to expand `$`.
* `sed --debug` writes its trace to standard output, mixed with results.
* The `e` command and `s///e` run shell commands; never use with untrusted scripts or data (use **--sandbox** for scripts).

# TROUBLESHOOTING

My substitution does nothing
: The regex is BRE by default: `+`, `?`, `|`, `(`, `)` are literal; write `\+` or use **-E**. Also check case (add the `I` flag).

`unknown option to s`
: The text contains the delimiter; switch the delimiter or escape it.

`sed -i .bak 's/a/b/' file` fails with "unknown command: `.'"
: The backup suffix must be attached to the option (`-i.bak`); with a space, `.bak` is taken as the script.

No output
: With **-n** you must print with `p`. Without **-n**, `d` or `c` may have removed everything.

Windows line endings remain
: `sed 's/\r$//'` removes CR.

File was not modified though sed printed it
: Without **-i** the result goes to standard output. Redirect to a new file (not onto the input) or use **-i**.

# DIFFERENCES FROM GNU

- A failed write to the file of a `w` command names that file; GNU says `couldn't flush <unknown>`.
- A script file that cannot be read to its end (any error but reading a directory) ends sed with status 4; GNU sed runs the part it read.
- A range `ADDR,+N` whose end is past the largest line number goes to the end of the input; GNU's sum wraps around and ends it at once.
- `-i`, when the new file cannot be given the old one's group: GNU says nothing and keeps the group permission bits, which then apply to another group. We limit that group to what others had, drop the set-group-ID bit and warn on standard error. The set-user-ID bit is likewise dropped when the owner cannot be kept. Output and exit status are as in GNU.
- `-i`, when the mode or access ACL cannot be set on the new file: we warn on standard error; the new file allows nobody more than the old one did.


# SEE ALSO

grep(1), awk(1), tr(1), ed(1), cut(1), sort(1), docs/compatibility/sed.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU sed 4.9 (`/usr/bin/sed --version` on the development machine). Consulted 2026-11-07: the GNU sed manual (https://www.gnu.org/software/sed/manual/sed.html) and POSIX.1-2024 sed, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/sed.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_sed.sh`).

See docs/compatibility/sed.md for details.

# LIMITATIONS

- Regular expressions use the Perl-dialect engine of regex-zig through src/posixre.zig. Alternation is made leftmost-longest, as in POSIX and GNU, except in patterns containing `$` or a word anchor, which are leftmost-first; group positions follow the Perl rule.
- `--debug` prints the canonical program and a per-line trace on standard output; the layout is compared with GNU only informally.
- C locale only: no multibyte characters.
- `-i` does not carry over other extended attributes (GNU sed does not either), nor an SELinux context (GNU sed does).
- `e` and `s///e` run the command with `/bin/sh -c` and read its output through a pipe; no temporary file is used.
- `--version` prints an abbreviated banner.


# VERSION

This manual describes util-core 0.6.3.

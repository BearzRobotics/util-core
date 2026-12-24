# NAME

dircolors - output commands to set the LS_COLORS environment variable

# SYNOPSIS

    dircolors [OPTION]... [FILE]

# DESCRIPTION

Read a color database (FILE, standard input when FILE is -, or the built-in database) and print the shell command that sets LS_COLORS, which `ls --color` uses to choose colors for file types and extensions. The output is meant to be evaluated by a shell, for example `eval "$(dircolors -b)"`.

The built-in database is the standard set of defaults. `dircolors --print-database` prints it so it can be copied and edited.

dircolors only translates a readable database into the compact `LS_COLORS` string (`di=01;34:*.gz=01;31:...`). It does not colour anything itself and does not change your environment: you must run the command it prints (usually with `eval`) in your shell startup file (`~/.bashrc`, `~/.profile`, `~/.zshrc`). Use it to change the colour of directories, executables, archives or any file extension, to turn colours off for dumb terminals, and to share one colour scheme between shells.

```text
 database file (or built-in) --parse--> keyword/value entries
          |                             + TERM / COLORTERM blocks filter
          v
  -b / -c / $SHELL  --> LS_COLORS='di=01;34:...:';  export LS_COLORS    (sh)
                    --> setenv LS_COLORS 'di=01;34:...:'                 (csh)
          |
          v   eval in your shell
   LS_COLORS in the environment --> ls --color, dir, vdir, tree, ...
```

## Value syntax

A VALUE is a list of SGR (Select Graphic Rendition) numbers separated by `;`, sent to the terminal as `ESC [ VALUE m`:

```text
 00 normal   01 bold   04 underline   05 blink   07 reverse
 30-37 foreground black red green yellow blue magenta cyan white
 40-47 background (same colours)      90-97 bright foreground
 38;5;N  256-colour foreground        48;5;N  256-colour background
 38;2;R;G;B  true-colour foreground   (terminal permitting)
 Example: 01;34 = bold blue, 40;33;01 = bold yellow on black
```

dircolors does not check that a VALUE makes sense; it copies it. Test colours with `--print-ls-colors`.

# OPTIONS

-b, --sh, --bourne-shell
: Output Bourne shell code: `LS_COLORS='...';` followed by `export LS_COLORS`.

-c, --csh, --c-shell
: Output C shell code: `setenv LS_COLORS '...'`.

-p, --print-database
: Print the built-in database and exit. The output is itself a valid database. Cannot be combined with a FILE, -b / -c, or --print-ls-colors.

--print-ls-colors
: Print one line per entry, colored as the entry says (`ESC[VALUEm`, the key, a tab, the value, `ESC[0m`). The strings are not shell-quoted. The escape sequences are the purpose of this option, so NO_COLOR does not apply. Cannot be combined with -b / -c or -p.

--help
: Print usage to standard output and exit.

--version
: Print version information to standard output and exit.

Long options may be abbreviated to an unambiguous prefix, and the short options may be clustered (`-bp`).

When neither -b nor -c is given, the syntax is chosen from $SHELL: C shell syntax if the last path component is exactly `csh` or `tcsh`, otherwise Bourne. If SHELL is unset or empty, an error is reported. If both -b and -c are given the last one wins.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU.

# DATABASE FORMAT

One entry per line: a KEYWORD, white space, then a VALUE, a list of SGR codes such as `01;34`. Blank lines are ignored. A `#` ends the line's value wherever it appears, which makes the rest a comment. White space around the value is removed. A line with a keyword but no value is an error.

KEYWORD is, case-insensitively, one of: NORMAL (NORM), FILE, RESET, DIR, LINK (LNK, SYMLINK), ORPHAN, MISSING, FIFO (PIPE), SOCK, BLOCK (BLK), CHAR (CHR), DOOR, EXEC, LEFTCODE (LEFT), RIGHTCODE (RIGHT), ENDCODE (END), SETUID (SUID), SETGID (SGID), STICKY, CAPABILITY, MULTIHARDLINK, CLRTOEOL, OTHER_WRITABLE (OWR), STICKY_OTHER_WRITABLE (OWT). Or it is a pattern beginning with `*` (for example `*~`), or an extension beginning with `.` (`.gz` means `*.gz`). OPTIONS, COLOR and EIGHTBIT are accepted and ignored.

TERM and COLORTERM lines take a glob pattern, matched case-sensitively against $TERM (`none` if unset or empty) and $COLORTERM (empty if unset). A matching line enables the entries after it. A non-matching line disables them, unless it follows a matching line with no entry in between. Entries before the first such line always apply. Because a later line can cancel an earlier match, one file can enable entries for some terminals and then disable them again.

An unknown keyword is an error only while a matching TERM or COLORTERM block is active; elsewhere it is skipped silently. All problems in the file are reported, and no output is produced if there are any.

The built-in database lists the terminals known to support color; for any other terminal LS_COLORS is empty. COLORTERM with any non-empty value also enables the colors.

Output quoting: inside the single-quoted result, `'` is written `'\''`; a `:` or `=` gets a backslash unless a backslash or `^` already protects it (LS_COLORS has its own escapes); in C shell syntax `!` gets a backslash.

# OPTION DETAILS

-b, --sh, --bourne-shell
: Print `LS_COLORS='...';` and `export LS_COLORS` for sh, bash, dash, zsh, ksh.

-c, --csh, --c-shell
: Print `setenv LS_COLORS '...'` for csh and tcsh.

If neither is given the shell is guessed from SHELL (`csh` or `tcsh` as last path component means C shell, anything else Bourne). With SHELL unset or empty: `dircolors: no SHELL environment variable, and no shell type option given`, status 1. Both given: last wins.

-p, --print-database
: Print the built-in database (about 215 lines of commented defaults, which you can save and edit: `dircolors -p > ~/.dircolors`). Cannot be mixed with a FILE or with **-b/-c** or **--print-ls-colors**: `dircolors: the options to output non shell syntax, and to select a shell syntax are mutually exclusive`, status 1.

--print-ls-colors
: Show every entry in its own colour, one per line: `ESC[VALUEm` key TAB value `ESC[0m`. A quick way to preview a database in a terminal. The escape sequences are always written, ignoring NO_COLOR. Page it with `less -R`.

--help, --version
: Print to standard output.

--json-in
: Take the single database file name from a JSON record on standard input. More than one record is an error (`--json-in: 2 records, but dircolors takes at most 1 file name(s)`).

# OPERANDS

FILE
: At most one database. `-` is standard input. Without it the built-in database is used. A second one: `dircolors: extra operand 'b'` (status 1). A missing one: `dircolors: nonexist: No such file or directory`.

# INPUT

A text database, one entry per line; see DATABASE FORMAT. The entire input is read and validated before anything is printed.

# OUTPUT

Standard output
: One command (two lines in sh syntax) or the database/preview with **-p**/**--print-ls-colors**. Nothing is printed when the database has errors. The string ends with a `:` after the last entry. If no entry applies (TERM not listed) the result is `LS_COLORS='';`.

Standard error
: Database errors in the form `FILE:LINE: message`, all of them, then status 1.

# EXAMPLES

Turn on the defaults in your shell startup:

    eval "$(dircolors -b)"

Customize: start from the defaults, edit, load.

    dircolors -p > ~/.dircolors
    $EDITOR ~/.dircolors
    eval "$(dircolors -b ~/.dircolors)"

A small custom database (`my.db`):

    # my colours
    TERM xterm*
    DIR 01;33
    .md 00;32   # docs
    *~ 00;90
    EXEC 01;31

    TERM=xterm dircolors -b my.db
    LS_COLORS='di=01;33:*.md=00;32:*~=00;90:ex=01;31:';
    export LS_COLORS

Check that it works:

    eval "$(TERM=xterm dircolors -b my.db)"
    ls --color=always xx.md | cat -v
    ^[[0m^[[00;32mxx.md^[[0m

C shell (the output is a `setenv` command for csh and tcsh):

    dircolors -c ~/.dircolors

Preview all colours:

    dircolors --print-ls-colors | less -R

Read from a pipe:

    printf '.log 33\n' | dircolors -b -

No colours at all: a TERM that the database does not list gives an empty value (when COLORTERM is unset):

    env -u COLORTERM TERM=dumb dircolors -b
    LS_COLORS='';
    export LS_COLORS

# DIAGNOSTICS

dircolors: FILE:LINE: invalid line;  missing second token
: A keyword with no value, e.g. `DIR` alone. Every such line is reported and no output is produced. Fix or remove the line. Status 1. The built-in database is called `<internal>`.

dircolors: FILE:LINE: unrecognized keyword KEYWORD
: A word that is not a known keyword, pattern (`*...`) or extension (`.xx`), inside an active TERM/COLORTERM block. Outside an active block it is silently skipped. Check the spelling against the list in DATABASE FORMAT.

dircolors: no SHELL environment variable, and no shell type option given
: SHELL is unset or empty. Give **-b** or **-c**.

dircolors: the options to output non shell syntax, and to select a shell syntax are mutually exclusive
: **-p** or **--print-ls-colors** with **-b/-c**. Followed by the usage hint, status 1.

dircolors: extra operand 'X'
: More than one file name.

dircolors: NAME: No such file or directory
: The database cannot be read.

# TROUBLESHOOTING

`ls` shows no colour after `eval "$(dircolors -b)"`
: Check `echo "$LS_COLORS"`. It is empty when TERM is not in the database (add a `TERM yourterm` line to your file, or set COLORTERM), and `ls` needs `--color=auto` or an alias (`alias ls='ls --color=auto'`).

LS_COLORS is empty on some terminals
: The default database lists known colour terminals (`xterm*`, `linux`, `*color*`, ...); `dumb` and unknown names are not listed. COLORTERM with any non-empty value turns the default entries on.

Custom entries ignored
: In a file with `TERM` lines, the entries after a non-matching TERM line are disabled. Put shared entries before the first TERM line. Your own file is filtered by its own `TERM` lines only; a non-empty COLORTERM does not override them (it only matters for the built-in database).

`#` inside a value
: A `#` always starts a comment, even inside a pattern. A pattern cannot contain `#`.

# ENVIRONMENT

SHELL
: Selects the output syntax when no option does.

TERM, COLORTERM
: Select database entries as described above.

# EXIT STATUS

0 on success; 1 for a usage error, an unreadable FILE, or any problem in the database: `FILE:LINE: invalid line;  missing second token` or `FILE:LINE: unrecognized keyword KEYWORD` (the built-in database is named `<internal>`).

# SEE ALSO

ls(1), dir(1), vdir(1), tree(1), console_codes(4), docs/compatibility/dircolors.md

# VERSION

This manual describes util-core 0.6.3.

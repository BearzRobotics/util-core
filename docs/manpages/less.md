# NAME

less - page a file or a stream on the terminal

# SYNOPSIS

    less [OPTION]... [+COMMAND]... [FILE]...
    COMMAND | less [OPTION]...
    less --help | --version

# DESCRIPTION

**less** is a pager: it shows text one screen at a time and lets you scroll forward and backward, search, jump to a line or percentage, switch between files, and follow a growing file or pipe. Use it to "read a long file", "page command output", "scroll back through output", "search in a file", "view a log and follow it" (`less +F`). Unlike `more` it can move backward, and it does not read the whole input first: a pipe can be scrolled, searched and followed while it is still being written, and the process that feeds it is not stopped.

When standard output is not a terminal (a pipe or a file), less copies its input to standard output unchanged, like `cat`, so `less file | grep x` and scripts that call a pager keep working.

It is a small implementation built into util-core so that paging works on every platform (Windows has no less) without a separate download; `cat` pages through the same code. Long lines wrap at the terminal width. With several files, one is shown at a time. Backspace overstriking, as in manual pages, is shown bold or underlined.

    FILE... / stdin --> read as it arrives --> text buffer (kept in memory)
                                                  |
    keys from /dev/tty --> pager commands --> screen (alternate screen)
    stdout not a tty ----------------------> plain copy to stdout (like cat)

# CONVENTIONS

N is a decimal number. A *count* is a number typed before a key (`50g` goes to line 50, `3j` scrolls three rows). Keys are written `^X` for Control-X and `ESC-x` for Escape then x. `+COMMAND` operands are keys to execute at startup (`+G` starts at the end, `+/text` starts at a match, `+F` follows). `--` ends options.

# OPTIONS

    -a, -A, --search-skip-screen  start a forward search after the screen
    -e, --quit-at-eof           quit the second time the end is reached
    -E, --QUIT-AT-EOF           quit the first time the end is reached
    -F, --quit-if-one-screen    quit at once if the text fits on one screen
    -g, --hilite-search         highlight only the line a search stopped at
    -G, --HILITE-SEARCH         do not highlight matches
    -i, --ignore-case           ignore case in searches unless the pattern has
                                capital letters
    -I, --IGNORE-CASE           ignore case in searches always
    -j, --jump-target=N         screen row for search results and jumps
                                (negative: from the bottom; .5: half way)
    -J, --status-column         mark matching and marked lines on the left
    -m, --long-prompt           show how far through the file
    -M, --LONG-PROMPT           show the name, lines and percentage
    -N, --LINE-NUMBERS          number the lines
    -o, --log-file=FILE         keep a copy of what is read from a pipe
    -O, --LOG-FILE=FILE         the same, overwriting FILE
    -p, --pattern=PATTERN       start at the first match
    -P, --prompt=[smMw=]STRING  the prompt: s short, m medium, M long, w while
                                  waiting in F, = the = command (see less(1),
                                  PROMPTS)
    -R, --RAW-CONTROL-CHARS     show colour escape sequences as colours (-r: same)
    -s, --squeeze-blank-lines   show runs of blank lines as one
    -S, --chop-long-lines       cut long lines at the screen edge instead of
                                wrapping them
    -U, --UNDERLINE-SPECIAL     show backspaces as ^H
    -w, -W, --hilite-unread     highlight the first new line after paging
    -x, --tabs=N                tab stops every N columns
    -X, --no-init               stay on the normal screen
    -z, --window=N              rows moved by a page (negative: all but N)
    -~, --tilde                 leave rows after the end empty
    -#, --shift=N               columns moved sideways
        --follow-name           when following, reopen a replaced file
        --header=N              keep the first N lines at the top
        --incsearch             search while the pattern is typed
        --mouse                 scroll with the mouse wheel
        --wheel-lines=N         rows for one step of the wheel
        --wordwrap              wrap at blanks
    -V, --version               output version information and exit
    -?, --help                  display this help and exit
    -L, --no-lessopen           do not use LESSOPEN
    -t, --tag=TAG               start at TAG of the tags file
    -T, --tag-file=FILE         the tags file (default: tags)
        --lesskey-src=FILE      read key bindings from this lesskey file
        --lesskey-content=TEXT  lesskey lines, separated by ';'
    -b -B -c -C -d -D -h -k -K -n -q -Q -u -y --use-color
                                accepted for compatibility, no effect

`-R` passes colour escape sequences (`ESC [` digits, `;` or `:`, `m`) and OSC 8 hyperlinks; every other escape sequence is shown as `^[` and the text that follows. With or without it, the control characters U+0080 to U+009F are shown as `<U+009B>` and bytes that are not part of a UTF-8 character as `<9B>`; valid UTF-8 is passed in every locale. A file name in a message is shown the same way.

A `+COMMAND` argument, and the `LESS` variable (options with or without their dash, and `+commands`), are applied as in less(1).


## Option interactions and precedence

* The `LESS` environment variable is applied first, then the command line, so the command line wins.
* **-E** quits at the first end of file, **-e** the second; **-F** quits at once only if the whole text fits on one screen and prints it like `cat`.
* **-i** (smart case) is overridden by **-I**; the same letters toggle interactively.
* **-S** chops long lines; sideways keys (Left, Right) then show the rest.
* **-R** shows ANSI colours; without it escape sequences are displayed as `^[`.
* **-o/-O** apply only when the first input is a pipe, not a regular file, and only when paging on a terminal.
* Options accepted for compatibility with no effect: `-b -B -c -C -d -h -K -n -q -Q -u -y --use-color` and the long options of GNU less 668 that have no short form and are not listed above (such as `--file-size`, `--rscroll`, `--line-num-width`, `--intr`, `--proc-backspace`). **-k**/`--lesskey-file` names a compiled lesskey file, which is not read, but one that cannot be opened is reported. **-D** colours nothing; a colour selector that GNU less would refuse is reported.
* **-f** matters only off a terminal (see OUTPUT).

# OPERANDS

FILE
: File to show; `-` or none means standard input. All inputs are opened before the screen is taken, so a missing file is reported first (`less: nosuch: No such file or directory`) and the rest are still shown. With no FILE and a terminal as standard input: `Missing filename ("less --help" for help)`, exit 1. A directory gives `less: dd: Is a directory`.

+COMMAND
: A key sequence run at startup. `+F` starts following; `+G` the end; `+50` line 50; `+/PATTERN` the first match.

# INPUT

Bytes, interpreted as UTF-8 for width; invalid bytes are shown as `<9B>`, controls U+0080-U+009F as `<U+009B>`. Input is read in the background while you page, so a slow producer does not delay the first screen. The text is kept in memory, so very large streams use memory proportional to their size. With **-o/-O** a copy of what is read from a pipe is written to a log file.

# OUTPUT

Standard output
: With a terminal on standard output: nothing (the screen is drawn on the terminal's alternate screen and restored on exit, unless **-X**). With output redirected, as GNU less: the input text, concatenated, unchanged, a name given twice once. What cannot be shown is named in the output, in its place (`nosuch: No such file or directory`, `DIR is a directory`, `X is not a regular file (use -f to see it)`; with **-f** a directory prints `read error`), the status stays 0, a failure to write is not reported, and no **-o/-O** log is made.

Standard error
: `less:` diagnostics. A read error on an input is reported after the pager has left the screen.

Keys are read from the terminal itself (`/dev/tty`, or the console on Windows), so standard input may be a pipe.

# KEYS

    Keys (a number typed first gives a count or a line):
      space, f, ^F, ^V, PgDn      forward a screen (z: and set its size)
      b, ^B, PgUp                 backward a screen (w: and set its size)
      d, ^D / u, ^U               forward / backward half a screen
      j, e, ^E, ^N, Enter, Down   forward a row
      k, y, ^Y, ^P, Up            backward a row
      g, <, Home / G, >, End      first / last line, or line N
      p, %                        N percent of the way through
      Left, Right, ESC-( ESC-)    sideways (with -S)
      /PATTERN, ?PATTERN          search forward / backward for an extended
                                  regular expression; at the prompt, ^N or !
                                  finds lines without it and ^R takes it as text
      n, N                        repeat the search in the same / other direction
      ESC-u                       highlighting off and on
      mX, 'X, ''                  set a mark, go to it, go back
      :n, :p, :x, :f              next, previous, first file; position
      -S, -N, -i, -I              toggle that option
      {, (, [ / }, ), ]           from a bracket in the top / bottom line to
                                  its partner
      ESC-^F XY, ESC-^B XY        the same for the pair XY
      :e FILE, E, ^X^V            examine another file
      s FILE                      save what is read from a pipe
      &PATTERN                    show only the lines that match
      v                           edit the file
      !COMMAND, #COMMAND          run a shell command
      |X COMMAND                  give text to a shell command
      :t TAG, t, T                go to a tag, the next, the previous one
      F                           follow: show new data as it arrives
      ^X, ^C (while following)    stop following
      =, ^G                       show the position
      r, R, ^L                    redraw
      h                           one-line help
      q, Q, ZZ, :q, ^C            quit

A search does not wrap past the end of the file, and stays in the shown file.

# BRACKETS

`{`, `(` and `[` take the first such bracket in the top line (with a count N, the Nth) and go to the bracket that matches it, which is put on the bottom row. `}`, `)` and `]` take the first (Nth) such bracket in the bottom line and put its partner on the top row. Nesting is counted. `ESC-^F` and `ESC-^B` do the same for any two characters typed after them, as `ESC ^F < >`. `''` goes back. The whole file is searched; `No bracket in top line`, `No bracket in bottom line`, `Nothing in bottom line` and `No matching bracket` say why nothing moved. A match near the start of the file cannot be put lower than the lines above it allow.

# EXAMINING OTHER FILES

`:e`, `E` or `^X^V` asks `Examine:` for one or more file names, which go into the list of files after the shown one; the first is shown, and `:n` and `:p` reach the rest. A name already in the list is shown where it is. Nothing typed does nothing.

    :e /etc/hosts                one file
    :e app.log "old log.txt"     two; quotes or a backslash keep a blank
    :e ~/notes                   a leading ~ is $HOME
    :e %.orig                    % is the shown file, # the one before (%% and ## for themselves)

Tab turns the last name into each file name that starts with it in turn (a directory ends in `/`), then into what was typed. No shell is used: `*`, `?` and `$VAR` are not expanded. Only regular files are read; a failure is reported (`NAME: No such file or directory`, `NAME is a directory`, `NAME is not a regular file`). The file is read whole, through `LESSOPEN` if set. It is refused while input is still arriving (`The file is still being read`); afterwards, following (F) no longer reads what is added to the earlier files.

# SAVING PIPED INPUT

`s` asks `log file:` and writes standard input, as it came, to that file; what is still to arrive is added until less quits. A file that exists is never written without an answer to `Warning: "NAME" exists; Overwrite, Append, Don't log, or Quit?` (`O`, `A`, `D`, `q`; other keys ask again; Esc drops it). A regular file being shown says `Input is not a pipe`; after `-o` or an earlier `s`, `Log file is already in use`.

# PROMPTS

`-P` sets a prompt string: `-Ps` or `-P` alone the short one, `-Pm` that of `-m`, `-PM` that of `-M`, `-P=` what `=` shows, `-Pw` what is shown while following waits for data (`-Ph`, the help prompt, is accepted and unused). A `$` ends the string, which lets `LESS` hold a prompt with blanks followed by more options:

    less -M '-PM%f line %lt of %L$' notes.txt
    export LESS='-Ps?f%f .?e(END)$ -i'

`%` items (`?` where the value is not known; an item not listed is dropped):

    %f %F %g    file name; its last part; with shell characters escaped
    %i %m %x    number of this file; how many; name of the next
    %lX %L      line number; lines in the file
    %bX %B %s   byte offset; size of the file
    %pX %PX     percent through the file by bytes; by lines
    %dX %D      page number; pages
    %c          columns scrolled sideways
    %E %T %o    "vi"; "file"; "?" (no OSC 8 link selection here)
    %t          remove the blanks before it

X picks the line: `t` top, `m` middle, `b` bottom, `B` after the bottom, `j` the target line of `-j`.

`?C ... :else ... .` shows the first part when condition C holds, else the second (the `:` part may be left out; tests nest). C: `a` something is shown already, `bX` `lX` `dX` `pX` `PX` that value is known, `B` `s` size known, `L` `D` line count known, `c` scrolled sideways, `e` at the end, `f` the input has a name, `m` several files, `n` first prompt for this file, `x` there is a next file. A backslash makes the next character literal. Outside a test a `.` shows nothing and a `:` drops the text up to the next one. An empty prompt is shown as `:`. Control characters are shown as `^X`, and a prompt wider than the screen loses its start. The default prompts are those of GNU less 668.

# FILTERING

`&PATTERN` shows only the lines that match; each further `&` narrows that, and an empty one shows everything again. `^N` or `!` first at the prompt inverts, `^R` takes the text as it is. The prompt starts with `&` while lines are hidden. Line numbers stay those of the file.

# RUNNING PROGRAMS

These, and `:e` and `s` above, work in `less` alone, not in the pager that `cat` has.

v
: Edit the shown file with `$VISUAL`, else `$EDITOR`, else `vi`, run as `$LESSEDIT` says (default `%E ?lm+%lm. %g`: the editor, the middle line, the file name); the file is then read again. Standard input cannot be edited.

!COMMAND
: Run COMMAND with `$SHELL -c` (default `sh`); an empty one starts a shell. `%` stands for the shown file and `#` for the one shown before it, `%%` and `##` for themselves; `!!` repeats the last command.

#COMMAND
: The same, with COMMAND expanded as a prompt string (see PROMPTS); `%f`, `%F`, `%g` and `%x` are all escaped for the shell.

|X COMMAND
: Give COMMAND the lines from mark X to the screen. X may also be `^` (start of the file), `$` (end), `.` or Enter (the screen).

A file name reaches the shell with every character it would read escaped; a name with a newline is not given to a command at all.

# TAGS

`-t TAG` opens the file that the tags file (`tags`, or `-T FILE`) gives for TAG and goes to the line; `:t TAG` does so while reading, `t` and `T` go to the next and previous of several places. Line numbers and `/^text$/` patterns are understood. Off a terminal tags are not used. `LESSGLOBALTAGS` (GNU global) is not supported.

# INPUT PREPROCESSOR

`LESSOPEN` and `LESSCLOSE` work as described in less(1): `|command %s` pipes the replacement text, `||` lets an empty one count when the command succeeds, `-` applies it to standard input too, and without `|` the command prints the name of a replacement file. `%s` is the file name, escaped for the shell. `-L` or `LESSSECURE` turns it off.

# LESSKEY

less reads a lesskey source file (`$LESSKEYIN`, else `$XDG_CONFIG_HOME/lesskey`, `~/.config/lesskey` or `~/.lesskey`), `$LESSKEY_CONTENT`, and a system file (`$LESSKEYIN_SYSTEM`, else `/usr/local/etc/syslesskey` or `/etc/syslesskey`). The `#command` section binds keys to actions, with the optional extra string; the `#env` section sets variables, which override the environment (those of the system file do not). `#line-edit` is read over. Actions that less here does not have (`examine`, the bracket and OSC 8 ones, and the like) do nothing; the keys themselves work. Compiled lesskey files are not read.

# SECURE MODE

With `LESSSECURE` set to anything, the editor, the shell, pipes, tags, lesskey files, `LESSOPEN`/`LESSCLOSE`, log files (`-o`, `s`), `:e` and Tab completion are off; `LESSSECURE_ALLOW` is a comma-separated list of those to leave on (`edit`, `examine`, `glob`, `shell`, `pipe`, `tags`, `lesskey`, `lessopen`, `logfile`), which may be shortened where that is unambiguous.


# FOLLOWING

F goes to the end of the text and shows new data as it arrives, from a pipe or from a file that is still being written, such as a log. All the keys keep working. After scrolling back, the view stays where it is while data continues to be read; G, or scrolling to the end, makes it move with the data again. ^X or ^C stops following and q quits. When several files are given, the last one is followed. A file is followed through the descriptor opened at the start, unless `--follow-name` is given: then a replaced or truncated file is read again from its start, after the text already shown.

Unlike less(1), where no other command works until following is interrupted, scrolling, searching and quitting work while following.


# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | On a terminal, a file could not be opened; a file could not be read, an option was invalid, or the tag of `-t` was not found. |
| other | What a lesskey `quit` binding names. |

# ENVIRONMENT

LESS
: Options (with or without their dash) and `+commands` applied before the command line.

SHELL, VISUAL, EDITOR, LESSEDIT
: For `!`, `|` and `v`.

LESSOPEN, LESSCLOSE, LESSKEYIN, LESSKEYIN_SYSTEM, LESSKEY_CONTENT, LESSSECURE, LESSSECURE_ALLOW
: See the sections above.

# FILES

/dev/tty
: Where keys are read (the console on Windows).

The **-o/-O** log FILE
: Created exclusively with **-o** (it refuses to overwrite: `FILE: ...; not logging`) and truncated with **-O**.

# SIGNALS

| Signal | Behavior |
|---|---|
| SIGHUP, SIGINT, SIGQUIT, SIGTERM | Leave the alternate screen, restore terminal modes, then end. |
| SIGTSTP | Restore the terminal before stopping; the screen is re-taken on SIGCONT. |

Not applicable on Windows. `^C` while following stops following instead of quitting.

# EXAMPLES

Page a file, and the output of a command:

    less /var/log/syslog
    ls -lR / 2>/dev/null | less

Start at a match, at the end, or at line 100:

    less +/error app.log
    less +G app.log
    less +100 big.txt

Watch a growing log (^X or ^C stops following, q quits):

    less +F /var/log/app.log
    less --follow-name +F /var/log/app.log      # survive log rotation

Show colours from other programs and keep a line-numbered view:

    git diff --color=always | less -R
    less -N -S wide.csv

One screen only, quit automatically if the text is short:

    less -F -X notes.txt

Copy a pipe to a log while paging:

    some-command | less -o saved.txt

Non-interactive use (output is not a tty, so less behaves like cat):

    $ less n | head -2
    one
    two

With a status line (run `less -M hund`; `hund` holds `seq 1 100`), the bottom row reads `hund lines 1-9/100 6%`, and after `G` it shows `lines 92-100/100 (END)`.

Common keys while paging: `space` next screen, `b` previous, `/word` search, `n` next match, `G` end, `g` start, `q` quit, `h` help.

# DIAGNOSTICS

less: nosuch: No such file or directory
: A named file is missing or unreadable (on a terminal; off one the message is part of the output). Other files are still shown; exit status 1.

less: DIR: Is a directory
: Directories cannot be paged.

Missing filename ("less --help" for help)
: Run with no FILE while standard input is a terminal. Name a file or pipe something in. Exit 1.

less: option -j: invalid number 'x'
: Numeric options (-j, -x, -z, -#, --header...) need decimal numbers. Same form for the other numeric options.

less: unrecognized option '--bogus'
: Followed by `Try 'less --help' for more information.`; exit 1.

No such tag in tags file, No tags file
: **-t** found nothing. Exit 1.

Command not available
: `LESSSECURE` turned the command off.

less: FILE: ...; not logging
: **-o** could not create the log (it already exists; use **-O**) or the first input is a regular file.

# CAVEATS

* The pager keeps all input in memory.
* Searching does not wrap past the end of the file and stays in the shown file.
* `-r` is treated as `-R`.

# TROUBLESHOOTING

Text disappears when I quit
: less draws on the terminal's alternate screen and restores the old screen on exit. Use **-X** to stay on the normal screen so the text remains visible; `less -FX` also quits at once when the text fits.

Colours show as `^[[31m`
: Pass **-R**: `cmd --color=always | less -R`.

`less` prints everything and exits
: Standard output is not a terminal (a pipe or file), so it acts like `cat`.

Keys do nothing while following
: Press `^X` or `^C` to stop following; scrolling, searching and quitting work while following.

Log rotation breaks `less +F`
: Use `--follow-name` so a replaced file is reopened.

Weird `<9B>` characters
: The file has bytes that are not valid UTF-8; they are shown in hex rather than sent to the terminal.

# DIFFERENCES FROM GNU

- With a terminal on standard output, a file that cannot be opened is reported on standard error, with status 1.
- A file shorter than the screen is shown at the top.
- A negative `-j` counts from the bottom, as documented; GNU less 668 left such results at the top when tried.
- `-r` is the same as `-R`.
- Messages do not wait for RETURN: any key drops them and does what it does.
- `:e` expands no wildcards or variables and reads regular files only.
- `#` and `LESSEDIT` escape `%f`, `%F` and `%x` as well as `%g`.
- A pipe's size and line count are known once all of it has been read; less 668 reads it only as far as needed, and knows them later.
- `%E` in a prompt is always `vi`.
- After `|`, the command's output stays on the screen until a key is pressed.
- Messages of `!`, `LESSOPEN` and tags may differ in wording or place; `LESSOPEN ignored` is not waited on.


# SEE ALSO

more(1), cat(1), head(1), tail(1), man(1), grep(1), docs/compatibility/less.md

# COMPATIBILITY

Reference: GNU less 668 (`less --version` on the development machine). Screens and prompts after the same keys are compared with it in tmux (test/tmux_less.sh). See docs/compatibility/less.md.

One deliberate difference: scrolling, searching and quitting work while following (see FOLLOWING).

# LIMITATIONS

- `^O` (OSC 8 link selection and opening) and `-D` colours are not implemented; nor are `#line-edit` bindings, compiled lesskey files and `LESSGLOBALTAGS`.
- `--header` keeps lines, not columns.
- The text is kept in memory.
- Windows: console input and sizing are compile-checked only.


# VERSION

This manual describes util-core 0.6.3.

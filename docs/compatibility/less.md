# less: compatibility record

Status: implemented as a subset; interactive, so verified by hand and by unit tests of the model, not by a differential suite. Date: 2026-11-21

## Reference

GNU less 668 (`less --version` on the development machine). Its `--help` and key behaviour were consulted as a black box; its source was not.

## Library

Module `util_core.pager` (`src/lib/pager.zig`): the growing text, wrapping, scrolling, search and frame drawing, with no terminal access (decision 0004). `src/pager_ui.zig` is the shared interactive layer (raw terminal through `sys.Tty`, a key-reading thread, a mutex-protected pager fed by the producer). `src/commands/less.zig` is the wrapper; `cat` uses the same UI.

## Supported

The options and keys listed in the manual page, `+commands` and the `LESS` variable; `&` filtering; bracket matching; `-P` prompt strings with the % items and conditions of less(1) PROMPTS (the default prompts are its own); in the `less` command, `:e` (with Tab completion), `s`, `v`, `!`, `#`, `|`, tags, lesskey files, `LESSOPEN`/`LESSCLOSE` and `LESSSECURE` (`src/lesshost.zig`, `src/lesskey.zig`). Search is for POSIX extended regular expressions with matches highlighted. Several files are separate (`:n`, `:p`). Following (`F`) keeps showing data that arrives from a pipe or is added to a regular file (the last one, if several). Streaming: input is read by the calling thread and fed to the pager while the user scrolls; the screen is redrawn at most about 30 times a second.

Tests: unit tests of the model in `src/lib/pager.zig`, `test/pty_less.py` on a pseudo-terminal, and `test/tmux_less.sh`, which sends the same keys to GNU less and ours and compares the text rows, and in the prompt, `:e` and `s` cases the prompt row.

## Extensions

Scrolling, searching and quitting work while following; GNU less has to be interrupted first. Otherwise it is a subset of less. Choice of the alternate screen: the text is not left on the screen after quitting (less without `-X`).

## Known deviations and gaps

- With a terminal on standard output, a file that cannot be opened is reported on standard error with status 1. Off a terminal the behaviour is GNU less's (messages in the output, status 0).
- Not implemented: `^O` (OSC 8 link selection and opening), `--use-color`/`-D` (accepted), `LESSGLOBALTAGS`, `#line-edit` bindings (no cursor editing at prompts), compiled lesskey files (`-k`), `-Ph` (the help is one line).
- `:e`, `s`, `!`, `#`, `|`, `v`, tags, lesskey and `LESSOPEN`/`LESSCLOSE` are in the `less` command only: the pager library leaves those keys alone unless `Options.host_commands` is set.
- A file name is given to a shell with each character it would read escaped with a backslash; one with a newline is not given to it. (less 668 was seen to let `$HOME` and backquotes in a name expand in a `!` command.)
- The output of a `|` command stays on the screen until a key is pressed.
- A file shorter than the screen is shown at the top; GNU less puts it at the bottom without the alternate screen.
- A negative `-j` counts from the bottom as documented; 668 did not when tried.
- Message wording differs, and no message waits for RETURN.
- `:e` asks no shell (no wildcards or variables), reads regular files only, and waits for the input to end; afterwards F follows none of the earlier files. It asks nothing about a binary file.
- `s` on input still arriving saves what is there and goes on adding; less 668 was seen to wait. A directory is refused.
- Prompt items: a pipe's size and line count are known as soon as it is read (less 668 learns them later); `%E` is `vi`; a `$` ends a `-P` string and, on the command line, what follows it is dropped.
- `#` and `LESSEDIT` escape `%f`, `%F` and `%x` too: a name from the file system does not reach a shell unescaped.
- Characters a terminal could act on are shown as text: U+0080 to U+009F as `<U+009B>`, bytes that are not UTF-8 as `<9B>` (GNU less highlights these; with `-R` it takes U+009B as the start of a sequence). With `-R`, escape sequences other than colours and OSC 8 links (and any over 4096 bytes) are shown as text, where GNU less drops them. Valid UTF-8 is passed in every locale, also where GNU less in the C locale shows its bytes as `<C3><A9>`. `-r` is the same as `-R`: GNU's `-r`, which passes everything, is not provided.
- A lone ESC is a key of its own and swallows the byte after it.
- The text is kept in memory.
- Windows and macOS: compiled, not run.

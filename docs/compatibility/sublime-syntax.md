# Sublime syntax engine: compatibility record

Status: partial (checked against Sublime's documentation, not against Sublime
Text or syntect). Date: 2026-12-24. Code: `src/syntax/` (definition.zig, engine.zig,
probe.zig). Regex: the `regex-zig` package, Oniguruma dialect. YAML: the
`yaml-zig` package.

## Reference

Sublime Text syntax definitions, https://www.sublimetext.com/docs/syntax.html,
consulted 2026-12-24, and the Oniguruma regex syntax. There is no reference
highlighter to compare scope output against, so where the documentation is
silent the behaviour is ours and unverified.

## Supported

- YAML: what yaml-zig reads (its docs list the limits), including anchors,
  aliases, tags and multi-line quoted scalars. Multiple documents, repeated
  mapping keys and invalid YAML are rejected with a line number. Aliases are
  followed; a grammar is refused if anonymous contexts nest more than 32 deep
  (which includes a context that contains itself) or if it unfolds to more than
  100,000 rules, captures and context references.
- Grammar: `name`, `scope`, `version`, `file_extensions`,
  `hidden_file_extensions`, `first_line_match`, `variables` (recursive
  `{{x}}`), `extends` (one parent or a list), contexts.
- Contexts: `match`, `include` (with `apply_prototype`), `meta_scope`,
  `meta_content_scope`, `meta_include_prototype`, `clear_scopes`,
  `meta_prepend`, `meta_append`, the `prototype` context.
- Rules: `scope`, `captures`, `push`, `set`, `pop` (also `pop: N`, and `pop`
  with `push`/`set`/`embed`), anonymous contexts, `with_prototype`, `embed`
  with `escape`, `embed_scope` and `escape_captures`.
- Backreferences `\1`..`\9` in `pop` and `escape` patterns name the groups of
  the match that pushed the context.
- Cross-grammar references (`scope:source.x[#ctx]`,
  `Packages/.../X.sublime-syntax[#ctx]`) resolve on first use against every
  grammar loaded, so load order does not matter; `--syntax-dir` and the user's
  directory are read with their subdirectories. A `Packages/` path is matched
  by file name alone.
- Order in a `push`/`set` list: the last listed is on top (documented).
- Scope of the matched text (documented): a push or set match gets the
  `meta_scope` of the contexts pushed, a pop or set match that of the context
  left but not its `meta_content_scope` (version 1, the default, keeps it for
  `set`); a match that pops and pushes gets nothing of the popped context.
- Matching: a line that is valid UTF-8 and not ASCII is matched as characters
  with Unicode classes, word boundaries and case folding; other lines as
  bytes. A pattern only one of the two modes accepts is used in that mode.

## Reported, not silent (recorded in `Syntax.warnings`)

`branch_point`, `branch`, `fail`, patterns the regex engine rejects, a parent
of `extends` that is not loaded, and includes or push targets that cannot be
resolved. The affected rule is skipped, so highlighting degrades instead of
failing.

`branch_point`/`fail` is left out on purpose: `fail` rewinds up to 128 lines,
but the highlighter writes each line as soon as it has it, so it would have to
hold back and re-highlight a window of lines.

## Limits and unverified assumptions

- `\G` means "start of this search".
- Detection uses the file name or extension, then `first_line_match` (first line
  of the first chunk read). When several grammars match, the first loaded wins:
  the user's before the built-in ones, by file name within a directory.
- Lines are read one at a time, with their newline; a pattern cannot look into
  the next line.
- A zero-width-match loop is broken after 64 steps by emitting one byte.
- Stack depth is capped at 256 contexts; at most 16 contexts per push; 8 levels
  of `extends` and of nested `with_prototype`.
- A captured closer is cut at 128 bytes; at most 256 patterns made from
  captures are kept compiled (the cache is then emptied).
- Inside an embedding, the lines are cut where `escape` matches, and contexts
  within cannot pop the embedded one.
- Backreferences in a `with_prototype` pop pattern do not see the captures of
  the match that added the prototype.
- No third-party grammar is bundled; the embedded grammars are our own
  (builtin-grammars.md), so they need no license audit.

## Used by cat

`cat` loads grammars from `--syntax-dir` and `~/.config/cat/syntaxes`, only for
a highlighted bat view. Theme: `src/syntax/theme.zig`, longest scope prefix
wins, innermost scope wins. Current speed: builtin-grammars.md.

## Measured (2026-11-04, WSL2, single thread, this machine)

Rust Enhanced grammar over 96,000 lines / 2.5 MB (a 12-line sample repeated):

| build        | time    | throughput |
|--------------|---------|------------|
| ReleaseSafe  | 2.1 s   | ~1.2 MB/s  |
| ReleaseFast  | 1.5 s   | ~1.7 MB/s  |

Before the first-byte prefilter in regex-zig, ReleaseSafe took 6.6 s. The
sample is repetitive and not representative of real code; bat was not
available to compare against.

## Tests

`zig build test` (aliases and their limits, toy grammar end to end including state across lines,
each construct above, every built-in pattern compiled and reference resolved, shuffled input
over every built-in grammar, lookup, loop termination, warnings); `sh test/test_cat.sh`. Manual: `zig build syntax-probe`, then `zig-out/bin/syntax-probe`.

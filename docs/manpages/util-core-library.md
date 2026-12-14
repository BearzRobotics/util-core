# NAME

util_core - Zig library of the util-core command logic and shared helpers

# SYNOPSIS

    // build.zig.zon
    .dependencies = .{ .util_core = .{ .url = "...", .hash = "..." } },

    // build.zig
    const uc = b.dependency("util_core", .{ .target = target, .optimize = optimize });
    exe.root_module.addImport("util_core", uc.module("util_core"));

    // your code
    const uc = @import("util_core");
    const wc = uc.wc;      // one namespace per command

# DESCRIPTION

util-core is a library first: each command's logic lives in a Zig module that
takes explicit options, an allocator and writers, and returns values. The
command-line programs (`cat`, `wc`, `grep`, ...) are thin wrappers that parse
`argv` and word diagnostics. Use the library to get the behaviour of a GNU
coreutils, findutils, grep, sed or diffutils program inside your own Zig
program without starting a process and without scraping text.

The module `util_core` has its root in `src/lib.zig`. Everything else under
`src/` is internal and may change. Zig 0.17.1 or newer is required
(`minimum_zig_version` in `build.zig.zon`); the `regex` package is a dependency
that the build wires in for you.

```
  your program                util_core module                  system
 +-------------+  Options   +----------------------+  sys.zig  +--------+
 | parse args  |----------->| uc.wc.run(env, opts, |---------->| files, |
 | word errors |<-----------|   inputs, out, obs)  |<----------| clock  |
 +-------------+  Result,   +----------------------+  queries  +--------+
        ^         Observer events         |
        |                                 v
        +------------- bytes ------> *std.Io.Writer you supply
```

# CONVENTIONS

Every command library follows the rules of decision 0004
(`docs/decisions/0004-library-first-architecture.md`).

- **No process state.** A library function does no argument parsing, prints
  nothing to a terminal of its own, never calls exit, and changes no signal
  disposition, umask, environment variable or current directory.
- **`common.Env`** carries what a call needs from its host: `io: std.Io`, `gpa:
  std.mem.Allocator` and an optional `environ: ?*const std.process.Environ.Map`
  (null means no environment; `env.getenv(key)` reads through it).
- **Output** goes to a `*std.Io.Writer` you pass. Input comes from `common.Input`
  (a path, or an open `Io.File`) or a reader you pass.
- **Options** are a plain `Options` struct whose defaults are the program's
  defaults; the library has no notion of `argv`.
- **Observer.** A problem that does not end the whole operation (one unreadable
  file among many) is delivered as a command-specific `Event` through
  `common.Observer(Event)`: a context pointer plus a callback. `Observer.none`
  drops events. You decide how to word and where to send them. A fatal problem is
  returned as an error. Results (`Result`, counts, lists) are returned as values.
- **Ordering.** Events and output are produced in the order the program would
  produce them; the exit-status rule of the program is available as a field of
  the result (for `wc`, `Result.failed`).

Example: count the lines, words and bytes of a file and collect failures.

    const uc = @import("util_core");
    const env: uc.common.Env = .{ .io = io, .gpa = gpa };
    // opts is uc.wc.Options (defaults: the program's defaults)
    const res = try uc.wc.run(env, opts, inputs, &writer.interface, observer);
    if (res.failed) { /* at least one input could not be read */ }

The exact `Options`, `Event` and `Result` of a command are declared at the top
of its file in `src/lib/NAME.zig`, which is also its reference documentation.

# MODULES

Shared helpers (all LGPL):

cli
: `Context` (command name, arguments after it, `io`, `gpa`, `environ`), the
  `CommandFn` type, diagnostics (`warn`, `writeStderr`), colour policy
  (`NO_COLOR`, `When`), and `version`.

getopt
: A getopt_long-compatible parser with glibc's diagnostics. `Parser.init(ctx,
  short, longs)` then `next()` yields `Item.opt`, `.done` or `.bad`. A leading
  `+` in `short` stops at the first operand.

tz, strftime, datetime, dateinfo
: TZif and POSIX TZ zones with civil-date arithmetic, GNU strftime (C locale),
  the parser of GNU date strings (`date -d`), and a broken-down moment with its
  `--json` form.

hash, digestinfo
: `hash.Algo` (sysv, bsd, crc, crc32b, md5, sha1, sha224, sha256, sha384,
  sha512, blake2b, sm3) and `hash.Hasher` with `init(algo, out_len)`,
  `update`, `final`; `digestinfo` is a computed checksum as data.

mode
: chmod-style symbolic and octal modes: `mode.apply(text, old, is_dir, umask)`
  returns the new mode or null when the text is invalid.

json, jsonin
: String and name writers for the `--json` forms (`json.writeString`,
  `json.writeName`) and the reader of `--json-in` file-name records
  (`jsonin.parse`, `jsonin.readNames`).

fileinfo, fsusage, diskusage, wordcount
: File metadata, file-system usage, per-path disk usage and `wc` counts as data
  with their JSON forms.

fmt_float, posixre
: Exact C-style float formatting; POSIX BRE and ERE translation onto the regex
  package.

Command libraries: one namespace per command or shared engine (`uc.grep`,
`uc.sort`, `uc.cp`, ...). `true`, `false` and `test` are exported as
`true_cmd`, `false_cmd` and `test_cmd`; `dir` and `vdir` are `ls` with other
defaults and have no module; the sha*/md5/b2sum/cksum sums share `hashsum`; the
base encoders share `baseenc`.

Not in the module (GPL): the command frontends and registry, and the `fmt`,
`ptx` and diff-family libraries.

# EXAMPLES: THE SMALL COMMANDS

Pure string helpers take and return slices (the result borrows from the input):

    uc.basename.baseName("/usr/include/stdio.h", ".h")   // "stdio"
    uc.dirname.dirName("/usr/bin/")                       // "/usr"
    uc.sleep.parseInterval("1m")                          // 60.0 (seconds), null if invalid
    uc.timeout.parseDuration("1.5")                       // 1_500_000_000 (ns), null if invalid

Commands that print take a writer; their `Options` default to the program's behaviour:

    var aw: std.Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    const env: uc.common.Env = .{ .io = io, .gpa = gpa };
    _ = try uc.seq.run(env, .{ .separator = "," }, &.{"3"}, &aw.writer, uc.seq.Observer.none);
    // aw.written() == "1,2,3\n"
    _ = try uc.printf.run(env, "%s=%d\n", &.{ "a", "1" }, &aw.writer, uc.printf.Observer.none);
    try uc.nproc.run(env, .{ .ignore = 1 }, &aw.writer);  // count - 1, at least 1

`uc.expr.eval` returns a `Value` (owns its memory; call `deinit`) with `text` and `isNull()` (exit status 1 case). `uc.test_cmd.evaluate(env, tokens, .{}, observer)` returns a bool or `error.Syntax`; `uc.factor.run` and `uc.factor.runReader` print factorisations and report invalid or too-hard numbers through the observer. Process-wide actions stay in the program wrappers: the library never replaces the process or changes signal handling. For `nice`, `nohup`, `env` and `stdbuf` it provides the parts that can be computed without side effects, such as `uc.nice.parseAdjustment`, `uc.nice.targetNice`, `uc.nohup.plan` and `uc.stdbuf.environment`, and the wrapper performs the `exec`.

# STABILITY

Dependants such as dkman rely on these signatures. Within a 0.x release line
signatures are changed by adding, not by altering; new fields in `Options`
carry defaults that keep old behaviour. Anything not re-exported by `src/lib.zig`
is not part of the interface.

# EXAMPLES

Hash a buffer with SHA-256:

    var h = uc.hash.Hasher.init(.sha256, 0);
    h.update("hello");
    var out: [uc.hash.max_digest]u8 = undefined;
    const n = h.final(&out);   // n bytes of digest in out[0..n]

Apply a mode string:

    const m = uc.mode.apply("u+x,go-w", 0o666, false, 0o022); // ?u16

# LICENSE

LGPL-2.1-or-later WITH Simple-Library-Usage-exception (`LICENSE.LGPL`). See
`docs/decisions/0009-library-license.md`.

# SEE ALSO

util-core(1), docs/architecture.md, docs/decisions/0004-library-first-architecture.md

# VERSION

This manual describes util-core 0.6.3.

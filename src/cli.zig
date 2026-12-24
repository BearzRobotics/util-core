// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Shared command-line facilities: the per-invocation context handed to every
//! command frontend, and small helpers for the --help/--version convention.
//!
//! Nothing here owns process-wide state. Commands receive everything they need
//! through `Context`, which is what lets the same command run as a standalone
//! executable or behind the multicall dispatcher (SPEC.md §6.2, §7).

const std = @import("std");
const builtin = @import("builtin");
const sys = @import("sys.zig");
const Io = std.Io;

pub const version = "0.6.3";

/// Everything a command frontend needs for one invocation.
pub const Context = struct {
    /// Command name as the user invoked it (used in diagnostics).
    name: []const u8,
    /// Arguments after the command name. Borrowed; valid for the whole run.
    args: []const [:0]const u8,
    io: Io,
    /// General-purpose allocator for temporary allocations.
    gpa: std.mem.Allocator,
    /// Environment variables; null when the host provides none (tests).
    environ: ?*const std.process.Environ.Map = null,
};

/// Whether the locale's characters are UTF-8: what LC_ALL, LC_CTYPE or LANG
/// says. Without any of them it is `unset`.
pub fn utf8Locale(environ: ?*const std.process.Environ.Map, unset: bool) bool {
    const map = environ orelse return unset;
    for ([_][]const u8{ "LC_ALL", "LC_CTYPE", "LANG" }) |key| {
        const value = map.get(key) orelse continue;
        if (value.len == 0) continue;
        return std.ascii.findIgnoreCase(value, "utf-8") != null or std.ascii.findIgnoreCase(value, "utf8") != null;
    }
    return unset;
}

/// Value of an environment variable, or null when unset or unavailable.
/// The folder for temporary files the environment names: TMPDIR, and on
/// Windows else TMP or TEMP. Null leaves the caller's default.
pub fn tempDirectory(ctx: Context) ?[]const u8 {
    if (getenv(ctx, "TMPDIR")) |dir| if (dir.len > 0) return dir;
    if (@import("builtin").os.tag != .windows) return null;
    return getenv(ctx, "TMP") orelse getenv(ctx, "TEMP");
}

pub fn getenv(ctx: Context, key: []const u8) ?[]const u8 {
    const map = ctx.environ orelse return null;
    return map.get(key);
}

/// Whether the obsolete `+N` operand of tail and uniq is read as an option:
/// GNU's rule, which only _POSIX2_VERSION from 200112 to 200808 turns off.
pub fn plusNumberAllowed(ctx: Context) bool {
    const text = getenv(ctx, "_POSIX2_VERSION") orelse return true;
    const v = std.fmt.parseInt(i32, text, 10) catch return true;
    return v < 200112 or v >= 200809;
}

/// The usual auto / always / never choice for --color and similar options.
pub const When = enum {
    auto,
    always,
    never,

    pub fn parse(text: []const u8) ?When {
        return std.meta.stringToEnum(When, text);
    }
};

/// True when NO_COLOR is set to a non-empty string (any value), per
/// https://no-color.org. See SPEC §5.4.
pub fn noColor(ctx: Context) bool {
    const v = getenv(ctx, "NO_COLOR") orelse return false;
    return v.len > 0;
}

/// Decide whether to emit color/text-style escapes on one output stream.
/// Precedence (SPEC §5.4): an explicit `always` / `never` wins; for `auto`,
/// color is used only when the stream is a terminal, TERM is not "dumb", and
/// NO_COLOR is not set.
pub fn colorEnabled(ctx: Context, when: When, stream_is_tty: bool) bool {
    switch (when) {
        .always => return true,
        .never => return false,
        .auto => {},
    }
    if (!stream_is_tty) return false;
    if (noColor(ctx)) return false;
    if (getenv(ctx, "TERM")) |t| if (std.mem.eql(u8, t, "dumb")) return false;
    return true;
}

/// Decide whether non-color text styles (bold, faint, ...) may be emitted.
/// NO_COLOR does not affect them (SPEC §5.4); `never` removes all styling.
pub fn styleEnabled(ctx: Context, when: When, stream_is_tty: bool) bool {
    switch (when) {
        .always => return true,
        .never => return false,
        .auto => {},
    }
    if (!stream_is_tty) return false;
    if (getenv(ctx, "TERM")) |t| if (std.mem.eql(u8, t, "dumb")) return false;
    return true;
}

/// A command frontend: returns the process exit status. A program that embeds
/// one calls `finish` with that status, which also forgets the command's write
/// failures. Two things still end the process, as the commands must: leaving
/// the built-in pager while its input is still blocked, and `dd` dying of the
/// SIGINT it was sent.
pub const CommandFn = *const fn (ctx: Context) u8;

/// True when `args` is exactly one argument equal to `flag`. GNU true/false
/// recognise --help/--version only in this position.
pub fn soleArg(args: []const [:0]const u8, flag: []const u8) bool {
    return args.len == 1 and std.mem.eql(u8, args[0], flag);
}

/// Result of matching a "--name" against a command's long options, following
/// getopt_long: an exact match wins, otherwise a unique prefix is accepted.
pub const LongMatch = union(enum) { found: usize, none, ambiguous };

/// `name` is the option text after "--" and before any "=value".
pub fn matchLong(name: []const u8, names: []const []const u8) LongMatch {
    var found: ?usize = null;
    var ambiguous = false;
    for (names, 0..) |n, i| {
        if (std.mem.eql(u8, n, name)) return .{ .found = i };
        if (name.len > 0 and std.mem.startsWith(u8, n, name)) {
            if (found != null) ambiguous = true;
            found = i;
        }
    }
    if (ambiguous) {
        // Remember the candidates for badLong's "possibilities:" list. A
        // command parses its options on one thread, so a plain global is safe.
        ambiguous_count = 0;
        for (names) |n| {
            if (std.mem.startsWith(u8, n, name) and ambiguous_count < ambiguous_names.len) {
                ambiguous_names[ambiguous_count] = n;
                ambiguous_count += 1;
            }
        }
        return .ambiguous;
    }
    return if (found) |i| .{ .found = i } else .none;
}

var ambiguous_names: [32][]const u8 = undefined;
var ambiguous_count: usize = 0;

/// Print the standard "invalid option" diagnostic for a short option.
pub fn invalidShort(ctx: Context, c: u8) void {
    warn(ctx, "invalid option -- '{c}'\nTry '{s} --help' for more information.", .{ c, ctx.name });
}

/// Print the standard diagnostic for an unknown or ambiguous long option.
pub fn badLong(ctx: Context, arg: []const u8, m: LongMatch) void {
    switch (m) {
        .ambiguous => {
            // glibc getopt: option '--k' is ambiguous; possibilities: '--a' '--b'
            var buf: [512]u8 = undefined;
            var n: usize = 0;
            const eq = std.mem.indexOfScalar(u8, arg, '=');
            _ = eq;
            for (ambiguous_names[0..ambiguous_count]) |cand| {
                const piece = std.fmt.bufPrint(buf[n..], " '--{s}'", .{cand}) catch break;
                n += piece.len;
            }
            warn(ctx, "option '{s}' is ambiguous; possibilities:{s}\nTry '{s} --help' for more information.", .{ arg, buf[0..n], ctx.name });
        },
        else => warn(ctx, "unrecognized option '{s}'\nTry '{s} --help' for more information.", .{ arg, ctx.name }),
    }
}

/// Write `text` to stdout. Returns false on write failure (e.g. closed pipe);
/// callers decide the exit status.
pub fn writeStdout(io: Io, text: []const u8) bool {
    Io.File.stdout().writeStreamingAll(io, text) catch |e| {
        noteStdoutFailure(errText(e));
        return false;
    };
    return true;
}

/// First error seen writing standard output, and whether any diagnostic was
/// printed; `finish` turns an unreported write failure into GNU's
/// close_stdout diagnostic and a failing exit status.
pub var stdout_err: ?[]const u8 = null;

/// Record the first failure writing standard output (strerror-style text).
pub fn noteStdoutFailure(text: []const u8) void {
    if (stdout_err == null) stdout_err = text;
}
pub var warned: bool = false; // a diagnostic mentioning a write failure was printed

/// Commands whose GNU counterpart prints a bare "write error" (no strerror text).
fn bareWriteError(name: []const u8) bool {
    const bare = [_][]const u8{ "sum", "md5sum", "sha1sum", "sha224sum", "sha256sum", "sha384sum", "sha512sum", "b2sum", "cksum", "wc", "du" };
    for (bare) |b| if (std.mem.eql(u8, name, b)) return true;
    return false;
}

/// Report a failed write to standard output the way GNU's close_stdout does.
pub fn writeErrorWarn(ctx: Context) void {
    warned = true;
    if (stdout_err) |e| {
        if (std.mem.eql(u8, ctx.name, "find")) {
            warn(ctx, "'standard output': {s}", .{e});
            return warn(ctx, "write error", .{});
        }
        if (std.mem.eql(u8, ctx.name, "yes")) return warn(ctx, "standard output: {s}", .{e});
        // GNU gives the reason when its final close fails, as on a closed
        // standard output.
        if (!bareWriteError(ctx.name) or std.mem.eql(u8, e, "Bad file descriptor")) return warn(ctx, "write error: {s}", .{e});
    }
    warn(ctx, "write error", .{});
}

/// A diagnostic was about reading a standard input that is closed.
var stdin_closed = false;

/// Whether standard input was closed before the command opened anything: the
/// next file opened would take its place.
pub fn stdinClosed() bool {
    var e: sys.E = .SUCCESS;
    return sys.fstatFd(Io.File.stdin().handle, &e) == null and e == .BADF;
}

/// The commands whose GNU counterpart, having failed to read a closed
/// standard input, fails to close it too and says so on a second line.
fn closedStdinName(name: []const u8) ?[]const u8 {
    const table = [_]struct { []const u8, []const []const u8 }{
        .{ "closing standard input", &.{ "cat", "fmt" } },
        .{ "-", &.{ "tac", "head", "tail", "nl", "cut", "paste", "expand", "unexpand", "fold", "wc" } },
        .{ "standard input", &.{ "od", "md5sum", "sha1sum", "sha224sum", "sha256sum", "sha384sum", "sha512sum", "b2sum", "cksum", "sum" } },
    };
    for (table) |row| for (row[1]) |n| if (std.mem.eql(u8, name, n)) return row[0];
    return null;
}

/// Called by the entry points after a command returns.
pub fn finish(ctx: Context, rc: u8) u8 {
    if (stdin_closed) {
        if (closedStdinName(ctx.name)) |what| warn(ctx, "{s}: Bad file descriptor", .{what});
    }
    // For a program that runs more than one command: the next starts afresh.
    defer {
        stdin_closed = false;
        stdout_err = null;
        warned = false;
    }
    if (stdout_err == null) return rc;
    if (!warned) writeErrorWarn(ctx);
    return if (rc == 0) 1 else rc;
}

/// The project's home, where issues are tracked.
pub const repo_url = "https://github.com/BearzRobotics/util-core";

/// Print the version block to stdout: `<name> (util-core) <version>`, copyright and
/// license, the project address, and how this binary was built.
pub fn printVersion(ctx: Context) bool {
    return versionBlock(ctx, "");
}

/// `printVersion` for a command that follows another project's program, naming
/// it and the version followed, for scripts that ask.
pub fn printVersionCompatible(ctx: Context, comptime with: []const u8) bool {
    return versionBlock(ctx, "Compatible with " ++ with ++ ".\n");
}

fn versionBlock(ctx: Context, compatible: []const u8) bool {
    var buf: [1024]u8 = undefined;
    const text = std.fmt.bufPrint(&buf,
        \\{s} (util-core) {s}
        \\Copyright (c) 2026 Dakota Keeler and the util-core contributors.
        \\License GPL-3.0-or-later <https://www.gnu.org/licenses/gpl-3.0.html>.
        \\This is free software: you are free to change and redistribute it.
        \\There is NO WARRANTY, to the extent permitted by law.
        \\
        \\Project and bug reports: {s}
        \\Built with Zig {s} for {s}-{s} ({s}).
        \\{s}
    , .{
        ctx.name,                          version,
        repo_url,                          builtin.zig_version_string,
        @tagName(builtin.target.cpu.arch), @tagName(builtin.target.os.tag),
        switch (builtin.mode) {
            .Debug => "Debug",
            .ReleaseSafe => "ReleaseSafe",
            .ReleaseFast => "ReleaseFast",
            .ReleaseSmall => "ReleaseSmall",
        },
        compatible,
    }) catch unreachable;
    return writeStdout(ctx.io, text);
}

/// Print a diagnostic `<name>: <message>\n` to stderr. Best effort.
pub fn warn(ctx: Context, comptime fmt: []const u8, args: anytype) void {
    var buf: [8192]u8 = undefined; // room for two PATH_MAX-long names
    var long: ?[]u8 = null;
    defer if (long) |l| ctx.gpa.free(l);
    // A walk can name files far below PATH_MAX; their messages must not vanish.
    const msg = std.fmt.bufPrint(&buf, "{s}: " ++ fmt ++ "\n", .{ctx.name} ++ args) catch blk: {
        long = std.fmt.allocPrint(ctx.gpa, "{s}: " ++ fmt ++ "\n", .{ctx.name} ++ args) catch return;
        break :blk long.?;
    };
    // Judged by our own wording, never by what was put into it: a file may be
    // called "rewrite".
    if (comptime std.mem.indexOf(u8, fmt, "writ") != null and std.mem.indexOf(u8, fmt, "write-protected") == null) warned = true;
    // fmt's own message gives no reason.
    if (std.mem.indexOf(u8, msg, "Bad file descriptor") != null or
        (std.mem.eql(u8, ctx.name, "fmt") and std.mem.eql(u8, msg, "fmt: read error\n")))
    {
        if (stdinClosed()) stdin_closed = true;
    }
    Io.File.stderr().writeStreamingAll(ctx.io, msg) catch {};
}

/// Print a line to stderr exactly as formatted (no command-name prefix).
pub fn writeStderr(ctx: Context, comptime fmt: []const u8, args: anytype) void {
    writeStderrNoNl(ctx, fmt ++ "\n", args);
}

/// Write to stderr exactly as formatted, without a trailing newline.
pub fn writeStderrNoNl(ctx: Context, comptime fmt: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    var long: ?[]u8 = null;
    defer if (long) |l| ctx.gpa.free(l);
    // A long name must not make a message, least of all a question, vanish.
    const msg = std.fmt.bufPrint(&buf, fmt, args) catch blk: {
        long = std.fmt.allocPrint(ctx.gpa, fmt, args) catch return;
        break :blk long.?;
    };
    Io.File.stderr().writeStreamingAll(ctx.io, msg) catch {};
}

/// Read the answer to one question from `file`: yes when the line begins with
/// y or Y. The whole line is consumed however long it is, so that none of it
/// can answer the next question, and nothing past it, which belongs to that
/// question or to whoever reads the file next. No answer, or an error, is no.
pub fn readYes(io: Io, file: Io.File) bool {
    var first: ?u8 = null;
    while (true) {
        var b: [1]u8 = undefined;
        const n = readChunk(io, file, &b) catch return false;
        if (n == 0) break;
        if (first == null) first = b[0];
        if (b[0] == '\n') break;
    }
    return first == 'y' or first == 'Y';
}

/// Print an informational line `<name>: <message>\n` to stdout (used by the
/// -v/--verbose options of mkdir, rmdir, ...). Best effort.
pub fn say(ctx: Context, comptime fmt: []const u8, args: anytype) void {
    var buf: [512]u8 = undefined;
    var long: ?[]u8 = null;
    defer if (long) |l| ctx.gpa.free(l);
    const msg = std.fmt.bufPrint(&buf, "{s}: " ++ fmt ++ "\n", .{ctx.name} ++ args) catch blk: {
        long = std.fmt.allocPrint(ctx.gpa, "{s}: " ++ fmt ++ "\n", .{ctx.name} ++ args) catch return;
        break :blk long.?;
    };
    _ = writeStdout(ctx.io, msg);
}
const quote_impl = @import("quote.zig");
pub const Quoted = quote_impl.Quoted;
pub const QuotedC = quote_impl.QuotedC;
pub const Visible = quote_impl.Visible;
pub const quote = quote_impl.quote;
pub const quoteA = quote_impl.quoteA;
pub const quoteC = quote_impl.quoteC;

/// `quote`, knowing the locale: in a UTF-8 one, printable characters beyond
/// ASCII stay as they are.
pub fn quoteName(ctx: Context, name: []const u8) Quoted {
    return .{ .name = name, .utf8 = utf8Locale(ctx.environ, false) };
}

/// `quoteName` for GNU's quoteaf: quoted even when nothing needs it.
pub fn quoteNameA(ctx: Context, name: []const u8) Quoted {
    return .{ .name = name, .always = true, .utf8 = utf8Locale(ctx.environ, false) };
}

/// `quoteC` knowing the locale: GNU's quote(), which in a UTF-8 locale puts
/// ‘ and ’ around the text and leaves printable characters as they are.
pub fn quoteArg(ctx: Context, text: []const u8) QuotedC {
    return .{ .text = text, .utf8 = utf8Locale(ctx.environ, false) };
}

/// `text`, a fixed part of a message such as a list of valid arguments, with
/// each 'word' in it as `quoteArg` would show it.
pub fn quoteMarks(ctx: Context, comptime text: []const u8) []const u8 {
    const marked = comptime quote_impl.curlyMarks(text);
    return if (utf8Locale(ctx.environ, false)) marked else text;
}

/// Human-readable text for common file errors, matching strerror() wording
/// that GNU tools print. Falls back to the Zig error name.
pub const errText = @import("errtext.zig").errText;

/// Buffered stdout. Not thread-safe. Failures are sticky: after the first
/// failed write `failed` is set and further writes are dropped, so callers
/// can check once at the end instead of after every call.
pub const Out = struct {
    io: Io,
    buf: [8192]u8 = undefined,
    len: usize = 0,
    failed: bool = false,
    /// Destination; standard output when null.
    file: ?Io.File = null,

    pub fn init(io: Io) Out {
        return .{ .io = io };
    }

    /// An Out that writes to `file` instead of standard output.
    pub fn initFile(io: Io, file: Io.File) Out {
        return .{ .io = io, .file = file };
    }

    fn sink(o: *Out, bytes: []const u8) bool {
        if (o.file) |f| {
            f.writeStreamingAll(o.io, bytes) catch return false;
            return true;
        }
        return writeStdout(o.io, bytes);
    }

    pub fn write(o: *Out, bytes: []const u8) void {
        if (o.failed) return;
        if (bytes.len > o.buf.len - o.len) {
            o.flush();
            if (o.failed) return;
            if (bytes.len >= o.buf.len) {
                if (!o.sink(bytes)) o.failed = true;
                return;
            }
        }
        @memcpy(o.buf[o.len..][0..bytes.len], bytes);
        o.len += bytes.len;
    }

    pub fn writeByte(o: *Out, byte: u8) void {
        if (o.len < o.buf.len and !o.failed) {
            o.buf[o.len] = byte;
            o.len += 1;
            return;
        }
        o.write(&.{byte});
    }

    /// Formatted text of any length.
    pub fn print(o: *Out, comptime fmt: []const u8, args: anytype) void {
        var staging: [256]u8 = undefined;
        var f: Formatter = .{ .out = o, .writer = .{ .vtable = &.{ .drain = Formatter.drain }, .buffer = &staging } };
        // `drain` takes everything; a real failure is recorded in `failed`.
        f.writer.print(fmt, args) catch {};
        o.write(f.writer.buffered());
    }

    /// Feeds what does not fit the staging buffer on to `out`.
    const Formatter = struct {
        out: *Out,
        writer: Io.Writer,

        fn drain(w: *Io.Writer, data: []const []const u8, splat: usize) Io.Writer.Error!usize {
            const f: *Formatter = @fieldParentPtr("writer", w);
            f.out.write(w.buffered());
            w.end = 0;
            var taken: usize = 0;
            for (data, 0..) |bytes, i| {
                const times = if (i == data.len - 1) splat else 1;
                for (0..times) |_| f.out.write(bytes);
                taken += bytes.len * times;
            }
            return taken;
        }
    };

    pub fn flush(o: *Out) void {
        if (o.failed or o.len == 0) return;
        if (!o.sink(o.buf[0..o.len])) o.failed = true;
        o.len = 0;
    }
};

/// Open `path` for reading; "-" means stdin. Directories are rejected with
/// error.IsDir at open time.
pub fn openInput(io: Io, path: []const u8) !Io.File {
    if (std.mem.eql(u8, path, "-")) return Io.File.stdin();
    return Io.Dir.cwd().openFile(io, path, .{ .allow_directory = false });
}

pub fn closeInput(io: Io, file: Io.File) void {
    if (file.handle != Io.File.stdin().handle) file.close(io);
}

/// POSIX 1.4 (utility description defaults): a utility that stops reading a
/// seekable input before end of file must leave the file offset just past the
/// last byte it processed. Call with the number of bytes read but not
/// consumed; a no-op (and no error) for pipes and terminals.
pub fn giveBack(io: Io, file: Io.File, unread: u64) void {
    if (unread == 0) return;
    const st = file.stat(io) catch return;
    if (st.kind != .file) return;
    io.vtable.fileSeekBy(io.userdata, file, -@as(i64, @intCast(@min(unread, std.math.maxInt(i63))))) catch {};
}

/// Flush a buffered standard-output writer; false (and the failure recorded
/// for `finish`) when the write fails.
pub fn flushWriter(fw: *Io.File.Writer) bool {
    fw.interface.flush() catch {
        noteStdoutFailure(errText(fw.err orelse error.WriteFailed));
        return false;
    };
    return true;
}

/// Read up to `buf.len` bytes; returns 0 at end of input.
pub fn readChunk(io: Io, file: Io.File, buf: []u8) !usize {
    return file.readStreaming(io, &.{buf}) catch |e| switch (e) {
        error.EndOfStream => 0,
        else => e,
    };
}

fn testCtx(map: *const std.process.Environ.Map) Context {
    return .{ .name = "t", .args = &.{}, .io = undefined, .gpa = std.testing.allocator, .environ = map };
}

test "colorEnabled: NO_COLOR, TERM, tty and explicit options" {
    var env = std.process.Environ.Map.init(std.testing.allocator);
    defer env.deinit();
    var ctx = testCtx(&env);

    try std.testing.expect(colorEnabled(ctx, .auto, true));
    try std.testing.expect(!colorEnabled(ctx, .auto, false));
    try std.testing.expect(colorEnabled(ctx, .always, false));
    try std.testing.expect(!colorEnabled(ctx, .never, true));

    try env.put("NO_COLOR", "1");
    ctx = testCtx(&env);
    try std.testing.expect(!colorEnabled(ctx, .auto, true));
    try std.testing.expect(colorEnabled(ctx, .always, true)); // explicit option wins

    try env.put("NO_COLOR", "0"); // any non-empty value counts
    try std.testing.expect(!colorEnabled(testCtx(&env), .auto, true));

    try env.put("NO_COLOR", ""); // empty is ignored
    try std.testing.expect(colorEnabled(testCtx(&env), .auto, true));

    // NO_COLOR removes color but not other styles.
    try env.put("NO_COLOR", "1");
    try std.testing.expect(!colorEnabled(testCtx(&env), .auto, true));
    try std.testing.expect(styleEnabled(testCtx(&env), .auto, true));
    try std.testing.expect(!styleEnabled(testCtx(&env), .never, true));
    try std.testing.expect(!styleEnabled(testCtx(&env), .auto, false));
    try env.put("NO_COLOR", "");

    try env.put("TERM", "dumb");
    try std.testing.expect(!colorEnabled(testCtx(&env), .auto, true));
    try std.testing.expect(!styleEnabled(testCtx(&env), .auto, true));
    try std.testing.expect(!colorEnabled(.{ .name = "t", .args = &.{}, .io = undefined, .gpa = std.testing.allocator }, .auto, false));
}

test "quote follows GNU quotef" {
    const t = std.testing;
    const cases = [_][2][]const u8{
        .{ "plain.txt", "plain.txt" }, .{ "a b", "'a b'" },                .{ "a'b", "\"a'b\"" },
        .{ "", "''" },                 .{ "#x", "'#x'" },                  .{ "a#x", "a#x" },
        .{ "{", "'{'" },               .{ "{}", "{}" },                    .{ "a:b", "'a:b'" },
        .{ "a\tb", "'a'$'\\t''b'" },   .{ "\xc3\xa9", "''$'\\303\\251'" },
    };
    for (cases) |c| {
        var buf: [64]u8 = undefined;
        var w: Io.Writer = .fixed(&buf);
        try quote(c[0]).format(&w);
        try t.expectEqualStrings(c[1], w.buffered());
    }
}

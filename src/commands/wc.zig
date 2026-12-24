// SPDX-License-Identifier: GPL-3.0-or-later
//! wc: thin wrapper over `util_core.wc` (decision 0004). Parses arguments the
//! way GNU wc does and words the diagnostics; the counting and the report are
//! in src/lib/wc.zig.

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const jsonin = @import("../jsonin.zig");
const wc = @import("../lib/wc.zig");
const getopt = @import("../getopt.zig");
const argmatch = @import("../argmatch.zig");

const id_debug = 'D';
const id_json = 2000;

const longs = [_]getopt.Long{
    .{ .name = "json-in", .id = 1190 },
    .{ .name = "bytes", .id = 'c' },
    .{ .name = "chars", .id = 'm' },
    .{ .name = "lines", .id = 'l' },
    .{ .name = "words", .id = 'w' },
    .{ .name = "max-line-length", .id = 'L' },
    .{ .name = "files0-from", .arg = .required, .id = 'f' },
    .{ .name = "total", .arg = .required, .id = 't' },
    .{ .name = "debug", .id = id_debug },
    .{ .name = "json", .id = id_json },
};

const total_values = [_]argmatch.Entry{
    .{ .name = "auto", .value = @backingInt(wc.Total.auto) },
    .{ .name = "always", .value = @backingInt(wc.Total.always) },
    .{ .name = "only", .value = @backingInt(wc.Total.only) },
    .{ .name = "never", .value = @backingInt(wc.Total.never) },
};

/// A list of names this large or larger is read one name at a time, like a pipe.
const max_list_bytes = 10 * 1024 * 1024;

pub fn main(ctx: cli.Context) u8 {
    var opts: wc.Options = .{};
    var files0: ?[]const u8 = null;

    var json_in = false;
    var parser = getopt.Parser.init(ctx, "clLmw", &longs);
    defer parser.deinit();
    parser.ext_min = id_json;
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            'c' => opts.show.bytes = true,
            'l' => opts.show.lines = true,
            'L' => opts.show.max_line = true,
            'm' => opts.show.chars = true,
            'w' => opts.show.words = true,
            'f' => files0 = o.arg.?,
            't' => switch (argmatch.match(o.arg.?, &total_values)) {
                .ok => |v| opts.total = @fromBackingInt(@intCast(v)),
                else => |r| {
                    argmatch.die(ctx, o.arg.?, "--total", &total_values, r);
                    return 1;
                },
            },
            // GNU names the processor instructions it counts with; there is
            // nothing to choose here.
            id_debug => {},
            id_json => opts.json = true,
            1190 => json_in = true,
            getopt.help_id => return help(ctx),
            getopt.version_id => return if (cli.printVersion(ctx)) 0 else 1,
            else => unreachable,
        },
    };
    var held: jsonin.Held = .{};
    defer held.deinit();
    if (json_in and files0 != null) {
        cli.warn(ctx, "--json-in cannot be combined with --files0-from", .{});
        return 1;
    }
    const operands = if (json_in) held.read(ctx, parser.operands.items, false) orelse return 1 else parser.operands.items;
    if (json_in and operands.len == 0) return 0;

    var buf: [8192]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: wc.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const observer: wc.Observer = .{ .context = @constCast(&ctx), .func = report };
    // Without a locale: the C locale, except on Windows, which has none.
    opts.encoding = if (cli.utf8Locale(ctx.environ, false))
        .utf8
    else if (@import("builtin").os.tag == .windows and cli.utf8Locale(ctx.environ, true))
        .mixed
    else
        .bytes;
    opts.posixly_correct = cli.getenv(ctx, "POSIXLY_CORRECT") != null;

    const result = (if (files0) |list| blk: {
        if (operands.len > 0) {
            cli.warn(ctx, "extra operand {f}\nfile operands cannot be combined with --files0-from\nTry '{s} --help' for more information.", .{ cli.quoteNameA(ctx, operands[0]), ctx.name });
            return 1;
        }
        break :blk fromList(ctx, env, opts, list, &stdout.interface, observer);
    } else fromOperands(ctx, env, opts, operands, &stdout.interface, observer)) catch |e| switch (e) {
        error.OutOfMemory => return oom(ctx),
        error.WriteFailed => {
            cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
            return 1;
        },
        error.Reported => return 1,
    };
    if (!cli.flushWriter(&stdout)) return 1;
    return if (result.failed) 1 else 0;
}

const Failure = Io.Writer.Error || error{ OutOfMemory, Reported };

fn inputFor(name: []const u8) wc.Input {
    return .{
        .name = name,
        .source = if (std.mem.eql(u8, name, "-")) .{ .file = Io.File.stdin() } else .{ .path = name },
    };
}

fn fromOperands(ctx: cli.Context, env: wc.Env, opts: wc.Options, operands: []const []const u8, out: *Io.Writer, observer: wc.Observer) Failure!wc.Result {
    var inputs: std.ArrayList(wc.Input) = .empty;
    defer inputs.deinit(ctx.gpa);
    var empty: usize = 0;
    for (operands) |name| {
        if (name.len == 0) empty += 1 else try inputs.append(ctx.gpa, inputFor(name));
    }
    if (operands.len == 0) try inputs.append(ctx.gpa, .{ .name = null, .source = .{ .file = Io.File.stdin() } });

    var rep: wc.Report = .init(env, opts, wc.columnWidth(env, opts, inputs.items), out, observer);
    if (empty == 0) {
        for (inputs.items) |in| try rep.add(in);
    } else for (operands) |name| {
        if (name.len == 0) {
            try out.flush();
            cli.warn(ctx, "invalid zero-length file name", .{});
            rep.refuse();
        } else try rep.add(inputFor(name));
    }
    return rep.finish();
}

/// --files0-from. A list in a small regular file is read first, so that the
/// columns can be sized; anything else is taken name by name.
fn fromList(ctx: cli.Context, env: wc.Env, opts: wc.Options, list: []const u8, out: *Io.Writer, observer: wc.Observer) Failure!wc.Result {
    const from_stdin = std.mem.eql(u8, list, "-");
    const file = if (from_stdin) Io.File.stdin() else Io.Dir.cwd().openFile(ctx.io, list, .{ .allow_directory = true }) catch |e| {
        cli.warn(ctx, "cannot open {f} for reading: {s}", .{ cli.quoteNameA(ctx, list), cli.errText(e) });
        return error.Reported;
    };
    defer if (!from_stdin) file.close(ctx.io);

    var arena: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer arena.deinit();

    var width: usize = 1;
    const st = file.stat(ctx.io) catch null;
    var whole: std.ArrayList(u8) = .empty;
    defer whole.deinit(ctx.gpa);
    const seekable = st != null and st.?.kind == .file and st.?.size <= max_list_bytes;

    var read_buf: [4096]u8 = undefined;
    var reader = file.readerStreaming(ctx.io, &read_buf);
    if (seekable) {
        reader.interface.appendRemaining(ctx.gpa, &whole, .limited(max_list_bytes + 1)) catch |e|
            return listError(ctx, list, if (e == error.ReadFailed) reader.err.? else e);
        var inputs: std.ArrayList(wc.Input) = .empty;
        var names = std.mem.splitScalar(u8, whole.items, 0);
        while (names.next()) |name| {
            if (names.index == null and name.len == 0) break;
            if (name.len > 0 and !(from_stdin and std.mem.eql(u8, name, "-")))
                try inputs.append(arena.allocator(), inputFor(name));
        }
        width = wc.columnWidth(env, opts, inputs.items);
    }

    var fixed: Io.Reader = .fixed(whole.items);
    const source = if (seekable) &fixed else &reader.interface;
    var rep: wc.Report = .init(env, opts, width, out, observer);
    var name: Io.Writer.Allocating = .init(ctx.gpa);
    defer name.deinit();
    var number: u64 = 0;
    while (true) {
        name.clearRetainingCapacity();
        _ = source.streamDelimiterEnding(&name.writer, 0) catch |e| switch (e) {
            error.ReadFailed => return listError(ctx, list, reader.err.?),
            error.WriteFailed => return error.OutOfMemory,
        };
        const terminated = source.bufferedLen() > 0;
        if (terminated) source.toss(1);
        const entry = name.written();
        if (entry.len == 0 and !terminated) break;
        number += 1;
        if (entry.len == 0) {
            try out.flush();
            cli.warn(ctx, "{f}:{d}: invalid zero-length file name", .{ cli.quoteName(ctx, list), number });
            rep.refuse();
        } else if (from_stdin and std.mem.eql(u8, entry, "-")) {
            try out.flush();
            cli.warn(ctx, "when reading file names from stdin, no file name of {f} allowed", .{cli.quoteNameA(ctx, entry)});
            rep.refuse();
        } else {
            // The report keeps no name, so the buffer can be used again.
            try rep.add(inputFor(entry));
        }
        if (!terminated) break;
    }
    return rep.finish();
}

fn listError(ctx: cli.Context, list: []const u8, e: anyerror) error{Reported} {
    cli.warn(ctx, "{f}: read error: {s}", .{ cli.quoteName(ctx, list), cli.errText(e) });
    return error.Reported;
}

fn report(context: ?*anyopaque, ev: wc.Event) void {
    const ctx: *const cli.Context = @ptrCast(@alignCast(context.?));
    // Without operands GNU calls the input by what it is.
    const unnamed = std.mem.eql(u8, ev.name, "-") and for (ctx.args) |a| {
        if (std.mem.eql(u8, a, "-")) break false;
    } else true;
    cli.warn(ctx.*, "{f}: {s}", .{ cli.quoteName(ctx.*, if (unnamed) "standard input" else ev.name), cli.errText(ev.err) });
}

fn help(ctx: cli.Context) u8 {
    return if (cli.writeStdout(ctx.io, "Usage: wc [OPTION]... [FILE]...\n" ++
        "Print newline, word, and byte counts for each FILE, and a total line if\n" ++
        "more than one FILE is specified. With no FILE, or when FILE is -, read\n" ++
        "standard input.\n\n" ++
        "  -c, --bytes            print the byte counts\n" ++
        "  -m, --chars            print the character counts\n" ++
        "  -l, --lines            print the newline counts\n" ++
        "  -L, --max-line-length  print the maximum display width\n" ++
        "  -w, --words            print the word counts\n" ++
        "      --files0-from=F    read input from the files named by NUL-terminated\n" ++
        "                           names in file F; if F is - then read names from\n" ++
        "                           standard input\n" ++
        "      --total=WHEN       when to print a line with total counts: auto,\n" ++
        "                           always, only or never\n" ++
        "      --help             display this help and exit\n" ++
        "      --version          output version information and exit\n" ++
        "      --json             print one JSON object per input (not in GNU)\n" ++
        "      --json-in          take the files from JSON on standard input (not in GNU)\n")) 0 else 1;
}

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "memory exhausted", .{});
    return 1;
}

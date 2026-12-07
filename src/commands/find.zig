// SPDX-License-Identifier: GPL-2.0-or-later
//! find: thin wrapper over `util_core.find` (decision 0004). Handles the
//! leading options (-H -L -P -D -O), --help/--version, the split between
//! start points and the expression, answers the -ok questions on the
//! terminal and words the diagnostics. The expression parser, the walk and the
//! actions are in src/lib/find.zig.

const std = @import("std");
const builtin = @import("builtin");
const cli = @import("../cli.zig");
const sys = @import("../sys.zig");
const find = @import("../lib/find.zig");
const LX = std.os.linux;
const Io = std.Io;

/// find has always used the general-purpose allocator without leak checking.

const help_text = @embedFile("../help/find.txt");

const Ui = struct {
    ctx: cli.Context,
    utf8: bool,

    fn q(u: *const Ui, text: []const u8) Quoted {
        return .{ .text = text, .utf8 = u.utf8, .gpa = u.ctx.gpa };
    }

    /// GNU find's message quoting, formatted on demand so nothing is left allocated.
    const Quoted = struct {
        text: []const u8,
        utf8: bool,
        gpa: std.mem.Allocator,

        pub fn format(self: Quoted, w: *std.Io.Writer) std.Io.Writer.Error!void {
            const s = find.quoteMsg(self.gpa, self.text, self.utf8) catch return w.writeAll(self.text);
            defer self.gpa.free(s);
            try w.writeAll(s);
        }
    };
};

fn report(context: ?*anyopaque, ev: find.Event) void {
    const u: *const Ui = @ptrCast(@alignCast(context.?));
    const ctx = u.ctx;
    switch (ev) {
        .path_error => |e| cli.warn(ctx, "{f}: {s}", .{ u.q(e.path), e.text }),
        .loop => |e| cli.warn(ctx, "File system loop detected; {f} is part of the same file system loop as {f}.", .{ u.q(e.path), u.q(e.ancestor) }),
        .delete_failed => |e| cli.warn(ctx, "cannot delete {f}: {s}", .{ u.q(e.path), e.text }),
        .output_failed => |e| cli.warn(ctx, "{f}: {s}", .{ u.q(e.path), e.text }),
        .exec_failed => |e| cli.warn(ctx, "{f}: {s}", .{ u.q(e.program), e.text }),
        .no_security_context => |p| cli.warn(ctx, "getfilecon failed: {f}: No data available", .{u.q(p)}),
        .warning => |t| cli.warn(ctx, "{s}", .{t}),
    }
}

/// -ok: print the question on stderr, read one line from standard input.
/// The whole line is consumed however long it is, so that none of it can
/// answer the next question; only its first byte decides.
fn confirm(context: ?*anyopaque, prompt: []const u8) bool {
    _ = context;
    _ = sys.writeAllFd(std.Io.File.stderr().handle, prompt);
    var first: u8 = '\n';
    var at_start = true;
    var err: LX.E = .SUCCESS;
    while (true) {
        // One byte at a time: what follows the line belongs to the next
        // question, or to whoever reads standard input after find.
        var b: [1]u8 = undefined;
        const got = sys.readFd(std.Io.File.stdin().handle, &b, &err) orelse break;
        if (got == 0) break;
        if (at_start) first = b[0];
        at_start = false;
        if (b[0] == '\n') break;
    }
    return first == 'y' or first == 'Y';
}

fn debugFlags(u: *const Ui, list: []const u8) void {
    var it = std.mem.splitScalar(u8, list, ',');
    while (it.next()) |f| {
        const known = [_][]const u8{ "exec", "opt", "rates", "search", "stat", "time", "tree", "all" };
        var ok = false;
        for (known) |k| {
            if (std.mem.eql(u8, k, f)) ok = true;
        }
        if (!ok) cli.warn(u.ctx, "Ignoring unrecognised debug flag {f}", .{u.q(f)});
    }
}

fn looksLikeExpr(a: []const u8) bool {
    if (a.len == 0) return false;
    if (a[0] == '-' and a.len > 1) return true;
    return std.mem.eql(u8, a, "(") or std.mem.eql(u8, a, "!");
}

pub fn main(ctx: cli.Context) u8 {
    const env: find.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const ui: Ui = .{ .ctx = ctx, .utf8 = find.localeIsUtf8(env) };
    var follow: find.Follow = .physical;
    var args_list: std.ArrayList([]const u8) = .empty;
    defer args_list.deinit(ctx.gpa);
    for (ctx.args) |a| args_list.append(ctx.gpa, a) catch return oom(ctx);
    const args = args_list.items;
    var i: usize = 0;
    // leading options
    while (i < args.len) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-H")) {
            follow = .command_line;
        } else if (std.mem.eql(u8, a, "-L")) {
            follow = .logical;
        } else if (std.mem.eql(u8, a, "-P")) {
            follow = .physical;
        } else if (std.mem.eql(u8, a, "-D")) {
            i += 1;
            if (i >= args.len) {
                cli.warn(ctx, "Missing argument after the -D option.\nTry '{s} --help' for more information.", .{ctx.name});
                return 1;
            }
            if (std.mem.eql(u8, args[i], "help")) {
                const t =
                    \\Valid arguments for -D:
                    \\exec       Show diagnostic information relating to -exec, -execdir, -ok and -okdir
                    \\opt        Show diagnostic information relating to optimisation
                    \\rates      Indicate how often each predicate succeeded
                    \\search     Navigate the directory tree verbosely
                    \\stat       Trace calls to stat(2) and lstat(2)
                    \\time       Show diagnostic information relating to time-of-day and timestamp comparisons
                    \\tree       Display the expression tree
                    \\all        Set all of the debug flags (but help)
                    \\help       Explain the various -D options
                    \\
                ;
                return if (cli.writeStdout(ctx.io, t)) 0 else 1;
            }
            debugFlags(&ui, args[i]);
        } else if (std.mem.startsWith(u8, a, "-D")) {
            debugFlags(&ui, a[2..]);
        } else if (std.mem.startsWith(u8, a, "-O")) {
            const rest = a[2..];
            if (rest.len == 0) {
                cli.warn(ctx, "The -O option must be immediately followed by a decimal integer", .{});
                return 1;
            }
            if (!std.ascii.isDigit(rest[0])) {
                cli.warn(ctx, "Please specify a decimal number immediately after -O", .{});
                return 1;
            }
        } else if (std.mem.eql(u8, a, "--")) {
            i += 1;
            break;
        } else break;
        i += 1;
    }
    if (args.len >= 1) {
        if (std.mem.eql(u8, args[0], "--help") or std.mem.eql(u8, args[0], "-help")) {
            const text = std.mem.replaceOwned(u8, ctx.gpa, help_text, "@NAME@", ctx.name) catch return 1;
            defer ctx.gpa.free(text);
            return if (cli.writeStdout(ctx.io, text)) 0 else 1;
        }
        if (std.mem.eql(u8, args[0], "--version") or std.mem.eql(u8, args[0], "-version")) {
            const v =
                \\find (GNU findutils) 4.10.0
                \\Copyright (C) 2024 Free Software Foundation, Inc.
                \\License GPLv3+: GNU GPL version 3 or later <https://gnu.org/licenses/gpl.html>.
                \\This is free software: you are free to change and redistribute it.
                \\There is NO WARRANTY, to the extent permitted by law.
                \\
                \\Written by Eric B. Decker, James Youngman, and Kevin Dalley.
                \\Features enabled: D_TYPE O_NOFOLLOW(enabled) LEAF_OPTIMISATION FTS(FTS_CWDFD) CBO(level=1) 
                \\
            ;
            return if (cli.writeStdout(ctx.io, v)) 0 else 1;
        }
    }
    // start points
    var starts: std.ArrayList([]const u8) = .empty;
    defer starts.deinit(ctx.gpa);
    while (i < args.len and !looksLikeExpr(args[i])) : (i += 1) {
        starts.append(ctx.gpa, args[i]) catch return oom(ctx);
    }

    const observer: find.Observer = .{ .context = @constCast(&ui), .func = report };
    var diag: find.Diagnostic = .{};
    defer diag.deinit(ctx.gpa);
    var expr = find.compile(env, args[i..], .{
        .follow = follow,
        .no_starts = starts.items.len == 0,
        .utf8 = ui.utf8,
        .files0_from = true,
    }, observer, &diag) catch |e| switch (e) {
        error.OutOfMemory => return oom(ctx),
        error.Invalid => {
            for (diag.lines) |l| cli.warn(ctx, "{s}", .{l});
            return 1;
        },
    };
    defer expr.deinit();

    // On Windows an empty argument can be lost before find starts (PowerShell
    // does this for a program named find.exe): "find $dir -delete" would then
    // delete everything below the current directory.
    if (builtin.os.tag == .windows and starts.items.len == 0 and expr.files0From() == null and expr.deletes()) {
        cli.warn(ctx, "refusing -delete without a starting directory; name one ('.' for the current directory). " ++
            "A shell may have dropped an empty one", .{});
        return 1;
    }

    var list: Names = .{};
    var names_arena: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer names_arena.deinit();
    if (expr.files0From()) |from| {
        if (starts.items.len > 0) {
            cli.warn(ctx, "extra operand {f}", .{cli.quoteA(starts.items[0])});
            cli.warn(ctx, "file operands cannot be combined with -files0-from", .{});
            return 1;
        }
        if (std.mem.eql(u8, from, "-") and expr.prompts()) {
            cli.warn(ctx, "option -files0-from reading from standard input cannot be combined with -ok, -okdir", .{});
            return 1;
        }
        list = readNames(ctx, names_arena.allocator(), from) orelse return 1;
        // Nothing named is nothing to search, not the current directory.
        if (list.names.len == 0) return @intFromBool(list.failed);
    }
    const roots = if (expr.files0From() != null) list.names else starts.items;

    var stdout = Io.File.stdout().writerStreaming(ctx.io, &.{});
    var stderr = Io.File.stderr().writerStreaming(ctx.io, &.{});
    const result = expr.run(roots, &stdout.interface, .{
        .stderr = &stderr.interface,
        .confirm = .{ .func = confirm },
        .terminals = .{
            .stdout = Io.File.stdout().isTty(ctx.io) catch false,
            .stderr = Io.File.stderr().isTty(ctx.io) catch false,
        },
    }, observer) catch return oom(ctx);
    if (result.write_failed) cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
    return if (list.failed and result.exit_status == 0) 1 else result.exit_status;
}

const Names = struct {
    names: []const []const u8 = &.{},
    /// An entry was refused.
    failed: bool = false,
};

/// The NUL-terminated names in `from` ("-": standard input). Null after a
/// diagnostic when the list cannot be read.
fn readNames(ctx: cli.Context, arena: std.mem.Allocator, from: []const u8) ?Names {
    const stdin = std.mem.eql(u8, from, "-");
    const file = if (stdin) Io.File.stdin() else Io.Dir.cwd().openFile(ctx.io, from, .{ .allow_directory = true }) catch |e| {
        cli.warn(ctx, "cannot open {f} for reading: {s}", .{ cli.quoteA(from), cli.errText(e) });
        return null;
    };
    defer if (!stdin) file.close(ctx.io);
    var buf: [4096]u8 = undefined;
    var reader = file.readerStreaming(ctx.io, &buf);
    const data = reader.interface.allocRemaining(arena, .unlimited) catch |e| {
        if (e == error.OutOfMemory) _ = oom(ctx) else cli.warn(ctx, "{f}: read error: {s}", .{ cli.quoteA(from), cli.errText(reader.err.?) });
        return null;
    };
    var result: Names = .{};
    var names: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, data, 0);
    var number: u64 = 0;
    while (it.next()) |name| {
        if (it.index == null and name.len == 0) break;
        number += 1;
        if (name.len == 0) {
            cli.warn(ctx, "{f}:{d}: invalid zero-length file name", .{ cli.quoteA(if (stdin) "(standard input)" else from), number });
            result.failed = true;
        } else names.append(arena, name) catch {
            _ = oom(ctx);
            return null;
        };
    }
    result.names = names.items;
    return result;
}

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "memory exhausted", .{});
    return 1;
}

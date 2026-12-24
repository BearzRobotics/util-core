// SPDX-License-Identifier: GPL-3.0-or-later
//! tee — copy standard input to standard output and to files.
//! References: GNU coreutils manual "tee invocation" (9.7); POSIX.1-2024 tee.
//!
//! Options: -a/--append, -i/--ignore-interrupts, -p, --output-error[=MODE].
//! As in POSIX and current GNU, a FILE named "-" is a file called "-", not
//! standard output. Output is not buffered: each chunk read is written
//! immediately to every destination.
//!
//! Error handling follows the GNU manual's --output-error table. Without the
//! option SIGPIPE stays as inherited (normally the process dies; if ignored, a
//! broken pipe is dropped in silence), as in GNU; with it SIGPIPE is ignored so a broken pipe surfaces as a write error.
//! -a is implemented with O_APPEND and is POSIX-only for now.

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/tee.txt");
const sys = @import("../sys.zig");
const getopt = @import("../getopt.zig");
const argmatch = @import("../argmatch.zig");
const tee = @import("../lib/tee.zig");

const mode_table = [_]argmatch.Entry{
    .{ .name = "warn", .value = @backingInt(tee.Mode.warn) },
    .{ .name = "warn-nopipe", .value = @backingInt(tee.Mode.warn_nopipe) },
    .{ .name = "exit", .value = @backingInt(tee.Mode.exit) },
    .{ .name = "exit-nopipe", .value = @backingInt(tee.Mode.exit_nopipe) },
};

pub fn main(ctx: cli.Context) u8 {
    var append = false;
    var ignore_int = false;
    var mode: tee.Mode = .default;
    var parser = getopt.Parser.init(ctx, "aip", &.{
        .{ .name = "append", .id = 'a' },
        .{ .name = "ignore-interrupts", .id = 'i' },
        .{ .name = "output-error", .arg = .optional, .id = 'E' },
    });
    defer parser.deinit();
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            'a' => append = true,
            'i' => ignore_int = true,
            'p' => mode = .warn_nopipe,
            'E' => mode = if (o.arg) |text| switch (argmatch.match(text, &mode_table)) {
                .ok => |v| @fromBackingInt(@intCast(v)),
                else => |r| {
                    argmatch.die(ctx, text, "--output-error", &mode_table, r);
                    return 1;
                },
            } else .warn_nopipe,
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n")) 0 else 1,
            else => return if (cli.printVersion(ctx)) 0 else 1,
        },
    };
    const paths = parser.operands.items;

    if (ignore_int) sys.ignoreSignal(.int);
    // SIGPIPE is as tee was started with it, normally the default action;
    // --output-error wants to see EPIPE as an ordinary write error instead.
    if (mode != .default) sys.ignoreSignal(.pipe);

    var dests: std.ArrayList(tee.Destination) = .empty;
    defer dests.deinit(ctx.gpa);
    dests.append(ctx.gpa, .{ .name = "standard output", .target = .{ .file = Io.File.stdout() } }) catch return oom(ctx);
    for (paths) |p| {
        dests.append(ctx.gpa, .{ .name = p, .target = .{ .path = p } }) catch return oom(ctx);
    }

    const stdin_closed = !sys.fdOpen(0);
    const env: tee.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const result = tee.run(env, .{ .append = append, .output_error = mode }, Io.File.stdin(), dests.items, .{
        .context = @constCast(&ctx),
        .func = report,
    }) catch return oom(ctx);
    // Closing an input that was never open fails too (GNU says both).
    if (stdin_closed) cli.warn(ctx, "standard input: {s}", .{sys.errnoText(.BADF)});
    return if (result.failed or stdin_closed) 1 else 0;
}

fn report(context: ?*anyopaque, ev: tee.Event) void {
    const ctx: *const cli.Context = @ptrCast(@alignCast(context.?));
    const text = if (ev.errno) |e| sys.errnoText(e) else cli.errText(ev.err);
    if (ev.read) return cli.warn(ctx.*, "read error: {s}", .{text});
    cli.warn(ctx.*, "{f}: {s}", .{ cli.quoteName(ctx.*, ev.name), text });
}

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "out of memory", .{});
    return 1;
}

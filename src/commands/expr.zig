// SPDX-License-Identifier: GPL-3.0-or-later
//! expr: thin wrapper over `util_core.expr` (decision 0004). Handles --help,
//! --version and `--`, words the diagnostics and maps results to GNU's exit
//! status (0 result is neither null nor 0, 1 null or 0, 2 syntax error,
//! 3 other errors; GNU 9.7 reports a division by zero with status 2 here).

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const expr = @import("../lib/expr.zig");
const help_text = @embedFile("../help/expr.txt");

pub fn main(ctx: cli.Context) u8 {
    var args: []const [:0]const u8 = ctx.args;
    if (args.len == 1 and std.mem.eql(u8, args[0], "--help")) return if (cli.writeStdout(ctx.io, help_text ++ "\n")) 0 else 3;
    if (args.len == 1 and std.mem.eql(u8, args[0], "--version")) return if (cli.printVersion(ctx)) 0 else 1;
    if (args.len > 0 and std.mem.eql(u8, args[0], "--")) args = args[1..];
    if (args.len == 0) {
        cli.warn(ctx, "missing operand\nTry '{s} --help' for more information.", .{ctx.name});
        return 2;
    }
    // A slice of sentinel-terminated slices has the layout of a slice of slices.
    const tokens: []const []const u8 = @ptrCast(args);

    var buf: [1024]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: expr.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const is_null = expr.run(env, tokens, &stdout.interface, .{
        .context = @constCast(&ctx),
        .func = report,
    }) catch |e| switch (e) {
        error.Syntax, error.Fatal => return 2,
        error.WriteFailed => {
            cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
            return 3;
        },
    };
    return if (is_null) 1 else 0;
}

fn report(context: ?*anyopaque, ev: expr.Event) void {
    const ctx: *const cli.Context = @ptrCast(@alignCast(context.?));
    switch (ev) {
        .missing_argument_after => |t| cli.warn(ctx.*, "syntax error: missing argument after {f}", .{cli.quoteArg(ctx.*, t)}),
        .expecting_close_after => |t| cli.warn(ctx.*, "syntax error: expecting {f} after {f}", .{ cli.quoteC(")"), cli.quoteArg(ctx.*, t) }),
        .expecting_close_instead => |t| cli.warn(ctx.*, "syntax error: expecting {f} instead of {f}", .{ cli.quoteC(")"), cli.quoteArg(ctx.*, t) }),
        .unexpected_close => cli.warn(ctx.*, "syntax error: unexpected ')'", .{}),
        .unexpected_argument => |t| cli.warn(ctx.*, "syntax error: unexpected argument {f}", .{cli.quoteArg(ctx.*, t)}),
        .non_integer_argument => cli.warn(ctx.*, "non-integer argument", .{}),
        .division_by_zero => cli.warn(ctx.*, "division by zero", .{}),
        .regex_error => |m| cli.warn(ctx.*, "{s}", .{m}),
        .regex_too_big => cli.warn(ctx.*, "Regular expression too big", .{}),
    }
}

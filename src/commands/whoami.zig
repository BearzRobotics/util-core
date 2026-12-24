// SPDX-License-Identifier: GPL-3.0-or-later
//! whoami: thin wrapper over `util_core.whoami` (decision 0004).

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/whoami.txt");
const lib = @import("../lib/whoami.zig");
const getopt = @import("../getopt.zig");

pub fn main(ctx: cli.Context) u8 {
    var parser = getopt.Parser.init(ctx, "", &.{});
    defer parser.deinit();
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n")) 0 else 1,
            else => return if (cli.printVersion(ctx)) 0 else 1,
        },
    };
    if (parser.operands.items.len > 0) {
        getopt.usageError(ctx, "extra operand {f}", .{cli.quoteArg(ctx, parser.operands.items[0])});
        return 1;
    }
    var buf: [512]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const res = lib.run(env, .{}, &stdout.interface) catch {
        cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
        return 1;
    };
    switch (res) {
        .no_name => |uid| {
            cli.warn(ctx, "cannot find name for user ID {d}", .{uid});
            return 1;
        },
        .printed => {},
    }
    return if (cli.flushWriter(&stdout)) 0 else 1;
}

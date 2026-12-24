// SPDX-License-Identifier: GPL-3.0-or-later
//! dirname: thin wrapper over `util_core.dirname` (decision 0004).

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/dirname.txt");
const lib = @import("../lib/dirname.zig");
const getopt = @import("../getopt.zig");

pub fn main(ctx: cli.Context) u8 {
    var terminator: u8 = '\n';
    var parser = getopt.Parser.init(ctx, "z", &.{.{ .name = "zero", .id = 'z' }});
    defer parser.deinit();
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            'z' => terminator = 0,
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n")) 0 else 1,
            else => return if (cli.printVersion(ctx)) 0 else 1,
        },
    };
    const names = parser.operands.items;
    if (names.len == 0) {
        cli.warn(ctx, "missing operand\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }

    var buf: [8192]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    lib.run(env, .{ .terminator = terminator }, names, &stdout.interface) catch {
        cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
        return 1;
    };
    return if (cli.flushWriter(&stdout)) 0 else 1;
}

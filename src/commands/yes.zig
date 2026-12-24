// SPDX-License-Identifier: GPL-3.0-or-later
//! yes: thin wrapper over `util_core.yes` (decision 0004). Parses arguments
//! the way GNU yes does; the line building and the output loop are in
//! src/lib/yes.zig.

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/yes.txt");
const lib = @import("../lib/yes.zig");
const getopt = @import("../getopt.zig");

pub fn main(ctx: cli.Context) u8 {
    // --help and --version count wherever they stand before "--", and any
    // other option is an error, as with every GNU command.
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

    // Unbuffered: the library hands over large chunks, one write each.
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &.{});
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    lib.run(env, .{ .strings = parser.operands.items }, &stdout.interface) catch |e| switch (e) {
        error.OutOfMemory => return oom(ctx),
        error.WriteFailed => {
            cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
            return 1;
        },
    };
    return 0;
}

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "out of memory", .{});
    return 1;
}

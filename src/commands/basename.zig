// SPDX-License-Identifier: GPL-3.0-or-later
//! basename: thin wrapper over `util_core.basename` (decision 0004). Parses
//! arguments the way GNU basename does; the stripping is in
//! src/lib/basename.zig.

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/basename.txt");
const lib = @import("../lib/basename.zig");
const getopt = @import("../getopt.zig");

pub fn main(ctx: cli.Context) u8 {
    var multiple = false;
    var suffix: ?[]const u8 = null;
    var terminator: u8 = '\n';
    // "+": options end at the first name, as in GNU.
    var parser = getopt.Parser.init(ctx, "+as:z", &.{
        .{ .name = "multiple", .id = 'a' },
        .{ .name = "suffix", .arg = .required, .id = 's' },
        .{ .name = "zero", .id = 'z' },
    });
    defer parser.deinit();
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            'a' => multiple = true,
            's' => {
                suffix = o.arg;
                multiple = true;
            },
            'z' => terminator = 0,
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n")) 0 else 1,
            else => return if (cli.printVersion(ctx)) 0 else 1,
        },
    };

    var names = parser.operands.items;
    if (names.len == 0) {
        cli.warn(ctx, "missing operand\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }
    if (!multiple) {
        if (names.len > 2) {
            getopt.usageError(ctx, "extra operand {f}", .{cli.quoteArg(ctx, names[2])});
            return 1;
        }
        if (names.len == 2) {
            suffix = names[1];
            names = names[0..1];
        }
    }

    var buf: [8192]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    lib.run(env, .{ .suffix = suffix, .terminator = terminator }, names, &stdout.interface) catch {
        cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
        return 1;
    };
    return if (cli.flushWriter(&stdout)) 0 else 1;
}

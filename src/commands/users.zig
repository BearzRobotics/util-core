// SPDX-License-Identifier: GPL-3.0-or-later
//! users: thin wrapper over `util_core.users` (decision 0004).

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/users.txt");
const lib = @import("../lib/users.zig");
const getopt = @import("../getopt.zig");

const json_id = 2000;
const help_extensions = "      --json        print {\"users\":[...],\"count\":N} as JSON (not in GNU)\n";

pub fn main(ctx: cli.Context) u8 {
    var as_json = false;
    var parser = getopt.Parser.init(ctx, "", &.{.{ .name = "json", .id = json_id }});
    defer parser.deinit();
    parser.ext_min = json_id;
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            json_id => as_json = true,
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n" ++ help_extensions)) 0 else 1,
            else => return if (cli.printVersion(ctx)) 0 else 1,
        },
    };
    const operands = parser.operands.items;
    if (operands.len > 1) {
        getopt.usageError(ctx, "extra operand {f}", .{cli.quoteArg(ctx, operands[1])});
        return 1;
    }
    var opts: lib.Options = .{ .json = as_json };
    if (operands.len == 1) opts.path = operands[0];

    var buf: [8192]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    lib.run(env, opts, &stdout.interface) catch |e| switch (e) {
        error.OutOfMemory => return 1,
        error.WriteFailed => {
            cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
            return 1;
        },
    };
    return if (cli.flushWriter(&stdout)) 0 else 1;
}

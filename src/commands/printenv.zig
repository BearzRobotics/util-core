// SPDX-License-Identifier: GPL-3.0-or-later
//! printenv: thin wrapper over `util_core.printenv` (decision 0004).
//! Exit status: 0 all found, 1 some not found, 2 usage or write error (as the
//! GNU manual).

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/printenv.txt");
const lib = @import("../lib/printenv.zig");
const getopt = @import("../getopt.zig");

const json_id = 2000;
const help_extensions = "      --json        print the result as JSON (not in GNU)\n";

pub fn main(ctx: cli.Context) u8 {
    var term: u8 = '\n';
    var as_json = false;
    // "+": options end at the first name, as in GNU.
    var parser = getopt.Parser.init(ctx, "+0", &.{
        .{ .name = "null", .id = '0' },
        .{ .name = "json", .id = json_id },
    });
    defer parser.deinit();
    parser.ext_min = json_id;
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 2,
        .opt => |o| switch (o.id) {
            '0' => term = 0,
            json_id => as_json = true,
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n" ++ help_extensions)) 0 else 2,
            else => return if (cli.printVersion(ctx)) 0 else 2,
        },
    };
    const names = parser.operands.items;
    if (as_json and term == 0) {
        cli.warn(ctx, "--json cannot be combined with -0", .{});
        return 2;
    }

    var buf: [8192]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const res = lib.run(env, .{ .terminator = term, .json = as_json }, names, &stdout.interface) catch {
        cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
        return 2;
    };
    if (!cli.flushWriter(&stdout)) return 2;
    return if (res.missing > 0) 1 else 0;
}

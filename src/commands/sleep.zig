// SPDX-License-Identifier: GPL-3.0-or-later
//! sleep: thin wrapper over `util_core.sleep` (decision 0004). Sums the
//! operands (GNU extension: NUMBER[smhd]) and waits through the library.

const std = @import("std");
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/sleep.txt");
const lib = @import("../lib/sleep.zig");
const getopt = @import("../getopt.zig");

pub const parseInterval = lib.parseInterval;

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
    const operands = parser.operands.items;
    if (operands.len == 0) {
        cli.warn(ctx, "missing operand\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }
    // Every bad operand is named before giving up.
    var total: f64 = 0;
    var bad = false;
    for (operands) |op| {
        if (lib.parseInterval(op)) |seconds| {
            total += seconds;
        } else {
            cli.warn(ctx, "invalid time interval {f}", .{cli.quoteArg(ctx, op)});
            bad = true;
        }
    }
    if (bad) {
        cli.writeStderr(ctx, "Try '{s} --help' for more information.", .{ctx.name});
        return 1;
    }

    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    lib.run(env, .{ .seconds = total }) catch return 1;
    return 0;
}

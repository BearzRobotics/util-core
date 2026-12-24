// SPDX-License-Identifier: GPL-3.0-or-later
//! nproc: thin wrapper over `util_core.nproc` (decision 0004).

const std = @import("std");
const numparse = @import("../numparse.zig");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/nproc.txt");
const lib = @import("../lib/nproc.zig");
const getopt = @import("../getopt.zig");

pub fn main(ctx: cli.Context) u8 {
    var opts: lib.Options = .{};
    var parser = getopt.Parser.init(ctx, "", &.{
        .{ .name = "all", .id = 'a' },
        .{ .name = "ignore", .arg = .required, .id = 'i' },
    });
    defer parser.deinit();
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            'a' => opts.all = true,
            'i' => opts.ignore = parseIgnore(o.arg.?) orelse {
                cli.warn(ctx, "invalid number: {f}", .{cli.quoteArg(ctx, o.arg.?)});
                return 1;
            },
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n")) 0 else 1,
            else => return if (cli.printVersion(ctx)) 0 else 1,
        },
    };
    if (parser.operands.items.len > 0) {
        getopt.usageError(ctx, "extra operand {f}", .{cli.quoteArg(ctx, parser.operands.items[0])});
        return 1;
    }
    var buf: [64]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    lib.run(env, opts, &stdout.interface) catch {
        cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
        return 1;
    };
    return if (cli.flushWriter(&stdout)) 0 else 1;
}

/// The count of --ignore as strtoul reads it: white space and "+" may come
/// first, "-" may not, and a number too large is the largest there is.
fn parseIgnore(text: []const u8) ?usize {
    var digits = std.mem.trimStart(u8, text, &std.ascii.whitespace);
    if (digits.len > 0 and digits[0] == '+') digits = digits[1..];
    if (digits.len == 0 or !std.ascii.isDigit(digits[0])) return null;
    return numparse.parseInt(usize, digits, 10) catch |e| switch (e) {
        error.Overflow => std.math.maxInt(usize),
        error.InvalidCharacter => null,
    };
}

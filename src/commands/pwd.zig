// SPDX-License-Identifier: GPL-3.0-or-later
//! pwd: thin wrapper over `util_core.pwd` (decision 0004).
//! References: GNU coreutils manual "pwd invocation" (9.7); POSIX.1-2024 pwd.
//!
//! Options -L / -P (last wins). POSIX defaults to -L; GNU's standalone pwd
//! defaults to -P unless POSIXLY_CORRECT is set. We follow GNU.

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const help_text = @embedFile("../help/pwd.txt");
const lib = @import("../lib/pwd.zig");
const getopt = @import("../getopt.zig");

pub fn main(ctx: cli.Context) u8 {
    var logical = cli.getenv(ctx, "POSIXLY_CORRECT") != null;
    var parser = getopt.Parser.init(ctx, "LP", &.{
        .{ .name = "logical", .id = 'L' },
        .{ .name = "physical", .id = 'P' },
    });
    defer parser.deinit();
    while (true) switch (parser.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| switch (o.id) {
            'L' => logical = true,
            'P' => logical = false,
            getopt.help_id => return if (cli.writeStdout(ctx.io, help_text ++ "\n")) 0 else 1,
            else => return if (cli.printVersion(ctx)) 0 else 1,
        },
    };
    if (parser.operands.items.len > 0) cli.warn(ctx, "ignoring non-option arguments", .{});

    var buf: [8192]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(ctx.io, &buf);
    const env: lib.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    lib.run(env, .{ .logical = logical }, &stdout.interface) catch |e| switch (e) {
        error.WriteFailed => {
            cli.noteStdoutFailure(cli.errText(stdout.err orelse error.WriteFailed));
            return 1;
        },
        // GNU's words, from the search it makes when the system has no path.
        error.CurrentDirUnlinked => {
            cli.warn(ctx, "couldn't find directory entry in '..' with matching i-node", .{});
            return 1;
        },
        else => {
            cli.warn(ctx, "cannot get current directory: {s}", .{cli.errText(e)});
            return 1;
        },
    };
    return if (cli.flushWriter(&stdout)) 0 else 1;
}

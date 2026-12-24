// SPDX-License-Identifier: GPL-3.0-or-later
//! Multicall entry point. Dispatch order (SPEC.md §7):
//!   1. basename of argv[0] names an enabled command  -> run it;
//!   2. otherwise argv[0] is the multicall binary itself and argv[1] is the
//!      command name: `util-core <command> [args...]`.
//! Unknown commands exit 127 (matching shell "command not found"); a bare
//! invocation or `--help` lists the enabled commands.

const std = @import("std");
const builtin = @import("builtin");
const options = @import("build_options");
const cli = @import("cli.zig");
const sys = @import("sys.zig");
const commands = @import("commands.zig");
const winglob = @import("winglob.zig");
const winpath = @import("winpath.zig");
const startup = @import("startup.zig");

const enabled = options.commands;

// Release builds drop the stack-trace machinery (about 6 KB per binary) and
// keep the panic message; Debug builds keep the full std behaviour.
pub const std_options: std.Options = .{
    .enable_segfault_handler = builtin.mode == .debug and std.debug.have_segfault_handling_support,
    .signal_stack_size = if (builtin.mode == .debug) 1 << 18 else null,
    .allow_stack_tracing = builtin.mode == .debug,
};
pub const panic = if (builtin.mode == .debug) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.simple_panic;

pub fn main(minimal: std.process.Init.Minimal) !u8 {
    return startup.run(minimal, start);
}

fn start(init: startup.Init) !u8 {
    sys.inheritSigpipe(@ptrCast(@alignCast(init.io.userdata.?)));
    // Every path the command uses is checked first (Windows).
    const io = winpath.guard(init.io);
    const given = try init.minimal.args.toSlice(init.arena.allocator());
    const args = winglob.argv(io, init.arena.allocator(), if (builtin.os.tag == .windows) init.minimal.args.vector, given);
    var ctx: cli.Context = .{
        .name = "",
        .args = args[1..],
        .io = io,
        .gpa = init.gpa,
        .environ = init.environ_map,
    };

    const invoked = baseName(args[0]);
    winpath.program = invoked;
    if (commands.find(enabled, invoked)) |run| {
        ctx.name = invoked;
        return cli.finish(ctx, run(ctx));
    }

    // Subcommand mode.
    if (args.len < 2 or std.mem.eql(u8, args[1], "--help")) return usage(ctx, args.len >= 2);
    if (std.mem.eql(u8, args[1], "--list")) return list(ctx);
    if (std.mem.eql(u8, args[1], "--version")) {
        ctx.name = invoked;
        return cli.finish(ctx, if (cli.printVersion(ctx)) 0 else 1);
    }
    ctx.name = args[1];
    winpath.program = args[1];
    ctx.args = args[2..];
    if (commands.find(enabled, args[1])) |run| return cli.finish(ctx, run(ctx));

    cli.warn(.{ .name = invoked, .args = &.{}, .io = io, .gpa = init.gpa }, "unknown command '{s}'", .{args[1]});
    return 127;
}

fn baseName(path: []const u8) []const u8 {
    var name = path;
    if (std.mem.lastIndexOfAny(u8, name, "/\\")) |i| name = name[i + 1 ..];
    // Windows executables carry an extension.
    if (std.ascii.endsWithIgnoreCase(name, ".exe")) name = name[0 .. name.len - 4];
    return name;
}

fn list(ctx: cli.Context) u8 {
    inline for (enabled) |e| {
        if (!cli.writeStdout(ctx.io, e ++ "\n")) return 1;
    }
    return 0;
}

fn usage(ctx: cli.Context, explicit: bool) u8 {
    const text = "Usage: util-core <command> [arguments...]\n" ++
        "   or: <command> [arguments...]  (when invoked through a link named after a command)\n\n" ++
        "Use 'util-core --list' to list the available commands.\n";
    if (explicit) return if (cli.writeStdout(ctx.io, text)) 0 else 1;
    std.Io.File.stderr().writeStreamingAll(ctx.io, text) catch {};
    return 2;
}

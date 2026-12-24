// SPDX-License-Identifier: GPL-3.0-or-later
//! Individual-executable entry point: one binary per command. The command is
//! fixed at build time through the `build_options.command` option.

const std = @import("std");
const builtin = @import("builtin");
const options = @import("build_options");
const cli = @import("cli.zig");
const sys = @import("sys.zig");
const commands = @import("commands.zig");
const winglob = @import("winglob.zig");
const winpath = @import("winpath.zig");
const startup = @import("startup.zig");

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
    winpath.program = options.command;
    const io = winpath.guard(init.io);
    const given = try init.minimal.args.toSlice(init.arena.allocator());
    const args = winglob.argv(io, init.arena.allocator(), if (builtin.os.tag == .windows) init.minimal.args.vector, given);
    const ctx: cli.Context = .{
        .name = options.command,
        .args = args[1..],
        .io = io,
        .gpa = init.gpa,
        .environ = init.environ_map,
    };
    return cli.finish(ctx, commands.get(options.command)(ctx));
}

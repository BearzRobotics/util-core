// SPDX-License-Identifier: GPL-3.0-or-later
//! What std's start-up does for a `main(std.process.Init)`, except that the
//! environment map is built by src/environ.zig: std's own stops the program
//! when the environment holds an entry with an empty name, which GNU tools
//! accept.

const std = @import("std");
const builtin = @import("builtin");
const environ = @import("environ.zig");

pub const Init = struct {
    minimal: std.process.Init.Minimal,
    arena: *std.heap.ArenaAllocator,
    gpa: std.mem.Allocator,
    io: std.Io,
    environ_map: *environ.Map,
};

var safe_allocator: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{});

/// Build what `body` needs and run it. The allocator is the one std would
/// have chosen for this build mode.
pub fn run(minimal: std.process.Init.Minimal, comptime body: fn (Init) anyerror!u8) !u8 {
    const checked = builtin.mode == .debug or builtin.mode == .safe or
        (!builtin.link_libc and builtin.single_threaded);
    const gpa = if (checked)
        safe_allocator.allocator()
    else if (builtin.link_libc)
        std.heap.c_allocator
    else
        std.heap.smp_allocator;
    defer if (checked) {
        _ = safe_allocator.deinit(); // Leaks do not affect the exit status.
    };

    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    var threaded: std.Io.Threaded = .init(gpa, .{
        .argv0 = .init(minimal.args),
        .environ = minimal.environ,
    });
    defer threaded.deinit();
    var map = environ.create(minimal.environ, gpa) catch |e|
        std.process.fatal("failed to parse environment variables: {t}", .{e});
    defer map.deinit();

    return body(.{ .minimal = minimal, .arena = &arena, .gpa = gpa, .io = threaded.io(), .environ_map = &map });
}

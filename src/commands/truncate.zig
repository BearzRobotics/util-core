// SPDX-License-Identifier: GPL-3.0-or-later
//! truncate: thin wrapper over `util_core.truncate` (decision 0004). Parses
//! the arguments and the SIZE operand and words the diagnostics.

const std = @import("std");
const cli = @import("../cli.zig");
const count_arg = @import("../count_arg.zig");
const sys = @import("../sys.zig");
const Io = std.Io;

const long_names = [_][]const u8{ "no-create", "io-blocks", "reference", "size", "help", "version" };

const truncate = @import("../lib/truncate.zig");
const Rel = truncate.Rel;

pub fn main(ctx: cli.Context) u8 {
    var no_create = false;
    var io_blocks = false;
    var reference: ?[]const u8 = null;
    var have_size = false;
    var rel: Rel = .none;
    var amount: u64 = 0;
    var files: std.ArrayList([]const u8) = .empty;
    defer files.deinit(ctx.gpa);
    var i: usize = 0;
    var only_operands = false;
    while (i < ctx.args.len) : (i += 1) {
        const a: []const u8 = ctx.args[i];
        if (only_operands or a.len < 2 or a[0] != '-') {
            files.append(ctx.gpa, a) catch return 1;
            continue;
        }
        if (std.mem.eql(u8, a, "--")) {
            only_operands = true;
            continue;
        }
        if (a[1] == '-') {
            const eq = std.mem.indexOfScalar(u8, a, '=');
            const m = cli.matchLong(a[2 .. eq orelse a.len], &long_names);
            const k = switch (m) {
                .found => |k| k,
                else => {
                    cli.badLong(ctx, a, m);
                    return 1;
                },
            };
            var value: ?[]const u8 = if (eq) |e| a[e + 1 ..] else null;
            const takes = k == 2 or k == 3;
            if (takes and value == null) {
                i += 1;
                if (i >= ctx.args.len) {
                    cli.warn(ctx, "option '--{s}' requires an argument\nTry '{s} --help' for more information.", .{ long_names[k], ctx.name });
                    return 1;
                }
                value = ctx.args[i];
            } else if (!takes and value != null) {
                cli.warn(ctx, "option '--{s}' doesn't allow an argument\nTry '{s} --help' for more information.", .{ long_names[k], ctx.name });
                return 1;
            }
            switch (k) {
                0 => no_create = true,
                1 => io_blocks = true,
                2 => reference = value,
                3 => {
                    if (!parseSize(ctx, value.?, &rel, &amount)) return 1;
                    have_size = true;
                },
                4 => return help(ctx),
                else => return if (cli.printVersion(ctx)) 0 else 1,
            }
            continue;
        }
        var j: usize = 1;
        while (j < a.len) : (j += 1) switch (a[j]) {
            'c' => no_create = true,
            'o' => io_blocks = true,
            'r', 's' => {
                var value: []const u8 = a[j + 1 ..];
                if (value.len == 0) {
                    i += 1;
                    if (i >= ctx.args.len) {
                        cli.warn(ctx, "option requires an argument -- '{c}'\nTry '{s} --help' for more information.", .{ a[j], ctx.name });
                        return 1;
                    }
                    value = ctx.args[i];
                }
                if (a[j] == 'r') reference = value else {
                    if (!parseSize(ctx, value, &rel, &amount)) return 1;
                    have_size = true;
                }
                break;
            },
            else => {
                cli.invalidShort(ctx, a[j]);
                return 1;
            },
        };
    }
    if (reference == null and !have_size) {
        cli.warn(ctx, "you must specify either '--size' or '--reference'\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }
    if (reference != null and have_size and rel == .none) {
        cli.warn(ctx, "you must specify a relative '--size' with '--reference'\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }
    if (io_blocks and !have_size) {
        cli.warn(ctx, "'--io-blocks' was specified but '--size' was not\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }
    if (files.items.len == 0) {
        cli.warn(ctx, "missing file operand\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }

    const cwd = Io.Dir.cwd();
    var ref_size: ?u64 = null;
    if (reference) |r| {
        const st = cwd.statFile(ctx.io, r, .{}) catch |e| {
            cli.warn(ctx, "cannot stat {f}: {s}", .{ cli.quoteNameA(ctx, r), cli.errText(e) });
            return 1;
        };
        // Only a regular file's size is its length; for anything else it is
        // where seeking to the end gets to, if anywhere.
        ref_size = if (st.kind == .file) st.size else endOffset(ctx, r) orelse return 1;
        if (!have_size) {
            amount = ref_size.?;
        }
    }

    const env: truncate.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const ok = truncate.run(env, .{
        .no_create = no_create,
        .io_blocks = io_blocks,
        .rel = rel,
        .amount = amount,
        .ref_size = ref_size,
        .have_size = have_size,
    }, files.items, .{ .context = @constCast(&ctx), .func = report });
    return if (ok) 0 else 1;
}

/// Read one SIZE operand: an optional relation character, then a count. As
/// with GNU, blanks may come before both and the relation of an earlier -s
/// stays in force.
fn parseSize(ctx: cli.Context, text: []const u8, rel: *Rel, amount: *u64) bool {
    var s = std.mem.trimStart(u8, text, &std.ascii.whitespace);
    if (s.len > 0) {
        const r: Rel = switch (s[0]) {
            '<' => .at_most,
            '>' => .at_least,
            '/' => .round_down,
            '%' => .round_up,
            else => .none,
        };
        if (r != .none) {
            rel.* = r;
            s = std.mem.trimStart(u8, s[1..], &std.ascii.whitespace);
        }
    }
    const shown = s; // GNU shows the sign but not the other modifiers
    const signed = s.len > 0 and (s[0] == '+' or s[0] == '-');
    if (signed) {
        if (rel.* != .none) {
            cli.warn(ctx, "multiple relative modifiers specified\nTry '{s} --help' for more information.", .{ctx.name});
            return false;
        }
        rel.* = if (s[0] == '+') .extend else .reduce;
        s = s[1..];
    }
    // truncate's suffixes are K, M, G... (g and t too) and KB, KiB...; "b"
    // is not one of them. A suffix alone means one of it, but not after a sign.
    var buf: [64]u8 = undefined;
    var digits: usize = 0;
    while (digits < s.len and std.ascii.isDigit(s[digits])) digits += 1;
    var c: ?count_arg.Count = null;
    const suffix = s[digits..];
    if (s.len > 0 and (digits > 0 or !signed) and suffix.len < 8 and (suffix.len == 0 or std.mem.indexOfScalar(u8, "EgGkKmMPQRtTYZ", suffix[0]) != null)) {
        const tail = std.fmt.bufPrint(&buf, "{s}", .{suffix}) catch unreachable;
        if (tail.len > 0) tail[0] = switch (tail[0]) {
            'g' => 'G',
            't' => 'T',
            else => tail[0],
        };
        // Leading zeros do not change the value, which keeps the buffer small.
        var first: usize = 0;
        while (first + 1 < digits and s[first] == '0') first += 1;
        var full: [96]u8 = undefined;
        // More digits than any size has: clamped like any other overflow.
        const number: []const u8 = if (digits - first > 40) "99999999999999999999999999999999" else s[first..digits];
        const joined = std.fmt.bufPrint(&full, "{s}{s}", .{ number, tail }) catch unreachable;
        c = count_arg.parse(joined);
    }
    if (c == null) {
        cli.warn(ctx, "Invalid number: {f}", .{cli.quoteArg(ctx, shown)});
        return false;
    }
    amount.* = c.?.value;
    // count_arg saturates (head and tail treat that as "everything"); any
    // value that was clamped is beyond this limit too.
    if (amount.* > truncate.maxAmount(rel.*)) {
        cli.warn(ctx, "Invalid number: {f}: Value too large for defined data type", .{cli.quoteArg(ctx, shown)});
        return false;
    }
    if ((rel.* == .round_down or rel.* == .round_up) and amount.* == 0) {
        cli.warn(ctx, "division by zero", .{});
        return false;
    }
    return true;
}

/// The offset of the end of `path`, or null with the diagnostic printed.
fn endOffset(ctx: cli.Context, path: []const u8) ?u64 {
    var err: sys.E = .SUCCESS;
    const fd = sys.openFd(path, sys.O.RDONLY | sys.O.NONBLOCK | sys.O.NOCTTY, 0, &err) orelse {
        cli.warn(ctx, "cannot get the size of {f}: {s}", .{ cli.quoteNameA(ctx, path), sys.errnoText(err) });
        return null;
    };
    defer _ = sys.closeFd(fd);
    const end = sys.seekFd(fd, 0, 2, &err) orelse {
        cli.warn(ctx, "cannot get the size of {f}: {s}", .{ cli.quoteNameA(ctx, path), sys.errnoText(err) });
        return null;
    };
    return @intCast(end);
}

fn report(context: ?*anyopaque, ev: truncate.Event) void {
    const ctx: *const cli.Context = @ptrCast(@alignCast(context.?));
    switch (ev) {
        .open_failed => |f| cli.warn(ctx.*, "cannot open {f} for writing: {s}", .{ cli.quoteNameA(ctx.*, f.path), sys.errnoText(f.errno) }),
        .size_failed => |f| if (f.err) |e|
            cli.warn(ctx.*, "cannot get the size of {f}: {s}", .{ cli.quoteNameA(ctx.*, f.path), cli.errText(e) })
        else
            cli.warn(ctx.*, "cannot get the size of {f}", .{cli.quoteNameA(ctx.*, f.path)}),
        .block_overflow => |f| cli.warn(ctx.*, "overflow in {s}{d} * {d} byte blocks for file {f}", .{ if (f.negative and f.blocks != 0) "-" else "", f.blocks, f.block_size, cli.quoteNameA(ctx.*, f.path) }),
        .extend_overflow => |f| cli.warn(ctx.*, "overflow extending size of file {f}", .{cli.quoteNameA(ctx.*, f.path)}),
        .truncate_failed => |f| cli.warn(ctx.*, "failed to truncate {f} at {d} bytes: {s}", .{ cli.quoteNameA(ctx.*, f.path), f.size, cli.errText(f.err) }),
    }
}

fn help(ctx: cli.Context) u8 {
    return if (cli.writeStdout(ctx.io, "Usage: truncate OPTION... FILE...\nShrink or extend the size of each FILE to the specified size\n\nA FILE argument that does not exist is created.\n\nIf a FILE is larger than the specified size, the extra data is lost.\nIf a FILE is shorter, it is extended and the sparse extended part (hole)\nreads as zero bytes.\n\n  -c, --no-create        do not create any files\n  -o, --io-blocks        treat SIZE as number of IO blocks instead of bytes\n  -r, --reference=RFILE  base size on RFILE\n  -s, --size=SIZE        set or adjust the file size by SIZE bytes\n      --help        display this help and exit\n      --version     output version information and exit\n\nSIZE is a whole number, with an optional unit: K, M, G, T, P, E, Z, Y, R or Q\nfor powers of 1024 (KiB, MiB, ... mean the same), KB, MB, ... for powers of\n1000. So 10K is 10240 bytes.\n\nOne character before SIZE makes it relative to the present size:\n  + longer by        - shorter by\n  < no longer than   > no shorter than\n  / round down to a multiple of SIZE\n  % round up to a multiple of SIZE\n")) 0 else 1;
}

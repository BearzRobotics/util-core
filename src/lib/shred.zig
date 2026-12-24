// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! shred: overwrite files in place, and optionally remove them.
//!
//! Written from the GNU coreutils manual ("shred invocation", "Random
//! sources"), the shred man page, Linux man pages, and black-box observation
//! of the previous build: pass names for every pass count, the system calls it
//! makes (also with injected failures), and which bytes of a --random-source
//! choose the order of the passes. The author of this file also knew the
//! general design of GNU shred's pass table and ordering.

const std = @import("std");
const winpath = @import("../winpath.zig");
const builtin = @import("builtin");
const common = @import("common.zig");
const quote = @import("../quote.zig");
const sys = @import("../sys.zig");
const human = @import("../human.zig");
const Io = std.Io;

pub const Env = common.Env;

pub const Remove = enum {
    none,

    unlink,

    wipe,

    wipesync,
};

pub const Options = struct {
    /// File names in messages are shown for a UTF-8 locale.
    utf8: bool = false,
    force: bool = false,

    n_iterations: u64 = 3,

    /// Bytes to shred; -1 means the file size.
    size: i64 = -1,

    remove: Remove = .none,

    verbose: bool = false,

    exact: bool = false,

    zero_fill: bool = false,

    /// Random bytes come from this file (not closed here); null: a secure
    /// generator seeded by the operating system.
    random_source: ?Io.File = null,
};

pub const Event = union(enum) {
    /// A diagnostic or progress line for standard error.
    diag: []const u8,
};

pub const Observer = common.Observer(Event);

pub const Error = error{
    OutOfMemory,
    /// The --random-source file ran out of bytes; GNU exits at once.
    RandomSourceExhausted,
};

const Rng = struct {
    io: Io,
    /// Unused when there is a `source`.
    csprng: std.Random.ChaCha,
    source: ?Io.File = null,

    fn init(io: Io, source: ?Io.File) Rng {
        var seed: [std.Random.ChaCha.secret_seed_length]u8 = @splat(0);
        if (source == null) io.randomSecure(&seed) catch io.random(&seed);
        return .{ .io = io, .csprng = .init(seed), .source = source };
    }

    /// Fill `buf`; a source is asked for no more than that.
    fn bytes(r: *Rng, buf: []u8) error{RandomSourceExhausted}!void {
        const file = r.source orelse return r.csprng.fill(buf);
        var got: usize = 0;
        while (got < buf.len) {
            const n = common.readChunk(r.io, file, buf[got..]) catch 0;
            if (n == 0) return error.RandomSourceExhausted;
            got += n;
        }
    }

    /// A number below `limit`, each equally likely. Nothing is drawn when
    /// there is only one.
    fn below(r: *Rng, limit: u64) error{RandomSourceExhausted}!u64 {
        if (limit <= 1) return 0;
        const max = std.math.maxInt(u64);
        const usable = max - max % limit;
        while (true) {
            var word: [8]u8 = undefined;
            try r.bytes(&word);
            const x = std.mem.readInt(u64, &word, .little);
            if (x < usable) return x % limit;
        }
    }
};

/// What one pass writes: random data, or 12 bits repeated, with `flip` set to
/// invert the top bit of the first byte of every 512.
const Pass = u32;
const random_pass: Pass = std.math.maxInt(u32);
const flip: Pass = 0x1000;

const Group = union(enum) {
    random: u64,
    fixed: []const Pass,
};

/// Taken in this order, from the start again when used up, until there are as
/// many passes as asked for.
const groups = [_]Group{
    .{ .random = 2 },
    .{ .fixed = &.{ 0x000, 0xfff } },
    .{ .fixed = &.{ 0x555, 0xaaa } },
    .{ .random = 1 },
    .{ .fixed = &.{ 0x249, 0x492, 0x6db, 0x924, 0xb6d, 0xdb6 } },
    .{ .fixed = &.{ 0x111, 0x222, 0x333, 0x444, 0x666, 0x777, 0x888, 0x999, 0xbbb, 0xccc, 0xddd, 0xeee } },
    .{ .random = 1 },
    .{ .fixed = &.{ 0x1000, 0x1249, 0x1492, 0x16db, 0x1924, 0x1b6d, 0x1db6, 0x1fff } },
    .{ .fixed = &.{ 0x1111, 0x1222, 0x1333, 0x1444, 0x1555, 0x1666, 0x1777, 0x1888, 0x1999, 0x1aaa, 0x1bbb, 0x1ccc, 0x1ddd, 0x1eee } },
    .{ .random = 1 },
};

/// Choose and order `list.len` passes. The first and last are random, further
/// random passes are spread evenly, and the fixed ones are shuffled.
fn arrange(list: []Pass, rng: *Rng) error{RandomSourceExhausted}!void {
    var fixed: usize = 0;
    var randoms: u64 = 0;
    var left: u64 = list.len;
    var g: usize = 0;
    while (left > 0) : (g = (g + 1) % groups.len) {
        switch (groups[g]) {
            .random => |n| {
                const take = @min(n, left);
                randoms += take;
                left -= take;
            },
            .fixed => |patterns| if (patterns.len <= left) {
                @memcpy(list[fixed..][0..patterns.len], patterns);
                fixed += patterns.len;
                left -= patterns.len;
            } else if (left < 2 or 3 * left < patterns.len) {
                // Too few places left to be worth a part of this group.
                randoms += left;
                left = 0;
            } else {
                // A random selection of the group, kept in its order.
                for (patterns, 0..) |p, i| {
                    const rest = patterns.len - i;
                    if (left == 0) break;
                    if (left == rest or try rng.below(rest) < left) {
                        list[fixed] = p;
                        fixed += 1;
                        left -= 1;
                    }
                }
            },
        }
    }

    // The fixed passes are at the front. Walk the list: a random pass pushes
    // what is in its place to the end; any other place gets one of those not
    // yet placed.
    var len = fixed;
    var placed: u64 = 0;
    for (0..list.len) |slot| {
        const due = placed < randoms and (placed == 0 or
            slot == std.math.divCeil(u128, @as(u128, placed) * (list.len - 1), randoms - 1) catch unreachable);
        if (due) {
            if (slot < len) list[len] = list[slot];
            list[slot] = random_pass;
            len += 1;
            placed += 1;
        } else {
            const j = slot + @as(usize, @intCast(try rng.below(len - slot)));
            std.mem.swap(Pass, &list[slot], &list[j]);
        }
    }
}

const chunk_size = 64 * 1024;
/// For patterns of three bytes: a multiple of 3 and of 4096, so that every
/// write starts at the same place in the pattern.
const triple_chunk_size = 5 * 3 * 4096;

fn patternBytes(pass: Pass) [3]u8 {
    const v: u24 = @intCast(pass & 0xfff);
    const twice = v << 12 | v;
    return .{ @truncate(twice >> 16), @truncate(twice >> 8), @truncate(twice) };
}

/// Fill the buffer for a fixed pass and return how much of it to write at once.
fn fillPattern(buf: *[chunk_size]u8, pass: Pass) usize {
    const p = patternBytes(pass);
    const uniform = p[0] == p[1] and p[1] == p[2];
    const len: usize = if (uniform) chunk_size else triple_chunk_size;
    if (uniform) {
        @memset(buf, p[0]);
    } else {
        var i: usize = 0;
        while (i < len) : (i += 3) buf[i..][0..3].* = p;
    }
    if (pass & flip != 0) {
        var i: usize = 0;
        while (i < len) : (i += 512) buf[i] ^= 0x80;
    }
    return len;
}

const progress_interval_ns = 5 * std.time.ns_per_s;

const Shredder = struct {
    env: Env,
    options: Options,
    observer: Observer,
    rng: Rng,
    buf: *[chunk_size]u8,
    /// The current name as messages write it.
    shown: []const u8 = "",

    fn say(s: *Shredder, comptime fmt: []const u8, args: anytype) void {
        const text = std.fmt.allocPrint(s.env.gpa, fmt, args) catch {
            s.observer.emit(.{ .diag = "memory exhausted" });
            return;
        };
        defer s.env.gpa.free(text);
        s.observer.emit(.{ .diag = text });
    }

    /// "NAME: what: why"; always false, the file's result.
    fn failed(s: *Shredder, what: []const u8, e: sys.E) bool {
        s.say("{s}: {s}: {s}", .{ s.shown, what, sys.errnoText(e) });
        return false;
    }

    /// Make what was written reach the device, by the narrowest call the
    /// descriptor accepts. `name` is for messages.
    fn flushToDisk(s: *Shredder, fd: sys.Handle, name: []const u8) bool {
        for ([_]struct { kind: sys.SyncKind, call: []const u8 }{
            .{ .kind = .data, .call = "fdatasync" },
            .{ .kind = .file, .call = "fsync" },
        }) |step| {
            const e = sys.syncFile(fd, step.kind) orelse return true;
            switch (e) {
                .INVAL, .BADF, .ISDIR => {},
                else => {
                    s.say("{s}: {s} failed: {s}", .{ name, step.call, sys.errnoText(e) });
                    return false;
                },
            }
        }
        _ = sys.syncFile(fd, .all);
        return true;
    }

    fn progress(s: *Shredder, label: []const u8, done: u64, size: ?u64, last: *[human.longest]u8, last_len: *usize) void {
        const unit = human.autoscale | human.base_1024 | human.si | human.b_suffix;
        var done_buf: [human.longest]u8 = undefined;
        var size_buf: [human.longest]u8 = undefined;
        const complete = if (size) |total| done == total else false;
        const done_text = human.readable(done, &done_buf, unit | (if (complete) human.ceiling else human.floor), 1, 1);
        if (!complete and std.mem.eql(u8, done_text, last[0..last_len.*])) return;
        @memcpy(last[0..done_text.len], done_text);
        last_len.* = done_text.len;
        if (size) |total| {
            const total_text = human.readable(total, &size_buf, unit | human.ceiling, 1, 1);
            const percent: u64 = if (total == 0) 100 else @intCast(@as(u128, done) * 100 / total);
            s.say("{s}: {s}...{s}/{s} {d}%", .{ s.shown, label, done_text, total_text, percent });
        } else {
            s.say("{s}: {s}...{s}", .{ s.shown, label, done_text });
        }
    }

    /// One pass over `size` bytes from the start. An unknown size (null) is
    /// found by writing until no more is taken, and stored.
    fn writePass(s: *Shredder, fd: sys.Handle, pass: Pass, size: *?u64, number: u64, count: u64, report: bool) Error!bool {
        var err: sys.E = .SUCCESS;
        if (sys.seekFd(fd, 0, 0, &err) == null) return s.failed("cannot rewind", err);

        const chunk = if (pass == random_pass) chunk_size else fillPattern(s.buf, pass);
        var label_buf: [80]u8 = undefined;
        var label: []const u8 = "";
        if (report) {
            const p = patternBytes(pass);
            const kind = if (pass == random_pass) "random" else std.fmt.bufPrint(label_buf[64..], "{x:0>2}{x:0>2}{x:0>2}", .{
                p[0] ^ @as(u8, if (pass & flip != 0) 0x80 else 0), p[1], p[2],
            }) catch unreachable;
            label = std.fmt.bufPrint(label_buf[0..64], "pass {d}/{d} ({s})", .{ number, count, kind }) catch unreachable;
            s.say("{s}: {s}...", .{ s.shown, label });
        }

        var since: i128 = if (report) sys.monotonicNs() else 0;
        var reported = false;
        var last: [human.longest]u8 = undefined;
        var last_len: usize = 0;
        var done: u64 = 0;
        while (size.* == null or done < size.*.?) {
            const want: usize = if (size.*) |total| @intCast(@min(chunk, total - done)) else chunk;
            if (pass == random_pass) try s.rng.bytes(s.buf[0..want]);
            var sent: usize = 0;
            err = .SUCCESS;
            while (sent < want) {
                const n = sys.writeFd(fd, s.buf[sent..want], &err) orelse 0;
                if (n == 0) break;
                sent += n;
            }
            done += sent;
            if (sent < want) {
                // Without a size the end of the device is where writing stops
                // for lack of room (or with nothing written); another failure
                // is a failure, not the end.
                if (size.* == null and (err == .SUCCESS or err == .NOSPC or err == .FBIG)) {
                    size.* = done;
                    break;
                }
                if (size.* == null) {
                    s.say("{s}: error writing at offset {d}: {s}", .{ s.shown, done, sys.errnoText(err) });
                    return false;
                }
                // Whatever the cause, it is reported as lack of room.
                s.say("{s}: error writing at offset {d}: {s}", .{ s.shown, done, sys.errnoText(.NOSPC) });
                return false;
            }
            if (report and (size.* == null or done < size.*.?)) {
                const now = sys.monotonicNs();
                if (now - since >= progress_interval_ns) {
                    s.progress(label, done, size.*, &last, &last_len);
                    since = now;
                    reported = true;
                }
            }
        }
        // A pass that was slow enough to report ends with the full figure.
        if (report and (reported or sys.monotonicNs() - since >= progress_interval_ns))
            s.progress(label, done, size.*, &last, &last_len);

        return s.flushToDisk(fd, s.shown);
    }

    /// All the passes over the first `size` bytes (null: all there is).
    fn writePasses(s: *Shredder, fd: sys.Handle, list: []const Pass, size: ?u64, report: bool) Error!bool {
        if (size == @as(?u64, 0)) return true;
        var total = size;
        const count: u64 = list.len + @intFromBool(s.options.zero_fill);
        var i: u64 = 0;
        while (i < count) : (i += 1) {
            const pass: Pass = if (i < list.len) list[@intCast(i)] else 0;
            if (!try s.writePass(fd, pass, &total, i + 1, count, report)) return false;
        }
        return true;
    }

    /// Overwrite the file open on `fd`.
    fn overwrite(s: *Shredder, fd: sys.Handle, is_stdout: bool) Error!bool {
        var err: sys.E = .SUCCESS;
        const st = sys.fstatFd(fd, &err) orelse return s.failed("fstat failed", err);
        const kind = st.mode & 0o170000;
        const tty = kind == 0o020000 and is_stdout and (Io.File.stdout().isTty(s.env.io) catch false);
        if (kind == 0o010000 or kind == 0o140000 or tty) {
            s.say("{s}: invalid file type", .{s.shown});
            return false;
        }

        const block: u64 = if (st.blksize > 0) st.blksize else 512;
        var size: ?u64 = null;
        if (s.options.size >= 0) {
            size = @intCast(s.options.size);
        } else if (st.isReg()) {
            // The slack of the last block may hold old data too.
            size = if (s.options.exact or st.size % block == 0) st.size else st.size +| (block - st.size % block);
        } else if (sys.seekFd(fd, 0, 2, &err)) |end| {
            if (end > 0) size = @intCast(end);
        }

        const n = std.math.cast(usize, s.options.n_iterations) orelse return s.outOfMemory();
        const list = s.env.gpa.alloc(Pass, n) catch return s.outOfMemory();
        defer s.env.gpa.free(list);
        try arrange(list, &s.rng);

        // A short file may be stored with its metadata, which writing past the
        // end would move to a new block: overwrite it at its own length first.
        if (st.isReg() and st.size > 0 and st.size < block and size.? > st.size) {
            if (!try s.writePasses(fd, list, st.size, false)) return false;
        }
        if (!try s.writePasses(fd, list, size, s.options.verbose)) return false;

        if (s.options.remove != .none) {
            if (sys.ftruncateFd(fd, 0)) |e| {
                if (st.isReg()) return s.failed("error truncating", e);
            }
        }
        return true;
    }

    fn outOfMemory(s: *Shredder) bool {
        s.say("{s}: memory exhausted", .{s.shown});
        return false;
    }

    fn standardOutput(s: *Shredder) Error!bool {
        const fd = Io.File.stdout().handle;
        var err: sys.E = .SUCCESS;
        const flags = sys.getStatusFlags(fd, &err) orelse return s.failed("fcntl failed", err);
        if (flags & sys.O.APPEND != 0) {
            s.say("{s}: cannot shred append-only file descriptor", .{s.shown});
            return false;
        }
        return s.overwrite(fd, true);
    }

    fn namedFile(s: *Shredder, name: []const u8) Error!bool {
        const flags = sys.O.WRONLY | sys.O.NOCTTY;
        var err: sys.E = .SUCCESS;
        var opened = sys.openFd(name, flags, 0, &err);
        if (opened == null and err == .ACCES and s.options.force) {
            if (sys.chmodPath(name, 0o200, false) == null) opened = sys.openFd(name, flags, 0, &err);
        }
        const fd = opened orelse return s.failed("failed to open for writing", err);

        var ok = s.overwrite(fd, false) catch |e| {
            _ = sys.closeFd(fd);
            return e;
        };
        if (sys.closeFd(fd)) |e| ok = s.failed("failed to close", e);
        if (ok and s.options.remove != .none) ok = try s.removeName(name);
        return ok;
    }

    /// Unlink `name`, first renaming it to shorter and shorter names so that
    /// the directory keeps no trace of the old one.
    fn removeName(s: *Shredder, name: []const u8) Error!bool {
        const gpa = s.env.gpa;
        if (s.options.verbose) s.say("{s}: removing", .{s.shown});

        const sep = winpath.lastSep(name);
        const base: usize = if (sep) |i| i + 1 else if (winpath.hasDrive(name)) 2 else 0;
        const dir_name: []const u8 = if (sep) |i| name[0..@max(i, 1)] else ".";

        const current = try gpa.dupe(u8, name);
        defer gpa.free(current);
        const next = try gpa.dupe(u8, name);
        defer gpa.free(next);

        // Windows cannot flush a directory. Nothing below may return early,
        // so that the directory is closed and a failure to do so reported.
        var dir: ?sys.Handle = null;
        if (s.options.remove == .wipesync and builtin.os.tag != .windows) {
            var err: sys.E = .SUCCESS;
            dir = sys.openFd(dir_name, sys.O.RDONLY | sys.O.DIRECTORY | sys.O.NOCTTY | sys.O.NONBLOCK, 0, &err);
        }

        var current_len = current.len;
        var ok = true;
        var renamed = false;
        var warned = false;
        var length: usize = if (s.options.remove == .unlink) 0 else name.len - base;
        while (length > 0) : (length -= 1) {
            const candidate = next[0 .. base + length];
            @memset(candidate[base..], name_characters[0]);
            while (true) {
                const e = sys.renamePath(current[0..current_len], candidate, sys.RENAME_NOREPLACE) orelse {
                    if (dir) |d| {
                        if (!s.flushToDisk(d, dir_name)) ok = false;
                    }
                    if (s.options.verbose)
                        s.say("{s}: renamed to {s}", .{ if (renamed) current[0..current_len] else s.shown, candidate });
                    @memcpy(current[0..candidate.len], candidate);
                    current_len = candidate.len;
                    renamed = true;
                    break;
                };
                if (e != .EXIST) {
                    if (!warned) s.say("{s}: warning: cannot rename, so the name is not fully wiped: {s}", .{ s.shown, sys.errnoText(e) });
                    warned = true;
                    break;
                }
                if (!nextName(candidate[base..])) break;
            }
        }

        if (sys.unlinkPath(current[0..current_len], false)) |e| {
            ok = s.failed("failed to remove", e);
        } else if (s.options.verbose) s.say("{s}: removed", .{s.shown});
        // Also after a failure: the renames are to be kept.
        if (dir) |d| {
            if (!s.flushToDisk(d, dir_name)) ok = false;
            if (sys.closeFd(d)) |e| {
                s.say("{f}: failed to close: {s}", .{ quote.Quoted{ .name = dir_name, .utf8 = s.options.utf8 }, sys.errnoText(e) });
                ok = false;
            }
        }
        return ok;
    }
};

const name_characters = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_.";

/// Count up through the names of this length; false after the last one.
fn nextName(name: []u8) bool {
    var i = name.len;
    while (i > 0) {
        i -= 1;
        const digit = std.mem.indexOfScalar(u8, name_characters, name[i]).?;
        if (digit + 1 < name_characters.len) {
            name[i] = name_characters[digit + 1];
            return true;
        }
        name[i] = name_characters[0];
    }
    return false;
}

/// Shred each named file ("-" is standard output). Returns false when any
/// failed.
pub fn run(env: Env, options: Options, names: []const []const u8, observer: Observer) Error!bool {
    const buf = try env.gpa.create([chunk_size]u8);
    defer env.gpa.destroy(buf);
    var s: Shredder = .{
        .env = env,
        .options = options,
        .observer = observer,
        .rng = .init(env.io, options.random_source),
        .buf = buf,
    };

    var ok = true;
    for (names) |name| {
        const shown = try std.fmt.allocPrint(env.gpa, "{f}", .{quote.Quoted{ .name = name, .utf8 = options.utf8 }});
        defer env.gpa.free(shown);
        s.shown = shown;
        const done = if (std.mem.eql(u8, name, "-")) try s.standardOutput() else try s.namedFile(name);
        if (!done) ok = false;
    }
    return ok;
}

test "arrange: random at both ends, every fixed pattern after 25 passes" {
    var rng: Rng = .init(std.testing.io, null);
    var list: [25]Pass = undefined;
    try arrange(&list, &rng);
    try std.testing.expectEqual(random_pass, list[0]);
    try std.testing.expectEqual(random_pass, list[24]);
    var randoms: usize = 0;
    for (list, 0..) |p, i| {
        if (p == random_pass) {
            randoms += 1;
        } else try std.testing.expect(std.mem.indexOfScalar(Pass, list[i + 1 ..], p) == null);
    }
    try std.testing.expectEqual(3, randoms);
}

test "Rng: every byte of the seed counts" {
    // A generator seeded from fewer bytes than these would give both the
    // same stream.
    var seed: [std.Random.ChaCha.secret_seed_length]u8 = @splat(7);
    var a: Rng = .{ .io = std.testing.io, .csprng = .init(seed) };
    seed[seed.len - 1] ^= 1;
    var b: Rng = .{ .io = std.testing.io, .csprng = .init(seed) };
    var x: [64]u8 = undefined;
    var y: [64]u8 = undefined;
    try a.bytes(&x);
    try b.bytes(&y);
    try std.testing.expect(!std.mem.eql(u8, &x, &y));
}

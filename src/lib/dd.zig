// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The copy done by dd: open, skip and seek, read, convert, write, report.
//!
//! Written from the POSIX dd specification, the GNU manual's "dd invocation"
//! node, Linux man pages, and the observed behaviour (output, messages and
//! system calls) of the previous build of this command. The character set
//! tables were read back from that build by converting all 256 byte values.
//! The author also remembered roughly how GNU dd goes about this; behaviour
//! was settled by observation.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("common.zig");
const quote = @import("../quote.zig");
const sys = @import("../sys.zig");
const human = @import("../human.zig");
const fmt_float = @import("../fmt_float.zig");

const Io = std.Io;
const E = sys.E;
const is_windows = builtin.os.tag == .windows;
const ns_per_s = std.time.ns_per_s;

pub const Env = common.Env;

pub const Event = union(enum) {
    /// A diagnostic, without the program name.
    diag: []const u8,
    /// Statistics, to be written to standard error as they are.
    raw: []const u8,
};

pub const Observer = common.Observer(Event);

pub const C_ASCII: u32 = 1 << 0;
pub const C_EBCDIC: u32 = 1 << 1;
pub const C_IBM: u32 = 1 << 2;
pub const C_BLOCK: u32 = 1 << 3;
pub const C_UNBLOCK: u32 = 1 << 4;
pub const C_LCASE: u32 = 1 << 5;
pub const C_UCASE: u32 = 1 << 6;
pub const C_SWAB: u32 = 1 << 7;
pub const C_SYNC: u32 = 1 << 8;
pub const C_NOERROR: u32 = 1 << 9;
pub const C_NOTRUNC: u32 = 1 << 10;
pub const C_FDATASYNC: u32 = 1 << 11;
pub const C_FSYNC: u32 = 1 << 12;
pub const C_EXCL: u32 = 1 << 13;
pub const C_NOCREAT: u32 = 1 << 14;
pub const C_SPARSE: u32 = 1 << 15;
pub const C_TWOBUFS: u32 = 1 << 16;

pub const Sym = struct {
    name: []const u8,
    value: u32,
};

pub const conversions = [_]Sym{
    .{ .name = "ascii", .value = C_ASCII | C_UNBLOCK | C_TWOBUFS },
    .{ .name = "ebcdic", .value = C_EBCDIC | C_BLOCK | C_TWOBUFS },
    .{ .name = "ibm", .value = C_IBM | C_BLOCK | C_TWOBUFS },
    .{ .name = "block", .value = C_BLOCK | C_TWOBUFS },
    .{ .name = "unblock", .value = C_UNBLOCK | C_TWOBUFS },
    .{ .name = "lcase", .value = C_LCASE | C_TWOBUFS },
    .{ .name = "ucase", .value = C_UCASE | C_TWOBUFS },
    .{ .name = "sparse", .value = C_SPARSE },
    .{ .name = "swab", .value = C_SWAB | C_TWOBUFS },
    .{ .name = "noerror", .value = C_NOERROR },
    .{ .name = "nocreat", .value = C_NOCREAT },
    .{ .name = "excl", .value = C_EXCL },
    .{ .name = "notrunc", .value = C_NOTRUNC },
    .{ .name = "sync", .value = C_SYNC },
    .{ .name = "fdatasync", .value = C_FDATASYNC },
    .{ .name = "fsync", .value = C_FSYNC },
};

pub const O_APPEND = sys.O.APPEND;
pub const O_DIRECT = sys.O.DIRECT;
pub const O_DIRECTORY = sys.O.DIRECTORY;
pub const O_DSYNC = sys.O.DSYNC;
pub const O_NOATIME = sys.O.NOATIME;
pub const O_NOCTTY = sys.O.NOCTTY;
pub const O_NOFOLLOW = sys.O.NOFOLLOW;
pub const O_NONBLOCK = sys.O.NONBLOCK;
pub const O_SYNC = sys.O.SYNC;
pub const O_RSYNC = sys.O.SYNC;
pub const O_FULLBLOCK: u32 = 1 << 28;
pub const O_NOCACHE: u32 = 1 << 29;
pub const O_COUNT_BYTES: u32 = 1 << 30;
pub const O_SKIP_BYTES: u32 = 1 << 31;
pub const O_SEEK_BYTES: u32 = 1 << 27;

/// The flags that are dd's own and must never reach the system.
const own_flags = O_FULLBLOCK | O_NOCACHE | O_COUNT_BYTES | O_SKIP_BYTES | O_SEEK_BYTES;

pub const flag_syms = [_]Sym{
    .{ .name = "append", .value = O_APPEND },
    .{ .name = "direct", .value = O_DIRECT },
    .{ .name = "directory", .value = O_DIRECTORY },
    .{ .name = "dsync", .value = O_DSYNC },
    .{ .name = "noatime", .value = O_NOATIME },
    .{ .name = "nocache", .value = O_NOCACHE },
    .{ .name = "noctty", .value = O_NOCTTY },
    .{ .name = "nofollow", .value = O_NOFOLLOW },
    .{ .name = "nonblock", .value = O_NONBLOCK },
    .{ .name = "sync", .value = O_SYNC },
    .{ .name = "fullblock", .value = O_FULLBLOCK },
    .{ .name = "count_bytes", .value = O_COUNT_BYTES },
    .{ .name = "skip_bytes", .value = O_SKIP_BYTES },
    .{ .name = "seek_bytes", .value = O_SEEK_BYTES },
};

pub const STATUS_DEFAULT = 0;
pub const STATUS_NONE = 1;
pub const STATUS_NOXFER = 2;
pub const STATUS_PROGRESS = 3;

pub const status_syms = [_]Sym{
    .{ .name = "none", .value = STATUS_NONE },
    .{ .name = "noxfer", .value = STATUS_NOXFER },
    .{ .name = "progress", .value = STATUS_PROGRESS },
};

/// What ASCII (the index) becomes under conv=ibm.
const ascii_to_ibm = [256]u8{
    0x00, 0x01, 0x02, 0x03, 0x37, 0x2d, 0x2e, 0x2f, 0x16, 0x05, 0x25, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f,
    0x10, 0x11, 0x12, 0x13, 0x3c, 0x3d, 0x32, 0x26, 0x18, 0x19, 0x3f, 0x27, 0x1c, 0x1d, 0x1e, 0x1f,
    0x40, 0x5a, 0x7f, 0x7b, 0x5b, 0x6c, 0x50, 0x7d, 0x4d, 0x5d, 0x5c, 0x4e, 0x6b, 0x60, 0x4b, 0x61,
    0xf0, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0x7a, 0x5e, 0x4c, 0x7e, 0x6e, 0x6f,
    0x7c, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xd1, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6,
    0xd7, 0xd8, 0xd9, 0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xad, 0xe0, 0xbd, 0x5f, 0x6d,
    0x79, 0x81, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x91, 0x92, 0x93, 0x94, 0x95, 0x96,
    0x97, 0x98, 0x99, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xc0, 0x4f, 0xd0, 0xa1, 0x07,
    0x20, 0x21, 0x22, 0x23, 0x24, 0x15, 0x06, 0x17, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x09, 0x0a, 0x1b,
    0x30, 0x31, 0x1a, 0x33, 0x34, 0x35, 0x36, 0x08, 0x38, 0x39, 0x3a, 0x3b, 0x04, 0x14, 0x3e, 0xe1,
    0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57,
    0x58, 0x59, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75,
    0x76, 0x77, 0x78, 0x80, 0x8a, 0x8b, 0x8c, 0x8d, 0x8e, 0x8f, 0x90, 0x9a, 0x9b, 0x9c, 0x9d, 0x9e,
    0x9f, 0xa0, 0xaa, 0xab, 0xac, 0xad, 0xae, 0xaf, 0xb0, 0xb1, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7,
    0xb8, 0xb9, 0xba, 0xbb, 0xbc, 0xbd, 0xbe, 0xbf, 0xca, 0xcb, 0xcc, 0xcd, 0xce, 0xcf, 0xda, 0xdb,
    0xdc, 0xdd, 0xde, 0xdf, 0xea, 0xeb, 0xec, 0xed, 0xee, 0xef, 0xfa, 0xfb, 0xfc, 0xfd, 0xfe, 0xff,
};

/// What EBCDIC (the index) becomes under conv=ascii.
const ebcdic_to_ascii = [256]u8{
    0x00, 0x01, 0x02, 0x03, 0x9c, 0x09, 0x86, 0x7f, 0x97, 0x8d, 0x8e, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f,
    0x10, 0x11, 0x12, 0x13, 0x9d, 0x85, 0x08, 0x87, 0x18, 0x19, 0x92, 0x8f, 0x1c, 0x1d, 0x1e, 0x1f,
    0x80, 0x81, 0x82, 0x83, 0x84, 0x0a, 0x17, 0x1b, 0x88, 0x89, 0x8a, 0x8b, 0x8c, 0x05, 0x06, 0x07,
    0x90, 0x91, 0x16, 0x93, 0x94, 0x95, 0x96, 0x04, 0x98, 0x99, 0x9a, 0x9b, 0x14, 0x15, 0x9e, 0x1a,
    0x20, 0xa0, 0xa1, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xd5, 0x2e, 0x3c, 0x28, 0x2b, 0x7c,
    0x26, 0xa9, 0xaa, 0xab, 0xac, 0xad, 0xae, 0xaf, 0xb0, 0xb1, 0x21, 0x24, 0x2a, 0x29, 0x3b, 0x7e,
    0x2d, 0x2f, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xcb, 0x2c, 0x25, 0x5f, 0x3e, 0x3f,
    0xba, 0xbb, 0xbc, 0xbd, 0xbe, 0xbf, 0xc0, 0xc1, 0xc2, 0x60, 0x3a, 0x23, 0x40, 0x27, 0x3d, 0x22,
    0xc3, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9,
    0xca, 0x6a, 0x6b, 0x6c, 0x6d, 0x6e, 0x6f, 0x70, 0x71, 0x72, 0x5e, 0xcc, 0xcd, 0xce, 0xcf, 0xd0,
    0xd1, 0xe5, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0xd2, 0xd3, 0xd4, 0x5b, 0xd6, 0xd7,
    0xd8, 0xd9, 0xda, 0xdb, 0xdc, 0xdd, 0xde, 0xdf, 0xe0, 0xe1, 0xe2, 0xe3, 0xe4, 0x5d, 0xe6, 0xe7,
    0x7b, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0xe8, 0xe9, 0xea, 0xeb, 0xec, 0xed,
    0x7d, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x4f, 0x50, 0x51, 0x52, 0xee, 0xef, 0xf0, 0xf1, 0xf2, 0xf3,
    0x5c, 0x9f, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9,
    0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0xfa, 0xfb, 0xfc, 0xfd, 0xfe, 0xff,
};

/// conv=ebcdic undoes conv=ascii exactly.
const ascii_to_ebcdic: [256]u8 = blk: {
    var table: [256]u8 = undefined;
    for (ebcdic_to_ascii, 0..) |a, e| table[a] = @intCast(e);
    break :blk table;
};

pub const Job = struct {
    fn qa(d: *const Job, name: []const u8) quote.Quoted {
        return .{ .name = name, .always = true, .utf8 = d.utf8 };
    }

    fn qn(d: *const Job, name: []const u8) quote.Quoted {
        return .{ .name = name, .utf8 = d.utf8 };
    }

    env: common.Env,
    observer: Observer,

    /// File names in diagnostics are shown for a UTF-8 locale.
    utf8: bool = false,

    /// Descriptors the job reads from and writes to; it closes both when done.
    /// Standard input / output unless `input_file` / `output_file` is set.
    in_fd: sys.Handle = sys.invalid_handle,
    /// Windows has no /dev/zero or /dev/urandom: what reading them gives is
    /// made here, and `in_fd` is NUL.
    made_input: enum { none, zero, random } = .none,
    out_fd: sys.Handle = sys.invalid_handle,
    last_errno: E = .SUCCESS,

    input_file: ?[]const u8 = null,
    output_file: ?[]const u8 = null,
    input_blocksize: usize = 0,
    output_blocksize: usize = 0,
    conversion_blocksize: usize = 0,
    skip_records: i64 = 0,
    skip_bytes: i64 = 0,
    seek_records: i64 = 0,
    seek_bytes: i64 = 0,
    max_records: i64 = std.math.maxInt(i64),
    max_bytes: usize = 0,
    conv: u32 = 0,
    iflags: u32 = 0,
    oflags: u32 = 0,
    status: u32 = STATUS_DEFAULT,

    translation_needed: bool = false,
    trans: [256]u8 = undefined,

    w_partial: i64 = 0,
    w_full: i64 = 0,
    r_partial: i64 = 0,
    r_full: i64 = 0,
    w_bytes: i64 = 0,
    r_truncate: i64 = 0,

    newline_char: u8 = '\n',
    space_char: u8 = ' ',
    /// Bytes waiting in `obuf`, and the length so far of the record that
    /// conv=block or conv=unblock is working on.
    oc: usize = 0,
    col: usize = 0,
    ibuf: []u8 = &.{},
    obuf: []u8 = &.{},
    separate_obuf: bool = false,
    /// A hole at the end of the output needs the length set explicitly.
    final_op_was_seek: bool = false,
    start_ns: i96 = 0,
    progress_len: usize = 0,
    warn_partial_read: bool = false,
    prev_nread: isize = 0,
    fullblock: bool = false,
    input_seekable: bool = false,
    input_offset: i64 = 0,
    pending_spaces: usize = 0,

    pub fn init(env: common.Env, observer: Observer) Job {
        return .{ .env = env, .observer = observer };
    }

    fn inputName(d: *const Job) []const u8 {
        return d.input_file orelse "standard input";
    }

    fn outputName(d: *const Job) []const u8 {
        return d.output_file orelse "standard output";
    }

    fn diag(d: *const Job, comptime format: []const u8, args: anytype) void {
        const text = std.fmt.allocPrint(d.env.gpa, format, args) catch
            return d.observer.emit(.{ .diag = "memory exhausted" });
        defer d.env.gpa.free(text);
        d.observer.emit(.{ .diag = text });
    }

    // ------------------------------------------------------------- statistics

    fn printStats(d: *Job) void {
        if (d.status == STATUS_NONE) return;
        var buf: [512]u8 = undefined;
        var w: Io.Writer = .fixed(&buf);
        // A progress line is still open.
        if (d.progress_len > 0) {
            w.writeByte('\n') catch return;
            d.progress_len = 0;
        }
        w.print("{d}+{d} records in\n{d}+{d} records out\n", .{ d.r_full, d.r_partial, d.w_full, d.w_partial }) catch return;
        if (d.r_truncate > 0) {
            w.print("{d} truncated record{s}\n", .{ d.r_truncate, if (d.r_truncate == 1) "" else "s" }) catch return;
        }
        if (d.status != STATUS_NOXFER) {
            d.writeTransfer(&w, sys.monotonicNs(), false) catch return;
            w.writeByte('\n') catch return;
        }
        d.observer.emit(.{ .raw = w.buffered() });
    }

    /// "N bytes (...) copied, T s, R/s".
    fn writeTransfer(d: *const Job, w: *Io.Writer, now: i128, progress: bool) !void {
        const bytes: u64 = @intCast(d.w_bytes);
        const style = human.autoscale | human.si | human.b_suffix | human.space_before_unit | human.round_to_nearest;
        var si_buf: [human.longest]u8 = undefined;
        var iec_buf: [human.longest]u8 = undefined;
        if (bytes == 1) {
            try w.writeAll("1 byte copied");
        } else if (bytes < 1000) {
            try w.print("{d} bytes copied", .{bytes});
        } else if (bytes < 1024) {
            try w.print("{d} bytes ({s}) copied", .{ bytes, human.readable(bytes, &si_buf, style, 1, 1) });
        } else {
            try w.print("{d} bytes ({s}, {s}) copied", .{
                bytes,
                human.readable(bytes, &si_buf, style, 1, 1),
                human.readable(bytes, &iec_buf, style | human.base_1024, 1, 1),
            });
        }

        const elapsed: i128 = now - d.start_ns;
        const seconds = @as(f64, @floatFromInt(elapsed)) / ns_per_s;
        const gpa = d.env.gpa;
        const time = try fmt_float.formatAlloc(gpa, if (progress)
            .{ .conv = 'f', .precision = 0 }
        else
            .{ .conv = 'g' }, seconds);
        defer gpa.free(time);
        try w.print(", {s} s, ", .{time});

        if (elapsed <= 0) return w.writeAll("Infinity B/s");
        const units = [_][]const u8{ "kB", "MB", "GB", "TB", "PB", "EB", "ZB", "YB", "RB", "QB" };
        var rate = @as(f64, @floatFromInt(bytes)) / seconds / 1000;
        var unit: usize = 0;
        while (rate >= 1000 and unit + 1 < units.len) : (unit += 1) rate /= 1000;
        const text = try fmt_float.formatAlloc(gpa, .{
            .conv = 'f',
            .precision = if (rate >= 100) 0 else 1,
        }, rate);
        defer gpa.free(text);
        try w.print("{s} {s}/s", .{ text, units[unit] });
    }

    /// The line status=progress rewrites in place.
    fn printProgress(d: *Job, now: i128) void {
        var buf: [512]u8 = undefined;
        var w: Io.Writer = .fixed(&buf);
        w.writeByte('\r') catch return;
        d.writeTransfer(&w, now, true) catch return;
        const len = w.end - 1;
        // Cover what is left of a longer line.
        if (len < d.progress_len) w.splatByteAll(' ', d.progress_len - len) catch return;
        d.progress_len = len;
        d.observer.emit(.{ .raw = w.buffered() });
    }

    /// Act on a signal caught since the last look.
    fn checkSignals(d: *Job) void {
        if (sys.interruptReceived()) {
            d.printStats();
            sys.dieOfInterrupt();
        }
        if (sys.takeStatisticsRequest()) d.printStats();
    }

    // ----------------------------------------------------------- input/output

    /// One read; null on failure, with the cause in `last_errno`.
    fn readOnce(d: *Job, buf: []u8) ?usize {
        if (is_windows) switch (d.made_input) {
            .none => {},
            .zero => {
                @memset(buf, 0);
                return buf.len;
            },
            .random => {
                d.env.io.random(buf);
                return buf.len;
            },
        };
        const n = while (true) {
            d.checkSignals();
            var err: E = .SUCCESS;
            if (sys.readFdInterruptible(d.in_fd, buf, &err)) |n| break n;
            if (err != .INTR) {
                d.last_errno = err;
                return null;
            }
        };
        // count= and skip= count reads, so short ones copy less than asked:
        // say so once, when it turns out that more input was still to come.
        if (d.warn_partial_read and n > 0 and d.status != STATUS_NONE) {
            if (d.prev_nread > 0 and d.prev_nread < buf.len) {
                d.diag("warning: partial read ({d} byte{s}); suggest iflag=fullblock", .{
                    d.prev_nread, if (d.prev_nread == 1) "" else "s",
                });
                d.warn_partial_read = false;
            }
            d.prev_nread = @intCast(n);
        }
        return n;
    }

    /// One input block: a single read, or with iflag=fullblock as many as it
    /// takes to fill it.
    fn readBlock(d: *Job, buf: []u8) ?usize {
        if (!d.fullblock) return d.readOnce(buf);
        var total: usize = 0;
        while (total < buf.len) {
            const n = d.readOnce(buf[total..]) orelse return null;
            if (n == 0) break;
            total += n;
        }
        return total;
    }

    /// Write all of `block`; less than its length means `last_errno` is set.
    fn writeBlock(d: *Job, block: []const u8) usize {
        // O_DIRECT cannot write a short last block.
        if (d.oflags & O_DIRECT != 0 and block.len < d.output_blocksize) {
            var err: E = .SUCCESS;
            if (sys.getStatusFlags(d.out_fd, &err)) |flags| {
                // A failure here shows up as a failed write.
                if (flags & O_DIRECT != 0) _ = sys.setStatusFlags(d.out_fd, flags & ~@as(usize, O_DIRECT));
            }
        }
        d.final_op_was_seek = false;
        if (!is_windows and d.conv & C_SPARSE != 0 and std.mem.allEqual(u8, block, 0)) {
            d.checkSignals();
            var err: E = .SUCCESS;
            if (sys.seekFd(d.out_fd, @intCast(block.len), 1, &err) != null) {
                d.final_op_was_seek = true;
                return block.len;
            }
            // An output that cannot seek gets the zeros instead.
            d.conv &= ~C_SPARSE;
        }
        var done: usize = 0;
        while (done < block.len) {
            d.checkSignals();
            var err: E = .SUCCESS;
            const n = sys.writeFdInterruptible(d.out_fd, block[done..], &err) orelse {
                if (err == .INTR) continue;
                d.last_errno = err;
                break;
            };
            if (n == 0) {
                d.last_errno = .NOSPC;
                break;
            }
            done += n;
        }
        return done;
    }

    // ------------------------------------------------------------ conversions

    fn flushFull(d: *Job) error{BlockLost}!void {
        const n = d.writeBlock(d.obuf);
        d.w_bytes += @intCast(n);
        d.oc = 0;
        if (n != d.obuf.len) {
            d.diag("writing to {f}: {s}", .{ d.qa(d.outputName()), sys.errnoText(d.last_errno) });
            if (n != 0) d.w_partial += 1;
            return error.BlockLost;
        }
        d.w_full += 1;
    }

    fn put(d: *Job, byte: u8) error{BlockLost}!void {
        d.obuf[d.oc] = byte;
        d.oc += 1;
        if (d.oc == d.obuf.len) try d.flushFull();
    }

    fn putRun(d: *Job, byte: u8, count: usize) error{BlockLost}!void {
        var left = count;
        while (left > 0) {
            const n = @min(left, d.obuf.len - d.oc);
            @memset(d.obuf[d.oc..][0..n], byte);
            d.oc += n;
            left -= n;
            if (d.oc == d.obuf.len) try d.flushFull();
        }
    }

    /// Converted input on its way into output blocks.
    fn emitData(d: *Job, data: []const u8) error{BlockLost}!void {
        const cbs = d.conversion_blocksize;
        if (d.conv & C_BLOCK != 0) {
            // Newline-terminated lines to records of cbs bytes.
            for (data) |c| {
                if (c == d.newline_char) {
                    if (d.col < cbs) try d.putRun(d.space_char, cbs - d.col);
                    d.col = 0;
                    continue;
                }
                // `col` goes one past cbs so a long line is counted once.
                if (d.col < cbs) try d.put(c) else if (d.col == cbs) d.r_truncate += 1;
                d.col +|= 1;
            }
        } else if (d.conv & C_UNBLOCK != 0) {
            // Records of cbs bytes to lines without their trailing spaces.
            for (data) |c| {
                if (d.col >= cbs) {
                    d.col = 0;
                    d.pending_spaces = 0;
                    try d.put(d.newline_char);
                }
                d.col += 1;
                if (c == d.space_char) {
                    d.pending_spaces += 1;
                } else {
                    try d.putRun(d.space_char, d.pending_spaces);
                    d.pending_spaces = 0;
                    try d.put(c);
                }
            }
        } else {
            var rest = data;
            while (rest.len > 0) {
                const n = @min(rest.len, d.obuf.len - d.oc);
                @memcpy(d.obuf[d.oc..][0..n], rest[0..n]);
                d.oc += n;
                rest = rest[n..];
                if (d.oc == d.obuf.len) try d.flushFull();
            }
        }
    }

    /// What is still held back when the input ends.
    fn finishOutput(d: *Job, odd_byte: ?u8) error{ BlockLost, WriteFailed }!void {
        if (!d.separate_obuf) return;
        if (odd_byte) |b| try d.emitData(&.{b});
        if (d.col > 0) {
            if (d.conv & C_BLOCK != 0) {
                if (d.col < d.conversion_blocksize) try d.putRun(d.space_char, d.conversion_blocksize - d.col);
            } else if (d.conv & C_UNBLOCK != 0) {
                try d.put(d.newline_char);
            }
        }
        if (d.oc > 0) {
            const n = d.writeBlock(d.obuf[0..d.oc]);
            d.w_bytes += @intCast(n);
            if (n != 0) d.w_partial += 1;
            const wanted = d.oc;
            d.oc = 0;
            if (n != wanted) {
                d.diag("error writing {f}: {s}", .{ d.qa(d.outputName()), sys.errnoText(d.last_errno) });
                return error.WriteFailed;
            }
        }
    }

    fn buildTranslation(d: *Job) void {
        const charset: ?*const [256]u8 = if (d.conv & C_ASCII != 0)
            &ebcdic_to_ascii
        else if (d.conv & C_EBCDIC != 0)
            &ascii_to_ebcdic
        else if (d.conv & C_IBM != 0)
            &ascii_to_ibm
        else
            null;
        d.translation_needed = charset != null or d.conv & (C_LCASE | C_UCASE) != 0;
        // Case is changed on the ASCII side of a character set conversion.
        const from_ascii = d.conv & (C_EBCDIC | C_IBM) != 0;
        for (&d.trans, 0..) |*out, i| {
            var c: u8 = @intCast(i);
            if (!from_ascii) {
                if (charset) |t| c = t[c];
            }
            if (d.conv & C_UCASE != 0) c = std.ascii.toUpper(c);
            if (d.conv & C_LCASE != 0) c = std.ascii.toLower(c);
            if (from_ascii) c = charset.?[c];
            out.* = c;
        }
        // The record conversions see the data after translation.
        d.newline_char = if (from_ascii) charset.?['\n'] else '\n';
        d.space_char = if (from_ascii) charset.?[' '] else ' ';
    }

    // ------------------------------------------------------------------ setup

    /// Add the iflag= / oflag= flags to a descriptor that is already open.
    fn setStreamFlags(d: *Job, fd: sys.Handle, wanted: u32, name: []const u8) bool {
        if (wanted == 0) return true;
        var err: E = .SUCCESS;
        const failure: ?E = blk: {
            const old = sys.getStatusFlags(fd, &err) orelse break :blk err;
            var new = old | (wanted & ~own_flags);
            if (!is_windows and new & O_DIRECTORY != 0) {
                const st = sys.fstatFd(fd, &err) orelse break :blk err;
                if (!st.isDir()) break :blk .NOTDIR;
            }
            // These only mean something to open().
            new &= ~@as(usize, O_DIRECTORY | O_NOCTTY | O_NOFOLLOW);
            if (new == old) break :blk null;
            break :blk sys.setStatusFlags(fd, new);
        };
        if (failure) |e| {
            d.diag("setting flags for {f}: {s}", .{ d.qa(name), sys.errnoText(e) });
            return false;
        }
        return true;
    }

    fn openInput(d: *Job) bool {
        const path = d.input_file orelse {
            if (d.in_fd == sys.invalid_handle) d.in_fd = Io.File.stdin().handle;
            return d.setStreamFlags(d.in_fd, d.iflags, d.inputName());
        };
        var real = path;
        if (is_windows) {
            if (std.mem.eql(u8, path, "/dev/zero")) {
                d.made_input = .zero;
            } else if (std.mem.eql(u8, path, "/dev/urandom") or std.mem.eql(u8, path, "/dev/random")) {
                d.made_input = .random;
            }
            if (d.made_input != .none) real = "NUL";
        }
        var err: E = .SUCCESS;
        d.in_fd = sys.openFd(real, sys.O.RDONLY | (d.iflags & ~own_flags), 0, &err) orelse {
            d.diag("failed to open {f}: {s}", .{ d.qa(path), sys.errnoText(err) });
            return false;
        };
        return true;
    }

    fn openOutput(d: *Job) bool {
        const path = d.output_file orelse {
            if (d.out_fd == sys.invalid_handle) d.out_fd = Io.File.stdout().handle;
            return d.setStreamFlags(d.out_fd, d.oflags, d.outputName());
        };
        // Only a seek of whole blocks keeps what the file holds: a seek of
        // less than one (seek=NB) truncates like no seek at all.
        const seeking = d.seek_records != 0;
        const truncate_at_seek = seeking and d.conv & C_NOTRUNC == 0;
        var length: i64 = 0;
        if (truncate_at_seek) {
            // Refuse before opening, so nothing is created or changed.
            length = byteOffset(d.seek_records, d.output_blocksize, d.seek_bytes) orelse {
                d.diag("offset too large: cannot truncate to a length of seek={d} ({d}-byte) blocks", .{
                    d.seek_records, d.output_blocksize,
                });
                return false;
            };
        }

        var flags: u32 = d.oflags & ~own_flags;
        if (d.conv & C_NOCREAT == 0) flags |= sys.O.CREAT;
        if (d.conv & C_EXCL != 0) flags |= sys.O.EXCL;
        if (!seeking and d.conv & C_NOTRUNC == 0) flags |= sys.O.TRUNC;

        var err: E = .SUCCESS;
        var fd: ?sys.Handle = null;
        if (seeking) fd = sys.openFd(path, flags | sys.O.RDWR, 0o666, &err);
        if (fd == null) fd = sys.openFd(path, flags | sys.O.WRONLY, 0o666, &err);
        d.out_fd = fd orelse {
            d.diag("failed to open {f}: {s}", .{ d.qa(path), sys.errnoText(err) });
            return false;
        };

        if (truncate_at_seek) {
            if (truncate(d.out_fd, @intCast(length))) |cause| {
                // Devices and pipes have no length to set. This failure does
                // not change the exit status.
                var stat_err: E = .SUCCESS;
                if (sys.fstatFd(d.out_fd, &stat_err)) |st| {
                    if (st.isReg() or st.isDir()) d.truncateFailed(length, cause);
                } else d.diag("cannot fstat {f}: {s}", .{ d.qa(path), sys.errnoText(stat_err) });
            }
        }
        return true;
    }

    fn truncateFailed(d: *const Job, length: i64, cause: E) void {
        d.diag("failed to truncate to {d} bytes in output file {f}: {s}", .{
            length, d.qa(d.outputName()), sys.errnoText(cause),
        });
    }

    fn allocateBuffers(d: *Job) bool {
        // swab carries an odd byte into the next block, which goes before it.
        const extra: usize = @intFromBool(d.conv & C_SWAB != 0);
        d.ibuf = d.env.gpa.alloc(u8, d.input_blocksize +| extra) catch
            return d.noMemory("input", d.input_blocksize);
        d.separate_obuf = d.conv & (C_TWOBUFS | C_SWAB | C_BLOCK | C_UNBLOCK) != 0;
        if (d.separate_obuf) {
            d.obuf = d.env.gpa.alloc(u8, d.output_blocksize) catch
                return d.noMemory("output", d.output_blocksize);
        }
        return true;
    }

    fn noMemory(d: *const Job, which: []const u8, size: usize) bool {
        var buf: [human.longest]u8 = undefined;
        const style = human.autoscale | human.si | human.base_1024 | human.b_suffix |
            human.space_before_unit | human.round_to_nearest;
        d.diag("memory exhausted by {s} buffer of size {d} bytes ({s})", .{
            which, size, human.readable(size, &buf, style, 1, 1),
        });
        return false;
    }

    // ----------------------------------------------------------- skip and seek

    fn cannotSkip(d: *const Job) void {
        if (d.status == STATUS_NONE) return;
        d.diag("{f}: cannot skip to specified offset", .{d.qn(d.inputName())});
    }

    /// skip=. False ends the job with a failure (already reported).
    fn skipInput(d: *Job, buf: []u8) bool {
        if (d.skip_records == 0 and d.skip_bytes == 0) return true;
        // Made-up input has no positions to skip over.
        if (is_windows and d.made_input != .none) return true;
        var err: E = .OVERFLOW;
        if (byteOffset(d.skip_records, d.input_blocksize, d.skip_bytes)) |offset| {
            if (sys.seekFd(d.in_fd, offset, 1, &err)) |reached| {
                // Seeking past the end of a file works; reading would not.
                var stat_err: E = .SUCCESS;
                if (sys.fstatFd(d.in_fd, &stat_err)) |st| {
                    // A size of 0 may only mean unknown, as under /proc.
                    if (st.isReg() and st.size != 0) {
                        // Windows does not say where a seek arrived.
                        const pos: u64 = if (is_windows) sys.filePosition(d.in_fd) orelse 0 else @intCast(reached);
                        if (pos > st.size) d.cannotSkip();
                    }
                } else d.cannotSkip();
                return true;
            }
        }
        var end_err: E = .SUCCESS;
        if (sys.seekFd(d.in_fd, 0, 2, &end_err) != null) {
            // A seekable input that will not go there.
            d.diag("{f}: cannot skip: {s}", .{ d.qn(d.inputName()), sys.errnoText(err) });
            return false;
        }

        // A pipe: read what is to be skipped. As for count=, only whole
        // blocks count as records, so a short read skips more than asked,
        // which is reported.
        var records = d.skip_records;
        var bytes: u64 = @intCast(d.skip_bytes);
        var exact = true;
        while (records > 0 or bytes > 0) {
            const size: usize = if (records > 0) d.input_blocksize else @intCast(bytes);
            const n = d.readBlock(buf[0..size]) orelse {
                const go_on = d.conv & C_NOERROR != 0;
                if (!go_on or d.status != STATUS_NONE) d.readFailed();
                if (!go_on) return false;
                d.printStats();
                continue;
            };
            if (n == 0) break;
            if (records == 0) {
                bytes -= n;
            } else if (n == size) {
                records -= 1;
            } else exact = false;
        }
        if (!exact or records > 0 or bytes > 0) d.cannotSkip();
        return true;
    }

    fn seekOutput(d: *Job) bool {
        if (d.seek_records == 0 and d.seek_bytes == 0) return true;
        var err: E = .OVERFLOW;
        if (byteOffset(d.seek_records, d.output_blocksize, d.seek_bytes)) |offset| {
            if (sys.seekFd(d.out_fd, offset, 1, &err) != null) return true;
        }
        d.diag("{f}: cannot seek: {s}", .{ d.qn(d.outputName()), sys.errnoText(err) });
        return false;
    }

    // ------------------------------------------------------------------- copy

    fn readFailed(d: *const Job) void {
        d.diag("error reading {f}: {s}", .{ d.qa(d.inputName()), sys.errnoText(d.last_errno) });
    }

    const Outcome = struct {
        status: u8,
        /// Whether a failure to close is still news. After a full block
        /// could not be written the job is simply given up.
        check_close: bool = true,
    };

    fn copy(d: *Job) Outcome {
        var result: u8 = 0;
        var partial: usize = 0;
        const ibs = d.input_blocksize;
        const swab = d.conv & C_SWAB != 0;
        // One byte of room before the data for the byte swab carries over.
        const lead: usize = @intFromBool(swab);
        const buf = d.ibuf[lead..][0..ibs];
        var odd_byte: ?u8 = null;
        const pad: u8 = if (d.conv & (C_BLOCK | C_UNBLOCK) != 0) ' ' else 0;
        // One block more than max_records holds the max_bytes remainder.
        const reads = d.max_records +| @intFromBool(d.max_bytes != 0);
        var next_progress: i128 = d.start_ns + ns_per_s;

        while (true) {
            if (d.status == STATUS_PROGRESS) {
                const now = sys.monotonicNs();
                if (now >= next_progress) {
                    d.printProgress(now);
                    next_progress = now + ns_per_s;
                }
            }
            const done = d.r_full +| d.r_partial;
            if (done >= reads) break;
            const size = if (done >= d.max_records) d.max_bytes else ibs;

            // Stays 0 for the block that stands in for an unreadable one.
            var len: usize = 0;
            if (d.readBlock(buf[0..size])) |n| {
                if (n == 0) break;
                len = n;
            } else {
                const go_on = d.conv & C_NOERROR != 0;
                if (!go_on or d.status != STATUS_NONE) d.readFailed();
                if (!go_on) {
                    // What was read before the failure is still written.
                    result = 1;
                    break;
                }
                d.printStats();
                // Step over the bad block: what is left of it, if the read
                // before came up short.
                var err: E = .SUCCESS;
                if (sys.seekFd(d.in_fd, @intCast(ibs - partial), 1, &err) == null) {
                    d.diag("{f}: cannot seek: {s}", .{ d.qn(d.inputName()), sys.errnoText(err) });
                    result = 1;
                }
                // With conv=sync a block of padding takes its place, unless
                // part of the block has been copied already.
                if (d.conv & C_SYNC == 0 or partial != 0) continue;
            }

            if (len == ibs) {
                d.r_full += 1;
                partial = 0;
            } else {
                d.r_partial += 1;
                partial = len;
            }
            if (d.conv & C_SYNC != 0 and len < ibs) {
                @memset(buf[len..], pad);
                len = ibs;
            }

            if (d.translation_needed) {
                for (buf[0..len]) |*c| c.* = d.trans[c.*];
            }

            if (!d.separate_obuf) {
                const n = d.writeBlock(buf[0..len]);
                d.w_bytes += @intCast(n);
                if (n != len) {
                    d.diag("error writing {f}: {s}", .{ d.qa(d.outputName()), sys.errnoText(d.last_errno) });
                    return .{ .status = 1 };
                }
                if (len == d.output_blocksize) d.w_full += 1 else d.w_partial += 1;
                continue;
            }

            var data: []u8 = buf[0..len];
            if (swab) {
                var start: usize = lead;
                if (odd_byte) |b| {
                    d.ibuf[0] = b;
                    start = 0;
                }
                data = d.ibuf[start .. lead + len];
                odd_byte = null;
                if (data.len % 2 != 0) {
                    odd_byte = data[data.len - 1];
                    data.len -= 1;
                }
                var i: usize = 0;
                while (i < data.len) : (i += 2) std.mem.swap(u8, &data[i], &data[i + 1]);
            }
            d.emitData(data) catch return .{ .status = 1, .check_close = false };
        }

        d.finishOutput(odd_byte) catch |e| return .{ .status = 1, .check_close = e != error.BlockLost };
        return .{ .status = result };
    }

    /// "nocache": what was read or written need not stay cached. A file that
    /// cannot be told so is reported only when nothing was to be copied
    /// (count=0), as by GNU.
    fn dropCaches(d: *Job) bool {
        var ok = true;
        const asked_only = d.max_records == 0 and d.max_bytes == 0;
        for ([_]struct { flags: u32, fd: sys.Handle, name: []const u8 }{
            .{ .flags = d.iflags, .fd = d.in_fd, .name = d.inputName() },
            .{ .flags = d.oflags, .fd = d.out_fd, .name = d.outputName() },
        }) |side| {
            if (side.flags & O_NOCACHE == 0) continue;
            if (sys.dropCache(side.fd)) |e| if (asked_only) {
                d.diag("failed to discard cache for: {f}: {s}", .{ d.qa(side.name), sys.errnoText(e) });
                ok = false;
            };
        }
        return ok;
    }

    /// Give the output its full length when it ends in a hole.
    fn extendToFinalSeek(d: *Job) bool {
        if (!d.final_op_was_seek) return true;
        var err: E = .SUCCESS;
        const st = sys.fstatFd(d.out_fd, &err) orelse {
            d.diag("cannot fstat {f}: {s}", .{ d.qa(d.outputName()), sys.errnoText(err) });
            return false;
        };
        if (!st.isReg()) return true;
        const pos = sys.filePosition(d.out_fd) orelse return true;
        if (pos <= st.size) return true;
        if (truncate(d.out_fd, pos)) |cause| {
            d.truncateFailed(@intCast(pos), cause);
            return false;
        }
        return true;
    }

    /// conv=fdatasync and conv=fsync.
    fn syncOutput(d: *Job) bool {
        var ok = true;
        var full = d.conv & C_FSYNC != 0;
        if (d.conv & C_FDATASYNC != 0) {
            if (sync(d.out_fd, .data)) |e| {
                if (e != .INVAL and e != .NOSYS) {
                    d.diag("fdatasync failed for {f}: {s}", .{ d.qa(d.outputName()), sys.errnoText(e) });
                    ok = false;
                }
                full = true;
            }
        }
        if (full) {
            if (sync(d.out_fd, .file)) |e| {
                d.diag("fsync failed for {f}: {s}", .{ d.qa(d.outputName()), sys.errnoText(e) });
                ok = false;
            }
        }
        return ok;
    }
};

/// fsync or fdatasync, again if a signal interrupts it.
fn sync(fd: sys.Handle, kind: sys.SyncKind) ?E {
    while (true) {
        const e = sys.syncFile(fd, kind) orelse return null;
        if (e != .INTR) return e;
    }
}

fn truncate(fd: sys.Handle, length: u64) ?E {
    while (true) {
        const e = sys.ftruncateFd(fd, length) orelse return null;
        if (e != .INTR) return e;
    }
}

/// records * size + bytes as a file offset, or null if there is no such one.
fn byteOffset(records: i64, size: usize, bytes: i64) ?i64 {
    const wide = @as(i128, records) * @as(i128, size) + bytes;
    return std.math.cast(i64, wide);
}

/// Report statistics on SIGINT and, unless `posixly_correct`, on SIGUSR1.
/// A process-wide change, so `run` leaves it to the caller.
pub fn catchSignals(posixly_correct: bool) void {
    sys.catchStatisticsSignals(!posixly_correct);
}

/// Do the copy `d` describes; returns the exit status.
pub fn run(d: *Job) u8 {
    d.start_ns = @intCast(sys.monotonicNs());
    d.buildTranslation();

    if (!d.openInput()) return 1;
    var err: E = .SUCCESS;
    if (sys.seekFd(d.in_fd, 0, 1, &err)) |pos| {
        d.input_seekable = true;
        d.input_offset = pos;
    }
    if (!d.openOutput()) {
        if (d.input_file != null) _ = sys.closeFd(d.in_fd);
        return 1;
    }

    defer {
        d.env.gpa.free(d.ibuf);
        d.env.gpa.free(d.obuf);
        d.ibuf = &.{};
        d.obuf = &.{};
    }
    if (!d.allocateBuffers()) {
        if (d.input_file != null) _ = sys.closeFd(d.in_fd);
        if (d.output_file != null) _ = sys.closeFd(d.out_fd);
        return 1;
    }

    var outcome: Job.Outcome = .{ .status = 1, .check_close = false };
    if (d.skipInput(d.ibuf[0..d.input_blocksize]) and d.seekOutput()) outcome = d.copy();
    var result = outcome.status;
    if (!d.extendToFinalSeek()) result = 1;
    if (!d.syncOutput()) result = 1;
    if (!d.dropCaches()) result = 1;

    // A failed close can mean lost data: report it and claim nothing. When
    // the job was given up there is nothing left to claim.
    if (sys.closeFd(d.in_fd)) |e| {
        if (outcome.check_close) {
            d.diag("closing input file {f}: {s}", .{ d.qa(d.inputName()), sys.errnoText(e) });
            if (d.output_file != null) _ = sys.closeFd(d.out_fd);
            return 1;
        }
    }
    if (sys.closeFd(d.out_fd)) |e| {
        if (outcome.check_close) {
            d.diag("closing output file {f}: {s}", .{ d.qa(d.outputName()), sys.errnoText(e) });
            return 1;
        }
    }
    d.printStats();
    if (sys.interruptReceived()) sys.dieOfInterrupt();
    return result;
}

test "the character set tables are permutations where they should be" {
    for (0..256) |i| try std.testing.expectEqual(i, ascii_to_ebcdic[ebcdic_to_ascii[i]]);
}

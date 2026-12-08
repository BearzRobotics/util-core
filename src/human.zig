// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Human-readable sizes (`-h`, `--si`, `-B`), and the numbers with size
//! suffixes that name a block size or a byte count.
//!
//! Written from the GNU coreutils manual ("Block size"), the SI and IEC
//! prefixes, POSIX strtoul, the output of the installed programs (du, df, ls,
//! dd, shred) around the rounding and unit boundaries, and the callers here.
//!
//! Sizes are computed with integers wide enough to be exact.

const std = @import("std");
const localedata = @import("localedata.zig");
const argmatch = @import("argmatch.zig");

// Option bits for `readable`. The two lowest choose how to round.

pub const ceiling: u32 = 0;

pub const round_to_nearest: u32 = 1;

pub const floor: u32 = 2;

/// Group the digits and use the locale's decimal point.
pub const group_digits: u32 = 4;

/// Write "1" rather than "1.0".
pub const suppress_point_zero: u32 = 8;

/// Choose the largest unit that keeps the number below the base.
pub const autoscale: u32 = 16;

/// Units are powers of 1024 rather than of 1000.
pub const base_1024: u32 = 32;

pub const space_before_unit: u32 = 64;

/// Write the unit's prefix letter.
pub const si: u32 = 128;

/// Write "B" after the prefix, or "iB" for a prefix of 1024.
pub const b_suffix: u32 = 256;

/// Longest text human_readable can produce.
pub const longest = 48;

const rounding_mask: u32 = 3;

/// kilo, mega, ... quetta.
const prefixes = "KMGTPEZYRQ";

/// Wide enough for any product of two u64 values and the scaling on top.
const Wide = u256;

fn divide(num: Wide, den: Wide, rounding: u32) Wide {
    const q = num / den;
    const r = num % den;
    const up = switch (rounding) {
        floor => false,
        // A tie goes to the even neighbour.
        round_to_nearest => r > den - r or (r == den - r and q & 1 == 1),
        else => r != 0,
    };
    return q + @intFromBool(up);
}

/// A size ready to be written: whole part, perhaps one decimal, and the power
/// of the base it is counted in.
const Scaled = struct {
    whole: Wide,
    tenth: ?u8 = null,
    power: usize,
};

/// Scale `num / den` units to the largest unit that fits. A quantity that is
/// not a whole number of units to begin with (a rate) is never shown in the
/// smallest unit, and keeps its decimal up to 100 instead of up to 10.
fn scale(num: Wide, den: Wide, opts: u32, fractional: bool) Scaled {
    const base: Wide = if (opts & base_1024 != 0) 1024 else 1000;
    const rounding = opts & rounding_mask;

    var power: usize = 0;
    var unit = den;
    while (power < prefixes.len and (num / base >= unit or (fractional and power == 0))) {
        unit *= base;
        power += 1;
    }

    while (true) {
        if (power == 0 or num == 0) return .{ .whole = divide(num, unit, rounding), .power = power };

        const tenths = divide(num * 10, unit, rounding);
        if (tenths < @as(Wide, if (fractional) 1000 else 100)) {
            const tenth: u8 = @intCast(tenths % 10);
            const drop = tenth == 0 and opts & suppress_point_zero != 0;
            return .{ .whole = tenths / 10, .tenth = if (drop) null else tenth, .power = power };
        }

        const whole = divide(num, unit, rounding);
        if (whole < base or power == prefixes.len) return .{ .whole = whole, .power = power };
        // Rounding reached the next unit: say it in that one.
        unit *= base;
        power += 1;
    }
}

/// The unit a fixed block size is called by: the first power of the base that
/// is not smaller than it.
fn powerOf(block: u64, opts: u32) usize {
    const base: Wide = if (opts & base_1024 != 0) 1024 else 1000;
    var unit: Wide = 1;
    var power: usize = 0;
    while (unit < block and power < prefixes.len) : (power += 1) unit *= base;
    return power;
}

fn writeUnit(w: *std.Io.Writer, power: usize, opts: u32) std.Io.Writer.Error!void {
    const letter = opts & si != 0 and power > 0;
    const byte = opts & b_suffix != 0;
    if (!letter and !byte) return;
    if (opts & space_before_unit != 0) try w.writeByte(' ');
    if (letter) {
        // SI writes kilo in lower case; the binary prefix is a capital.
        const decimal_kilo = power == 1 and opts & base_1024 == 0;
        try w.writeByte(if (decimal_kilo) 'k' else prefixes[power - 1]);
        if (byte and opts & base_1024 != 0) try w.writeByte('i');
    }
    if (byte) try w.writeByte('B');
}

/// Format `n` (in units of `from_block`) in units of `to_block` into `buf`
/// (at least `longest` bytes) and return the text.
pub fn readable(n: u64, buf: []u8, opts: u32, from_block: u64, to_block: u64) []const u8 {
    return readableIn(n, buf, opts, from_block, to_block, null);
}

/// `readable`, and with `group_digits` asked for and a locale given, the
/// whole digits grouped as it groups them. `buf` must hold `longest` bytes.
pub fn readableIn(n: u64, buf: []u8, opts: u32, from_block: u64, to_block: u64, locale: ?localedata.Numeric) []const u8 {
    const num = @as(Wide, n) * from_block;
    const den: Wide = to_block;
    const size: Scaled = if (opts & autoscale != 0)
        scale(num, den, opts, from_block % to_block != 0)
    else
        .{
            .whole = divide(num, den, opts & rounding_mask),
            .power = if (opts & si != 0) powerOf(to_block, opts) else 0,
        };

    if (opts & group_digits != 0) {
        if (locale) |l| {
            // A locale with long separators may not fit; then go without.
            if (write(buf, size, opts, l)) |text| return text else |_| {}
        }
    }
    // `longest` bytes hold any size without separators.
    return write(buf, size, opts, null) catch unreachable;
}

fn write(buf: []u8, size: Scaled, opts: u32, locale: ?localedata.Numeric) error{ WriteFailed, OutOfMemory }![]const u8 {
    var w: std.Io.Writer = .fixed(buf);
    var digit_buf: [80]u8 = undefined;
    const digits = digit_buf[0..std.fmt.printInt(&digit_buf, size.whole, 10, .lower, .{})];
    var point: []const u8 = ".";
    if (locale) |l| {
        var space: [2048]u8 = undefined;
        var fixed: std.heap.FixedBufferAllocator = .init(&space);
        var grouped: std.ArrayList(u8) = .empty;
        try l.writeGrouped(&grouped, fixed.allocator(), digits);
        try w.writeAll(grouped.items);
        if (l.decimal_point.len > 0) point = l.decimal_point;
    } else try w.writeAll(digits);
    if (size.tenth) |t| {
        try w.writeAll(point);
        try w.writeByte('0' + t);
    }
    try writeUnit(&w, size.power, opts);
    return w.buffered();
}

pub const StrtolError = enum {
    ok,

    overflow,

    invalid_suffix_char,

    invalid_suffix_char_with_overflow,

    invalid,
};

pub const Parsed = struct {
    err: StrtolError,

    value: u64 = 0,

    /// Offset just past the consumed text.
    end: usize = 0,
};

/// xstrtoumax(s, &p, 0, &val, valid_suffixes) with GNU's suffix handling.
pub fn strtoumax(s: []const u8, valid_suffixes: []const u8) Parsed {
    return strtoumaxBase(s, valid_suffixes, false);
}

const Suffix = struct {
    /// The multiplier is `base` to the `power`.
    base: u64,
    power: usize = 1,
    len: usize = 1,
};

/// The suffix `text` starts with. With `second_letters`, a prefix letter may
/// be followed by "iB" (1024, as without) or by "B" or "D" (1000).
fn suffixAt(text: []const u8, second_letters: bool) ?Suffix {
    switch (text[0]) {
        'b' => return .{ .base = 512 },
        'B' => return .{ .base = 1024 },
        'c' => return .{ .base = 1 },
        'w' => return .{ .base = 2 },
        else => {},
    }
    // Only these prefixes are also taken in lower case.
    const letter = switch (text[0]) {
        'k', 'm', 'g', 't' => std.ascii.toUpper(text[0]),
        else => text[0],
    };
    const index = std.mem.indexOfScalar(u8, prefixes, letter) orelse return null;
    var suffix: Suffix = .{ .base = 1024, .power = index + 1 };
    if (second_letters) {
        const rest = text[1..];
        if (std.mem.startsWith(u8, rest, "iB")) {
            suffix.len = 3;
        } else if (rest.len > 0 and (rest[0] == 'B' or rest[0] == 'D')) {
            suffix.base = 1000;
            suffix.len = 2;
        }
    }
    return suffix;
}

/// Like strtoumax; `decimal` forces base 10 (no 0x / leading-zero octal).
///
/// White space and a "+" may come first; a "-" is refused. A suffix named in
/// `valid_suffixes` may stand without a number, meaning one of it, and "0"
/// among them allows the two-letter forms ("kB", "KiB"). A value too large is
/// returned as the largest u64.
pub fn strtoumaxBase(s: []const u8, valid_suffixes: []const u8, decimal: bool) Parsed {
    const max = std.math.maxInt(u64);
    var i: usize = 0;
    while (i < s.len and std.ascii.isWhitespace(s[i])) i += 1;
    if (i < s.len and s[i] == '+') i += 1;

    var radix: u8 = 10;
    if (!decimal and i < s.len and s[i] == '0') {
        radix = 8;
        // "0x" counts only with a digit after it; else it is "0" and "x".
        if (i + 2 < s.len and (s[i + 1] == 'x' or s[i + 1] == 'X') and std.ascii.isHex(s[i + 2])) {
            radix = 16;
            i += 2;
        }
    }

    const first_digit = i;
    var value: u64 = 0;
    var overflow = false;
    while (i < s.len) : (i += 1) {
        const digit = std.fmt.charToDigit(s[i], radix) catch break;
        const next = @as(u128, value) * radix + digit;
        if (next > max) overflow = true;
        value = @intCast(@min(next, max));
    }

    if (i == first_digit) {
        if (i == s.len or std.mem.indexOfScalar(u8, valid_suffixes, s[i]) == null)
            return .{ .err = .invalid };
        value = 1;
    }

    var junk = false;
    if (i < s.len) {
        const known = std.mem.indexOfScalar(u8, valid_suffixes, s[i]) != null;
        const second_letters = std.mem.indexOfScalar(u8, valid_suffixes, '0') != null;
        if (if (known) suffixAt(s[i..], second_letters) else null) |suffix| {
            for (0..suffix.power) |_| {
                const product = std.math.mul(u64, value, suffix.base) catch blk: {
                    overflow = true;
                    break :blk max;
                };
                value = product;
            }
            i += suffix.len;
        }
        junk = i < s.len;
    }

    const err: StrtolError = if (junk)
        (if (overflow) .invalid_suffix_char_with_overflow else .invalid_suffix_char)
    else if (overflow) .overflow else .ok;
    return .{ .err = err, .value = value, .end = i };
}

pub const BlockSize = struct {
    opts: u32 = 0,

    size: u64 = 0,

    err: StrtolError = .ok,
};

/// The words a block size may be instead of a number, abbreviated or not.
const formats = [_]argmatch.Entry{
    .{ .name = "human-readable", .value = autoscale | si | base_1024 },
    .{ .name = "si", .value = autoscale | si },
};

/// The suffixes of a block size. The lower case letters that are no
/// multiplier are refused as suffixes rather than as numbers.
const block_suffixes = "eEgGkKmMpPtTyYzZ0";

/// GNU human_options. `spec` null means "use BLOCK_SIZE / BLOCKSIZE", which
/// the caller passes in already resolved (`env_block_size`).
///
/// With `err` set, `opts` is empty and `size` is still usable, as a value
/// from the environment is taken as far as it goes.
pub fn options(spec: ?[]const u8, env_block_size: ?[]const u8, posixly_correct: bool) BlockSize {
    const default: u64 = if (posixly_correct) 512 else 1024;
    var text = spec orelse env_block_size orelse return .{ .size = default };

    var grouping: u32 = 0;
    if (std.mem.startsWith(u8, text, "'")) {
        grouping = group_digits;
        text = text[1..];
    }

    switch (argmatch.match(text, &formats)) {
        .ok => |opts| return .{ .opts = opts | grouping, .size = 1 },
        .invalid, .ambiguous => {},
    }

    const number = strtoumax(text, block_suffixes);
    if (number.value == 0) return .{ .size = default, .err = .invalid };
    if (number.err != .ok) return .{ .size = number.value, .err = number.err };

    var opts = grouping;
    // A unit without a count ("K", "MB") is also written after each size.
    for (text) |c| {
        if (std.ascii.isDigit(c)) break;
    } else {
        opts |= si;
        const bytes = std.mem.endsWith(u8, text, "B");
        if (bytes) opts |= b_suffix;
        if (!bytes or std.mem.endsWith(u8, text, "iB")) opts |= base_1024;
    }
    return .{ .opts = opts, .size = number.value };
}

test "readable" {
    var buf: [longest]u8 = undefined;
    const t = std.testing;
    try t.expectEqualStrings("4.0K", readable(4096, &buf, autoscale | si | base_1024, 1, 1));
    try t.expectEqualStrings("12", readable(12, &buf, 0, 1, 1));
    try t.expectEqualStrings("2", readable(2048, &buf, 0, 1, 1024));
    try t.expectEqualStrings("1.5M", readable(1572864, &buf, autoscale | si | base_1024, 1, 1));
}

test "readable rounding and units" {
    var buf: [longest]u8 = undefined;
    const t = std.testing;
    const h = autoscale | si | base_1024;
    try t.expectEqualStrings("1023K", readable(1023 * 1024, &buf, h, 1, 1));
    try t.expectEqualStrings("1.0M", readable(1023 * 1024 + 1, &buf, h, 1, 1));
    try t.expectEqualStrings("10K", readable(10 * 1024 - 1, &buf, h, 1, 1));
    try t.expectEqualStrings("16E", readable(std.math.maxInt(u64), &buf, h, 1, 1));
    const dd = autoscale | round_to_nearest | space_before_unit | si | b_suffix;
    try t.expectEqualStrings("1.2 GiB", readable(5 << 28, &buf, dd | base_1024, 1, 1));
    try t.expectEqualStrings("0 B", readable(0, &buf, dd, 1, 1));
    // A rate: bytes in 1000000001 nanoseconds.
    try t.expectEqualStrings("0 kB", readable(0, &buf, dd, 1_000_000_000, 1_000_000_001));
    try t.expectEqualStrings("0.4 kB", readable(400, &buf, dd, 1_000_000_000, 1_000_000_001));
    try t.expectEqualStrings("10.4 kB", readable(10400, &buf, dd, 1_000_000_000, 1_000_000_001));
    // Block sizes at and beyond half the range of a u64.
    try t.expectEqualStrings("1", readable(std.math.maxInt(i64), &buf, 0, 1, std.math.maxInt(u64)));
}

test "block sizes" {
    const t = std.testing;
    try t.expectEqual(BlockSize{ .opts = si | b_suffix, .size = 1000 }, options("kB", null, false));
    try t.expectEqual(BlockSize{ .opts = si | b_suffix | base_1024, .size = 1024 }, options("KiB", null, false));
    try t.expectEqual(BlockSize{ .size = 512, .err = .invalid }, options(null, "0", true));
    try t.expectEqual(BlockSize{ .size = 1, .err = .invalid_suffix_char }, options("'1x", null, false));
}

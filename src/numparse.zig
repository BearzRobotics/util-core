// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! strtold-like parsing of a floating-point prefix, shared by printf and
//! numfmt. Accepts leading white space, a sign, decimal numbers with an
//! optional exponent, hexadecimal floating point (0x1.8p3), "inf"/"infinity"
//! and "nan" in any case. Values are x87 extended doubles (f80) (f80 is x87 long double, as GNU uses).

const std = @import("std");

/// `std.fmt.parseInt` for a number the user wrote: it also takes the digit
/// separators of Zig source ("1_0" for 10), which no C tool does.
pub fn parseInt(comptime T: type, text: []const u8, base: u8) std.fmt.ParseIntError!T {
    if (std.mem.indexOfScalar(u8, text, '_') != null) return error.InvalidCharacter;
    return std.fmt.parseInt(T, text, base);
}

/// `std.fmt.parseFloat`, likewise without the separators.
pub fn parseFloat(comptime T: type, text: []const u8) std.fmt.ParseFloatError!T {
    if (std.mem.indexOfScalar(u8, text, '_') != null) return error.InvalidCharacter;
    const value = try std.fmt.parseFloat(T, text);
    if (T == f80) return roundLong(text) orelse value;
    return value;
}

/// std.fmt.parseFloat(f80) is one unit off in the last place for some numbers
/// of more than 19 digits. This rounds those exactly, as strtold does. Null
/// when `std`'s value is to be kept: short, not decimal, or out of the normal
/// range.
fn roundLong(text: []const u8) ?f80 {
    var digits: [1201]u8 = undefined;
    var n: usize = 0;
    var exp10: i64 = 0;
    var dropped = false;
    var point = false;
    var negative = false;
    var i: usize = 0;
    if (i < text.len and (text[i] == '+' or text[i] == '-')) {
        negative = text[i] == '-';
        i += 1;
    }
    while (i < text.len) : (i += 1) switch (text[i]) {
        '0'...'9' => |c| {
            if (point) exp10 -= 1;
            if (n == 0 and c == '0') continue;
            if (n < digits.len - 1) {
                digits[n] = c;
                n += 1;
            } else {
                exp10 += 1;
                if (c != '0') dropped = true;
            }
        },
        '.' => point = true,
        'e', 'E' => {
            exp10 +|= std.fmt.parseInt(i32, text[i + 1 ..], 10) catch return null;
            break;
        },
        else => return null,
    };
    if (n <= 19) return null;
    // A last digit standing for everything that was cut off.
    if (dropped) {
        digits[n] = '1';
        n += 1;
        exp10 -= 1;
    }
    const magnitude = exp10 +| @as(i64, @intCast(n));
    if (magnitude > 4933 or magnitude < -4930) return null;
    var memory: [64 * 1024]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&memory);
    return divideRounded(fixed.allocator(), digits[0..n], @intCast(exp10), negative) catch null;
}

/// `digits` * 10^`exp10` rounded half to even to a 64-bit mantissa.
fn divideRounded(gpa: std.mem.Allocator, digits: []const u8, exp10: i32, negative: bool) !?f80 {
    const Big = std.math.big.int.Managed;
    var num = try Big.init(gpa);
    try num.setString(10, digits);
    var den = try Big.initSet(gpa, 1);
    var ten = try Big.initSet(gpa, 10);
    var power = try Big.init(gpa);
    try power.pow(&ten, @abs(exp10));
    if (exp10 >= 0) try num.mul(&num, &power) else try den.mul(&den, &power);
    // Scale by a power of two so that the quotient has at least 66 bits.
    const shift: i64 = 66 - (@as(i64, @intCast(num.bitCountAbs())) - @as(i64, @intCast(den.bitCountAbs())));
    if (shift > 0) try num.shiftLeft(&num, @intCast(shift)) else try den.shiftLeft(&den, @intCast(-shift));
    var q = try Big.init(gpa);
    var r = try Big.init(gpa);
    try Big.divFloor(&q, &r, &num, &den);
    const quotient = try q.toInt(u128);
    const drop: u7 = @intCast(128 - @clz(quotient) - 64);
    var mant = quotient >> drop;
    const half = @as(u128, 1) << (drop - 1);
    const rest = quotient & (2 * half - 1);
    if (rest > half or (rest == half and (!r.eqlZero() or mant & 1 != 0))) mant += 1;
    var exp2: i64 = @as(i64, drop) - shift;
    if (mant >> 64 != 0) {
        mant >>= 1;
        exp2 += 1;
    }
    if (exp2 + 63 > 16383 or exp2 + 63 < -16382) return null;
    const value = scale2(@floatFromInt(@as(u64, @intCast(mant))), @intCast(exp2));
    return if (negative) -value else value;
}

test "more than 19 digits round as strtold does" {
    const t = std.testing;
    try t.expectEqual(@as(f80, 0x9.514ba08d51ac08fp+1), try parseFloat(f80, "18.635120457652505159"));
    try t.expectEqual(@as(f80, 0x8.84a54070c519b09p+58), try parseFloat(f80, "2455188581670741698.3"));
    try t.expectEqual(@as(f80, 18446744073709551616), try parseFloat(f80, "18446744073709551617"));
    try t.expectEqual(@as(f80, -1), try parseFloat(f80, "-1.00000000000000000000000000"));
}

test "no digit separators" {
    try std.testing.expectError(error.InvalidCharacter, parseInt(u32, "1_0", 10));
    try std.testing.expectError(error.InvalidCharacter, parseFloat(f64, "1_0e-2"));
    try std.testing.expectEqual(@as(u32, 10), try parseInt(u32, "10", 10));
}

pub const Parsed = struct { value: f80, len: usize };

fn isSpace(c: u8) bool {
    return c == ' ' or (c >= '\t' and c <= '\r');
}

fn startsWithNoCase(s: []const u8, prefix: []const u8) bool {
    return s.len >= prefix.len and std.ascii.eqlIgnoreCase(s[0..prefix.len], prefix);
}

/// v * 2^e in steps of 2^±1000 (powers of two that f64 holds exactly).
fn scale2(v: f80, e: i32) f80 {
    var r = v;
    var k = e;
    while (k > 0) {
        const step = @min(k, 1000);
        r *= @as(f80, std.math.pow(f64, 2, @floatFromInt(step)));
        k -= step;
    }
    while (k < 0) {
        const step = @min(-k, 1000);
        r /= @as(f80, std.math.pow(f64, 2, @floatFromInt(step)));
        k += step;
    }
    return r;
}

/// Parse a prefix of `s`; null when no number starts there.
pub fn parseFloatPrefix(s: []const u8) ?Parsed {
    var i: usize = 0;
    while (i < s.len and isSpace(s[i])) i += 1;
    var neg = false;
    if (i < s.len and (s[i] == '+' or s[i] == '-')) {
        neg = s[i] == '-';
        i += 1;
    }
    const rest = s[i..];
    if (startsWithNoCase(rest, "infinity")) return .{ .value = if (neg) -std.math.inf(f80) else std.math.inf(f80), .len = i + 8 };
    if (startsWithNoCase(rest, "inf")) return .{ .value = if (neg) -std.math.inf(f80) else std.math.inf(f80), .len = i + 3 };
    if (startsWithNoCase(rest, "nan")) {
        var n: usize = 3;
        // nan(chars)
        if (rest.len > 3 and rest[3] == '(') {
            if (std.mem.indexOfScalar(u8, rest[3..], ')')) |close| n = 3 + close + 1;
        }
        return .{ .value = if (neg) -std.math.nan(f80) else std.math.nan(f80), .len = i + n };
    }
    if (rest.len >= 3 and rest[0] == '0' and (rest[1] == 'x' or rest[1] == 'X') and (std.ascii.isHex(rest[2]) or (rest[2] == '.' and rest.len > 3 and std.ascii.isHex(rest[3])))) {
        var v: f80 = 0;
        var k: usize = 2;
        while (k < rest.len and std.ascii.isHex(rest[k])) : (k += 1) v = v * 16 + @as(f80, @floatFromInt(std.fmt.charToDigit(rest[k], 16) catch 0));
        var scale: f80 = 1;
        if (k < rest.len and rest[k] == '.') {
            k += 1;
            while (k < rest.len and std.ascii.isHex(rest[k])) : (k += 1) {
                scale /= 16;
                v += scale * @as(f80, @floatFromInt(std.fmt.charToDigit(rest[k], 16) catch 0));
            }
        }
        if (k < rest.len and (rest[k] == 'p' or rest[k] == 'P')) {
            var m = k + 1;
            var eneg = false;
            if (m < rest.len and (rest[m] == '+' or rest[m] == '-')) {
                eneg = rest[m] == '-';
                m += 1;
            }
            if (m < rest.len and std.ascii.isDigit(rest[m])) {
                var e: i32 = 0;
                while (m < rest.len and std.ascii.isDigit(rest[m])) : (m += 1) e = @min(e *| 10 +| @as(i32, rest[m] - '0'), 100000);
                v = scale2(v, if (eneg) -e else e);
                k = m;
            }
        }
        return .{ .value = if (neg) -v else v, .len = i + k };
    }
    var k: usize = 0;
    var digits: usize = 0;
    while (k < rest.len and std.ascii.isDigit(rest[k])) : (k += 1) digits += 1;
    if (k < rest.len and rest[k] == '.') {
        k += 1;
        while (k < rest.len and std.ascii.isDigit(rest[k])) : (k += 1) digits += 1;
    }
    if (digits == 0) return null;
    if (k < rest.len and (rest[k] == 'e' or rest[k] == 'E')) {
        var m = k + 1;
        if (m < rest.len and (rest[m] == '+' or rest[m] == '-')) m += 1;
        if (m < rest.len and std.ascii.isDigit(rest[m])) {
            while (m < rest.len and std.ascii.isDigit(rest[m])) m += 1;
            k = m;
        }
    }
    const v = parseFloat(f80, rest[0..k]) catch 0;
    return .{ .value = if (neg) -v else v, .len = i + k };
}

test "parseFloatPrefix" {
    const t = std.testing;
    try t.expectEqual(@as(f80, 1.5), parseFloatPrefix("1.5").?.value);
    try t.expectEqual(@as(usize, 3), parseFloatPrefix("1.5abc").?.len);
    try t.expectEqual(@as(f80, 8), parseFloatPrefix("0x1p3").?.value);
    try t.expect(parseFloatPrefix("abc") == null);
    try t.expect(std.math.isInf(parseFloatPrefix("-INF").?.value));
    try t.expectEqual(@as(f80, 1000), parseFloatPrefix(" 1e3").?.value);
}

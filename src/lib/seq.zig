// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! seq — print a sequence of numbers.
//! Reference: GNU coreutils manual "seq invocation" (9.7); POSIX does not
//! specify seq.
//!
//! Two evaluation paths:
//!  * Decimal path: when FIRST, INCREMENT and LAST are fixed-point decimal
//!    numbers (an exponent is allowed) and no -f is given, values are exact
//!    scaled integers (i128), so `seq 0 0.1 0.3` includes 0.3 and there is no
//!    accumulated rounding error. Output uses %.PRECf with PRECISION from the
//!    operands (GNU manual).
//!  * Float path: -f FORMAT, hexadecimal or infinite operands. The k-th value
//!    is FIRST + k*INCREMENT in double precision (GNU uses long double, so the
//!    last digits of huge or non-representable values can differ), formatted
//!    with src/fmt_float.zig.
//! The float path computes and prints in x87 long double, as GNU does.

const std = @import("std");
const numparse = @import("../numparse.zig");
const Io = std.Io;
const common = @import("common.zig");
const Sink = @import("sink.zig").Sink;
const ff = @import("../fmt_float.zig");
const localedata = @import("../localedata.zig");

pub const Env = common.Env;

/// A decimal operand: value = mant * 10^-scale (scale may be negative).
const Dec = struct {
    mant: i128,
    scale: i32,
    inf: i2 = 0, // +1 / -1 for infinities, mant ignored
    /// Written as a zero with a minus sign, which `mant` cannot hold.
    negative_zero: bool = false,

    fn precision(d: Dec) usize {
        return @intCast(@max(d.scale, 0));
    }
};

/// Everything `run` needs besides the operands.
pub const Options = struct {
    /// printf-style floating-point FORMAT (-f); null for the default.
    format: ?[]const u8 = null,
    /// Written between numbers (-s).
    separator: []const u8 = "\n",
    /// Zero-pad to a common width (-w). The caller rejects it together with
    /// `format`; the library does not.
    equal_width: bool = false,
};

/// A problem that stops the run before any number is produced.
pub const Event = union(enum) {
    /// A width or precision beyond what C can print.
    format_too_wide,
    /// An operand is not a floating-point number.
    invalid_argument: []const u8,
    /// An operand is NaN.
    not_a_number: []const u8,
    /// INCREMENT is zero (the operand text).
    zero_increment: []const u8,
    format_ends_in_percent: []const u8,
    format_too_many_directives: []const u8,
    format_no_directive: []const u8,
    format_unknown_directive: struct { format: []const u8, conv: u8 },
    /// No longer emitted: every GNU directive is supported.
    format_unsupported_directive: struct { format: []const u8, conv: u8 },
};
pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// False when an event stopped the run (the GNU exit status is then 1).
    ok: bool,
};

pub const Error = error{ OutOfMemory, WriteFailed };

/// Print the sequence for one to three operands: LAST, FIRST LAST, or FIRST
/// INCREMENT LAST. The caller has checked the operand count (1 to 3).
pub fn run(env: Env, options: Options, operands: []const []const u8, w: *Io.Writer, observer: Observer) Error!Result {
    const nums = operands;
    const first_s: []const u8 = if (nums.len > 1) nums[0] else "1";
    const step_s: []const u8 = if (nums.len > 2) nums[1] else "1";
    const last_s: []const u8 = nums[nums.len - 1];

    // Validate every operand first so errors come out in operand order.
    const ops = [_][]const u8{ first_s, step_s, last_s };
    var vals: [3]f80 = undefined;
    var decs: [3]?Dec = undefined;
    for (ops, 0..) |t, k| {
        if (k == 1 and nums.len < 3) {
            vals[k] = 1;
            decs[k] = .{ .mant = 1, .scale = 0 };
            continue;
        }
        if (k == 0 and nums.len < 2) {
            vals[k] = 1;
            decs[k] = .{ .mant = 1, .scale = 0 };
            continue;
        }
        decs[k] = parseDecimal(t);
        vals[k] = parseFloatArg(t) orelse {
            observer.emit(.{ .invalid_argument = t });
            return .{ .ok = false };
        };
        if (std.math.isNan(vals[k])) {
            observer.emit(.{ .not_a_number = t });
            return .{ .ok = false };
        }
    }
    if (vals[1] == 0) {
        observer.emit(.{ .zero_increment = step_s });
        return .{ .ok = false };
    }

    var out = Sink.init(w);
    const sep = options.separator;
    // As in GNU: fixed places when every operand says how many (a hexadecimal
    // integer has none), else %g and no padding.
    const texts = [3][]const u8{
        if (nums.len > 1) first_s else "1",
        if (nums.len > 2) step_s else "1",
        last_s,
    };
    var known: [3]?usize = undefined;
    for (texts, &known) |t, *p| p.* = placesOf(t);
    const places: ?usize = if (known[0] != null and known[1] != null and known[2] != null) @max(known[0].?, known[1].?) else null;
    const width: usize = if (options.equal_width and places != null) equalWidth(texts[0], texts[2], places.?) else 0;
    const ok = if (options.format == null and decs[0] != null and decs[1] != null and decs[2] != null)
        decimalPath(env, observer, &out, decs[0].?, decs[1].?, decs[2].?, sep, width)
    else if (options.format == null and !options.equal_width and sep.len == 1 and places == 0 and
        vals[0] >= 0 and std.math.isFinite(vals[0]) and vals[1] > 0 and vals[1] <= 200 and @trunc(vals[1]) == vals[1] and vals[2] >= 0)
        integerStrings(env, &out, texts, vals, sep[0])
    else
        floatPath(env, observer, &out, vals, options.format, places, sep, width);
    const done = try ok;
    out.flush();
    if (out.failed) return error.WriteFailed;
    return .{ .ok = done };
}

fn isHex(t: []const u8) bool {
    return std.mem.indexOfAny(u8, t, "xX") != null;
}

/// The digits after the point an operand asks for; null if it does not say.
fn placesOf(t: []const u8) ?usize {
    if (parseDecimal(t)) |d| return d.precision();
    if (isHex(t)) return if (std.mem.indexOfScalar(u8, t, '.') != null or std.mem.indexOfScalar(u8, t, 'p') != null) null else 0;
    // Too many digits or too large an exponent for the exact form.
    const e = std.mem.indexOfAny(u8, t, "eE");
    var places: i64 = 0;
    if (std.mem.indexOfScalar(u8, t, '.')) |dot| places = @intCast((e orelse t.len) - dot - 1);
    if (e) |at| places -|= std.fmt.parseInt(i32, t[at + 1 ..], 10) catch 0;
    return @intCast(std.math.clamp(places, 0, std.math.maxInt(i32) - 1));
}

fn isDigits(t: []const u8) bool {
    return t.len > 0 and std.mem.indexOfNone(u8, t, "0123456789") == null;
}

/// Non-negative integers with a small step, beyond what `decimalPath` holds:
/// counted in decimal text, as GNU does. Operands written as plain digits are
/// used as they are; others as long double prints them.
fn integerStrings(env: Env, out: *Sink, texts: [3][]const u8, vals: [3]f80, sep: u8) Error!bool {
    var arena = std.heap.ArenaAllocator.init(env.gpa);
    defer arena.deinit();
    const gpa = arena.allocator();
    const plain = isDigits(texts[0]) and isDigits(texts[2]);
    var ends: [2][]const u8 = undefined;
    for (&ends, [2]usize{ 0, 2 }) |*end, k| {
        const text = if (plain) texts[k] else ff.formatAllocLong(gpa, .{ .conv = 'f', .precision = 0 }, vals[k]) catch return error.OutOfMemory;
        end.* = std.mem.trimStart(u8, text, "0");
        if (end.len == 0) end.* = "0";
    }
    const last: ?[]const u8 = if (std.math.isInf(vals[2])) null else ends[1];
    var number: std.ArrayList(u8) = .empty;
    try number.appendSlice(gpa, ends[0]);
    const step: u32 = @intFromFloat(vals[1]);
    var first = true;
    while (true) {
        if (last) |l| {
            const n = number.items;
            if (n.len > l.len or (n.len == l.len and std.mem.order(u8, n, l) == .gt)) break;
        }
        if (!first) out.writeByte(sep);
        first = false;
        out.write(number.items);
        if (out.failed) return true;
        var carry = step;
        var i = number.items.len;
        while (i > 0 and carry > 0) {
            i -= 1;
            carry += number.items[i] - '0';
            number.items[i] = @intCast('0' + carry % 10);
            carry /= 10;
        }
        while (carry > 0) : (carry /= 10) try number.insert(gpa, 0, @intCast('0' + carry % 10));
    }
    if (!first) out.writeByte('\n');
    return true;
}

/// The width -w takes from an operand as written (GNU's scan_arg): leading
/// zeros count. Hexadecimal and infinite operands have none.
fn writtenWidth(t: []const u8) i64 {
    if (isHex(t)) return 0;
    const value = parseFloatArg(t) orelse return 0;
    if (!std.math.isFinite(value)) return 0;
    const s = std.mem.trimStart(u8, t, " \t\n\x0b\x0c\r+");
    var width: i64 = @intCast(s.len);
    const dot = std.mem.indexOfScalar(u8, s, '.');
    const e = std.mem.indexOfAny(u8, s, "eE");
    var fraction: i64 = 0;
    if (dot) |d| {
        fraction = @intCast((e orelse s.len) -| (d + 1));
        if (fraction == 0) {
            width -= 1;
        } else if (d == 0 or !std.ascii.isDigit(s[d - 1])) width += 1;
    }
    if (e) |at| {
        var exp: i64 = std.fmt.parseInt(i32, s[at + 1 ..], 10) catch 0;
        width -= @intCast(s.len - at);
        if (exp < 0) {
            if (dot) |d| {
                if (at == d + 1) width += 1;
            } else width += 1;
            exp = -exp;
        } else {
            if (dot != null and fraction != 0 and fraction <= exp) width -= 1;
            exp -= @min(fraction, exp);
        }
        width += exp;
    }
    return width;
}

/// The common width of -w, from FIRST and LAST printed with `places` places.
fn equalWidth(first: []const u8, last: []const u8, places: usize) usize {
    const prec: i64 = @intCast(places);
    const first_places: i64 = @intCast(placesOf(first) orelse 0);
    const last_places: i64 = @intCast(placesOf(last) orelse 0);
    var a = writtenWidth(first) + (prec - first_places);
    var b = writtenWidth(last) + (prec - last_places);
    if (last_places != 0 and prec == 0) b -= 1;
    if (last_places == 0 and prec != 0) b += 1;
    if (first_places == 0 and prec != 0) a += 1;
    return @intCast(@max(a, b, 0));
}

/// Any floating-point spelling C's strtod accepts (decimal, exponent, hex,
/// inf/infinity/nan with a sign), or null.
fn parseFloatArg(text: []const u8) ?f80 {
    // strtold skips leading white space.
    const t = std.mem.trimStart(u8, text, " \t\n\x0b\x0c\r");
    if (t.len == 0) return null;
    return numparse.parseFloat(f80, t) catch null;
}

/// Parse `[+-]digits[.digits][e[+-]digits]` (at least one mantissa digit) or
/// an infinity into exact form; null for anything else (hex, nan, overflow).
fn parseDecimal(t: []const u8) ?Dec {
    var s = std.mem.trimStart(u8, t, " \t\n\x0b\x0c\r");
    var neg = false;
    if (s.len > 0 and (s[0] == '+' or s[0] == '-')) {
        neg = s[0] == '-';
        s = s[1..];
    }
    if (std.ascii.eqlIgnoreCase(s, "inf") or std.ascii.eqlIgnoreCase(s, "infinity"))
        return .{ .mant = 0, .scale = 0, .inf = if (neg) -1 else 1 };
    var mant: i128 = 0;
    var digits: usize = 0;
    var frac: i32 = 0;
    var seen_point = false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (std.ascii.isDigit(c)) {
            mant = std.math.mul(i128, mant, 10) catch return null;
            mant = std.math.add(i128, mant, c - '0') catch return null;
            digits += 1;
            if (seen_point) frac += 1;
        } else if (c == '.' and !seen_point) {
            seen_point = true;
        } else break;
    }
    if (digits == 0) return null;
    var exp: i32 = 0;
    if (i < s.len) {
        if (s[i] != 'e' and s[i] != 'E') return null;
        exp = numparse.parseInt(i32, s[i + 1 ..], 10) catch return null;
        if (@abs(exp) > 60) return null; // far outside i128 range; use the float path
    }
    return .{ .mant = if (neg) -mant else mant, .scale = frac - exp, .negative_zero = neg and mant == 0 };
}

fn pow10(n: u32) ?i128 {
    var r: i128 = 1;
    var k: u32 = 0;
    while (k < n) : (k += 1) r = std.math.mul(i128, r, 10) catch return null;
    return r;
}

/// `d` as a mantissa at the common scale `s`.
fn rescale(d: Dec, s: i32) ?i128 {
    // Zero fits at any scale, even one beyond every power of ten here.
    if (d.mant == 0) return 0;
    const shift: u32 = @intCast(s - d.scale);
    return std.math.mul(i128, d.mant, pow10(shift) orelse return null) catch null;
}

fn decimalPath(env: Env, observer: Observer, out: *Sink, first: Dec, step: Dec, last: Dec, sep: []const u8, width: usize) Error!bool {
    if (first.inf != 0 or step.inf != 0) return floatFallback(env, observer, out, first, step, last, sep, width);
    var scale: i32 = @max(@max(first.scale, step.scale), 0);
    if (last.inf == 0) scale = @max(scale, last.scale);
    const f = rescale(first, scale) orelse return floatFallback(env, observer, out, first, step, last, sep, width);
    const st = rescale(step, scale) orelse return floatFallback(env, observer, out, first, step, last, sep, width);
    const l: i128 = if (last.inf > 0) std.math.maxInt(i128) else if (last.inf < 0) std.math.minInt(i128) else rescale(last, scale) orelse return floatFallback(env, observer, out, first, step, last, sep, width);

    // Digits printed after the point: from FIRST and INCREMENT only (GNU).
    const prec: u32 = @intCast(@max(first.precision(), step.precision()));
    const shown_scale: u32 = @intCast(scale);
    // `value` is stored at `scale` digits; values reachable from FIRST and
    // STEP have at most `prec` meaningful digits, so dropping extra ones is exact.
    const drop = pow10(shown_scale - prec).?;

    // Room for one number: the point and all `prec` places, or the 39 digits
    // an i128 can have, with a sign. There is no limit to `prec`.
    const room = @max(prec, width, 39) + 42;
    const bufs = try env.gpa.alloc(u8, room);
    defer env.gpa.free(bufs);
    const b1 = bufs;

    // (A LAST with decimals leaves `f` and `st` scaled: not for this path.)
    if (!first.negative_zero and shown_scale == 0 and width == 0 and last.inf == 0 and st != 0 and fitsI64(f) and fitsI64(l) and fitsI64(st)) {
        integerPath(out, @intCast(f), @intCast(l), @intCast(st), sep);
        return true;
    }

    var x = f;
    var first_item = true;
    while (if (st > 0) x <= l else x >= l) {
        if (!first_item) out.write(sep);
        first_item = false;
        if (first.negative_zero and x == f) {
            // Only the first number keeps the sign of a "-0".
            out.write("-");
            out.write(fmtDec(b1, 0, prec, width -| 1));
        } else out.write(fmtDec(b1, @divTrunc(x, drop), prec, width));
        if (out.failed) return true;
        x = std.math.add(i128, x, st) catch break;
    }
    if (!first_item) out.writeByte('\n');
    return true;
}

fn fitsI64(v: i128) bool {
    return v >= std.math.minInt(i64) and v <= std.math.maxInt(i64);
}

/// Integers without padding: plain 64-bit arithmetic and a two-digits-at-a-
/// time formatter instead of the exact i128 decimal machinery (which divides
/// 128-bit numbers once per digit). Output is identical to the general path.
fn integerPath(out: *Sink, first: i64, last: i64, step: i64, sep: []const u8) void {
    var x = first;
    var any = false;
    var buf: [24]u8 = undefined;
    while (if (step > 0) x <= last else x >= last) {
        if (any) out.write(sep);
        any = true;
        out.write(formatI64(&buf, x));
        if (out.failed) return;
        x = std.math.add(i64, x, step) catch break;
    }
    if (any) out.writeByte('\n');
}

const digit_pairs = blk: {
    var t: [200]u8 = undefined;
    for (0..100) |i| {
        t[2 * i] = '0' + i / 10;
        t[2 * i + 1] = '0' + i % 10;
    }
    break :blk t;
};

/// Decimal text of `v`, written backwards into the end of `buf`.
fn formatI64(buf: *[24]u8, v: i64) []const u8 {
    var m: u64 = @abs(v);
    var i: usize = buf.len;
    while (m >= 100) {
        const r: usize = @intCast(m % 100);
        m /= 100;
        i -= 2;
        buf[i] = digit_pairs[2 * r];
        buf[i + 1] = digit_pairs[2 * r + 1];
    }
    if (m >= 10) {
        i -= 2;
        buf[i] = digit_pairs[2 * @as(usize, @intCast(m))];
        buf[i + 1] = digit_pairs[2 * @as(usize, @intCast(m)) + 1];
    } else {
        i -= 1;
        buf[i] = '0' + @as(u8, @intCast(m));
    }
    if (v < 0) {
        i -= 1;
        buf[i] = '-';
    }
    return buf[i..];
}

/// Format `v` (scaled by 10^prec) with `prec` decimals, zero padded to `width`.
/// `buf` must have room for the result (see decimalPath).
fn fmtDec(buf: []u8, v: i128, prec: u32, width: usize) []const u8 {
    var tmp: [39]u8 = undefined;
    var n: usize = 0;
    var m: u128 = @abs(v);
    while (m > 0) : (m /= 10) {
        tmp[n] = @intCast('0' + m % 10);
        n += 1;
    }
    // At least one digit before the point; zeros make up what `v` lacks.
    const count = @max(n, @as(usize, prec) + 1);
    var len: usize = 0;
    const neg = v < 0;
    const total = count + @intFromBool(prec > 0) + @intFromBool(neg);
    const pad = if (width > total) width - total else 0;
    if (neg) {
        buf[len] = '-';
        len += 1;
    }
    @memset(buf[len..][0..pad], '0');
    len += pad;
    // tmp holds digits least-significant first: insert the point before `prec` digits.
    var d = count;
    while (d > 0) {
        d -= 1;
        buf[len] = if (d < n) tmp[d] else '0';
        len += 1;
        if (prec > 0 and d == prec) {
            buf[len] = '.';
            len += 1;
        }
    }
    return buf[0..len];
}

fn decToFloat(d: Dec) f80 {
    if (d.inf != 0) return if (d.inf > 0) std.math.inf(f80) else -std.math.inf(f80);
    var power: f80 = 1;
    for (0..@abs(d.scale)) |_| power *= 10;
    const mant: f80 = @floatFromInt(d.mant);
    return if (d.scale < 0) mant * power else mant / power;
}

fn floatFallback(env: Env, observer: Observer, out: *Sink, first: Dec, step: Dec, last: Dec, sep: []const u8, width: usize) Error!bool {
    // As in GNU, decimal operands keep their places even when printed as
    // floating point.
    const prec = @max(first.precision(), step.precision());
    return floatPath(env, observer, out, .{ decToFloat(first), decToFloat(step), decToFloat(last) }, null, prec, sep, width);
}

const Parsed = struct { prefix: []const u8, spec: ff.Spec, suffix: []const u8, grouping: bool = false };

/// Split FORMAT around its single float conversion. Messages follow GNU seq.
fn parseFormat(observer: Observer, f: []const u8) ?Parsed {
    var i: usize = 0;
    var found: ?Parsed = null;
    var prefix_end: usize = 0;
    while (i < f.len) {
        if (f[i] != '%') {
            i += 1;
            continue;
        }
        if (i + 1 >= f.len) {
            observer.emit(.{ .format_ends_in_percent = f });
            return null;
        }
        if (f[i + 1] == '%') {
            i += 2;
            continue;
        }
        if (found != null) {
            observer.emit(.{ .format_too_many_directives = f });
            return null;
        }
        const start = i;
        i += 1;
        var spec: ff.Spec = .{};
        var grouping = false;
        while (i < f.len and std.mem.indexOfScalar(u8, "-+ #0'", f[i]) != null) : (i += 1) switch (f[i]) {
            '-' => spec.left = true,
            '+' => spec.plus = true,
            ' ' => spec.space = true,
            '#' => spec.alt = true,
            '0' => spec.zero = true,
            else => grouping = true,
        };
        var w: usize = 0;
        while (i < f.len and std.ascii.isDigit(f[i])) : (i += 1) w = w *| 10 +| (f[i] - '0');
        spec.width = w;
        if (i < f.len and f[i] == '.') {
            i += 1;
            var p: usize = 0;
            while (i < f.len and std.ascii.isDigit(f[i])) : (i += 1) p = p *| 10 +| (f[i] - '0');
            spec.precision = p;
        }
        if (i < f.len and f[i] == 'L') i += 1;
        if (i >= f.len) {
            observer.emit(.{ .format_ends_in_percent = f });
            return null;
        }
        const c = f[i];
        if (std.mem.indexOfScalar(u8, "aAeEfFgG", c) == null) {
            observer.emit(.{ .format_unknown_directive = .{ .format = f, .conv = c } });
            return null;
        }
        spec.conv = c;
        found = .{ .prefix = f[0..start], .spec = spec, .suffix = "", .grouping = grouping };
        prefix_end = i + 1;
        i += 1;
    }
    if (found) |d| if (d.spec.width >= std.math.maxInt(i32) or (d.spec.precision orelse 0) >= std.math.maxInt(i32)) {
        observer.emit(.format_too_wide);
        return null;
    };
    var p = found orelse {
        observer.emit(.{ .format_no_directive = f });
        return null;
    };
    p.suffix = f[prefix_end..];
    return p;
}

/// Write literal text from FORMAT, turning "%%" into "%".
fn writeLiteral(out: *Sink, text: []const u8) void {
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        out.writeByte(text[i]);
        if (text[i] == '%' and i + 1 < text.len and text[i + 1] == '%') i += 1;
    }
}

fn floatPath(env: Env, observer: Observer, out: *Sink, v: [3]f80, format: ?[]const u8, places: ?usize, sep: []const u8, width: usize) Error!bool {
    const first = v[0];
    const step = v[1];
    const last = v[2];
    var parsed: Parsed = undefined;
    if (format) |f| {
        parsed = parseFormat(observer, f) orelse return false;
    } else {
        var plain: ff.Spec = if (places) |n| .{ .conv = 'f', .precision = n } else .{ .conv = 'g' };
        plain.zero = width != 0;
        plain.width = width;
        parsed = .{ .prefix = "", .spec = plain, .suffix = "" };
    }
    var locale_arena = std.heap.ArenaAllocator.init(env.gpa);
    defer locale_arena.deinit();
    if (parsed.grouping) parsed.spec.group = localedata.numeric(env.io, locale_arena.allocator(), env.environ);
    var k: u64 = 0;
    var first_item = true;
    while (true) : (k += 1) {
        // Not computed for the first one: -0 + 0 is +0.
        const x = if (k == 0) first else first + @as(f80, @floatFromInt(k)) * step;
        if (if (step >= 0) x > last else x < last) break;
        if (!first_item) out.write(sep);
        first_item = false;
        writeLiteral(out, parsed.prefix);
        const s = ff.formatAllocLong(env.gpa, parsed.spec, x) catch return error.OutOfMemory;
        defer env.gpa.free(s);
        out.write(s);
        writeLiteral(out, parsed.suffix);
        if (out.failed) return true;
    }
    if (!first_item) out.writeByte('\n');
    return true;
}

test "parseDecimal" {
    const t = std.testing;
    const a = parseDecimal("1.50").?;
    try t.expectEqual(@as(i128, 150), a.mant);
    try t.expectEqual(@as(i32, 2), a.scale);
    const b = parseDecimal("1e3").?;
    try t.expectEqual(@as(i32, -3), b.scale);
    try t.expectEqual(@as(usize, 0), b.precision());
    try t.expectEqual(@as(i32, 5), parseDecimal("1e-5").?.scale);
    try t.expectEqual(@as(i128, -5), parseDecimal("-.5").?.mant);
    try t.expect(parseDecimal("0x10") == null);
    try t.expect(parseDecimal("") == null);
    try t.expect(parseDecimal("1.2.3") == null);
    try t.expectEqual(@as(i2, -1), parseDecimal("-inf").?.inf);
}

test "fmtDec" {
    var b: [64]u8 = undefined;
    try std.testing.expectEqualStrings("0.5", fmtDec(&b, 5, 1, 0));
    try std.testing.expectEqualStrings("-0.05", fmtDec(&b, -5, 2, 0));
    try std.testing.expectEqualStrings("007", fmtDec(&b, 7, 0, 3));
    try std.testing.expectEqualStrings("-07", fmtDec(&b, -7, 0, 3));
    try std.testing.expectEqualStrings("0", fmtDec(&b, 0, 0, 0));
    try std.testing.expectEqualStrings("12.30", fmtDec(&b, 1230, 2, 0));
}

test "formatI64" {
    var b: [24]u8 = undefined;
    const t = std.testing;
    try t.expectEqualStrings("0", formatI64(&b, 0));
    try t.expectEqualStrings("7", formatI64(&b, 7));
    try t.expectEqualStrings("10", formatI64(&b, 10));
    try t.expectEqualStrings("-99", formatI64(&b, -99));
    try t.expectEqualStrings("100", formatI64(&b, 100));
    try t.expectEqualStrings("123456789", formatI64(&b, 123456789));
    try t.expectEqualStrings("9223372036854775807", formatI64(&b, std.math.maxInt(i64)));
    try t.expectEqualStrings("-9223372036854775808", formatI64(&b, std.math.minInt(i64)));
}

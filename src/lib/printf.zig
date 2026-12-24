// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! printf library: format and print data the way GNU printf does.
//! References: GNU coreutils manual "printf invocation" (9.7); POSIX.1-2024
//! printf (format, escapes, argument reuse).
//!
//! Numbers are held as intmax/uintmax (integers) and f80 (floating point, the
//! x87 long double GNU uses, so 0.1 prints as 0.1L and %a shows 64 bits).
//! \u and \U escapes naming a non-ASCII character become UTF-8 in a UTF-8
//! locale and are otherwise printed back as escapes (upper-case hex), as GNU
//! does.
//!
//! Also accepted, as GNU printf does: %q, %b, \e, and the numbered forms
//! "%N$" and "*N$" (POSIX.1-2024), where each use of the format takes as many
//! arguments as the highest number or the unnumbered ones, whichever is more.

const std = @import("std");
const quote = @import("../quote.zig");
const Io = std.Io;
const common = @import("common.zig");
const Sink = @import("sink.zig").Sink;
const fmt_float = @import("../fmt_float.zig");
const numparse = @import("../numparse.zig");

pub const Env = common.Env;
const localedata = @import("../localedata.zig");
const fu = @import("fu_common.zig");
const unicode = @import("../unicode.zig");

/// A diagnostic raised while formatting. The fatal ones (`missing_hex_digits`,
/// `invalid_universal_name`, `invalid_spec`) end the run (`Result.fatal`);
/// the others only make the final status 1 (numbers) or are warnings.
pub const Event = union(enum) {
    missing_hex_digits,
    /// The hex digits of a rejected \u name.
    invalid_universal_name: []const u8,
    /// The conversion specification text, e.g. "%z".
    invalid_spec: []const u8,
    /// The argument text for each of these three.
    not_numeric: []const u8,
    partial_number: []const u8,
    number_out_of_range: []const u8,
    /// A character constant ('A) followed by more characters; the extra text.
    char_constant_extra: []const u8,
    /// The argument of a "*" width or precision beyond a C int (fatal).
    invalid_width: []const u8,
    invalid_precision: []const u8,
    /// A conversion asked for more than C can print at once; it was left out.
    /// Sent once, at the end.
    field_too_wide,
};
pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// 0, or 1 when an argument was not a clean number (or a fatal event).
    status: u8 = 0,
    /// A fatal event ended the run early (the GNU exit status is 1).
    fatal: bool = false,
    /// The format used no arguments but some were given: the first of them
    /// (GNU warns "ignoring excess arguments, starting with ...").
    excess_argument: ?[]const u8 = null,
};

pub const Error = error{ OutOfMemory, WriteFailed };

const State = struct {
    env: Env,
    locale_arena: std.heap.ArenaAllocator,
    numeric_read: bool = false,
    numeric_locale: ?localedata.Numeric = null,
    observer: Observer,
    out: *Sink,
    args: []const []const u8,
    /// The argument the next unnumbered conversion takes.
    next: usize = 0,
    /// Where this use of the format began; numbers count from here.
    pass_start: usize = 0,
    /// One past the last argument a numbered conversion named.
    numbered_end: usize = 0,
    status: u8 = 0,
    stop: bool = false, // \c seen
    used_any: bool = false,
    oom: bool = false,
    too_wide: bool = false,

    /// The locale's number conventions, read when first asked for.
    fn numeric(s: *State) ?localedata.Numeric {
        if (!s.numeric_read) {
            s.numeric_read = true;
            s.numeric_locale = localedata.numeric(s.env.io, s.locale_arena.allocator(), s.env.environ);
        }
        return s.numeric_locale;
    }

    /// The argument numbered `n` (from 1), or else the next unnumbered one.
    fn index(s: *const State, n: ?usize) usize {
        return if (n) |k| s.pass_start +| (k - 1) else s.next;
    }

    fn peekArg(s: *const State, n: ?usize) []const u8 {
        const i = s.index(n);
        return if (i < s.args.len) s.args[i] else "";
    }

    fn nextArg(s: *State, n: ?usize) ?[]const u8 {
        s.used_any = true;
        const i = s.index(n);
        if (n != null) {
            s.numbered_end = @max(s.numbered_end, i +| 1);
        } else if (i < s.args.len) s.next += 1;
        return if (i < s.args.len) s.args[i] else null;
    }
};

/// Format `args` according to `format` and write the result to `w`. The format
/// is reused while arguments remain (and a pass consumed some). Output already
/// produced is flushed to `w` before returning, also after a fatal event.
pub fn run(env: Env, format: []const u8, args: []const []const u8, w: *Io.Writer, observer: Observer) Error!Result {
    var out = Sink.init(w);
    var st: State = .{ .env = env, .observer = observer, .out = &out, .args = args, .locale_arena = std.heap.ArenaAllocator.init(env.gpa) };
    defer st.locale_arena.deinit();
    var result: Result = .{};
    while (true) {
        const before = st.next;
        st.pass_start = before;
        st.numbered_end = before;
        st.used_any = false;
        if (!pass(&st, format)) {
            out.flush();
            if (st.oom) return error.OutOfMemory;
            result.fatal = true;
            result.status = 1;
            return result;
        }
        if (st.stop) break;
        st.next = @min(@max(st.next, st.numbered_end), st.args.len);
        if (st.next == before) {
            if (st.args.len > 0 and !st.used_any) result.excess_argument = st.args[0];
            break;
        }
        if (st.next >= st.args.len) break;
    }
    out.flush();
    if (out.failed) return error.WriteFailed;
    if (st.too_wide) {
        observer.emit(.field_too_wide);
        st.status = 1;
    }
    result.status = st.status;
    return result;
}

/// One pass over the format. Returns false after a fatal error.
fn pass(st: *State, format: []const u8) bool {
    var i: usize = 0;
    while (i < format.len) {
        const c = format[i];
        if (c == '\\') {
            i += escape(st, format, i, false) orelse return false;
            if (st.stop) return true;
            continue;
        }
        if (c != '%') {
            st.out.writeByte(c);
            i += 1;
            continue;
        }
        i += conversion(st, format, i) orelse return false;
        if (st.stop) return true;
    }
    return true;
}

fn hexVal(c: u8) ?u8 {
    return std.fmt.charToDigit(c, 16) catch null;
}

/// Interpret the backslash sequence at `s[i..]` (s[i] == '\\'). Returns its
/// length in `s`, or null after a fatal error. `in_b` selects the %b rules
/// (an octal escape needs a leading 0 there; \c stops all output).
fn escape(st: *State, s: []const u8, i: usize, in_b: bool) ?usize {
    const out = st.out;
    if (i + 1 >= s.len) {
        out.writeByte('\\');
        return 1;
    }
    const c = s[i + 1];
    switch (c) {
        '\\' => out.writeByte('\\'),
        '"' => out.writeByte('"'),
        'a' => out.writeByte(7),
        'b' => out.writeByte(8),
        'e' => out.writeByte(27),
        'f' => out.writeByte(12),
        'n' => out.writeByte('\n'),
        'r' => out.writeByte('\r'),
        't' => out.writeByte('\t'),
        'v' => out.writeByte(11),
        'c' => {
            st.stop = true;
            return 2;
        },
        '0'...'7' => {
            // %b: \0NNN (up to three digits after the 0); format: \NNN.
            var j = i + 1;
            var digits: usize = 0;
            var v: u32 = 0;
            if (in_b and c == '0') j += 1;
            const max: usize = 3;
            while (j < s.len and digits < max and s[j] >= '0' and s[j] <= '7') : (j += 1) {
                v = v * 8 + (s[j] - '0');
                digits += 1;
            }
            out.writeByte(@truncate(v));
            return j - i;
        },
        'x' => {
            var j = i + 2;
            var v: u32 = 0;
            var n: usize = 0;
            while (j < s.len and n < 2) : (j += 1) {
                const d = hexVal(s[j]) orelse break;
                v = v * 16 + d;
                n += 1;
            }
            if (n == 0) {
                st.observer.emit(.missing_hex_digits);
                return null;
            }
            out.writeByte(@truncate(v));
            return j - i;
        },
        'u', 'U' => {
            const want: usize = if (c == 'u') 4 else 8;
            var j = i + 2;
            var v: u32 = 0;
            var n: usize = 0;
            while (j < s.len and n < want) : (j += 1) {
                const d = hexVal(s[j]) orelse break;
                v = v *% 16 +% d;
                n += 1;
            }
            if (n < want) {
                st.observer.emit(.missing_hex_digits);
                return null;
            }
            // Surrogates name no character. The observer gets the digits;
            // their number (4 or 8) says whether it was \u or \U.
            if (v >= 0xD800 and v <= 0xDFFF) {
                st.observer.emit(.{ .invalid_universal_name = s[i + 2 .. j] });
                return null;
            }
            var utf8: [4]u8 = undefined;
            if (v < 0x80) {
                out.writeByte(@intCast(v));
            } else if (v <= 0x10FFFF and fu.localeIsUtf8(st.env)) {
                const len = std.unicode.utf8Encode(@intCast(v), &utf8) catch unreachable;
                out.write(utf8[0..len]);
            } else if (v <= 0xFFFF) {
                out.print("\\u{X:0>4}", .{v});
            } else out.print("\\U{X:0>8}", .{v});
            return j - i;
        },
        else => {
            out.writeByte('\\');
            out.writeByte(c);
        },
    }
    return 2;
}

/// C's printf counts what it prints in an int: no field can reach this.
const field_limit = std.math.maxInt(i32);

const Spec = struct {
    left: bool = false,
    plus: bool = false,
    space: bool = false,
    alt: bool = false,
    zero: bool = false,
    quote: bool = false, // the ' flag
    /// glibc's I flag (the locale's digits). Accepted; digits stay ASCII.
    locale_digits: bool = false,
    width: usize = 0,
    precision: ?usize = null,
};

/// Handle the conversion at `f[i..]` (f[i] == '%'); returns its length.
fn conversion(st: *State, f: []const u8, i: usize) ?usize {
    var j = i + 1;
    var sp: Spec = .{};
    const value_at = numbered(f, &j);
    while (j < f.len) : (j += 1) switch (f[j]) {
        '-' => sp.left = true,
        '+' => sp.plus = true,
        ' ' => sp.space = true,
        '#' => sp.alt = true,
        '0' => sp.zero = true,
        '\'' => sp.quote = true,
        'I' => sp.locale_digits = true,
        else => break,
    };
    // Width.
    if (j < f.len and f[j] == '*') {
        j += 1;
        const at = numbered(f, &j);
        const text = st.peekArg(at);
        const w = intArg(st, at);
        if (w < std.math.minInt(i32) or w > std.math.maxInt(i32)) {
            st.observer.emit(.{ .invalid_width = text });
            return null;
        }
        if (w < 0) sp.left = true;
        sp.width = @intCast(@abs(w));
    } else {
        while (j < f.len and std.ascii.isDigit(f[j])) : (j += 1) sp.width = sp.width *| 10 +| (f[j] - '0');
    }
    // Precision.
    if (j < f.len and f[j] == '.') {
        j += 1;
        if (j < f.len and f[j] == '*') {
            j += 1;
            const at = numbered(f, &j);
            const text = st.peekArg(at);
            const p = intArg(st, at);
            if (p > std.math.maxInt(i32)) {
                st.observer.emit(.{ .invalid_precision = text });
                return null;
            }
            sp.precision = if (p < 0) null else @intCast(p);
        } else {
            var p: usize = 0;
            while (j < f.len and std.ascii.isDigit(f[j])) : (j += 1) p = p *| 10 +| (f[j] - '0');
            sp.precision = p;
        }
    }
    // Length modifiers are ignored, except that %b and %q take none.
    const before_length = j;
    while (j < f.len and std.mem.indexOfScalar(u8, "hlLjzt", f[j]) != null) j += 1;
    const has_length = j != before_length;
    if (j >= f.len) {
        st.observer.emit(.{ .invalid_spec = f[i..] });
        return null;
    }
    const conv = f[j];
    j += 1;
    if (!flagsAllowed(conv, sp) or (has_length and (conv == 'b' or conv == 'q'))) return invalidSpec(st, f[i..j]);
    // The precision of %s only limits what is taken from the argument.
    if (std.mem.indexOfScalar(u8, "diouxXeEfFgGaAcs", conv) != null and
        (sp.width >= field_limit or (conv != 's' and (sp.precision orelse 0) >= field_limit)))
    {
        _ = st.nextArg(value_at);
        st.too_wide = true;
        return j - i;
    }
    switch (conv) {
        '%' => {
            if (j - i != 2) {
                st.observer.emit(.{ .invalid_spec = f[i..j] });
                return null;
            }
            st.out.writeByte('%');
        },
        's' => {
            const a = st.nextArg(value_at) orelse "";
            const text = if (sp.precision) |p| a[0..@min(p, a.len)] else a;
            pad(st, text, sp);
        },
        'c' => {
            const a = st.nextArg(value_at) orelse "";
            pad(st, if (a.len == 0) "\x00" else a[0..1], sp);
        },
        'b' => {
            if (hasModifiers(sp)) return invalidSpec(st, f[i..j]);
            const a = st.nextArg(value_at) orelse "";
            if (!bArg(st, a)) return null;
        },
        'q' => {
            if (hasModifiers(sp)) return invalidSpec(st, f[i..j]);
            const a = st.nextArg(value_at) orelse "";
            // The result goes back to a shell: it must never be cut short.
            var quoted: std.Io.Writer.Allocating = .init(st.env.gpa);
            defer quoted.deinit();
            quoteShell(&quoted.writer, a, fu.localeIsUtf8(st.env)) catch {
                st.oom = true; // the only way this writer fails
                return null;
            };
            pad(st, quoted.written(), sp);
        },
        'd', 'i' => {
            const v = intArg(st, value_at);
            fmtSigned(st, v, sp);
        },
        'o', 'u', 'x', 'X' => {
            const v = uintArg(st, value_at);
            fmtUnsigned(st, v, conv, sp);
        },
        'e', 'E', 'f', 'F', 'g', 'G', 'a', 'A' => {
            const v = floatArg(st, value_at);
            const s = fmt_float.formatAllocLong(st.env.gpa, .{ .left = sp.left, .plus = sp.plus, .space = sp.space, .alt = sp.alt, .zero = sp.zero, .width = sp.width, .precision = sp.precision, .conv = conv, .group = if (sp.quote) st.numeric() else null }, v) catch {
                st.oom = true;
                return null;
            };
            defer st.env.gpa.free(s);
            st.out.write(s);
        },
        else => {
            st.observer.emit(.{ .invalid_spec = f[i..j] });
            return null;
        },
    }
    return j - i;
}

/// The N of "N$" at `f[j.*..]`, stepping `j` past it; null (and `j` kept)
/// when there is none. "0$" is not a number.
fn numbered(f: []const u8, j: *usize) ?usize {
    var k = j.*;
    var n: usize = 0;
    while (k < f.len and std.ascii.isDigit(f[k])) : (k += 1) n = n *| 10 +| (f[k] - '0');
    if (n == 0 or k >= f.len or f[k] != '$') return null;
    j.* = k + 1;
    return n;
}

fn pad(st: *State, text: []const u8, sp: Spec) void {
    const fill = if (sp.width > text.len) sp.width - text.len else 0;
    if (!sp.left) for (0..fill) |_| st.out.writeByte(' ');
    st.out.write(text);
    if (sp.left) for (0..fill) |_| st.out.writeByte(' ');
}

/// %b: the argument with backslash escapes; \c ends all output.
fn bArg(st: *State, a: []const u8) bool {
    var i: usize = 0;
    while (i < a.len) {
        if (a[i] == '\\') {
            i += escape(st, a, i, true) orelse return false;
            if (st.stop) return true;
        } else {
            st.out.writeByte(a[i]);
            i += 1;
        }
    }
    return true;
}

/// Which flags GNU accepts with which conversion (found by probing 9.7):
/// d i u: - + space 0 '   o x X e E a A: - + space # 0   f F g G: all but none
/// missing   c s: - + space only; c takes no precision.
fn flagsAllowed(conv: u8, sp: Spec) bool {
    if (sp.locale_digits and std.mem.indexOfScalar(u8, "diufFgG", conv) == null) return false;
    switch (conv) {
        'd', 'i', 'u' => return !sp.alt,
        'o', 'x', 'X', 'e', 'E', 'a', 'A' => return !sp.quote,
        'f', 'F', 'g', 'G' => return true,
        'c' => return !sp.alt and !sp.zero and !sp.quote and sp.precision == null,
        's' => return !sp.alt and !sp.zero and !sp.quote,
        else => return true,
    }
}

fn hasModifiers(sp: Spec) bool {
    return sp.left or sp.plus or sp.space or sp.alt or sp.zero or sp.quote or sp.locale_digits or sp.width != 0 or sp.precision != null;
}

fn invalidSpec(st: *State, text: []const u8) ?usize {
    st.observer.emit(.{ .invalid_spec = text });
    return null;
}

/// Shell quoting as printf %q: plain when safe, '...' or $'...' otherwise
/// (GNU shell-escape quoting, the rules of `quote.Quoted` without ':').
fn quoteShell(w: *std.Io.Writer, name: []const u8, utf8: bool) !void {
    return quote.Quoted.format(.{ .name = name, .colon = false, .utf8 = utf8 }, w);
}

// ------------------------------------------------------------ numeric args

fn reportNumber(st: *State, text: []const u8, what: enum { none, not_numeric, partial, range }) void {
    switch (what) {
        .none => {},
        .not_numeric => st.observer.emit(.{ .not_numeric = text }),
        .partial => st.observer.emit(.{ .partial_number = text }),
        .range => st.observer.emit(.{ .number_out_of_range = text }),
    }
    if (what != .none) st.status = 1;
}

/// Next argument as intmax_t (width/precision arguments pass `silent`).
fn intArg(st: *State, n: ?usize) i64 {
    const a = st.nextArg(n) orelse return 0;
    if (a.len >= 2 and (a[0] == '\'' or a[0] == '"')) {
        return @intCast(charConstant(st, a));
    }
    return parseInteger(st, a, true);
}

fn uintArg(st: *State, n: ?usize) u64 {
    const a = st.nextArg(n) orelse return 0;
    if (a.len >= 2 and (a[0] == '\'' or a[0] == '"')) {
        return charConstant(st, a);
    }
    return @bitCast(parseInteger(st, a, false));
}

/// "'AB": the value is that of 'A'; the rest is ignored with a warning. In a
/// UTF-8 locale 'A' is a character, otherwise a byte.
fn charConstant(st: *State, a: []const u8) u32 {
    var value: u32 = a[1];
    var len: usize = 1;
    if (fu.localeIsUtf8(st.env)) {
        const d = unicode.decode(a, 1);
        if (d.valid) {
            value = d.cp;
            len = d.len;
        }
    }
    if (a.len > 1 + len) st.observer.emit(.{ .char_constant_extra = a[1 + len ..] });
    return value;
}

/// strtoimax / strtoumax with base detection, as GNU printf does.
fn parseInteger(st: *State, a: []const u8, signed: bool) i64 {
    var i: usize = 0;
    while (i < a.len and (a[i] == ' ' or (a[i] >= '\t' and a[i] <= '\r'))) i += 1;
    var neg = false;
    if (i < a.len and (a[i] == '+' or a[i] == '-')) {
        neg = a[i] == '-';
        i += 1;
    }
    var base: u8 = 10;
    if (i + 1 < a.len and a[i] == '0' and (a[i + 1] == 'x' or a[i + 1] == 'X') and i + 2 < a.len and std.ascii.isHex(a[i + 2])) {
        base = 16;
        i += 2;
    } else if (i + 2 < a.len and a[i] == '0' and (a[i + 1] == 'b' or a[i + 1] == 'B') and (a[i + 2] == '0' or a[i + 2] == '1')) {
        base = 2;
        i += 2;
    } else if (i < a.len and a[i] == '0') base = 8;
    const start = i;
    var v: u128 = 0;
    var over = false;
    while (i < a.len) : (i += 1) {
        const d = std.fmt.charToDigit(a[i], base) catch break;
        v = v * base + d;
        if (v > std.math.maxInt(u64) * 2) {
            over = true;
            v = std.math.maxInt(u64) * 2;
        }
    }
    if (i == start and base != 8) {
        reportNumber(st, a, .not_numeric);
        return 0;
    }
    if (i == start and base == 8) {
        // lone "0" handled by the loop; an empty digit run here is "0" itself
    }
    var result: i64 = undefined;
    var range = over;
    if (signed) {
        if (neg) {
            if (v > @as(u128, 1) << 63) {
                result = std.math.minInt(i64);
                range = true;
            } else result = @intCast(-@as(i128, @intCast(v)));
        } else if (v > std.math.maxInt(i64)) {
            result = std.math.maxInt(i64);
            range = true;
        } else result = @intCast(v);
    } else {
        // strtoumax: a minus sign negates modulo 2^64.
        if (v > std.math.maxInt(u64)) {
            result = -1;
            range = true;
        } else {
            const u: u64 = @intCast(v);
            result = @bitCast(if (neg) 0 -% u else u);
        }
    }
    if (range) {
        reportNumber(st, a, .range);
    } else if (i < a.len) reportNumber(st, a, .partial);
    return result;
}

fn floatArg(st: *State, n: ?usize) f80 {
    const a = st.nextArg(n) orelse return 0;
    if (a.len >= 2 and (a[0] == '\'' or a[0] == '"')) {
        return @as(f80, @floatFromInt(charConstant(st, a)));
    }
    const p = numparse.parseFloatPrefix(a) orelse {
        reportNumber(st, a, .not_numeric);
        return 0;
    };
    if (outOfRange(a[0..p.len], p.value)) {
        reportNumber(st, a, .range);
    } else if (p.len < a.len) reportNumber(st, a, .partial);
    return p.value;
}

/// What strtold calls ERANGE: a finite number that became infinite, one that
/// vanished, or a decimal one that only a denormal (inexactly) holds.
fn outOfRange(text: []const u8, v: f80) bool {
    if (@abs(v) >= std.math.floatMin(f80) and !std.math.isInf(v)) return false;
    if (std.mem.indexOfAny(u8, text, "nN") != null) return false; // inf, nan
    const hex = std.mem.indexOfAny(u8, text, "xX") != null;
    if (std.math.isInf(v)) return true;
    if (v != 0) return !hex;
    // Only the digits before the exponent say whether the number was zero.
    const end = std.mem.indexOfAny(u8, text, if (hex) "pP" else "eE") orelse text.len;
    const nonzero: []const u8 = if (hex) "123456789abcdefABCDEF" else "123456789";
    const digits = if (hex) text[std.mem.indexOfAny(u8, text, "xX").? + 1 .. end] else text[0..end];
    return std.mem.indexOfAny(u8, digits, nonzero) != null;
}

// ------------------------------------------------------- integer formatting

fn fmtSigned(st: *State, v: i64, sp: Spec) void {
    var digits: [32]u8 = undefined;
    const neg = v < 0;
    const mag: u64 = if (neg) @intCast(-@as(i128, v)) else @intCast(v);
    const text = std.fmt.bufPrint(&digits, "{d}", .{mag}) catch unreachable;
    const sign: []const u8 = if (neg) "-" else if (sp.plus) "+" else if (sp.space) " " else "";
    emitGrouped(st, sign, text, sp, mag == 0);
}

fn fmtUnsigned(st: *State, v: u64, conv: u8, sp: Spec) void {
    var digits: [80]u8 = undefined;
    const text = switch (conv) {
        'o' => std.fmt.bufPrint(&digits, "{o}", .{v}) catch unreachable,
        'x' => std.fmt.bufPrint(&digits, "{x}", .{v}) catch unreachable,
        'X' => std.fmt.bufPrint(&digits, "{X}", .{v}) catch unreachable,
        else => std.fmt.bufPrint(&digits, "{d}", .{v}) catch unreachable,
    };
    var prefix: []const u8 = "";
    if (sp.alt and v != 0) {
        if (conv == 'x') prefix = "0x";
        if (conv == 'X') prefix = "0X";
    }
    // "#o" forces a leading zero unless the output starts with one anyway: as
    // padding to the precision, or as the digit of 0, which precision 0 drops.
    if (sp.alt and conv == 'o') {
        const precision = sp.precision;
        const starts_with_zero = if (v == 0)
            precision == null or precision.? > 0
        else
            precision != null and precision.? > text.len;
        if (!starts_with_zero) prefix = "0";
    }
    if (conv == 'u') return emitGrouped(st, "", text, sp, v == 0);
    emitNumber(st, "", prefix, text, sp, v == 0);
}

/// Sign, prefix and digits with precision (minimum digits) and width.
/// A decimal integer, with the locale's separators for the ' flag.
fn emitGrouped(st: *State, sign: []const u8, digits: []const u8, sp: Spec, is_zero: bool) void {
    if (sp.quote) if (st.numeric()) |locale| {
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(st.env.gpa);
        // A precision counts digits, not separators.
        if (sp.precision) |p| if (p > digits.len) out.appendNTimes(st.env.gpa, '0', p - digits.len) catch {};
        if (locale.writeGrouped(&out, st.env.gpa, digits)) |_| return emitNumber(st, sign, "", out.items, sp, is_zero) else |_| {}
    };
    emitNumber(st, sign, "", digits, sp, is_zero);
}

fn emitNumber(st: *State, sign: []const u8, prefix: []const u8, digits: []const u8, sp: Spec, is_zero: bool) void {
    var body_digits = digits;
    var zero_digits: usize = 0;
    if (sp.precision) |p| {
        if (p == 0 and is_zero) body_digits = "";
        if (p > body_digits.len) zero_digits = p - body_digits.len;
    }
    const len = sign.len + prefix.len + zero_digits + body_digits.len;
    var fill: usize = if (sp.width > len) sp.width - len else 0;
    const zero_pad = sp.zero and !sp.left and sp.precision == null;
    if (!sp.left and !zero_pad) for (0..fill) |_| st.out.writeByte(' ');
    st.out.write(sign);
    st.out.write(prefix);
    if (zero_pad) {
        for (0..fill) |_| st.out.writeByte('0');
        fill = 0;
    }
    for (0..zero_digits) |_| st.out.writeByte('0');
    st.out.write(body_digits);
    if (sp.left) for (0..fill) |_| st.out.writeByte(' ');
}


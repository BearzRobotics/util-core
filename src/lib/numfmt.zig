// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! numfmt: read numbers with unit suffixes, rescale them and print them again.
//!
//! Written from the GNU coreutils manual ("numfmt invocation"), POSIX printf
//! for the directive, and the observed behaviour of the installed program and
//! of the previous build of this command.

const std = @import("std");
const common = @import("common.zig");
const fmt_float = @import("../fmt_float.zig");
const json = @import("../json.zig");
const localedata = @import("../localedata.zig");
const unicode = @import("../unicode.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Env = common.Env;

pub const Scale = enum {
    none,
    auto,
    si,
    iec,
    iec_i,
};

pub const Round = enum {
    up,
    down,
    from_zero,
    towards_zero,
    nearest,
};

pub const Inval = enum {
    abort,
    fail,
    warn,
    ignore,
};

/// Outcome of parsing one number with an optional unit suffix.
pub const Sse = enum {
    ok,
    precision_loss,
    overflow,
    invalid_number,
    forbidden_suffix,
    invalid_suffix,
    missing_i,
};

/// An inclusive range of field numbers (1-based).
pub const Range = struct {
    lo: u64,
    hi: u64,
};

pub const Options = struct {
    /// Scale of the input (--from) and of the output (--to).
    scale_from: Scale = .none,
    scale_to: Scale = .none,
    round: Round = .from_zero,
    /// What to do with an input that is not a number (--invalid).
    invalid: Inval = .abort,
    /// Suffix to strip from the input and add to the output (--suffix).
    suffix: ?[]const u8 = null,
    /// Written between a number and its unit, and accepted there on input
    unit_separator: ?[]const u8 = null,
    /// --from-unit and --to-unit multipliers.
    from_unit: u64 = 1,
    to_unit: u64 = 1,
    /// Set by --grouping or a ' flag in the format; no effect in the C locale.
    grouping: bool = false,
    /// --padding; negative pads on the right. Zero: none (or automatic).
    padding_width: i64 = 0,
    /// Width of a `%0N` format.
    zero_padding_width: usize = 0,
    /// Digits after the point (from the format); -1: derived from the input.
    user_precision: i64 = -1,
    /// Literal text before and after the number from --format. `applyFormat`
    /// sets these as slices of the format string, which must outlive the run.
    format_prefix: ?[]const u8 = null,
    format_suffix: ?[]const u8 = null,
    /// Field delimiter (-d); null: runs of blanks.
    delimiter: ?u8 = null,
    /// Line terminator (-z gives 0).
    line_delim: u8 = '\n',
    /// Leading lines passed through unchanged (--header).
    header: u64 = 0,
    /// Emit the --debug diagnostics.
    debug: bool = false,
    /// Fields to convert (--field), sorted and merged; null: field 1 only.
    fields: ?[]const Range = null,
    /// Extension (decision 0003): one JSON object per converted field
    /// (`input`, `output`, `value`) instead of the converted lines. Header
    /// lines and fields that are not converted are not written.
    json: bool = false,
};

/// Diagnostics. Each is a problem with one input; `aborted` runs stop after
/// the first one that is not suppressed.
pub const Event = union(enum) {
    /// The number could not be parsed; `kind` is never `.ok` or `.precision_loss`.
    bad_number: struct { kind: Sse, input: []const u8 },
    /// Parsed, but followed by `rest`.
    invalid_suffix_in_input: struct { input: []const u8, rest: []const u8 },
    /// --debug: more digits than long double holds.
    precision_loss: []const u8,
    /// The value and the precision are too large to print without --to.
    too_large_with_precision: struct { value: []const u8, precision: usize },
    too_large: []const u8,
    /// Beyond 999Q.
    too_large_for_scale: []const u8,
    /// --debug, with --header and command-line operands.
    header_ignored,
    /// --debug: the format's padding replaced --padding.
    padding_overridden,
    /// --debug: at the end, some input numbers were invalid.
    some_failed,
};

pub const Observer = common.Observer(Event);

pub const Result = struct {
    /// `--invalid=abort` met a bad number and the run stopped there.
    aborted: bool = false,
    /// Every number converted.
    valid: bool = true,
};

pub const Input = union(enum) {
    /// One line per operand.
    operands: []const []const u8,
    /// Everything readable from the reader, split into lines.
    reader: *Io.Reader,
};

pub const Error = error{ OutOfMemory, WriteFailed, ReadFailed };

// ---------------------------------------------------------------------------
// Units

/// The prefixes in order of magnitude; the index plus one is the power.
const prefixes = "KMGTPEZYRQ";
/// Digits that can be read at all, and digits an x87 long double holds.
const max_digits = 33;
const exact_digits = 18;

fn prefixPower(c: u8) ?u8 {
    const letter = if (c == 'k') 'K' else c;
    const at = std.mem.findScalar(u8, prefixes, letter) orelse return null;
    return @intCast(at + 1);
}

fn raise(base: f80, power: usize) f80 {
    var v: f80 = 1;
    for (0..power) |_| v *= base;
    return v;
}

/// A --from-unit or --to-unit size: digits, a prefix (with `i` for powers of
/// 1024), or both. Null when it is none of those, zero, or beyond 64 bits.
pub fn parseUnit(text: []const u8) ?u64 {
    var i: usize = 0;
    while (i < text.len and std.ascii.isDigit(text[i])) i += 1;
    var value: u64 = 1;
    if (i > 0) value = std.fmt.parseInt(u64, text[0..i], 10) catch return null;
    if (i < text.len) {
        const power = prefixPower(text[i]) orelse return null;
        i += 1;
        var base: u64 = 1000;
        if (i < text.len and text[i] == 'i') {
            base = 1024;
            i += 1;
        }
        if (i != text.len) return null;
        for (0..power) |_| value = std.math.mul(u64, value, base) catch return null;
    } else if (i == 0) return null;
    return if (value == 0) null else value;
}

// ---------------------------------------------------------------------------
// --field

/// What was wrong with a --field list.
pub const FieldsProblem = struct {
    kind: Kind = .out_of_memory,
    /// The offending text, for `too_large` and `invalid_value`.
    text: []const u8 = "",

    pub const Kind = enum { invalid_range, from_one, decreasing, too_large, invalid_value, missing_list, out_of_memory };
};

fn rangeBefore(_: void, a: Range, b: Range) bool {
    return a.lo < b.lo;
}

/// cut-style field list (`N`, `N-`, `N-M`, `-M`, `-`, separated by commas or
/// blanks). Returns the sorted, merged ranges (caller frees), or null with
/// `problem` filled in.
pub fn parseFields(gpa: Allocator, spec: []const u8, problem: *FieldsProblem) ?[]Range {
    var list: std.ArrayList(Range) = .empty;
    defer list.deinit(gpa);
    scanFields(gpa, spec, &list, problem) catch return null;

    std.mem.sort(Range, list.items, {}, rangeBefore);
    var kept: usize = 0;
    for (list.items) |r| {
        if (kept > 0 and r.lo <= list.items[kept - 1].hi) {
            list.items[kept - 1].hi = @max(list.items[kept - 1].hi, r.hi);
        } else {
            list.items[kept] = r;
            kept += 1;
        }
    }
    list.shrinkRetainingCapacity(kept);
    return list.toOwnedSlice(gpa) catch {
        problem.* = .{ .kind = .out_of_memory };
        return null;
    };
}

fn scanFields(gpa: Allocator, spec: []const u8, list: *std.ArrayList(Range), problem: *FieldsProblem) error{Bad}!void {
    const fail = struct {
        fn with(p: *FieldsProblem, kind: FieldsProblem.Kind, text: []const u8) error{Bad} {
            p.* = .{ .kind = kind, .text = text };
            return error.Bad;
        }
    }.with;

    var first: ?u64 = null;
    var last: ?u64 = null;
    var number: u64 = 0;
    var have_number = false;
    var number_start: usize = 0;
    var dashed = false;

    var i: usize = 0;
    while (true) : (i += 1) {
        const c: u8 = if (i < spec.len) spec[i] else 0;
        const end = i >= spec.len or c == ',' or c == ' ' or c == '\t';
        if (std.ascii.isDigit(c) and i < spec.len) {
            if (!have_number) number_start = i;
            have_number = true;
            const grown = std.math.mul(u64, number, 10) catch null;
            const next = if (grown) |g| std.math.add(u64, g, c - '0') catch null else null;
            // The largest value is reserved to mean "to the end".
            if (next == null or next.? == std.math.maxInt(u64)) {
                var stop = i;
                while (stop < spec.len and std.ascii.isDigit(spec[stop])) stop += 1;
                return fail(problem, .too_large, spec[number_start..stop]);
            }
            number = next.?;
        } else if (c == '-' and i < spec.len) {
            if (dashed) return fail(problem, .invalid_range, "");
            dashed = true;
            if (have_number) {
                if (number == 0) return fail(problem, .from_one, "");
                first = number;
            }
            number = 0;
            have_number = false;
        } else if (end) {
            if (dashed) {
                if (have_number) last = number;
                const lo = first orelse 1;
                const hi = last orelse std.math.maxInt(u64);
                if (hi < lo) return fail(problem, .decreasing, "");
                list.append(gpa, .{ .lo = lo, .hi = hi }) catch return fail(problem, .out_of_memory, "");
            } else {
                if (number == 0) return fail(problem, .from_one, "");
                list.append(gpa, .{ .lo = number, .hi = number }) catch return fail(problem, .out_of_memory, "");
            }
            if (i >= spec.len) break;
            first = null;
            last = null;
            number = 0;
            have_number = false;
            dashed = false;
        } else {
            return fail(problem, .invalid_value, spec[i..]);
        }
    }
}

// ---------------------------------------------------------------------------
// --format

/// Why a --format string was rejected.
pub const FormatError = error{ NoDirective, EndsInPercent, InvalidPrecision, InvalidDirective, TooManyDirectives };

/// Index of the next `%` that is not half of a `%%`.
fn directiveAt(s: []const u8) ?usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] != '%') continue;
        if (i + 1 < s.len and s[i + 1] == '%') i += 1 else return i;
    }
    return null;
}

/// Parse a --format string (`%[0]['][-][N][.][N]f` with literal text around
/// it) and apply it to `o`: the literal prefix and suffix (slices of `fmt`,
/// which must outlive the run), padding, zero padding, precision and grouping.
pub fn applyFormat(o: *Options, fmt: []const u8, observer: Observer) FormatError!void {
    const percent = directiveAt(fmt) orelse return error.NoDirective;
    var i = percent + 1;

    var zero = false;
    var grouping = false;
    while (i < fmt.len) : (i += 1) switch (fmt[i]) {
        ' ' => {},
        '\'' => grouping = true,
        '0' => zero = true,
        else => break,
    };

    var width: i64 = 0;
    {
        var j = i;
        var negative = false;
        if (j < fmt.len and (fmt[j] == '+' or fmt[j] == '-')) {
            negative = fmt[j] == '-';
            j += 1;
        }
        const digits = j;
        var magnitude: i64 = 0;
        while (j < fmt.len and std.ascii.isDigit(fmt[j])) : (j += 1)
            magnitude = magnitude *| 10 +| (fmt[j] - '0');
        // A sign with no digits is left for the directive check to refuse.
        if (j > digits) {
            i = j;
            width = if (negative) -magnitude else magnitude;
        }
    }
    // Said as soon as the width is read, before the rest is checked.
    const padding = width != 0 and !(zero and width > 0);
    if (padding and o.padding_width != 0 and o.debug) observer.emit(.padding_overridden);
    if (i >= fmt.len) return error.EndsInPercent;

    var precision: i64 = -1;
    if (fmt[i] == '.') {
        i += 1;
        if (i < fmt.len and std.mem.findScalar(u8, " \t+", fmt[i]) != null) return error.InvalidPrecision;
        // "-0" and a bare "-" are no precision at all; below zero is refused.
        const negative = i < fmt.len and fmt[i] == '-';
        if (negative) i += 1;
        precision = 0;
        while (i < fmt.len and std.ascii.isDigit(fmt[i])) : (i += 1) {
            precision = std.math.mul(i64, precision, 10) catch return error.InvalidPrecision;
            precision = std.math.add(i64, precision, fmt[i] - '0') catch return error.InvalidPrecision;
        }
        if (negative and precision != 0) return error.InvalidPrecision;
    }
    if (i >= fmt.len or fmt[i] != 'f') return error.InvalidDirective;
    const rest = fmt[i + 1 ..];
    if (directiveAt(rest) != null) return error.TooManyDirectives;

    if (padding) {
        o.padding_width = width;
    } else if (width != 0) {
        o.zero_padding_width = std.math.cast(usize, width) orelse std.math.maxInt(usize);
    }
    o.user_precision = precision;
    o.grouping = o.grouping or grouping;
    // The prefix is as long as it would be with each "%%" read as one "%", but
    // is copied as written: odd, and kept as it was.
    o.format_prefix = fmt[0 .. percent - std.mem.count(u8, fmt[0..percent], "%%")];
    o.format_suffix = rest;
}

// ---------------------------------------------------------------------------
// Reading one number

fn isBlank(c: u8) bool {
    return c == ' ' or c == '\t';
}

const Digits = struct {
    value: f80 = 0,
    len: usize = 0,
    significant: usize = 0,

    fn read(text: []const u8) Digits {
        var d: Digits = .{};
        while (d.len < text.len and std.ascii.isDigit(text[d.len])) : (d.len += 1) {
            if (d.significant > 0 or text[d.len] != '0') d.significant += 1;
            if (d.significant <= max_digits) d.value = d.value * 10 + @as(f80, @floatFromInt(text[d.len] - '0'));
        }
        return d;
    }
};

const Number = struct {
    value: f80,
    /// Digits written after the point.
    decimals: usize,
    /// Something (a unit, or the gap before one) followed the digits, so
    /// their number no longer says how many decimals to print.
    scaled: bool,
    inexact: bool,
};

const Parsed = union(enum) {
    ok: Number,
    bad: Sse,
    /// A good number followed by this.
    trailing: []const u8,
};

fn parseNumber(o: *const Options, text: []const u8) Parsed {
    var i: usize = 0;
    const negative = text.len > 0 and text[0] == '-';
    if (negative) i = 1;

    const whole = Digits.read(text[i..]);
    i += whole.len;
    // ".5" is a number; a sign or a letter alone is not.
    if (whole.len == 0 and !(i < text.len and text[i] == '.')) return .{ .bad = .invalid_number };
    if (whole.significant > max_digits) return .{ .bad = .overflow };
    var value: f80 = if (negative) -whole.value else whole.value;
    var inexact = whole.significant > exact_digits;

    var decimals: usize = 0;
    if (i < text.len and text[i] == '.') {
        i += 1;
        const part = Digits.read(text[i..]);
        if (part.len == 0 and !(i < text.len and text[i] == '.')) return .{ .bad = .invalid_number };
        if (part.significant > max_digits) return .{ .bad = .overflow };
        i += part.len;
        decimals = part.len;
        const fraction = part.value / raise(10, part.len);
        value = if (negative) value - fraction else value + fraction;
        inexact = inexact or part.significant > exact_digits;
    }
    var number: Number = .{ .value = value, .decimals = decimals, .scaled = false, .inexact = inexact };
    var rest = text[i..];
    if (rest.len == 0) return .{ .ok = number };

    // What may stand between the number and its unit: any blanks by default;
    // with --unit-separator that string, or one blank unless it is empty.
    if (o.unit_separator) |sep| {
        if (sep.len > 0) {
            if (std.mem.startsWith(u8, rest, sep)) {
                rest = rest[sep.len..];
            } else if (isBlank(rest[0])) rest = rest[1..];
        }
    } else while (rest.len > 0 and isBlank(rest[0])) rest = rest[1..];

    const power: ?u8 = if (rest.len > 0) prefixPower(rest[0]) else null;
    if (rest.len > 0 and power == null) return .{ .bad = .invalid_suffix };
    if (o.scale_from == .none) return .{ .bad = .forbidden_suffix };

    var base: f80 = if (o.scale_from == .iec or o.scale_from == .iec_i) 1024 else 1000;
    if (power != null) rest = rest[1..];
    const has_i = power != null and rest.len > 0 and rest[0] == 'i';
    if (o.scale_from == .iec_i) {
        if (!has_i) return .{ .bad = .missing_i };
        rest = rest[1..];
    } else if (o.scale_from == .auto and has_i) {
        base = 1024;
        rest = rest[1..];
    }
    if (rest.len > 0) return .{ .trailing = rest };
    if (power) |p| number.value = value * raise(base, p);
    number.scaled = true;
    return .{ .ok = number };
}

// ---------------------------------------------------------------------------
// Writing one number

fn roundWhole(v: f80, how: Round) f80 {
    const r: f80 = switch (how) {
        .up => @ceil(v),
        .down => @floor(v),
        .from_zero => if (v < 0) @floor(v) else @ceil(v),
        .towards_zero => @trunc(v),
        .nearest => @round(v),
    };
    // Rounding never yields "-0".
    return if (r == 0) 0 else r;
}

fn roundTo(v: f80, decimals: usize, how: Round) f80 {
    const factor = raise(10, decimals);
    return roundWhole(v * factor, how) / factor;
}

/// The power of ten of the leading digit; zero for anything below ten.
fn decimalExponent(v: f80) usize {
    var a = @abs(v);
    var n: usize = 0;
    while (a >= 10) : (a /= 10) n += 1;
    return n;
}

const Converter = struct {
    gpa: Allocator,
    o: *const Options,
    w: *Io.Writer,
    observer: Observer,
    locale: ?localedata.Numeric,
    result: Result = .{},
    /// The number with its unit and suffix, built here before padding.
    text: std.ArrayList(u8) = .empty,
    /// JSON mode: `w` collects the text path's output in `cap`, and each
    /// converted field is written to `real` as an object.
    real: ?*Io.Writer = null,
    cap: ?*Io.Writer.Allocating = null,
    /// The number rendered last, in the units it is printed in (before --to
    /// scaling and rounding), when a double holds it exactly.
    value: ?f64 = null,

    fn flushOut(c: *Converter) Io.Writer.Error!void {
        try (c.real orelse c.w).flush();
    }

    /// %Lg, as the diagnostics show a value.
    fn general(c: *Converter, v: f80) Allocator.Error![]u8 {
        return fmt_float.formatAllocLong(c.gpa, .{ .conv = 'g' }, v) catch error.OutOfMemory;
    }

    fn appendFixed(c: *Converter, v: f80, precision: usize) Allocator.Error!void {
        const width = c.o.zero_padding_width;
        // A field this wide cannot be built; say so without trying.
        if (width > std.math.maxInt(i32) or precision > std.math.maxInt(i32)) return error.OutOfMemory;
        const s = fmt_float.formatAllocLong(c.gpa, .{
            .zero = width > 0,
            .width = width,
            .precision = precision,
            .group = c.locale,
        }, v) catch return error.OutOfMemory;
        defer c.gpa.free(s);
        try c.text.appendSlice(c.gpa, s);
    }

    /// Build the printed form in `text`; false after reporting why not.
    fn render(c: *Converter, number: Number) Allocator.Error!bool {
        const o = c.o;
        var v = number.value * @as(f80, @floatFromInt(o.from_unit)) / @as(f80, @floatFromInt(o.to_unit));
        const precision: usize = if (o.user_precision >= 0)
            std.math.cast(usize, o.user_precision) orelse std.math.maxInt(usize)
        else if (number.scaled) 0 else number.decimals;

        const digits = decimalExponent(v);
        if (o.scale_to == .none and digits +| precision > exact_digits) {
            const shown = try c.general(v);
            defer c.gpa.free(shown);
            c.observer.emit(if (precision > 0)
                .{ .too_large_with_precision = .{ .value = shown, .precision = precision } }
            else
                .{ .too_large = shown });
            return false;
        }
        if (digits >= max_digits) {
            const shown = try c.general(v);
            defer c.gpa.free(shown);
            c.observer.emit(.{ .too_large_for_scale = shown });
            return false;
        }

        c.value = null;
        {
            const narrow: f64 = @floatCast(v);
            if (std.math.isFinite(narrow) and @as(f80, narrow) == v) c.value = narrow;
        }
        c.text.clearRetainingCapacity();
        if (o.scale_to == .none) {
            try c.appendFixed(roundTo(v, precision, o.round), precision);
        } else {
            const base: f80 = if (o.scale_to == .si) 1000 else 1024;
            var power: usize = 0;
            while (@abs(v) >= base) : (power += 1) v /= base;
            // An asked-for precision cannot reveal more than three digits per
            // power; by default one decimal is kept below ten.
            const keep: usize = if (o.user_precision >= 0)
                @min(precision, power * 3)
            else
                @intFromBool(@abs(v) < 10);
            v = roundTo(v, keep, o.round);
            if (@abs(v) >= base) {
                v /= base;
                power += 1;
            }
            const shown: usize = if (o.user_precision >= 0)
                precision
            else
                @intFromBool(power > 0 and v != 0 and @abs(v) < 10);
            try c.appendFixed(v, shown);
            if (power > 0) {
                if (o.unit_separator) |sep| try c.text.appendSlice(c.gpa, sep);
                if (power > prefixes.len) {
                    try c.text.appendSlice(c.gpa, "(error)");
                } else {
                    const letter: u8 = if (power == 1 and o.scale_to == .si) 'k' else prefixes[power - 1];
                    try c.text.append(c.gpa, letter);
                }
                if (o.scale_to == .iec_i) try c.text.append(c.gpa, 'i');
            }
        }
        if (o.suffix) |s| try c.text.appendSlice(c.gpa, s);
        return true;
    }

    fn spaces(c: *Converter, count: u64) Io.Writer.Error!void {
        const blank: [64]u8 = @splat(' ');
        var left = count;
        while (left > 0) {
            const n: usize = @intCast(@min(left, blank.len));
            try c.w.writeAll(blank[0..n]);
            left -= n;
        }
    }

    /// The columns `text` takes, or null when that is not known and it is not
    /// to be padded. In the C locale only printable ASCII is known; with the
    /// number conventions of a locale loaded, any printable character is.
    fn columns(c: *const Converter, text: []const u8) ?u64 {
        var n: u64 = 0;
        var i: usize = 0;
        while (i < text.len) {
            const d = unicode.decode(text, i);
            const known = d.valid and (if (c.locale == null) d.cp >= 0x20 and d.cp < 0x7f else unicode.isPrint(d.cp));
            if (!known) return null;
            n += unicode.width(d.cp);
            i += d.len;
        }
        return n;
    }

    fn emitPadded(c: *Converter, auto_width: usize) Io.Writer.Error!void {
        const o = c.o;
        const text = c.text.items;
        var width: u64 = auto_width;
        var left = false;
        if (o.padding_width != 0) {
            width = @abs(o.padding_width);
            left = o.padding_width < 0;
        }
        const fill: u64 = if (c.columns(text)) |n| width -| n else 0;
        if (o.format_prefix) |p| try c.w.writeAll(p);
        if (!left) try c.spaces(fill);
        try c.w.writeAll(text);
        if (left) try c.spaces(fill);
        if (o.format_suffix) |s| try c.w.writeAll(s);
    }

    /// Convert one selected field; `index` counts fields from 1.
    fn field(c: *Converter, original: []const u8, index: u64) Error!void {
        const real = c.real orelse return c.fieldText(original, index);
        const cap = c.cap.?;
        const start = cap.written().len;
        c.value = null;
        try c.fieldText(original, index);
        if (!c.result.aborted) {
            const printed = cap.written()[start..];
            try real.writeAll("{\"input\":");
            try json.writeString(real, original);
            try real.writeAll(",\"output\":");
            try json.writeString(real, printed);
            if (c.value) |v| try real.print(",\"value\":{d}", .{v});
            try real.writeAll("}\n");
        }
        cap.shrinkRetainingCapacity(start);
    }

    fn fieldText(c: *Converter, original: []const u8, index: u64) Error!void {
        const o = c.o;
        var t = original;
        if (o.suffix) |s| {
            if (t.len > s.len and std.mem.endsWith(u8, t, s)) t = t[0 .. t.len - s.len];
        }
        const full = t.len;
        var lead: usize = 0;
        while (lead < t.len and isBlank(t[lead])) lead += 1;
        // Right-align in the columns the input field took up.
        const auto_width: usize = if (o.delimiter == null and o.padding_width == 0 and (lead > 0 or index > 1)) full else 0;
        t = t[lead..];

        switch (parseNumber(o, t)) {
            .bad => |kind| return c.reject(original, .{ .bad_number = .{ .kind = kind, .input = t } }),
            .trailing => |rest| return c.reject(original, .{ .invalid_suffix_in_input = .{ .input = t, .rest = rest } }),
            .ok => |number| {
                if (number.inexact and o.debug) c.observer.emit(.{ .precision_loss = t });
                // The value diagnostics come from `render` itself, unless
                // --invalid=ignore silences them.
                const keep = c.observer;
                defer c.observer = keep;
                if (o.invalid == .ignore) c.observer = .none;
                const rendered = c.render(number) catch {
                    // An impossibly wide field: keep the input, carry on.
                    c.result.valid = false;
                    return c.w.writeAll(original);
                };
                if (rendered) return c.emitPadded(auto_width);
                return c.failed(original);
            },
        }
    }

    fn reject(c: *Converter, original: []const u8, event: Event) Error!void {
        if (c.o.invalid != .ignore) c.observer.emit(event);
        return c.failed(original);
    }

    fn failed(c: *Converter, original: []const u8) Error!void {
        c.result.valid = false;
        if (c.o.invalid == .abort) {
            c.result.aborted = true;
            return;
        }
        try c.w.writeAll(original);
    }

    fn selected(c: *const Converter, index: u64) bool {
        const ranges = c.o.fields orelse return index == 1;
        for (ranges) |r| {
            if (index < r.lo) return false;
            if (index <= r.hi) return true;
        }
        return false;
    }

    fn line(c: *Converter, text: []const u8, terminated: bool) Error!void {
        defer if (c.cap) |cap| cap.clearRetainingCapacity();
        return c.lineText(text, terminated);
    }

    fn lineText(c: *Converter, text: []const u8, terminated: bool) Error!void {
        const o = c.o;
        var start: usize = 0;
        var index: u64 = 1;
        while (true) : (index += 1) {
            var end = start;
            if (o.delimiter) |d| {
                end = std.mem.findScalarPos(u8, text, start, d) orelse text.len;
            } else {
                // A newline is only met here with -z, where it separates too.
                while (end < text.len and (isBlank(text[end]) or text[end] == '\n')) end += 1;
                while (end < text.len and !(isBlank(text[end]) or text[end] == '\n')) end += 1;
            }
            const part = text[start..end];
            if (c.selected(index)) {
                try c.field(part, index);
                if (c.result.aborted) return;
            } else try c.w.writeAll(part);
            if (end >= text.len) break;
            try c.w.writeByte(o.delimiter orelse ' ');
            start = end + 1;
        }
        if (terminated) try c.w.writeByte(o.line_delim);
    }

    /// Lines as they arrive; the output so far is pushed out before waiting
    /// for more input.
    fn stream(c: *Converter, r: *Io.Reader) Error!void {
        var batcher: common.Batcher = .{};
        defer batcher.deinit(c.gpa);
        var header = c.o.header;
        const delim = [_]u8{c.o.line_delim};
        while (true) {
            if (r.bufferedLen() == 0) {
                r.fillMore() catch |e| switch (e) {
                    error.EndOfStream => break,
                    error.ReadFailed => return error.ReadFailed,
                };
                if (r.bufferedLen() == 0) continue;
            }
            const chunk = r.buffered();
            const batch = try batcher.add(c.gpa, chunk, &delim);
            r.toss(chunk.len);
            var rest = batch orelse continue;
            while (std.mem.findScalar(u8, rest, c.o.line_delim)) |at| {
                // As GNU, which reads lines as C strings: a NUL ends one.
                const text = std.mem.sliceTo(rest[0..at], 0);
                if (header > 0) {
                    header -= 1;
                    if (c.real == null) try c.w.writeAll(if (text.len < at) text else rest[0 .. at + 1]);
                } else try c.line(text, true);
                if (c.result.aborted) return;
                rest = rest[at + 1 ..];
            }
            try c.flushOut();
        }
        const tail = batcher.rest();
        if (tail.len == 0) return;
        if (header > 0) {
            if (c.real == null) try c.w.writeAll(std.mem.sliceTo(tail, 0));
            return;
        }
        try c.line(std.mem.sliceTo(tail, 0), false);
    }
};

/// Convert the numbers of `input` and write the result to `w`.
pub fn run(env: Env, o: Options, input: Input, w: *Io.Writer, observer: Observer) Error!Result {
    var arena: std.heap.ArenaAllocator = .init(env.gpa);
    defer arena.deinit();
    var c: Converter = .{
        .gpa = env.gpa,
        .o = &o,
        .w = w,
        .observer = observer,
        .locale = if (o.grouping) localedata.numeric(env.io, arena.allocator(), env.environ) else null,
    };
    defer c.text.deinit(env.gpa);
    var capture: Io.Writer.Allocating = .init(env.gpa);
    defer capture.deinit();
    if (o.json) {
        c.real = w;
        c.cap = &capture;
        c.w = &capture.writer;
    }

    switch (input) {
        .operands => |operands| {
            if (o.header > 0 and o.debug) observer.emit(.header_ignored);
            for (operands) |operand| {
                try c.line(operand, true);
                if (c.result.aborted) break;
            }
        },
        .reader => |r| try c.stream(r),
    }
    if (c.result.aborted) {
        // What was converted before the bad number still goes out.
        w.flush() catch {};
        return c.result;
    }
    try w.flush();
    if (o.debug and !c.result.valid) observer.emit(.some_failed);
    return c.result;
}

test "numfmt: units and field lists" {
    const t = std.testing;
    try t.expectEqual(@as(?u64, 5120), parseUnit("5Ki"));
    try t.expectEqual(@as(?u64, 1000), parseUnit("k"));
    try t.expectEqual(@as(?u64, null), parseUnit("1Z"));
    var problem: FieldsProblem = .{};
    const ranges = parseFields(t.allocator, "5,1-2,2-3", &problem).?;
    defer t.allocator.free(ranges);
    try t.expectEqualSlices(Range, &.{ .{ .lo = 1, .hi = 3 }, .{ .lo = 5, .hi = 5 } }, ranges);
}

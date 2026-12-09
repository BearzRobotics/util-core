// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! date(1) and strftime(3) conversions with the GNU flags and widths.
//!
//! Written from POSIX strftime, strftime(3), date(1), the "Date format
//! specifiers" part of the coreutils manual, ISO 8601 week numbering, and from
//! observing what date prints (the installed program and an earlier build).

const std = @import("std");
const tz = @import("tz.zig");
const unicode = @import("unicode.zig");
const localedata = @import("localedata.zig");

/// ISO 8601 week number and year of `tm`.
pub fn isoWeek(tm: *const tz.Tm) struct { year: i64, week: i64 } {
    // A week belongs to the year that holds its Thursday.
    var year = tm.year;
    var thursday: i64 = @as(i64, tm.yday) - daysSinceMonday(tm) + 3;
    if (thursday < 0) {
        year -= 1;
        thursday += yearLength(year);
    } else if (thursday >= yearLength(year)) {
        thursday -= yearLength(year);
        year += 1;
    }
    return .{ .year = year, .week = @divFloor(thursday, 7) + 1 };
}

fn daysSinceMonday(tm: *const tz.Tm) i64 {
    return @mod(@as(i64, tm.wday) + 6, 7);
}

fn yearLength(year: i64) i64 {
    const leap = @mod(year, 4) == 0 and (@mod(year, 100) != 0 or @mod(year, 400) == 0);
    return if (leap) 366 else 365;
}

/// The last of the flags `-`, `_`, `0` and `+` given.
const Pad = enum { default, none, space, zero, plus };

/// A conversion specification, without the conversion character.
const Spec = struct {
    pad: Pad = .default,
    /// `^`
    upper: bool = false,
    /// `#`
    swap: bool = false,
    width: ?u32 = null,
    /// `E`, `O` or 0.
    modifier: u8 = 0,
    colons: usize = 0,
};

/// Larger widths mean the same: none of them can be produced.
const max_width: u32 = std.math.maxInt(i32);

const Case = enum { keep, upper, lower };

const Number = struct {
    magnitude: u64,
    /// Kept apart from the magnitude: the century of year -1 is "-0".
    negative: bool = false,
    /// The width when none is given, sign included.
    digits: u32 = 2,
    fill: u8 = '0',
    /// For years and centuries: how many digits fit before `+` shows a sign.
    year_digits: ?u32 = null,

    fn signed(value: i64, digits: u32) Number {
        return .{ .magnitude = @abs(value), .negative = value < 0, .digits = digits };
    }
};

const english: localedata.Time = .{
    .abday = .{ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" },
    .day = .{ "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" },
    .abmon = .{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" },
    .mon = .{ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" },
    .am_pm = .{ "AM", "PM" },
    // The E modifier gives the year as the C library writes it, which is what
    // %c and %x show in the C locale.
    .d_t_fmt = "%a %b %e %H:%M:%S %EY",
    .d_fmt = "%m/%d/%Ey",
    .t_fmt = "%H:%M:%S",
    .t_fmt_ampm = "%I:%M:%S %p",
    .date_fmt = "%a %b %e %H:%M:%S %Z %Y",
};

const Formatter = struct {
    out: *std.ArrayList(u8),
    gpa: std.mem.Allocator,
    tm: *const tz.Tm,
    epoch: i64,
    nsec: u32,

    const Error = std.mem.Allocator.Error;

    /// `nested`: `fmt` is itself the expansion of %c, %x, %X or %r.
    fn expand(f: *Formatter, fmt: []const u8, nested: bool) Error!void {
        var i: usize = 0;
        while (std.mem.indexOfScalarPos(u8, fmt, i, '%')) |percent| {
            try f.out.appendSlice(f.gpa, fmt[i..percent]);
            i = percent + 1;
            var spec: Spec = .{};
            while (i < fmt.len) : (i += 1) switch (fmt[i]) {
                '-' => spec.pad = .none,
                '_' => spec.pad = .space,
                '0' => spec.pad = .zero,
                '+' => spec.pad = .plus,
                '^' => spec.upper = true,
                '#' => spec.swap = true,
                else => break,
            };
            while (i < fmt.len and std.ascii.isDigit(fmt[i])) : (i += 1) {
                spec.width = @min((spec.width orelse 0) *| 10 +| (fmt[i] - '0'), max_width);
            }
            if (i < fmt.len and (fmt[i] == 'E' or fmt[i] == 'O')) {
                spec.modifier = fmt[i];
                i += 1;
            }
            while (i < fmt.len and fmt[i] == ':') : (i += 1) spec.colons += 1;

            // What is not a conversion is copied, up to and including the
            // character that spoils it. Where colons do not lead to z, the
            // run stops after the first and the rest is ordinary text.
            var end = if (spec.colons > 0 and i < fmt.len) i - spec.colons + 1 else i;
            if (i < fmt.len and (spec.colons == 0 or fmt[i] == 'z')) {
                end = i + 1;
                const plain_percent = fmt[i] == '%' and i == percent + 1;
                if (plain_percent) {
                    try f.out.append(f.gpa, '%');
                    i = end;
                    continue;
                }
                if (spec.colons <= 3 and allows(spec.modifier, fmt[i]) and try f.convert(fmt[i], spec, nested)) {
                    i = end;
                    continue;
                }
            }
            // A "%" that ends such a run is not counted in its width.
            const trailing = spec.colons == 0 and end > percent + 1 and fmt[end - 1] == '%';
            const run = fmt[percent .. end - @intFromBool(trailing)];
            // "#" raises a month abbreviation even when it is refused.
            const month = spec.swap and spec.colons == 0 and end > 0 and (fmt[end - 1] == 'b' or fmt[end - 1] == 'h');
            try f.text(run, spec, if (spec.upper or month) .upper else .keep);
            if (trailing) try f.out.append(f.gpa, '%');
            i = end;
        }
        try f.out.appendSlice(f.gpa, fmt[i..]);
    }

    fn allows(modifier: u8, conversion: u8) bool {
        const refused = switch (modifier) {
            'E' => "aAbBdDeFgGhHIjklmMNSUVwW",
            'O' => "aAcDFqxXY",
            else => "",
        };
        return std.mem.indexOfScalar(u8, refused, conversion) == null;
    }

    /// False when `c` is no conversion.
    fn convert(f: *Formatter, c: u8, spec: Spec, nested: bool) Error!bool {
        const tm = f.tm;
        const names = tm.locale orelse &english;
        const name_case: Case = if (spec.upper or spec.swap) .upper else .keep;
        const hour12: u8 = if (tm.hour % 12 == 0) 12 else tm.hour % 12;
        const yday: i64 = tm.yday;
        switch (c) {
            'a' => try f.text(names.abday[tm.wday], spec, name_case),
            'A' => try f.text(names.day[tm.wday], spec, name_case),
            'b', 'h' => try f.text(names.abmon[tm.mon - 1], spec, name_case),
            'B' => try f.text(names.mon[tm.mon - 1], spec, name_case),
            'p' => try f.text(names.am_pm[@intFromBool(tm.hour >= 12)], spec, if (spec.swap) .lower else .keep),
            'P' => try f.text(names.am_pm[@intFromBool(tm.hour >= 12)], spec, .lower),
            'Z' => try f.text(tm.zoneName(), spec, if (spec.swap) .lower else if (spec.upper) .upper else .keep),
            'n' => try f.text("\n", spec, .keep),
            't' => try f.text("\t", spec, .keep),

            // A locale's formats may name each other; the second time round
            // the fixed forms are used, so the expansion ends.
            'c' => try f.composite(if (nested) "%a %b %e %H:%M:%S %Y" else names.d_t_fmt, spec, true),
            'x' => try f.composite(if (nested) "%m/%d/%y" else names.d_fmt, spec, true),
            'X' => try f.composite(if (nested) english.t_fmt else names.t_fmt, spec, true),
            'r' => try f.composite(if (nested or names.t_fmt_ampm.len == 0) english.t_fmt_ampm else names.t_fmt_ampm, spec, true),
            'D' => try f.slashDate(spec, nested),
            'R' => try f.composite("%H:%M", spec, nested),
            'T' => try f.composite("%H:%M:%S", spec, nested),
            'F' => try f.date(spec),

            'C' => {
                // E asks for the C library's century, rounded down.
                if (spec.modifier == 'E') return f.libraryNumber(spec, "{d}", @divFloor(tm.year, 100));
                const n: Number = .{ .magnitude = @abs(tm.year) / 100, .negative = tm.year < 0, .year_digits = 2 };
                try f.numberOr(n, spec, "{d}", @divFloor(tm.year, 100));
            },
            'y' => try f.shortYear(tm.year, spec),
            'g' => try f.shortYear(isoWeek(tm).year, spec),
            'Y' => {
                if (spec.modifier == 'E') return f.libraryNumber(spec, "{d}", tm.year);
                try f.number(year(tm.year), spec);
            },
            'G' => {
                const iso = isoWeek(tm).year;
                try f.numberOr(year(iso), spec, "{d}", iso);
            },

            'd' => try f.twoDigits(tm.mday, '0', spec),
            'e' => try f.twoDigits(tm.mday, ' ', spec),
            'H' => try f.twoDigits(tm.hour, '0', spec),
            'I' => try f.twoDigits(hour12, '0', spec),
            'k' => try f.twoDigits(tm.hour, ' ', spec),
            'l' => try f.twoDigits(hour12, ' ', spec),
            'm' => try f.twoDigits(tm.mon, '0', spec),
            'M' => try f.twoDigits(tm.min, '0', spec),
            'S' => try f.twoDigits(tm.sec, '0', spec),
            'U' => try f.twoDigits(@divFloor(yday + 7 - tm.wday, 7), '0', spec),
            'V' => try f.twoDigits(isoWeek(tm).week, '0', spec),
            'W' => try f.twoDigits(@divFloor(yday + 7 - daysSinceMonday(tm), 7), '0', spec),
            'j' => try f.numberOr(Number.signed(yday + 1, 3), spec, "{d:0>3}", @as(u64, tm.yday) + 1),
            'u' => {
                const day = daysSinceMonday(tm) + 1;
                try f.numberOr(Number.signed(day, 1), spec, "{d}", day);
            },
            'w' => try f.numberOr(Number.signed(tm.wday, 1), spec, "{d}", tm.wday),
            'q' => try f.number(Number.signed((tm.mon - 1) / 3 + 1, 1), spec),
            's' => try f.number(Number.signed(f.epoch, 1), spec),
            'N' => try f.nanoseconds(spec),
            'z' => try f.offset(spec),
            else => return false,
        }
        return true;
    }

    fn year(value: i64) Number {
        var n = Number.signed(value, 4);
        n.year_digits = 4;
        return n;
    }

    fn twoDigits(f: *Formatter, value: i64, fill: u8, spec: Spec) Error!void {
        var n = Number.signed(value, 2);
        n.fill = fill;
        const v: u64 = @intCast(value);
        if (fill == ' ') return f.numberOr(n, spec, "{d: >2}", v);
        return f.numberOr(n, spec, "{d:0>2}", v);
    }

    /// %y and %g. The digits of a negative year are those of its magnitude,
    /// except in the C library's form, which counts up from the century below.
    fn shortYear(f: *Formatter, full: i64, spec: Spec) Error!void {
        const library: u64 = @intCast(@mod(full, 100));
        if (spec.modifier != 0) {
            _ = try f.libraryNumber(spec, "{d:0>2}", library);
            return;
        }
        try f.number(.{ .magnitude = @abs(full) % 100, .year_digits = 2 }, spec);
    }

    /// `n`, unless the O modifier asks the C library for `value`; a negative
    /// number is never left to it.
    fn numberOr(f: *Formatter, n: Number, spec: Spec, comptime library: []const u8, value: anytype) Error!void {
        if (spec.modifier == 'O' and !n.negative) {
            _ = try f.libraryNumber(spec, library, value);
            return;
        }
        try f.number(n, spec);
    }

    /// A number as strftime(3) writes it, padded like a piece of text.
    /// Returns true, for `convert`.
    fn libraryNumber(f: *Formatter, spec: Spec, comptime format_string: []const u8, value: anytype) Error!bool {
        var buf: [32]u8 = undefined;
        const digits = std.fmt.bufPrint(&buf, format_string, .{value}) catch unreachable;
        try f.text(digits, spec, .keep);
        return true;
    }

    fn number(f: *Formatter, n: Number, spec: Spec) Error!void {
        const width = spec.width orelse n.digits;
        var sign: []const u8 = if (n.negative) "-" else "";
        if (spec.pad == .plus and !n.negative) if (n.year_digits) |fits| {
            const limit: u64 = if (fits == 2) 100 else 10_000;
            if (n.magnitude >= limit or width > fits) sign = "+";
        };
        try f.signedDigits(sign, n.magnitude, width, n.fill, spec.pad);
    }

    /// `sign` and `magnitude`, padded to `width` bytes in all.
    fn signedDigits(f: *Formatter, sign: []const u8, magnitude: u64, width: u32, default_fill: u8, pad: Pad) Error!void {
        var buf: [20]u8 = undefined;
        const digits = buf[0..std.fmt.printInt(&buf, magnitude, 10, .lower, .{})];
        const fill: u8 = switch (pad) {
            .default => default_fill,
            .space => ' ',
            .zero, .plus => '0',
            .none => 0,
        };
        const count = if (fill == 0) 0 else width -| (sign.len + digits.len);
        // Spaces go before the sign, zeros after it.
        if (fill == ' ') try f.out.appendNTimes(f.gpa, ' ', count);
        try f.out.appendSlice(f.gpa, sign);
        if (fill == '0') try f.out.appendNTimes(f.gpa, '0', count);
        try f.out.appendSlice(f.gpa, digits);
    }

    /// Append `bytes` in the case asked for, padded on the left to the width.
    fn text(f: *Formatter, bytes: []const u8, spec: Spec, case: Case) Error!void {
        const start = f.out.items.len;
        try f.out.appendSlice(f.gpa, bytes);
        try f.finishText(start, spec, case);
    }

    /// The same for what has been appended since `start`.
    fn finishText(f: *Formatter, start: usize, spec: Spec, case: Case) Error!void {
        if (case != .keep) try f.changeCase(start, case);
        const width = spec.width orelse return;
        const length = f.out.items.len - start;
        if (spec.pad == .none or width <= length) return;
        const added = try f.out.addManyAt(f.gpa, start, width - length);
        @memset(added, if (spec.pad == .zero or spec.pad == .plus) '0' else ' ');
    }

    fn changeCase(f: *Formatter, start: usize, case: Case) Error!void {
        const old = try f.gpa.dupe(u8, f.out.items[start..]);
        defer f.gpa.free(old);
        f.out.shrinkRetainingCapacity(start);
        var i: usize = 0;
        while (i < old.len) {
            const d = unicode.decode(old, i);
            if (d.valid) {
                var buf: [4]u8 = undefined;
                const mapped = if (case == .upper) unicode.toUpper(d.cp) else unicode.toLower(d.cp);
                try f.out.appendSlice(f.gpa, unicode.encode(mapped, &buf));
            } else {
                try f.out.append(f.gpa, old[i]);
            }
            i += d.len;
        }
    }

    fn composite(f: *Formatter, fmt: []const u8, spec: Spec, nested: bool) Error!void {
        const start = f.out.items.len;
        try f.expand(fmt, nested);
        try f.finishText(start, spec, if (spec.upper) .upper else .keep);
    }

    /// %D. The padding flag reaches the year as well as the whole.
    fn slashDate(f: *Formatter, spec: Spec, nested: bool) Error!void {
        const start = f.out.items.len;
        try f.expand("%m/%d/", nested);
        try f.shortYear(f.tm.year, .{ .pad = spec.pad });
        try f.finishText(start, spec, .keep);
    }

    /// %F. Flags and width apply to the year, the width less the six bytes
    /// of "-mm-dd"; with neither, it is %+4Y.
    fn date(f: *Formatter, spec: Spec) Error!void {
        var of_year = spec;
        if (spec.pad == .default and spec.width == null) {
            of_year.pad = .plus;
            of_year.width = 4;
        } else {
            of_year.width = (spec.width orelse 0) -| 6;
        }
        try f.number(year(f.tm.year), of_year);
        try f.expand("-%m-%d", false);
    }

    /// %N: a fraction, so it is cut or extended on the right.
    fn nanoseconds(f: *Formatter, spec: Spec) Error!void {
        var buf: [9]u8 = undefined;
        var rest = f.nsec;
        var i: usize = buf.len;
        while (i > 0) {
            i -= 1;
            buf[i] = '0' + @as(u8, @intCast(rest % 10));
            rest /= 10;
        }
        const width = spec.width orelse 9;
        var digits: []const u8 = buf[0..@min(width, buf.len)];
        const trim = spec.pad == .none or spec.pad == .space;
        if (trim) while (digits.len > 1 and digits[digits.len - 1] == '0') {
            digits.len -= 1;
        };
        try f.out.appendSlice(f.gpa, digits);
        if (spec.pad != .none) try f.out.appendNTimes(f.gpa, if (spec.pad == .space) ' ' else '0', width -| digits.len);
    }

    /// %z, %:z, %::z and %:::z.
    fn offset(f: *Formatter, spec: Spec) Error!void {
        const seconds = @abs(f.tm.gmtoff);
        const hours = seconds / 3600;
        const minutes = seconds / 60 % 60;
        const rest = seconds % 60;
        // A zone abbreviated "-..." at offset 0 means the offset is unknown.
        const negative = f.tm.gmtoff < 0 or (f.tm.gmtoff == 0 and std.mem.startsWith(u8, f.tm.zoneName(), "-"));

        var buf: [8]u8 = undefined;
        var leading: u64 = hours;
        const tail: []const u8 = switch (spec.colons) {
            0 => none: {
                leading = hours * 100 + minutes;
                break :none "";
            },
            1 => std.fmt.bufPrint(&buf, ":{d:0>2}", .{minutes}) catch unreachable,
            2 => std.fmt.bufPrint(&buf, ":{d:0>2}:{d:0>2}", .{ minutes, rest }) catch unreachable,
            // As many parts as are needed.
            else => if (rest != 0)
                std.fmt.bufPrint(&buf, ":{d:0>2}:{d:0>2}", .{ minutes, rest }) catch unreachable
            else if (minutes != 0)
                std.fmt.bufPrint(&buf, ":{d:0>2}", .{minutes}) catch unreachable
            else
                "",
        };
        if (spec.colons == 0 and spec.modifier == 'O' and !negative) {
            var number_buf: [24]u8 = undefined;
            const plain = std.fmt.bufPrint(&number_buf, "+{d:0>4}", .{leading}) catch unreachable;
            return f.text(plain, spec, .keep);
        }
        const natural: u32 = @intCast(if (spec.colons == 0) 5 else 3 + tail.len);
        const width = (spec.width orelse natural) -| @as(u32, @intCast(tail.len));
        try f.signedDigits(if (negative) "-" else "+", leading, width, '0', spec.pad);
        try f.out.appendSlice(f.gpa, tail);
    }
};

/// Append the formatted time. `epoch` and `nsec` feed %s and %N.
pub fn format(out: *std.ArrayList(u8), gpa: std.mem.Allocator, fmt: []const u8, tm: *const tz.Tm, epoch: i64, nsec: u32) std.mem.Allocator.Error!void {
    var f: Formatter = .{ .out = out, .gpa = gpa, .tm = tm, .epoch = epoch, .nsec = nsec };
    try f.expand(fmt, false);
}

test "a width too large to read is cut, not an overflow" {
    var tm = tz.breakdown(0, 0);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(std.testing.allocator);
    // Only with - is such a field short enough to look at.
    try format(&out, std.testing.allocator, "%-99999999999999999999d|", &tm, 0, 0);
    try std.testing.expectEqualStrings("1|", out.items);
}

test "flags, widths and years as date prints them" {
    const t = std.testing;
    var tm = tz.breakdown(1709611506, 0);
    tm.zone_len = 3;
    @memcpy(tm.zone[0..3], "UTC");
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(t.allocator);
    try format(&out, t.allocator, "%P%^P%#P|%-5N|%+12F|%4:q|%:q|%+e|%+5a|%12D|%-D|%+3y|%5%", &tm, 1709611506, 7006008);
    try t.expectEqualStrings("amamam|007|+02024-03-05| %4:q|%:q|05|00Tue|    03/05/24|03/05/24|+24|   %5%", out.items);
}

test "format basics" {
    const t = std.testing;
    var tm = tz.breakdown(1700000000, 0);
    tm.zone_len = 3;
    @memcpy(tm.zone[0..3], "UTC");
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(t.allocator);
    try format(&out, t.allocator, "%Y-%m-%d %H:%M:%S %a %b %e %j %U %V %Z %z %:z %s", &tm, 1700000000, 0);
    try t.expectEqualStrings("2023-11-14 22:13:20 Tue Nov 14 318 46 46 UTC +0000 +00:00 1700000000", out.items);
}

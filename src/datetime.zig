// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Date strings: the free-form input of `date -d`, `touch -d` and
//! `find -newerXt`, and the numeric time operand of POSIX `date` and `touch`.
//!
//! Written from POSIX.1-2024 (date, touch), the GNU coreutils manual, chapter
//! "Date input formats", and the observed behaviour of date, touch and find
//! binaries. Where those binaries do something the manual does not say, the
//! comments here call it observed behaviour; callers and tests rely on it.
//!
//! The work is in three steps: a scanner turns the text into tokens, a parser
//! collects the items into a `Fields` record (items may come in any order), and
//! `resolve` turns that record into an instant.

const std = @import("std");
const tz = @import("tz.zig");
const trace_mod = @import("datetime_trace.zig");
pub const Trace = trace_mod.Trace;
const Stamp = trace_mod.Stamp;
const Offset = trace_mod.Offset;
const Padded = trace_mod.Padded;
const Io = std.Io;

pub const Timespec = struct {
    sec: i64,
    nsec: u32,
};

const ns_per_s = 1_000_000_000;

// ---------------------------------------------------------------- POSIX form

/// POSIX date/touch time operand: `[[CC]YY]MMDDhhmm[.ss]` (leading_year) or
/// `MMDDhhmm[[CC]YY][.ss]` (trailing year), interpreted in `zone`. Years
/// 69-99 are 19xx, 00-68 are 20xx; the result must round-trip through mktime.
pub fn posixTime(zone: *const tz.Zone, s: []const u8, leading_year: bool, now_year: i64) ?i64 {
    var digits = s;
    var second: u8 = 0;
    if (std.mem.indexOfScalar(u8, s, '.')) |dot| {
        const tail = s[dot + 1 ..];
        if (tail.len != 2) return null;
        second = twoDigits(tail) orelse return null;
        // 60 is the leap second POSIX allows; it counts as the next second.
        if (second > 60) return null;
        digits = s[0..dot];
    }
    if (digits.len != 8 and digits.len != 10 and digits.len != 12) return null;

    const year_len = digits.len - 8;
    const year_text = if (leading_year) digits[0..year_len] else digits[8..];
    const rest = if (leading_year) digits[year_len..] else digits[0..8];

    var year = now_year;
    if (year_len == 2) {
        year = century(twoDigits(year_text) orelse return null);
    } else if (year_len == 4) {
        const high: i64 = twoDigits(year_text[0..2]) orelse return null;
        year = high * 100 + (twoDigits(year_text[2..4]) orelse return null);
    }

    var f: [4]u8 = undefined;
    for (&f, 0..) |*v, i| v.* = twoDigits(rest[i * 2 ..][0..2]) orelse return null;

    const civil: Civil = .{
        .year = year,
        .month = @as(i64, f[0]) - 1,
        .day = f[1],
        .hour = f[2],
        .minute = f[3],
        .second = @min(second, 59),
    };
    if (!fitsYear(year)) return null;
    const t = civil.toTime(zone, -1);
    if (!civil.matches(zone, t)) return null;
    return t + @intFromBool(second == 60);
}

fn twoDigits(s: []const u8) ?u8 {
    if (!std.ascii.isDigit(s[0]) or !std.ascii.isDigit(s[1])) return null;
    return (s[0] - '0') * 10 + (s[1] - '0');
}

/// The year meant by a two-digit year.
fn century(yy: i64) i64 {
    return yy + @as(i64, if (yy <= 68) 2000 else 1900);
}

/// Whether `year` can be held by `struct tm`, the limit the tools work within.
fn fitsYear(year: i64) bool {
    const since = std.math.sub(i64, year, 1900) catch return false;
    return std.math.cast(i32, since) != null;
}

/// Broken-down local time as mktime takes it: month counts from zero and any
/// field may be out of its range.
const Civil = struct {
    year: i64,
    month: i64,
    day: i64,
    hour: i64,
    minute: i64,
    second: i64,

    /// Every field must be within the range of an `int` (the year after
    /// subtracting 1900), which keeps the arithmetic far from overflow.
    fn toTime(c: Civil, zone: *const tz.Zone, isdst: i8) i64 {
        return tz.mktimeIsdst(zone, c.year, c.month, c.day, c.hour, c.minute, c.second, isdst);
    }

    /// False when mktime had to move the fields, so that they named no time:
    /// February 30th, 24:00, or an hour skipped by a clock change.
    fn matches(c: Civil, zone: *const tz.Zone, t: i64) bool {
        const tm = tz.localtime(zone, t);
        return tm.year == c.year and @as(i64, tm.mon) - 1 == c.month and tm.mday == c.day and
            tm.hour == c.hour and tm.min == c.minute and tm.sec == c.second;
    }
};

// ------------------------------------------------------------------- scanner

const Number = struct {
    /// Carries the sign. For a decimal number this is the floor of the value
    /// and `nanos` counts upwards from it.
    value: i64,
    nanos: u32 = 0,
    /// Digits before the decimal point; "07" and "7" can mean different things.
    digits: usize,
    sign: enum { none, plus, minus },
    decimal: bool,
};

const Unit = struct {
    field: enum { year, month, day, hour, minute, second },
    scale: i64 = 1,
};

const ZoneWord = struct {
    kind: enum {
        /// May be followed by "DST" or by a correction such as "+3".
        standard,
        /// Already a daylight saving time; takes no suffix.
        daylight,
        /// An abbreviation of the zone in force; selects standard or daylight
        /// time there instead of giving an offset.
        local,
        /// The military letter T, which also separates date and time.
        letter_t,
        /// The military letter J: "local time", which changes nothing.
        letter_j,
    },
    /// Minutes east of UTC.
    minutes: i32 = 0,
    /// For `local`, as tm_isdst: 0, 1, or -1 when the name serves for both.
    isdst: i8 = -1,
};

const Token = union(enum) {
    end,
    number: Number,
    colon,
    comma,
    slash,
    at,
    am,
    pm,
    month: u8,
    weekday: u8,
    unit: Unit,
    /// "tomorrow", "yesterday", "today", "now": a shift in days.
    day_shift: i8,
    ordinal: i8,
    /// "ago" (-1) or "hence" (1), after a relative item.
    direction: i8,
    dst,
    zone: ZoneWord,
    /// Anything that cannot be part of a date.
    junk,

    fn isInteger(t: Token) bool {
        return t == .number and !t.number.decimal;
    }
    fn isUnsigned(t: Token) bool {
        return t.isInteger() and t.number.sign == .none;
    }
    fn isSigned(t: Token) bool {
        return t.isInteger() and t.number.sign != .none;
    }
};

const Keyword = struct { []const u8, Token };

fn standardZone(minutes: i32) Token {
    return .{ .zone = .{ .kind = .standard, .minutes = minutes } };
}
fn daylightZone(minutes: i32) Token {
    return .{ .zone = .{ .kind = .daylight, .minutes = minutes } };
}

/// These keep their meaning even where the zone in force uses the same name.
const universal_names = [_]Keyword{
    .{ "UT", standardZone(0) },
    .{ "UTC", standardZone(0) },
    .{ "GMT", standardZone(0) },
};

/// Abbreviations with a fixed offset, found by trying candidates on the tools.
const zone_names = [_]Keyword{
    .{ "WET", standardZone(0) },
    .{ "WEST", daylightZone(60) },
    .{ "BST", daylightZone(60) },
    .{ "ART", standardZone(-180) },
    .{ "BRT", standardZone(-180) },
    .{ "BRST", daylightZone(-120) },
    .{ "NST", standardZone(-210) },
    .{ "NDT", daylightZone(-150) },
    .{ "AST", standardZone(-240) },
    .{ "ADT", daylightZone(-180) },
    .{ "CLT", standardZone(-240) },
    .{ "CLST", daylightZone(-180) },
    .{ "EST", standardZone(-300) },
    .{ "EDT", daylightZone(-240) },
    .{ "CST", standardZone(-360) },
    .{ "CDT", daylightZone(-300) },
    .{ "MST", standardZone(-420) },
    .{ "MDT", daylightZone(-360) },
    .{ "PST", standardZone(-480) },
    .{ "PDT", daylightZone(-420) },
    .{ "AKST", standardZone(-540) },
    .{ "AKDT", daylightZone(-480) },
    .{ "HST", standardZone(-600) },
    .{ "HAST", standardZone(-600) },
    .{ "HADT", daylightZone(-540) },
    .{ "SST", standardZone(-720) },
    .{ "WAT", standardZone(60) },
    .{ "CET", standardZone(60) },
    .{ "CEST", daylightZone(120) },
    .{ "MET", standardZone(60) },
    .{ "MEZ", standardZone(60) },
    .{ "MEST", daylightZone(120) },
    .{ "MESZ", daylightZone(120) },
    .{ "EET", standardZone(120) },
    .{ "EEST", daylightZone(180) },
    .{ "CAT", standardZone(120) },
    .{ "SAST", standardZone(120) },
    .{ "EAT", standardZone(180) },
    .{ "MSK", standardZone(180) },
    .{ "MSD", daylightZone(240) },
    .{ "IST", standardZone(330) },
    .{ "SGT", standardZone(480) },
    .{ "KST", standardZone(540) },
    .{ "JST", standardZone(540) },
    .{ "GST", standardZone(600) },
    .{ "NZST", standardZone(720) },
    .{ "NZDT", daylightZone(780) },
};

const month_names = [_][]const u8{
    "JANUARY", "FEBRUARY", "MARCH",     "APRIL",   "MAY",      "JUNE",
    "JULY",    "AUGUST",   "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER",
};

/// Sunday first, matching `tm_wday`.
const weekday_names = [_][]const u8{
    "SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY",
};

const month_extras = [_]Keyword{.{ "SEPT", .{ .month = 9 } }};

const weekday_extras = [_]Keyword{
    .{ "TUES", .{ .weekday = 2 } },
    .{ "WEDNES", .{ .weekday = 3 } },
    .{ "THUR", .{ .weekday = 4 } },
    .{ "THURS", .{ .weekday = 4 } },
};

/// Each may also be written in the plural.
const unit_names = [_]Keyword{
    .{ "YEAR", .{ .unit = .{ .field = .year } } },
    .{ "MONTH", .{ .unit = .{ .field = .month } } },
    .{ "FORTNIGHT", .{ .unit = .{ .field = .day, .scale = 14 } } },
    .{ "WEEK", .{ .unit = .{ .field = .day, .scale = 7 } } },
    .{ "DAY", .{ .unit = .{ .field = .day } } },
    .{ "HOUR", .{ .unit = .{ .field = .hour } } },
    .{ "MINUTE", .{ .unit = .{ .field = .minute } } },
    .{ "MIN", .{ .unit = .{ .field = .minute } } },
    .{ "SECOND", .{ .unit = .{ .field = .second } } },
    .{ "SEC", .{ .unit = .{ .field = .second } } },
};

const relative_words = [_]Keyword{
    .{ "TOMORROW", .{ .day_shift = 1 } },
    .{ "YESTERDAY", .{ .day_shift = -1 } },
    .{ "TODAY", .{ .day_shift = 0 } },
    .{ "NOW", .{ .day_shift = 0 } },
    .{ "LAST", .{ .ordinal = -1 } },
    .{ "THIS", .{ .ordinal = 0 } },
    .{ "NEXT", .{ .ordinal = 1 } },
    .{ "FIRST", .{ .ordinal = 1 } },
    // No "second": that word is the unit.
    .{ "THIRD", .{ .ordinal = 3 } },
    .{ "FOURTH", .{ .ordinal = 4 } },
    .{ "FIFTH", .{ .ordinal = 5 } },
    .{ "SIXTH", .{ .ordinal = 6 } },
    .{ "SEVENTH", .{ .ordinal = 7 } },
    .{ "EIGHTH", .{ .ordinal = 8 } },
    .{ "NINTH", .{ .ordinal = 9 } },
    .{ "TENTH", .{ .ordinal = 10 } },
    .{ "ELEVENTH", .{ .ordinal = 11 } },
    .{ "TWELFTH", .{ .ordinal = 12 } },
    .{ "AGO", .{ .direction = -1 } },
    .{ "HENCE", .{ .direction = 1 } },
};

fn find(table: []const Keyword, word: []const u8) ?Token {
    for (table) |entry| {
        if (std.mem.eql(u8, entry[0], word)) return entry[1];
    }
    return null;
}

/// A month or weekday: the whole name, or its first three letters with or
/// without a period.
fn matchName(names: []const []const u8, word: []const u8) ?u8 {
    const short = word.len == 3 or (word.len == 4 and word[3] == '.');
    for (names, 0..) |name, i| {
        if (std.mem.eql(u8, name, word) or (short and std.mem.eql(u8, name[0..3], word[0..3])))
            return @intCast(i);
    }
    return null;
}

/// The abbreviations the zone in force uses around the reference time, which
/// a date string may name. They take precedence over the fixed table.
const LocalNames = struct {
    types: [2]tz.Type = undefined,
    isdst: [2]i8 = undefined,
    len: usize = 0,

    /// Looks at the reference time and three later points a quarter apart,
    /// keeping the first standard and the first daylight name seen.
    fn collect(zone: *const tz.Zone, now: i64) LocalNames {
        var names: LocalNames = .{};
        var seen = [2]bool{ false, false };
        var quarter: i64 = 0;
        while (quarter < 4) : (quarter += 1) {
            const ty = zone.at(now +| quarter * 90 * 86400);
            const slot: usize = @intFromBool(ty.isdst);
            if (seen[slot]) continue;
            seen[slot] = true;
            if (names.len == 1 and std.mem.eql(u8, names.types[0].name(), ty.name())) {
                names.isdst[0] = -1;
                continue;
            }
            names.types[names.len] = ty;
            names.isdst[names.len] = @intFromBool(ty.isdst);
            names.len += 1;
        }
        return names;
    }

    fn lookup(names: *const LocalNames, word: []const u8) ?Token {
        for (names.types[0..names.len], names.isdst[0..names.len]) |*ty, isdst| {
            if (std.mem.eql(u8, ty.name(), word))
                return .{ .zone = .{ .kind = .local, .isdst = isdst } };
        }
        return null;
    }
};

/// The military zone letters. A to M (without J) run east, N to Y west.
fn militaryZone(letter: u8) Token {
    const hours: i32 = switch (letter) {
        'A'...'I' => @as(i32, letter - 'A') + 1,
        'K'...'M' => @as(i32, letter - 'A'),
        'N'...'Y' => -@as(i32, letter - 'M'),
        else => 0,
    };
    return switch (letter) {
        'J' => .{ .zone = .{ .kind = .letter_j } },
        'T' => .{ .zone = .{ .kind = .letter_t, .minutes = hours * 60 } },
        else => standardZone(hours * 60),
    };
}

/// Meaning of an upper-cased word. The order of the searches matters where a
/// zone abbreviation of the user's spells some other word.
fn classify(word: []const u8, locals: *const LocalNames) Token {
    for ([_][]const u8{ "AM", "A.M." }) |s| if (std.mem.eql(u8, word, s)) return .am;
    for ([_][]const u8{ "PM", "P.M." }) |s| if (std.mem.eql(u8, word, s)) return .pm;

    if (matchName(&month_names, word)) |i| return .{ .month = i + 1 };
    if (find(&month_extras, word)) |t| return t;
    if (matchName(&weekday_names, word)) |i| return .{ .weekday = i };
    if (find(&weekday_extras, word)) |t| return t;

    if (find(&universal_names, word)) |t| return t;
    if (locals.lookup(word)) |t| return t;
    if (find(&zone_names, word)) |t| return t;

    if (std.mem.eql(u8, word, "DST")) return .dst;
    if (find(&unit_names, word)) |t| return t;
    if (word[word.len - 1] == 'S') {
        if (find(&unit_names, word[0 .. word.len - 1])) |t| return t;
    }
    if (find(&relative_words, word)) |t| return t;
    if (word.len == 1) return militaryZone(word[0]);

    // Zone abbreviations (only) may be written with periods, as in "U.T.C.".
    var bare_buf: [max_word]u8 = undefined;
    var n: usize = 0;
    for (word) |c| {
        if (c == '.') continue;
        bare_buf[n] = c;
        n += 1;
    }
    const bare = bare_buf[0..n];
    return find(&universal_names, bare) orelse locals.lookup(bare) orelse
        find(&zone_names, bare) orelse .junk;
}

/// Longer words are cut to this length before they are looked up, as observed.
const max_word = 19;

const Scanner = struct {
    text: []const u8,
    pos: usize = 0,
    locals: *const LocalNames,
    trace: ?*Trace = null,
    /// Where a number too large to read began.
    overflow_at: ?usize = null,

    fn peekByte(s: *const Scanner) u8 {
        return if (s.pos < s.text.len) s.text[s.pos] else 0;
    }

    fn skipSpace(s: *Scanner) void {
        while (std.ascii.isWhitespace(s.peekByte())) s.pos += 1;
    }

    /// Parentheses nest; an unclosed comment runs to the end.
    fn skipComment(s: *Scanner) void {
        var depth: usize = 0;
        while (s.pos < s.text.len) {
            const c = s.text[s.pos];
            s.pos += 1;
            if (c == '(') depth += 1;
            if (c == ')') depth -= 1;
            if (depth == 0) return;
        }
    }

    fn next(s: *Scanner) Token {
        while (true) {
            s.skipSpace();
            if (s.pos >= s.text.len) return .end;
            const c = s.text[s.pos];
            if (std.ascii.isDigit(c)) return s.number(.none);
            if (std.ascii.isAlphabetic(c)) return s.word();
            if (c == '(') {
                s.skipComment();
                continue;
            }
            s.pos += 1;
            switch (c) {
                '+', '-' => {
                    // The sign belongs to a number that may follow after
                    // blanks; of several signs the last counts. A sign with
                    // no number is ignored.
                    var sign = c;
                    while (true) {
                        s.skipSpace();
                        const d = s.peekByte();
                        if (d != '+' and d != '-') break;
                        sign = d;
                        s.pos += 1;
                    }
                    if (std.ascii.isDigit(s.peekByte()))
                        return s.number(if (sign == '-') .minus else .plus);
                },
                ':' => return .colon,
                ',' => return .comma,
                '/' => return .slash,
                '@' => return .at,
                else => return .junk,
            }
        }
    }

    fn word(s: *Scanner) Token {
        var buf: [max_word]u8 = undefined;
        var len: usize = 0;
        while (std.ascii.isAlphabetic(s.peekByte()) or s.peekByte() == '.') : (s.pos += 1) {
            if (len == buf.len) continue;
            buf[len] = std.ascii.toUpper(s.text[s.pos]);
            len += 1;
        }
        const token = classify(buf[0..len], s.locals);
        if (token == .junk) {
            if (s.trace) |t| {
                var bare: [max_word]u8 = undefined;
                const size = std.mem.replacementSize(u8, buf[0..len], ".", "");
                _ = std.mem.replace(u8, buf[0..len], ".", "", &bare);
                t.line("error: unknown word '{s}'", .{bare[0..size]});
            }
        }
        return token;
    }

    /// A number too large for 64 bits is junk.
    fn number(s: *Scanner, sign: @FieldType(Number, "sign")) Token {
        const start = s.pos;
        const negative = sign == .minus;
        var value: i64 = 0;
        var digits: usize = 0;
        var overflow = false;
        while (std.ascii.isDigit(s.peekByte())) : (s.pos += 1) {
            const d: i64 = s.text[s.pos] - '0';
            // Accumulate with the sign so that the minimum value fits.
            const scaled = std.math.mul(i64, value, 10) catch blk: {
                overflow = true;
                break :blk 0;
            };
            value = std.math.add(i64, scaled, if (negative) -d else d) catch blk: {
                overflow = true;
                break :blk 0;
            };
            digits += 1;
        }
        var n: Number = .{ .value = value, .digits = digits, .sign = sign, .decimal = false };

        const mark = s.peekByte();
        if ((mark == '.' or mark == ',') and s.pos + 1 < s.text.len and std.ascii.isDigit(s.text[s.pos + 1])) {
            s.pos += 1;
            n.decimal = true;
            var nanos: u32 = 0;
            var place: u32 = ns_per_s / 10;
            var dropped = false;
            while (std.ascii.isDigit(s.peekByte())) : (s.pos += 1) {
                const d: u32 = s.text[s.pos] - '0';
                if (place == 0) {
                    dropped = dropped or d != 0;
                } else {
                    nanos += d * place;
                    place /= 10;
                }
            }
            // Excess precision rounds towards minus infinity.
            if (negative) {
                nanos += @intFromBool(dropped);
                if (nanos != 0) {
                    n.value = std.math.sub(i64, n.value, 1) catch blk: {
                        overflow = true;
                        break :blk 0;
                    };
                    nanos = ns_per_s - nanos;
                }
            }
            n.nanos = nanos;
        }
        if (overflow and s.overflow_at == null) s.overflow_at = start;
        return if (overflow) .junk else .{ .number = n };
    }
};

// -------------------------------------------------------------------- parser

const Invalid = error{Invalid};

const Year = struct { value: i64, digits: usize };
const Meridian = enum { none, am, pm };

const TimeOfDay = struct {
    hour: i64,
    minute: i64 = 0,
    second: i64 = 0,
    nanos: u32 = 0,
    meridian: Meridian = .none,
};

const Relative = struct {
    year: i64 = 0,
    month: i64 = 0,
    day: i64 = 0,
    hour: i64 = 0,
    minute: i64 = 0,
    second: i64 = 0,
    /// Kept apart from `second` until the end; may be negative.
    nanos: i64 = 0,
};

/// What the items of one date string said.
const Fields = struct {
    date: ?struct { month: i64, day: i64 } = null,
    /// Only meaningful with `date`; a later pure number may supply it.
    year: ?Year = null,
    time: ?TimeOfDay = null,
    /// `counted` when the string put a number or ordinal word before the day.
    weekday: ?struct { day: u8, ordinal: i64, counted: bool } = null,
    /// How often each kind of item appeared: any of them twice is an error,
    /// but the whole string is read first. `zones` counts offsets and
    /// military letters, `local_zones` abbreviations of the zone in force.
    dates: u32 = 0,
    times: u32 = 0,
    days: u32 = 0,
    zones: u32 = 0,
    local_zones: u32 = 0,
    letters_j: u32 = 0,
    /// Dates and times that came from the number of a "12 +1 day" pair. They
    /// count as repeats, but GNU's trace shows the item after them in full.
    hybrid_dates: u32 = 0,
    hybrid_times: u32 = 0,
    /// Minutes east of UTC, when a zone item gave an offset.
    offset: ?i32 = null,
    /// Set by an abbreviation of the zone in force.
    local_isdst: ?i8 = null,
    has_relative: bool = false,
    relative: Relative = .{},

    fn repeated(f: *const Fields) bool {
        return f.dates > 1 or f.times > 1 or f.days > 1 or f.zones + f.local_zones + f.letters_j > 1;
    }
};

const Parser = struct {
    scanner: Scanner,
    ahead: [2]Token = undefined,
    ahead_len: usize = 0,
    f: Fields = .{},
    trace: ?*Trace = null,
    /// The year of the reference time, for tracing a date without one.
    ref_year: i64 = 0,
    /// End of the last token taken, and whether it was the end of the string:
    /// where a syntax error was noticed.
    ahead_end: [2]usize = undefined,
    taken_end: usize = 0,
    at_end: bool = false,

    fn peekAt(p: *Parser, k: usize) Token {
        while (p.ahead_len <= k) : (p.ahead_len += 1) {
            p.ahead[p.ahead_len] = p.scanner.next();
            p.ahead_end[p.ahead_len] = p.scanner.pos;
        }
        return p.ahead[k];
    }

    fn peek(p: *Parser) Token {
        return p.peekAt(0);
    }

    /// A syntax error found by looking ahead: it is at token `k`.
    fn noticed(p: *Parser, k: usize) void {
        p.taken_end = p.ahead_end[k];
        p.at_end = p.ahead[k] == .end;
    }

    fn take(p: *Parser) Token {
        const t = p.peek();
        p.taken_end = p.ahead_end[0];
        p.at_end = t == .end;
        p.ahead_len -= 1;
        if (p.ahead_len == 1) {
            p.ahead[0] = p.ahead[1];
            p.ahead_end[0] = p.ahead_end[1];
        }
        return t;
    }

    fn eat(p: *Parser, tag: std.meta.Tag(Token)) bool {
        if (p.peek() != tag) return false;
        _ = p.take();
        return true;
    }

    fn takeUnsigned(p: *Parser) Invalid!Number {
        const t = p.take();
        if (!t.isUnsigned()) return error.Invalid;
        return t.number;
    }

    // Each kind of item other than a relative one may appear once.

    fn setDate(p: *Parser, month: i64, day: i64, year: ?Year) void {
        p.f.dates +|= 1;
        p.f.date = .{ .month = month, .day = day };
        // A repeated date is an error anyway; a year once given stays seen.
        p.f.year = year orelse p.f.year;
    }

    fn setTime(p: *Parser, time: TimeOfDay) void {
        p.f.times +|= 1;
        p.f.time = time;
    }

    fn setZone(p: *Parser) void {
        p.f.zones +|= 1;
    }

    fn setWeekday(p: *Parser, day: u8, ordinal: i64, counted: bool) void {
        p.f.days +|= 1;
        p.f.weekday = .{ .day = day, .ordinal = ordinal, .counted = counted };
    }

    // What `--debug` says about each item. An item that repeats its kind is
    // named without its content.

    fn traceDate(p: *Parser, out: *Io.Writer) Io.Writer.Error!void {
        const date = p.f.date.?;
        const year = if (p.f.year) |y| y.value else p.ref_year;
        try out.print("(Y-M-D) {f}-{f}-{f}", .{
            Padded{ .value = year, .width = 4 }, Padded{ .value = date.month }, Padded{ .value = date.day },
        });
    }

    fn traceTime(p: *Parser, out: *Io.Writer) Io.Writer.Error!void {
        const time = p.f.time.?;
        try out.print("{f}:{f}:{f}", .{
            Padded{ .value = time.hour }, Padded{ .value = time.minute }, Padded{ .value = time.second },
        });
        if (time.nanos != 0) try out.print(".{d:0>9}", .{time.nanos});
        if (time.meridian == .pm) try out.writeAll("pm");
    }

    /// "parsed KIND part: CONTENT", for the items made of a date and a time.
    fn reportItem(p: *Parser, kind: []const u8, with_date: bool, with_time: bool, offset: ?i32) void {
        const t = p.trace orelse return;
        var buf: [256]u8 = undefined;
        var out: Io.Writer = .fixed(&buf);
        const first = (!with_date or p.f.dates - p.f.hybrid_dates == 1) and
            (!with_time or p.f.times - p.f.hybrid_times == 1);
        if (first) {
            if (with_date) p.traceDate(&out) catch {};
            if (with_date and with_time) out.writeByte(' ') catch {};
            if (with_time) p.traceTime(&out) catch {};
        }
        // The first offset of the string is shown even after a repeated item.
        if (offset) |m| if (p.f.zones == 1) {
            const gap: []const u8 = if (out.end == 0) "" else " ";
            out.print("{s}UTC{f}", .{ gap, Offset{ .seconds = @as(i64, m) * 60 } }) catch {};
        };
        t.line("parsed {s} part: {s}", .{ kind, out.buffered() });
    }

    fn reportZone(p: *Parser, minutes: i32) void {
        const t = p.trace orelse return;
        if (p.f.zones > 1) return t.line("parsed zone part: ", .{});
        t.line("parsed zone part: UTC{f}", .{Offset{ .seconds = @as(i64, minutes) * 60 }});
    }

    fn reportDay(p: *Parser) void {
        const t = p.trace orelse return;
        if (p.f.days > 1) return t.line("parsed day part: ", .{});
        var buf: [64]u8 = undefined;
        const w = p.f.weekday.?;
        t.line("parsed day part: {s} (day ordinal={d} number={d})", .{ dayName(&buf, &p.f), w.ordinal, w.day });
    }

    fn reportRelative(p: *Parser, kind: []const u8) void {
        const t = p.trace orelse return;
        const r = p.f.relative;
        var buf: [256]u8 = undefined;
        var out: Io.Writer = .fixed(&buf);
        const parts = [_]struct { i64, []const u8 }{
            .{ r.year, "year(s)" },      .{ r.month, "month(s)" }, .{ r.day, "day(s)" },
            .{ r.hour, "hour(s)" },      .{ r.minute, "minutes" }, .{ r.second, "seconds" },
            .{ r.nanos, "nanoseconds" },
        };
        for (parts) |part| {
            if (part[0] == 0) continue;
            const sign: []const u8 = if (part[0] < 0) "" else "+";
            const gap: []const u8 = if (out.end == 0) "" else " ";
            out.print("{s}{s}{d} {s}", .{ gap, sign, part[0], part[1] }) catch {};
        }
        t.line("parsed {s} part: {s}", .{ kind, if (out.end == 0) "today/this/now" else out.buffered() });
    }

    /// The whole string: either "@seconds" or a list of items.
    fn run(p: *Parser) Invalid!?Timespec {
        if (p.eat(.at)) {
            const t = p.take();
            if (t != .number) return error.Invalid;
            if (p.trace) |trace| trace.line("parsed number of seconds part: number of seconds: {d}", .{t.number.value});
            if (p.take() != .end) return error.Invalid;
            return .{ .sec = t.number.value, .nsec = t.number.nanos };
        }
        while (p.peek() != .end) try p.item();
        return null;
    }

    fn item(p: *Parser) Invalid!void {
        switch (p.take()) {
            .number => |n| if (n.decimal or n.sign != .none) {
                // Only a relative item starts with a sign or a fraction.
                const t = p.take();
                if (t != .unit) return error.Invalid;
                try p.relativeItem(n, t.unit);
                p.reportRelative("relative");
            } else try p.afterNumber(n),
            .month => |m| try p.afterMonth(m),
            .weekday => |d| {
                p.setWeekday(d, 0, false);
                // "Monday," as in the usual English and RFC 5322 forms; a
                // counted weekday takes no comma.
                _ = p.eat(.comma);
                p.reportDay();
            },
            .ordinal => |o| switch (p.take()) {
                .unit => |u| {
                    try p.relativeItem(plain(o), u);
                    p.reportRelative("relative");
                },
                .weekday => |d| {
                    p.setWeekday(d, o, true);
                    p.reportDay();
                },
                else => return error.Invalid,
            },
            .unit => |u| {
                try p.relativeItem(plain(1), u);
                p.reportRelative("relative");
            },
            .day_shift => |d| {
                p.f.has_relative = true;
                try accumulate(&p.f.relative.day, d);
                p.reportRelative("relative");
            },
            .zone => |z| try p.afterZone(z),
            .end, .colon, .comma, .slash, .at, .am, .pm, .direction, .dst, .junk => return error.Invalid,
        }
    }

    fn plain(value: i64) Number {
        return .{ .value = value, .digits = 1, .sign = .none, .decimal = false };
    }

    /// A count and a unit, with the "ago" or "hence" that may follow.
    fn relativeItem(p: *Parser, n: Number, unit: Unit) Invalid!void {
        // Fractions are for seconds only: an error at the unit itself.
        if (n.decimal and unit.field != .second) return error.Invalid;
        var direction: i8 = 1;
        if (p.peek() == .direction) direction = p.take().direction;
        try p.addRelative(n, unit, direction);
    }

    fn addRelative(p: *Parser, n: Number, unit: Unit, direction: i8) Invalid!void {
        // Fractions are for seconds only.
        if (n.decimal and unit.field != .second) return error.Invalid;
        var value = std.math.mul(i64, n.value, unit.scale) catch return error.Invalid;
        var nanos: i64 = n.nanos;
        if (direction < 0) {
            value = std.math.negate(value) catch return error.Invalid;
            nanos = -nanos;
        }
        const r = &p.f.relative;
        p.f.has_relative = true;
        switch (unit.field) {
            .year => try accumulate(&r.year, value),
            .month => try accumulate(&r.month, value),
            .day => try accumulate(&r.day, value),
            .hour => try accumulate(&r.hour, value),
            .minute => try accumulate(&r.minute, value),
            .second => {
                try accumulate(&r.second, value);
                r.nanos +|= nanos;
            },
        }
    }

    fn accumulate(sum: *i64, value: i64) Invalid!void {
        sum.* = std.math.add(i64, sum.*, value) catch return error.Invalid;
    }

    /// A signed number directly followed by a unit. After a bare number or a
    /// bare zone name such a pair is read together with it, and then takes no
    /// "ago" (observed behaviour).
    fn signedRelativeFollows(p: *Parser) bool {
        return p.peek().isSigned() and p.peekAt(1) == .unit;
    }

    fn takeSignedRelative(p: *Parser) Invalid!void {
        const n = p.take().number;
        const u = p.take().unit;
        try p.addRelative(n, u, 1);
    }

    fn afterNumber(p: *Parser, n: Number) Invalid!void {
        switch (p.peek()) {
            .colon => {
                const offset = try p.clock(n.value, true);
                p.reportItem("time", false, true, offset);
            },
            .am, .pm => {
                p.setTime(.{ .hour = n.value, .meridian = p.meridian() });
                p.reportItem("time", false, true, null);
            },
            .unit => |u| {
                _ = p.take();
                try p.relativeItem(n, u);
                p.reportRelative("relative");
            },
            .weekday => |d| {
                _ = p.take();
                p.setWeekday(d, n.value, true);
                p.reportDay();
            },
            // 14 November [2022], also 14-nov-2022.
            .month => |m| {
                _ = p.take();
                var year: ?Year = null;
                if (p.peek().isInteger()) {
                    const y = p.take().number;
                    // The number is kept negated, as after a hyphen. A negative
                    // one then means its size, with no century added: "+99"
                    // is the year 99 as written.
                    year = switch (y.sign) {
                        .none => .{ .value = y.value, .digits = y.digits },
                        .plus => .{ .value = -y.value, .digits = y.digits },
                        .minus => try hyphenated(y),
                    };
                }
                p.setDate(m, n.value, year);
                p.reportItem("date", true, false, null);
            },
            .slash => try p.slashDate(n),
            .number => |s| {
                if (s.decimal or s.sign == .none) return p.numberItem(n);
                if (p.peekAt(1).isSigned()) {
                    try p.isoDate(n);
                } else if (p.peekAt(1) == .unit) {
                    switch (p.pureNumber(n)) {
                        .year => {},
                        .date => p.f.hybrid_dates +|= 1,
                        .time => p.f.hybrid_times +|= 1,
                    }
                    try p.takeSignedRelative();
                    p.reportRelative("hybrid");
                } else {
                    // An hour with a zone correction, as in "12+01".
                    p.setTime(.{ .hour = n.value });
                    p.setZone();
                    p.f.offset = try p.correction();
                    p.reportItem("time", false, true, p.f.offset);
                }
            },
            else => p.numberItem(n),
        }
    }

    /// In "14-nov-2022" and "2022-11-14" the hyphens reach the parser as the
    /// signs of the numbers, so the value meant is the negation.
    fn hyphenated(n: Number) Invalid!Year {
        return .{ .value = std.math.negate(n.value) catch return error.Invalid, .digits = n.digits };
    }

    /// What a number means when no neighbour says so (manual, "Pure numbers").
    fn pureNumber(p: *Parser, n: Number) enum { year, date, time } {
        const f = &p.f;
        if (f.date != null and f.year == null and !f.has_relative and (n.digits > 2 or f.time != null)) {
            f.year = .{ .value = n.value, .digits = n.digits };
            return .year;
        }
        if (n.digits > 4) {
            // [YY]YYMMDD
            const year: Year = .{ .value = @divTrunc(n.value, 10000), .digits = n.digits - 4 };
            p.setDate(@rem(@divTrunc(n.value, 100), 100), @rem(n.value, 100), year);
            return .date;
        }
        if (n.digits > 2) {
            p.setTime(.{ .hour = @divTrunc(n.value, 100), .minute = @rem(n.value, 100) });
        } else {
            p.setTime(.{ .hour = n.value });
        }
        return .time;
    }

    fn numberItem(p: *Parser, n: Number) void {
        switch (p.pureNumber(n)) {
            .year => if (p.trace) |t| t.line("parsed number part: year: {f}", .{Padded{ .value = n.value, .width = 4 }}),
            .date => p.reportItem("number", true, false, null),
            .time => p.reportItem("number", false, true, null),
        }
    }

    /// Takes an "am" or "pm" if one is next.
    fn meridian(p: *Parser) Meridian {
        const m: Meridian = switch (p.peek()) {
            .am => .am,
            .pm => .pm,
            else => return .none,
        };
        _ = p.take();
        return m;
    }

    /// hour:minute[:second[.fraction]], then am/pm or a zone correction,
    /// whose offset is returned. An ISO 8601 time takes no am/pm.
    fn clock(p: *Parser, hour: i64, twelve_hour: bool) Invalid!?i32 {
        if (!p.eat(.colon)) return error.Invalid;
        var time: TimeOfDay = .{ .hour = hour, .minute = (try p.takeUnsigned()).value };
        if (p.eat(.colon)) {
            const t = p.take();
            if (t != .number or t.number.sign != .none) return error.Invalid;
            time.second = t.number.value;
            time.nanos = t.number.nanos;
        }
        if (twelve_hour) time.meridian = p.meridian();
        p.setTime(time);
        if (time.meridian != .none or !p.peek().isSigned()) return null;
        p.setZone();
        p.f.offset = try p.correction();
        return p.f.offset;
    }

    /// ±h, ±hh, ±hmm, ±hhmm or ±h:mm, in minutes; at most a day.
    fn correction(p: *Parser) Invalid!i32 {
        const n = p.take().number;
        const size: u64 = @abs(n.value);
        var hours: u64 = size;
        var minutes: u64 = 0;
        if (p.eat(.colon)) {
            minutes = @intCast((try p.takeUnsigned()).value);
        } else if (n.digits > 2) {
            hours = size / 100;
            minutes = size % 100;
        }
        const day = 24 * 60;
        if (hours > day or minutes > day or hours * 60 + minutes > day) return error.Invalid;
        const total: i32 = @intCast(hours * 60 + minutes);
        return if (n.sign == .minus) -total else total;
    }

    /// month/day[/year], or year/month/day when the first has four digits.
    fn slashDate(p: *Parser, first: Number) Invalid!void {
        _ = p.take();
        const second = try p.takeUnsigned();
        if (!p.eat(.slash)) {
            p.setDate(first.value, second.value, null);
            return p.reportItem("date", true, false, null);
        }
        const third = try p.takeUnsigned();
        if (first.digits >= 4) {
            if (p.trace) |t| t.line("warning: value {d} has {d} digits. Assuming YYYY/MM/DD", .{ first.value, first.digits });
            p.setDate(second.value, third.value, .{ .value = first.value, .digits = first.digits });
        } else {
            if (p.trace) |t| t.line("warning: value {d} has less than 4 digits. Assuming MM/DD/YY[YY]", .{first.value});
            p.setDate(first.value, second.value, .{ .value = third.value, .digits = third.digits });
        }
        p.reportItem("date", true, false, null);
    }

    /// year-month-day, and the ISO 8601 time that a "T" may attach to it.
    fn isoDate(p: *Parser, year: Number) Invalid!void {
        const month = try hyphenated(p.take().number);
        const day = try hyphenated(p.take().number);
        p.setDate(month.value, day.value, .{ .value = year.value, .digits = year.digits });

        // A "T" here announces a time: without a number it is an error.
        const t = p.peek();
        if (t != .zone or t.zone.kind != .letter_t) return p.reportItem("date", true, false, null);
        if (!p.peekAt(1).isUnsigned()) {
            p.noticed(1);
            return error.Invalid;
        }
        _ = p.take();
        const hour = p.take().number.value;
        var offset: ?i32 = null;
        switch (p.peek()) {
            .colon => offset = try p.clock(hour, false),
            else => {
                // An hour alone needs a correction after it.
                if (!p.peek().isSigned()) {
                    p.noticed(0);
                    return error.Invalid;
                }
                p.setTime(.{ .hour = hour });
                p.setZone();
                p.f.offset = try p.correction();
                offset = p.f.offset;
            },
        }
        p.reportItem("datetime", true, true, offset);
    }

    /// November 14[, 2022], also nov-14-2022.
    fn afterMonth(p: *Parser, month: u8) Invalid!void {
        const t = p.take();
        if (!t.isInteger()) return error.Invalid;
        if (t.number.sign == .none) {
            var year: ?Year = null;
            if (p.eat(.comma)) {
                const y = try p.takeUnsigned();
                year = .{ .value = y.value, .digits = y.digits };
            }
            p.setDate(month, t.number.value, year);
        } else {
            if (!p.peek().isSigned()) {
                p.noticed(0);
                return error.Invalid;
            }
            const day = try hyphenated(t.number);
            const year = try hyphenated(p.take().number);
            p.setDate(month, day.value, year);
        }
        p.reportItem("date", true, false, null);
    }

    fn afterZone(p: *Parser, z: ZoneWord) Invalid!void {
        switch (z.kind) {
            .letter_j => {
                p.f.letters_j +|= 1;
                if (p.trace) |t| t.line("parsed J part: ", .{});
            },
            .daylight => {
                p.setZone();
                p.f.offset = z.minutes;
                p.reportZone(z.minutes);
            },
            .local => {
                p.f.local_zones +|= 1;
                p.f.local_isdst = z.isdst;
                const dst = p.eat(.dst);
                if (dst) p.f.local_isdst = 1;
                const t = p.trace orelse return;
                if (p.f.local_zones > 1) return t.line("parsed local_zone part: ", .{});
                const suffix: []const u8 = if (dst) " DST" else "";
                t.line("parsed local_zone part: isdst={d}{s}", .{ p.f.local_isdst.?, suffix });
            },
            .letter_t => {
                p.setZone();
                p.f.offset = z.minutes;
                if (p.signedRelativeFollows()) {
                    try p.takeSignedRelative();
                    p.reportRelative("relative");
                } else if (p.peek().isSigned()) {
                    // The letter takes no correction.
                    p.noticed(1);
                    return error.Invalid;
                }
                p.reportZone(z.minutes);
            },
            .standard => {
                p.setZone();
                var minutes = z.minutes;
                if (p.eat(.dst)) {
                    minutes += 60;
                } else if (p.signedRelativeFollows()) {
                    try p.takeSignedRelative();
                    p.reportRelative("relative");
                } else if (p.peek().isSigned()) {
                    minutes += try p.correction();
                }
                p.f.offset = minutes;
                p.reportZone(minutes);
            },
        }
    }
};

// ---------------------------------------------------------------- evaluation

fn intField(value: i64) Invalid!i64 {
    if (std.math.cast(i32, value) == null) return error.Invalid;
    return value;
}

fn addInt(a: i64, b: i64) Invalid!i64 {
    return intField(std.math.add(i64, a, b) catch return error.Invalid);
}

fn addTime(t: *i64, count: i64, unit: i64) Invalid!void {
    const seconds = std.math.mul(i64, count, unit) catch return error.Invalid;
    t.* = std.math.add(i64, t.*, seconds) catch return error.Invalid;
}

fn hourOfDay(time: TimeOfDay) Invalid!i64 {
    if (time.meridian == .none) {
        if (time.hour < 0 or time.hour > 23) return error.Invalid;
        return time.hour;
    }
    if (time.hour < 1 or time.hour > 12) return error.Invalid;
    const half: i64 = if (time.meridian == .pm) 12 else 0;
    return @mod(time.hour, 12) + half;
}

/// The name `--debug` gives the weekday item: "Mon", "next/first Mon".
fn dayName(buf: []u8, f: *const Fields) []const u8 {
    const w = f.weekday.?;
    const words = [_][]const u8{
        "last",  "this",    "next/first", "(SECOND)", "third", "fourth",   "fifth",
        "sixth", "seventh", "eighth",     "ninth",    "tenth", "eleventh", "twelfth",
    };
    const names = [_][]const u8{ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" };
    const name = names[w.day % 7];
    if (!w.counted) return name;
    if (w.ordinal >= -1 and w.ordinal <= 12) {
        return std.fmt.bufPrint(buf, "{s} {s}", .{ words[@intCast(w.ordinal + 1)], name }) catch name;
    }
    return std.fmt.bufPrint(buf, "{d} {s}", .{ w.ordinal, name }) catch name;
}

/// Why the fields of a well-formed string name no time.
fn fail(trace: ?*Trace, comptime fmt: []const u8, args: anytype) Invalid {
    if (trace) |t| t.line("error: " ++ fmt, args);
    return error.Invalid;
}

fn requested(c: Civil, offset: ?i32) Stamp {
    return .{
        .year = c.year,
        .month = c.month + 1,
        .day = c.day,
        .hour = c.hour,
        .minute = c.minute,
        .second = c.second,
        .offset = offset,
    };
}

fn stampAt(zone: *const tz.Zone, t: i64, offset: ?i32) Stamp {
    return .ofTm(tz.localtime(zone, t), offset);
}

/// The instant `f` names, taking from `now` whatever it leaves open.
///
/// The order of the steps shows in the results around clock changes: the date
/// and time are fixed first, then the weekday, then years, months and days on
/// the calendar, then the zone's offset, and last hours, minutes and seconds
/// as elapsed time.
fn resolve(f: *const Fields, zone: *const tz.Zone, now: Timespec, trace: ?*Trace) Invalid!Timespec {
    const ref = tz.localtime(zone, now.sec);
    if (!fitsYear(ref.year)) return error.Invalid;

    var start: Civil = .{
        .year = ref.year,
        .month = @as(i64, ref.mon) - 1,
        .day = ref.mday,
        .hour = ref.hour,
        .minute = ref.min,
        .second = ref.sec,
    };
    var nanos: i64 = now.nsec;
    // Without a date, weekday or time of its own the string keeps the
    // reference's kind of time, even when midnight today was of the other.
    var isdst: i8 = @intFromBool(ref.isdst);
    if (f.date != null or f.weekday != null or f.time != null) isdst = -1;

    const overflow = "year, month, or day overflow";
    if (f.date) |date| {
        if (f.year) |y| {
            // Only the month-day-year forms with signs give a negative year.
            start.year = if (y.value < 0) std.math.negate(y.value) catch return fail(trace, overflow, .{}) else y.value;
            if (y.digits == 2 and y.value >= 0) {
                start.year = century(y.value);
                if (trace) |t| t.line("warning: adjusting year value {d} to {d}", .{ y.value, start.year });
            }
            if (!fitsYear(start.year)) {
                if (trace) |t| t.line("error: out-of-range year {d}", .{start.year});
                return fail(trace, overflow, .{});
            }
        }
        start.month = intField(std.math.sub(i64, date.month, 1) catch return fail(trace, overflow, .{})) catch
            return fail(trace, overflow, .{});
        start.day = intField(date.day) catch return fail(trace, overflow, .{});
    }

    if (f.time) |time| {
        start.hour = hourOfDay(time) catch {
            const suffix: []const u8 = switch (time.meridian) {
                .none => "",
                .am => "am",
                .pm => "pm",
            };
            return fail(trace, "invalid hour {d}{s}", .{ time.hour, suffix });
        };
        start.minute = try intField(time.minute);
        start.second = try intField(time.second);
        nanos = time.nanos;
        if (trace) |t| t.line("using specified time as starting value: '{f}:{f}:{f}'", .{
            Padded{ .value = start.hour }, Padded{ .value = start.minute }, Padded{ .value = start.second },
        });
    } else if (!f.has_relative or f.date != null or f.weekday != null) {
        // Only a purely relative string ("tomorrow") keeps the time of day.
        start.hour = 0;
        start.minute = 0;
        start.second = 0;
        nanos = 0;
        if (trace) |t| t.line("warning: using midnight as starting time: 00:00:00", .{});
    } else if (trace) |t| {
        t.line("using current time as starting value: '{f}:{f}:{f}'", .{
            Padded{ .value = start.hour }, Padded{ .value = start.minute }, Padded{ .value = start.second },
        });
    }
    if (f.local_isdst) |d| {
        // No time of a zone that has no daylight saving is in it.
        if (d > 0 and !zone.hasDaylight()) return error.Invalid;
        isdst = d;
    }

    // Whether `t` is the wall clock read in `zone`, so that an offset given in
    // the string still has to be applied.
    var is_wall = true;
    var t = start.toTime(zone, isdst);
    if (!start.matches(zone, t)) {
        // A time skipped here by a clock change still exists at the offset
        // the string itself gave.
        const minutes = f.offset orelse {
            if (trace) |tr| trace_mod.invalidTime(tr, requested(start, null), stampAt(zone, t, null));
            return error.Invalid;
        };
        const fixed: tz.Zone = .{ .gpa = zone.gpa, .rule = .{ .std = .{ .utoff = minutes * 60, .isdst = false } } };
        t = start.toTime(&fixed, isdst);
        if (!start.matches(&fixed, t)) {
            if (trace) |tr| trace_mod.invalidTime(tr, requested(start, minutes), stampAt(&fixed, t, minutes));
            return error.Invalid;
        }
        is_wall = false;
    }
    if (f.date == null and f.weekday == null) {
        if (trace) |tr| tr.line("using current date as starting value: '(Y-M-D) {d}-{f}-{f}'", .{
            start.year, Padded{ .value = start.month + 1 }, Padded{ .value = start.day },
        });
    }
    // The date reached so far. It starts as the one just validated, which is
    // not necessarily the date of `t` in `zone`.
    var day = start;
    // The wall clock reached so far, as the trace shows it.
    var shown = requested(start, f.offset);
    var name_buf: [64]u8 = undefined;

    // A weekday beside a calendar date is only a remark about it.
    if (f.weekday) |w| if (f.date != null) {
        if (trace) |tr| tr.line("warning: day ({s}) ignored when explicit dates are given", .{dayName(&name_buf, f)});
    } else {
        const today = @mod(tz.daysFromCivil(day.year, day.month + 1, day.day) + 4, 7);
        var weeks = w.ordinal;
        // The coming such day is already the first one, unless that is today.
        if (weeks > 0 and today != w.day) weeks -= 1;
        const ahead = @mod(@as(i64, w.day) - today, 7);
        const moved: Invalid!i64 = if (std.math.mul(i64, weeks, 7)) |days|
            if (std.math.add(i64, days, ahead)) |sum| addInt(day.day, sum) else |_| error.Invalid
        else |_|
            error.Invalid;
        day.day = moved catch return fail(trace, "day '{s}' (day ordinal={d} number={d}) resulted in an invalid date", .{
            dayName(&name_buf, f), w.ordinal, w.day,
        });
        t = day.toTime(zone, -1);
        is_wall = true;
        const tm = tz.localtime(zone, t);
        day.year = tm.year;
        day.month = @as(i64, tm.mon) - 1;
        day.day = tm.mday;
        shown = .ofTm(tm, f.offset);
        if (trace) |tr| tr.line("new start date: '{s}' is '{f}'", .{ dayName(&name_buf, f), shown });
    };
    if (trace) |tr| tr.line("starting date/time: '{f}'", .{shown});

    const r = f.relative;
    if (r.year != 0 or r.month != 0 or r.day != 0) {
        const bad_date = "adding relative date resulted in an invalid date";
        if (trace) |tr| {
            if ((r.year != 0 or r.month != 0) and day.day != 15)
                tr.line("warning: when adding relative months/years, it is recommended to specify the 15th of the months", .{});
            if (r.day != 0 and start.hour != 12)
                tr.line("warning: when adding relative days, it is recommended to specify noon", .{});
        }
        if (!fitsYear(day.year)) return fail(trace, bad_date, .{});
        // The time of day is the one asked for, even if a clock change moved
        // the weekday step off it.
        var c = start;
        c.year = 1900 + (addInt(day.year - 1900, r.year) catch return fail(trace, bad_date, .{}));
        c.month = addInt(day.month, r.month) catch return fail(trace, bad_date, .{});
        c.day = addInt(day.day, r.day) catch return fail(trace, bad_date, .{});
        t = c.toTime(zone, isdst);
        is_wall = true;
        // The calendar step may not leave the years struct tm holds.
        const tm = tz.localtime(zone, t);
        if (!fitsYear(tm.year)) return fail(trace, bad_date, .{});
        shown = .ofTm(tm, f.offset);
        if (trace) |tr| {
            tr.line("after date adjustment ({s}{d} years, {s}{d} months, {s}{d} days),", .{
                plus(r.year), r.year, plus(r.month), r.month, plus(r.day), r.day,
            });
            tr.line("    new date/time = '{f}'", .{shown});
            if (isdst != -1 and @intFromBool(tm.isdst) != @intFromBool(isdst > 0))
                tr.line("warning: daylight saving time changed after date adjustment", .{});
            // The month was too short for the day, which spilled into the next.
            if ((r.year != 0 or r.month != 0) and r.day == 0 and tm.mday != day.day) {
                tr.line("warning: month/year adjustment resulted in shifted dates:", .{});
                tr.line("     adjusted Y M D: {d} {f} {f}", .{ c.year, Padded{ .value = c.month + 1 }, Padded{ .value = c.day } });
                tr.line("   normalized Y M D: {d} {f} {f}", .{ tm.year, Padded{ .value = tm.mon }, Padded{ .value = tm.mday } });
            }
        }
    }

    // The kind of time of the wall clock, before an offset moves the instant.
    const wall_isdst = if (trace != null) zone.at(t).isdst else false;
    if (f.offset) |minutes| if (is_wall) {
        // Read the same wall clock at the given offset instead.
        try addTime(&t, @as(i64, zone.at(t).utoff) - @as(i64, minutes) * 60, 1);
    };
    if (trace) |tr| tr.line("'{f}' = {d} epoch-seconds", .{ shown, t });

    const bad_time = "adding relative time caused an overflow";
    addTime(&t, r.hour, 3600) catch return fail(trace, bad_time, .{});
    addTime(&t, r.minute, 60) catch return fail(trace, bad_time, .{});
    addTime(&t, r.second, 1) catch return fail(trace, bad_time, .{});
    nanos +|= r.nanos;
    addTime(&t, @divFloor(nanos, ns_per_s), 1) catch return fail(trace, bad_time, .{});
    if (trace) |tr| if (r.hour != 0 or r.minute != 0 or r.second != 0 or r.nanos != 0) {
        tr.line("after time adjustment ({s}{d} hours, {s}{d} minutes, {s}{d} seconds, {s}{d} ns),", .{
            plus(r.hour),   r.hour,   plus(r.minute), r.minute,
            plus(r.second), r.second, plus(r.nanos),  r.nanos,
        });
        tr.line("    new time = {d} epoch-seconds", .{t});
        if (wall_isdst != zone.at(t).isdst)
            tr.line("warning: daylight saving time changed after time adjustment", .{});
    };
    return .{ .sec = t, .nsec = @intCast(@mod(nanos, ns_per_s)) };
}

/// The sign C's "%+d" writes before a number that is not negative.
fn plus(value: i64) []const u8 {
    return if (value < 0) "" else "+";
}

// ---------------------------------------------------------------- entry point

/// A leading `TZ="rule"`, where the rule may escape `"` and `\` with a
/// backslash. `quoted` is the rule as written.
const ZonePrefix = struct { quoted: []const u8, rest: []const u8 };

fn zonePrefix(text: []const u8) ?ZonePrefix {
    const trimmed = std.mem.trimStart(u8, text, &std.ascii.whitespace);
    const open = "TZ=\"";
    if (!std.mem.startsWith(u8, trimmed, open)) return null;
    var i: usize = open.len;
    while (i < trimmed.len) : (i += 1) {
        switch (trimmed[i]) {
            '"' => return .{ .quoted = trimmed[open.len..i], .rest = trimmed[i + 1 ..] },
            '\\' => {
                i += 1;
                if (i >= trimmed.len or (trimmed[i] != '"' and trimmed[i] != '\\')) return null;
            },
            else => {},
        }
    }
    return null;
}

fn parseIn(zone: *const tz.Zone, text: []const u8, now: Timespec, trace: ?*Trace) ?Timespec {
    // No NUL is allowed; the scanner alone would skip one inside a comment.
    if (std.mem.indexOfScalar(u8, text, 0) != null) return null;
    const locals = LocalNames.collect(zone, now.sec);
    var p: Parser = .{ .scanner = .{ .text = text, .locals = &locals, .trace = trace }, .trace = trace };
    if (trace != null) p.ref_year = tz.localtime(zone, now.sec).year;
    // A blank string is midnight today, as if it were the hour "0". Comments
    // or stray signs alone are not the same: they leave the time unspecified.
    if (std.mem.trimStart(u8, text, &std.ascii.whitespace).len == 0) {
        p.setTime(.{ .hour = 0 });
        p.reportItem("number", false, true, null);
    }
    const absolute = p.run() catch {
        if (trace) |t| syntaxError(t, &p);
        return null;
    };
    if (trace) |t| {
        const f = &p.f;
        if (absolute != null) {
            t.line("input timezone: '@timespec' - always UTC", .{});
        } else if (f.offset) |minutes| {
            t.line("input timezone: parsed date/time string ({f})", .{Offset{ .seconds = @as(i64, minutes) * 60 }});
        } else t.inputZone(if (f.local_isdst) |d| d > 0 else false);
    }
    if (p.f.repeated()) {
        const t = trace orelse return null;
        if (p.f.times > 1) t.line("error: seen multiple time parts", .{});
        if (p.f.dates > 1) t.line("error: seen multiple date parts", .{});
        if (p.f.days > 1) t.line("error: seen multiple days parts", .{});
        if (p.f.zones + p.f.local_zones + p.f.letters_j > 1) t.line("error: seen multiple time-zone parts", .{});
        return null;
    }
    const result = absolute orelse resolve(&p.f, zone, now, trace) catch return null;
    if (trace) |t| t.final(zone, result.sec, result.nsec);
    return result;
}

/// Say that the string is not made of date items, and from where on it was not
/// read.
fn syntaxError(t: *Trace, p: *const Parser) void {
    const text = p.scanner.text;
    const from = p.scanner.overflow_at orelse p.taken_end;
    if (from >= text.len and (!t.batch or p.at_end)) return t.line("error: parsing failed", .{});
    // The newline of a batch line is part of what GNU was reading.
    const newline: []const u8 = if (t.batch) "\n" else "";
    t.line("error: parsing failed, stopped at '{s}{s}'", .{ text[@min(from, text.len)..], newline });
}

/// Parse `text` relative to `now` in `zone_default`. Returns null for an
/// invalid date. A `TZ="..."` prefix in the text loads the zone it names, for
/// which `gpa` and `io` are used.
pub fn parse(gpa: std.mem.Allocator, io: Io, text_in: []const u8, now: Timespec, zone_default: *const tz.Zone) ?Timespec {
    return parseTraced(gpa, io, text_in, now, zone_default, null);
}

/// `parse`, also writing to `trace` how the string was read (`date --debug`).
pub fn parseTraced(
    gpa: std.mem.Allocator,
    io: Io,
    text_in: []const u8,
    now: Timespec,
    zone_default: *const tz.Zone,
    trace: ?*Trace,
) ?Timespec {
    if (trace) |t| t.tz_string = null;
    const prefix = zonePrefix(text_in) orelse return parseIn(zone_default, text_in, now, trace);

    const rule = gpa.alloc(u8, prefix.quoted.len) catch return null;
    defer gpa.free(rule);
    var n: usize = 0;
    var i: usize = 0;
    while (i < prefix.quoted.len) : (i += 1) {
        if (prefix.quoted[i] == '\\') i += 1;
        rule[n] = prefix.quoted[i];
        n += 1;
    }
    var zone = tz.load(gpa, io, rule[0..n]);
    defer zone.deinit();
    if (trace) |t| t.tz_string = rule[0..n];
    defer if (trace) |t| {
        t.tz_string = null;
    };
    return parseIn(&zone, prefix.rest, now, trace);
}

// --------------------------------------------------------------------- tests

test "parse basics" {
    const t = std.testing;
    var z = tz.Zone.utc(t.allocator);
    const r = parse(t.allocator, undefined, "2024-02-29", .{ .sec = 1700000000, .nsec = 0 }, &z);
    try t.expect(r != null);
    try t.expectEqual(@as(i64, 1709164800), r.?.sec);
}

/// Tuesday 2021-06-15 14:35:46.5 UTC.
const test_now: Timespec = .{ .sec = 1623767746, .nsec = 500_000_000 };

fn expectParses(zone: *const tz.Zone, text: []const u8, sec: i64, nsec: u32) !void {
    const r = parse(std.testing.allocator, std.testing.io, text, test_now, zone) orelse {
        std.debug.print("no date: {s}\n", .{text});
        return error.TestUnexpectedResult;
    };
    std.testing.expectEqual(Timespec{ .sec = sec, .nsec = nsec }, r) catch |e| {
        std.debug.print("wrong date: {s}\n", .{text});
        return e;
    };
}

test "items in various forms" {
    var z = tz.Zone.utc(std.testing.allocator);
    const noon = 1709208000; // 2024-02-29 12:00 UTC
    for ([_][]const u8{
        "2024-02-29 12:00",                "2024-02-29T12:00Z",
        "02/29/2024 12pm",                 "29 Feb 2024 12:00 UTC",
        "29-feb-24 1200 (comment) j",      "20240229 12",
        "12:00 +0100 20240229 +1 hour",    "TZ=\"XXX3\" 2024-02-29 09:00",
        "Thu, 29 Feb 2024 07:00:00 -0500",
    }) |text| try expectParses(&z, text, noon, 0);
    try expectParses(&z, "now", test_now.sec, test_now.nsec);
    try expectParses(&z, "", 1623715200, 0);
    try expectParses(&z, "tomorrow", test_now.sec + 86400, test_now.nsec);
    try expectParses(&z, "1 week 2 days ago", test_now.sec + 5 * 86400, test_now.nsec);
    try expectParses(&z, "next monday", 1624233600, 0);
    try expectParses(&z, "@-1.25", -2, 750_000_000);
    try expectParses(&z, "1.5 sec ago", test_now.sec - 1, 0);
    // The signed number after a time is a zone, not a count.
    try expectParses(&z, "12:00 +1 day", 1623754800 + 86400, 0);
}

test "nothing overflows" {
    var z = tz.Zone.utc(std.testing.allocator);
    for ([_][]const u8{
        "99999999999999999999-01-01",   "9999999999999999 years",
        "12:00 +1:9223372036854775807", "jun -9223372036854775808 -1",
        "-9223372036854775808.5 sec",   "-9223372036854775808 sec ago",
        "9223372036854775807 monday",   "2147485548-01-01",
        "1/9223372036854775807",        "9223372036854775807/1/1",
        "2000-01-01 2147483648 days",   "9223372036854775807 sec 1 sec",
        "TZ=\"",                        "12:00 \x00",
        ")",                            "(\x00)",
    }) |text| {
        try std.testing.expect(parse(std.testing.allocator, std.testing.io, text, test_now, &z) == null);
    }
    for ([_]i64{ std.math.minInt(i64), std.math.maxInt(i64) }) |sec| {
        try std.testing.expect(parse(std.testing.allocator, std.testing.io, "now", .{ .sec = sec, .nsec = 0 }, &z) == null);
        try std.testing.expect(posixTime(&z, "01010000", true, sec) == null);
    }
}

test "POSIX time operand" {
    const t = std.testing;
    var z = tz.Zone.utc(t.allocator);
    try t.expectEqual(@as(?i64, 1623758400), posixTime(&z, "202106151200", true, 0));
    try t.expectEqual(@as(?i64, 1623758400), posixTime(&z, "0615120021", false, 0));
    try t.expectEqual(@as(?i64, 1623758460), posixTime(&z, "06151200.60", true, 2021));
    try t.expectEqual(@as(?i64, null), posixTime(&z, "02291200", true, 2021));
    try t.expectEqual(@as(?i64, null), posixTime(&z, "06151200.6", true, 2021));
}

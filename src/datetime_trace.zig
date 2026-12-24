// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The explanation `date --debug` gives of how a date string was read and
//! turned into a time. src/datetime.zig calls this while it parses and
//! resolves; the wording is that observed from GNU date 9.7.
//!
//! Everything goes to the caller's writer (standard error for date). A write
//! that fails is ignored: the trace is a remark beside the result, and the
//! run's own output and status do not depend on it.

const std = @import("std");
const tz = @import("tz.zig");
const Io = std.Io;

pub const Trace = struct {
    out: *Io.Writer,
    /// TZ as the zone in force was loaded from it; null when unset.
    tz_env: ?[]const u8 = null,
    /// Set for a line of `date -f`: GNU reads it with its newline, which shows
    /// in the report of where parsing stopped.
    batch: bool = false,
    /// The rule of a `TZ="..."` prefix in the date string (set by the parser).
    tz_string: ?[]const u8 = null,

    /// One line of the trace.
    pub fn line(t: *Trace, comptime fmt: []const u8, args: anytype) void {
        t.out.print("date: " ++ fmt ++ "\n", args) catch {};
    }

    /// The zone a string without one is read in.
    pub fn inputZone(t: *Trace, dst: bool) void {
        const suffix: []const u8 = if (dst) ", dst" else "";
        if (t.tz_string) |rule| {
            t.line("input timezone: TZ=\"{s}\" in date string{s}", .{ rule, suffix });
        } else if (t.tz_env) |v| {
            const or_u: []const u8 = if (std.mem.eql(u8, v, "UTC0")) " or -u" else "";
            t.line("input timezone: TZ=\"{s}\" environment value{s}{s}", .{ v, or_u, suffix });
        } else t.line("input timezone: system default{s}", .{suffix});
    }

    /// The instant reached, in universal time and in the zone it was read in.
    pub fn final(t: *Trace, zone: *const tz.Zone, sec: i64, nsec: u32) void {
        const rule = t.tz_string orelse t.tz_env;
        if (rule) |v| {
            if (std.mem.eql(u8, v, "UTC0")) {
                t.line("timezone: Universal Time", .{});
            } else t.line("timezone: TZ=\"{s}\" environment value", .{v});
        } else t.line("timezone: system default", .{});
        t.line("final: {d}.{d:0>9} (epoch-seconds)", .{ sec, nsec });

        const utc = tz.breakdown(sec, 0);
        if (!tz.fitsStructTm(&utc)) return;
        const local = tz.localtime(zone, sec);
        if (!tz.fitsStructTm(&local)) return;
        t.line("final: {f} (UTC)", .{Stamp.ofTm(utc, null)});
        t.line("final: {f} (UTC{f})", .{ Stamp.ofTm(local, null), Offset{ .seconds = local.gmtoff } });
    }
};

/// "+01", "-00:30", "-04:56:02": an offset east of UTC.
pub const Offset = struct {
    seconds: i64,

    pub fn format(o: Offset, w: *Io.Writer) Io.Writer.Error!void {
        const size = @abs(o.seconds);
        try w.writeByte(if (o.seconds < 0) '-' else '+');
        try w.print("{d:0>2}", .{size / 3600});
        if (size % 3600 != 0) try w.print(":{d:0>2}", .{size / 60 % 60});
        if (size % 60 != 0) try w.print(":{d:0>2}", .{size % 60});
    }
};

/// C's "%0*d": the sign counts towards the width.
pub const Padded = struct {
    value: i64,
    width: usize = 2,

    pub fn format(p: Padded, w: *Io.Writer) Io.Writer.Error!void {
        var width = p.width;
        if (p.value < 0) {
            try w.writeByte('-');
            width -|= 1;
        }
        try w.printInt(@abs(p.value), 10, .lower, .{ .width = width, .fill = '0', .alignment = .right });
    }
};

/// A broken-down time as the trace shows it, with fields possibly out of range.
pub const Stamp = struct {
    year: i64,
    /// Counting from one.
    month: i64,
    day: i64,
    hour: i64,
    minute: i64,
    second: i64,
    /// Minutes east of UTC that the date string gave.
    offset: ?i32 = null,

    pub fn ofTm(tm: tz.Tm, offset: ?i32) Stamp {
        return .{
            .year = tm.year,
            .month = tm.mon,
            .day = tm.mday,
            .hour = tm.hour,
            .minute = tm.min,
            .second = tm.sec,
            .offset = offset,
        };
    }

    pub fn format(s: Stamp, w: *Io.Writer) Io.Writer.Error!void {
        try w.print("(Y-M-D) {d}-{f}-{f} {f}:{f}:{f}", .{
            s.year,                    Padded{ .value = s.month },  Padded{ .value = s.day },
            Padded{ .value = s.hour }, Padded{ .value = s.minute }, Padded{ .value = s.second },
        });
        if (s.offset) |m| try w.print(" TZ={f}", .{Offset{ .seconds = @as(i64, m) * 60 }});
    }
};

/// The date asked for named no time: what mktime made of it, which fields it
/// had to move, and the usual reasons.
pub fn invalidTime(t: *Trace, asked: Stamp, got: Stamp) void {
    t.line("error: invalid date/time value:", .{});
    t.line("    user provided time: '{f}'", .{asked});
    t.line("       normalized time: '{f}'", .{got});

    const moved = [_]bool{
        asked.year != got.year, asked.month != got.month,   asked.day != got.day,
        asked.hour != got.hour, asked.minute != got.minute, asked.second != got.second,
    };
    var marks: [64]u8 = @splat(' ');
    // Under the year of the line above.
    var at: usize = 33;
    var end: usize = 0;
    for (moved, 0..) |m, i| {
        const width: usize = if (i == 0) 4 else 2;
        if (m) {
            @memset(marks[at..][0..width], '-');
            end = at + width;
        }
        at += width + 1;
    }
    t.line("{s}", .{marks[0..end]});

    t.line("     possible reasons:", .{});
    if (moved[1] and moved[2]) t.line("       invalid day/month combination;", .{});
    if (!moved[0] and !moved[1] and !moved[2] and moved[3] and !moved[4] and !moved[5])
        t.line("       nonexistent due to daylight-saving time;", .{});
    t.line("       numeric values overflow;", .{});
    t.line("       {s} timezone", .{if (asked.offset != null) "incorrect" else "missing"});
}

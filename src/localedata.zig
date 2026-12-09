// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The date and number conventions of the locale the environment names, read
//! from the compiled locales of the GNU C library: `$LOCPATH`, the
//! `locale-archive`, or one directory per locale. Only the file formats are
//! used; no C code. Where there is no such data (other systems, a locale that
//! is not installed) the result is null and the C locale applies.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Map = std.process.Environ.Map;

pub const Time = struct {
    abday: [7][]const u8,
    day: [7][]const u8,
    abmon: [12][]const u8,
    mon: [12][]const u8,
    am_pm: [2][]const u8,
    /// The formats of %c, %x, %X and %r, and of `date` with no format.
    d_t_fmt: []const u8,
    d_fmt: []const u8,
    t_fmt: []const u8,
    t_fmt_ampm: []const u8,
    date_fmt: []const u8,
};

pub const Numeric = struct {
    decimal_point: []const u8,
    thousands_sep: []const u8,
    /// Sizes of the digit groups from the right; the last one repeats, and
    /// 127 or more ends the grouping.
    grouping: []const u8,

    /// Write `digits`, a run of decimal digits, with the separators put in.
    pub fn writeGrouped(n: Numeric, out: *std.ArrayList(u8), gpa: Allocator, digits: []const u8) Allocator.Error!void {
        if (n.thousands_sep.len == 0 or n.grouping.len == 0) return out.appendSlice(gpa, digits);
        // Where the separators go, counted from the left, found from the right.
        var cuts: std.ArrayList(usize) = .empty;
        defer cuts.deinit(gpa);
        var left = digits.len;
        var at: usize = 0;
        while (true) {
            const size = n.grouping[at];
            if (size == 0 or size >= 127 or left <= size) break;
            left -= size;
            try cuts.append(gpa, left);
            if (at + 1 < n.grouping.len) at += 1;
        }
        var from: usize = 0;
        while (cuts.pop()) |cut| {
            try out.appendSlice(gpa, digits[from..cut]);
            try out.appendSlice(gpa, n.thousands_sep);
            from = cut;
        }
        try out.appendSlice(gpa, digits[from..]);
    }
};

/// The C library's category numbers.
const Category = enum(u32) { numeric = 1, time = 2 };

/// The locale of one category, as the C library chooses it; null for the C
/// locale.
fn localeName(environ: ?*const Map, category: []const u8) ?[]const u8 {
    const map = environ orelse return null;
    for ([_][]const u8{ "LC_ALL", category, "LANG" }) |key| {
        const value = map.get(key) orelse continue;
        if (value.len == 0) continue;
        if (std.mem.eql(u8, value, "C") or std.mem.eql(u8, value, "POSIX") or std.mem.startsWith(u8, value, "C.")) return null;
        // A name is not a path here.
        if (std.mem.indexOfScalar(u8, value, '/') != null or value.len > 128) return null;
        return value;
    }
    return null;
}

/// "en_US.UTF-8" as the files spell it: "en_US.utf8".
fn normalize(buf: []u8, name: []const u8) []const u8 {
    const dot = std.mem.indexOfScalar(u8, name, '.') orelse return name;
    const end = std.mem.indexOfScalarPos(u8, name, dot, '@') orelse name.len;
    var len = dot + 1;
    @memcpy(buf[0..len], name[0..len]);
    for (name[dot + 1 .. end]) |c| {
        if (!std.ascii.isAlphanumeric(c)) continue;
        buf[len] = std.ascii.toLower(c);
        len += 1;
    }
    @memcpy(buf[len..][0 .. name.len - end], name[end..]);
    return buf[0 .. len + name.len - end];
}

const max_category = 1 << 20;

fn readAt(io: Io, file: Io.File, buf: []u8, offset: u64) ?void {
    const n = file.readPositionalAll(io, buf, offset) catch return null;
    if (n != buf.len) return null;
}

fn word(bytes: []const u8, index: usize) u32 {
    return std.mem.readInt(u32, bytes[index * 4 ..][0..4], builtin.cpu.arch.endian());
}

/// The category's data of `name` in the locale archive at `path`.
fn fromArchive(io: Io, arena: Allocator, path: []const u8, name: []const u8, category: Category) ?[]const u8 {
    const file = Io.Dir.cwd().openFile(io, path, .{}) catch return null;
    defer file.close(io);
    var head: [56]u8 = undefined;
    readAt(io, file, &head, 0) orelse return null;
    if (word(&head, 0) != 0xde020109) return null;
    const names_at = word(&head, 2);
    const names = word(&head, 4);
    if (names > 1 << 16) return null;
    const table = arena.alloc(u8, names * 12) catch return null;
    readAt(io, file, table, names_at) orelse return null;
    for (0..names) |i| {
        const name_at = word(table, i * 3 + 1);
        const record_at = word(table, i * 3 + 2);
        if (record_at == 0) continue;
        var found: [129]u8 = undefined;
        if (name.len >= found.len) return null;
        const n = file.readPositionalAll(io, found[0 .. name.len + 1], name_at) catch return null;
        if (n != name.len + 1 or found[name.len] != 0 or !std.mem.eql(u8, found[0..name.len], name)) continue;
        // A count of uses, then offset and length for each category.
        var record: [8]u8 = undefined;
        readAt(io, file, &record, @as(u64, record_at) + 4 + @intFromEnum(category) * 8) orelse return null;
        const len = word(&record, 1);
        if (len > max_category) return null;
        const data = arena.alloc(u8, len) catch return null;
        readAt(io, file, data, word(&record, 0)) orelse return null;
        return data;
    }
    return null;
}

fn fromFile(io: Io, arena: Allocator, dir: []const u8, name: []const u8, category: Category) ?[]const u8 {
    const file_name = switch (category) {
        .numeric => "LC_NUMERIC",
        .time => "LC_TIME",
    };
    const path = std.fmt.allocPrint(arena, "{s}/{s}/{s}", .{ dir, name, file_name }) catch return null;
    return Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(max_category)) catch null;
}

fn categoryData(io: Io, arena: Allocator, environ: ?*const Map, variable: []const u8, category: Category) ?[]const u8 {
    if (builtin.os.tag != .linux) return null;
    const name = localeName(environ, variable) orelse return null;
    var buf: [129]u8 = undefined;
    const plain = normalize(&buf, name);
    if (environ.?.get("LOCPATH")) |dirs| if (dirs.len > 0) {
        var it = std.mem.tokenizeScalar(u8, dirs, ':');
        while (it.next()) |dir| {
            if (fromFile(io, arena, dir, name, category)) |data| return data;
            if (fromFile(io, arena, dir, plain, category)) |data| return data;
        }
        return null;
    };
    return fromArchive(io, arena, "/usr/lib/locale/locale-archive", plain, category) orelse
        fromFile(io, arena, "/usr/lib/locale", plain, category);
}

/// The strings of a compiled category.
const Strings = struct {
    data: []const u8,
    count: u32,

    fn init(data: []const u8, category: Category) ?Strings {
        if (data.len < 8 or word(data, 0) != 0x20031115 ^ @intFromEnum(category)) return null;
        const count = word(data, 1);
        if (count > (data.len - 8) / 4) return null;
        return .{ .data = data, .count = count };
    }

    fn get(s: Strings, index: usize) []const u8 {
        if (index >= s.count) return "";
        const at = word(s.data, 2 + index);
        if (at >= s.data.len) return "";
        const end = std.mem.indexOfScalarPos(u8, s.data, at, 0) orelse return "";
        return s.data[at..end];
    }
};

/// The date conventions of the environment's locale. Allocate with an arena:
/// the result points into what is read.
pub fn time(io: Io, arena: Allocator, environ: ?*const Map) ?*const Time {
    const data = categoryData(io, arena, environ, "LC_TIME", .time) orelse return null;
    const s = Strings.init(data, .time) orelse return null;
    const t = arena.create(Time) catch return null;
    for (0..7) |i| {
        t.abday[i] = s.get(i);
        t.day[i] = s.get(7 + i);
    }
    for (0..12) |i| {
        t.abmon[i] = s.get(14 + i);
        t.mon[i] = s.get(26 + i);
    }
    t.am_pm = .{ s.get(38), s.get(39) };
    t.d_t_fmt = s.get(40);
    t.d_fmt = s.get(41);
    t.t_fmt = s.get(42);
    t.t_fmt_ampm = s.get(43);
    t.date_fmt = s.get(108);
    return t;
}

/// The number conventions of the environment's locale, as `time` reads dates.
pub fn numeric(io: Io, arena: Allocator, environ: ?*const Map) ?Numeric {
    const data = categoryData(io, arena, environ, "LC_NUMERIC", .numeric) orelse return null;
    const s = Strings.init(data, .numeric) orelse return null;
    return .{ .decimal_point = s.get(0), .thousands_sep = s.get(1), .grouping = s.get(2) };
}

test "localedata: names and grouping" {
    var buf: [129]u8 = undefined;
    try std.testing.expectEqualStrings("en_US.utf8", normalize(&buf, "en_US.UTF-8"));
    try std.testing.expectEqualStrings("de_DE.utf8@euro", normalize(&buf, "de_DE.UTF-8@euro"));
    try std.testing.expectEqualStrings("en_IN", normalize(&buf, "en_IN"));
    const gpa = std.testing.allocator;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    const western: Numeric = .{ .decimal_point = ".", .thousands_sep = ",", .grouping = "\x03\x03" };
    try western.writeGrouped(&out, gpa, "1234567");
    try out.append(gpa, ' ');
    try western.writeGrouped(&out, gpa, "100");
    try out.append(gpa, ' ');
    const indian: Numeric = .{ .decimal_point = ".", .thousands_sep = ",", .grouping = "\x03\x02" };
    try indian.writeGrouped(&out, gpa, "123456789");
    try out.append(gpa, ' ');
    const once: Numeric = .{ .decimal_point = ".", .thousands_sep = ",", .grouping = "\x03\x7f" };
    try once.writeGrouped(&out, gpa, "123456789");
    try std.testing.expectEqualStrings("1,234,567 100 12,34,56,789 123456,789", out.items);
}

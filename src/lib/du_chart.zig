// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The picture `du --chart` draws of what was measured, after dust: the
//! biggest files and directories as a tree growing upwards from its start,
//! each with a bar for its share of the whole. Scanning is not done here: the
//! caller feeds `add` from `du.Options.entries` and then calls `render`.

const std = @import("std");
const unicode = @import("../unicode.zig");
const du = @import("du.zig");
const Io = std.Io;

pub const Style = struct {
    /// Columns of the whole line.
    width: usize = 80,
    /// Draw with box and block characters rather than ASCII.
    unicode: bool = true,
};

/// How a size is written; `buf` holds the text.
pub const Format = *const fn (context: ?*anyopaque, size: u64, buf: *[32]u8) []const u8;

const Node = struct {
    name: []const u8,
    size: u64,
    depth: usize,
    children: std.ArrayList(*Node) = .empty,
    shown: bool = false,

    fn bigger(_: void, a: *Node, b: *Node) bool {
        if (a.size != b.size) return a.size > b.size;
        return std.mem.lessThan(u8, a.name, b.name);
    }
};

pub const Chart = struct {
    arena: std.heap.ArenaAllocator,
    /// At most this many entries are drawn.
    rows: usize,
    /// Entries whose directory is still being measured, by depth.
    pending: std.ArrayList(std.ArrayList(*Node)) = .empty,
    failed: bool = false,

    pub fn init(gpa: std.mem.Allocator, rows: usize) Chart {
        return .{ .arena = .init(gpa), .rows = @max(rows, 1) };
    }

    pub fn deinit(c: *Chart) void {
        c.arena.deinit();
    }

    /// Forget what was added, for the next start point.
    pub fn reset(c: *Chart) void {
        _ = c.arena.reset(.retain_capacity);
        c.pending = .empty;
    }

    /// Entries come as du reports them: what is inside a directory before the
    /// directory itself.
    pub fn add(c: *Chart, e: du.Measured) void {
        c.insert(e) catch {
            c.failed = true;
        };
    }

    fn insert(c: *Chart, e: du.Measured) !void {
        const a = c.arena.allocator();
        const depth: usize = @intCast(e.depth);
        while (c.pending.items.len <= depth + 1) try c.pending.append(a, .empty);
        const node = try a.create(Node);
        const name = if (depth == 0) e.path else std.fs.path.basename(e.path);
        node.* = .{ .name = try a.dupe(u8, name), .size = e.size, .depth = depth };
        node.children = c.pending.items[depth + 1];
        c.pending.items[depth + 1] = .empty;
        // No more than `rows` of any directory can be drawn.
        std.mem.sort(*Node, node.children.items, {}, Node.bigger);
        if (node.children.items.len > c.rows) node.children.shrinkRetainingCapacity(c.rows);
        try c.pending.items[depth].append(a, node);
    }

    /// Draw the chart of one start point.
    pub fn render(c: *Chart, w: *Io.Writer, style: Style, format: Format, context: ?*anyopaque) !void {
        if (c.pending.items.len == 0 or c.pending.items[0].items.len == 0) return;
        const a = c.arena.allocator();
        const root = c.pending.items[0].items[0];

        // The biggest entries, a directory before what is in it.
        var all: std.ArrayList(*Node) = .empty;
        try all.append(a, root);
        var i: usize = 0;
        while (i < all.items.len) : (i += 1) try all.appendSlice(a, all.items[i].children.items);
        std.mem.sort(*Node, all.items, {}, struct {
            fn before(_: void, x: *Node, y: *Node) bool {
                if (x.size != y.size) return x.size > y.size;
                return x.depth < y.depth;
            }
        }.before);
        root.shown = true;
        var count: usize = 1;
        for (all.items) |n| {
            if (count == c.rows) break;
            if (n.shown) continue;
            n.shown = true;
            count += 1;
        }

        var lines: std.ArrayList(Line) = .empty;
        try collect(a, &lines, root, "", root.size, root.size, style, null);

        var size_width: usize = 0;
        var label_width: usize = 0;
        for (lines.items) |*l| {
            var buf: [32]u8 = undefined;
            l.size_text = try a.dupe(u8, std.mem.trim(u8, format(context, l.size, &buf), " "));
            size_width = @max(size_width, l.size_text.len);
            label_width = @max(label_width, columns(l.label));
        }
        // Size, name, then "|bar|" and the percentage.
        const fixed = size_width + 1 + 2 + 1 + 5;
        const room = style.width -| fixed;
        label_width = @min(label_width, @max(room / 2, 12));
        const bar_width = @max(room -| label_width, 10);

        for (lines.items) |l| {
            try w.splatByteAll(' ', size_width - l.size_text.len);
            try w.print("{s} ", .{l.size_text});
            const used = try clip(w, l.label, label_width);
            try w.splatByteAll(' ', label_width - used);
            try w.writeAll(if (style.unicode) " \u{2502}" else " |");
            const own = share(l.size, root.size, bar_width);
            const of_parent = @max(share(l.parent, root.size, bar_width), own);
            try w.splatByteAll(' ', bar_width - of_parent);
            for (own..of_parent) |_| try w.writeAll(if (style.unicode) "\u{2591}" else "-");
            for (0..own) |_| try w.writeAll(if (style.unicode) "\u{2588}" else "#");
            const percent = if (root.size == 0) 100 else @as(u128, l.size) * 100 / root.size;
            try w.print("{s} {d: >3}%\n", .{ if (style.unicode) "\u{2502}" else "|", percent });
        }
    }
};

const Line = struct {
    label: []const u8,
    size: u64,
    parent: u64,
    size_text: []const u8 = "",
};

fn share(size: u64, total: u64, width: usize) usize {
    if (total == 0) return width;
    return @intCast(@min((@as(u128, size) * width + total / 2) / total, width));
}

/// The lines of `node` and what is drawn above it. `first` says whether it is
/// the topmost of its directory; null for the start.
fn collect(a: std.mem.Allocator, lines: *std.ArrayList(Line), node: *Node, prefix: []const u8, parent: u64, total: u64, style: Style, first: ?bool) !void {
    var inside: std.ArrayList(*Node) = .empty;
    // Smallest at the top, the biggest next to its directory.
    var i = node.children.items.len;
    while (i > 0) {
        i -= 1;
        if (node.children.items[i].shown) try inside.append(a, node.children.items[i]);
    }
    const below = if (first == null) prefix else try std.mem.concat(a, u8, &.{ prefix, if (first.?) "  " else if (style.unicode) "\u{2502} " else "| " });
    for (inside.items, 0..) |child, k| try collect(a, lines, child, below, node.size, total, style, k == 0);

    const corner: []const u8 = if (!style.unicode) "+-" else if (first orelse true) "\u{250c}\u{2500}" else "\u{251c}\u{2500}";
    const stem: []const u8 = if (inside.items.len == 0) (if (style.unicode) "\u{2500}" else "-") else (if (style.unicode) "\u{2534}" else "+");
    // Control characters in a name are not for the terminal.
    const name = try a.dupe(u8, node.name);
    for (name) |*ch| if (ch.* < 0x20 or ch.* == 0x7f) {
        ch.* = '?';
    };
    try lines.append(a, .{ .label = try std.mem.concat(a, u8, &.{ prefix, corner, stem, " ", name }), .size = node.size, .parent = parent });
}

fn columns(s: []const u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (n += 1) i += @max(unicode.decode(s, i).len, 1);
    return n;
}

/// Write at most `width` columns of `s`, ending in ".." when cut. Returns the
/// columns written.
fn clip(w: *Io.Writer, s: []const u8, width: usize) !usize {
    const all = columns(s);
    const keep = if (all <= width) all else width -| 2;
    var n: usize = 0;
    var i: usize = 0;
    while (n < keep) : (n += 1) {
        const len = @max(unicode.decode(s, i).len, 1);
        try w.writeAll(s[i..@min(i + len, s.len)]);
        i += len;
    }
    if (all <= width) return n;
    try w.writeAll("..");
    return n + 2;
}

test "du chart: the biggest entries, upwards, with their shares" {
    const gpa = std.testing.allocator;
    var c = Chart.init(gpa, 4);
    defer c.deinit();
    for ([_]du.Measured{
        .{ .path = "r/d/big", .depth = 2, .size = 60, .is_dir = false },
        .{ .path = "r/d/tiny", .depth = 2, .size = 1, .is_dir = false },
        .{ .path = "r/d", .depth = 1, .size = 61, .is_dir = true },
        .{ .path = "r/f", .depth = 1, .size = 39, .is_dir = false },
        .{ .path = "r", .depth = 0, .size = 100, .is_dir = true },
    }) |e| c.add(e);
    var aw: Io.Writer.Allocating = .init(gpa);
    defer aw.deinit();
    const plain = struct {
        fn f(_: ?*anyopaque, size: u64, buf: *[32]u8) []const u8 {
            return std.fmt.bufPrint(buf, "{d}", .{size}) catch "";
        }
    }.f;
    try c.render(&aw.writer, .{ .width = 40, .unicode = false }, plain, null);
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, aw.written(), "\n"), '\n');
    for ([_][]const u8{ " 39 +-- f", " 60 | +-- big", " 61 +-+ d", "100 +-+ r" }) |want| {
        const got = lines.next().?;
        try std.testing.expect(std.mem.startsWith(u8, got, want));
        try std.testing.expectEqual(40, got.len);
    }
    try std.testing.expectEqual(null, lines.next());
}

// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Which lines of a new text are still lines of the old one, for the change
//! marks of `lib/gitchanges`. Not a minimal diff and not `diff`'s: common ends
//! are matched, then the lines that occur once on each side anchor the rest
//! (the "patience" method), and a small stretch without such a line gets a
//! plain longest-common-subsequence table. Work and memory are bounded; what
//! is left over counts as changed.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const unmatched = std.math.maxInt(u32);

/// Cells of the largest table built for a stretch without anchors.
const table_limit = 1 << 20;

const Region = struct { a0: u32, a1: u32, b0: u32, b1: u32 };

/// Per distinct line, within the region at hand.
const Seen = struct { a: u32 = 0, b: u32 = 0, at_b: u32 = 0 };

/// For each line of `new` the index of the line of `old` it keeps, or
/// `unmatched`. The indices increase. Owned by the caller. A line includes its
/// newline, so a last line that gained or lost one has changed.
pub fn match(gpa: Allocator, old: []const u8, new: []const u8) error{OutOfMemory}![]u32 {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var ids: std.StringHashMapUnmanaged(u32) = .empty;
    const a = try number(arena, &ids, old);
    const b = try number(arena, &ids, new);

    const partner = try gpa.alloc(u32, b.len);
    errdefer gpa.free(partner);
    @memset(partner, unmatched);

    const seen = try arena.alloc(Seen, ids.count());
    @memset(seen, .{});
    var budget: u64 = 32 * @as(u64, a.len + b.len) + 4 * table_limit;

    var todo: std.ArrayList(Region) = .empty;
    try todo.append(arena, .{ .a0 = 0, .a1 = @intCast(a.len), .b0 = 0, .b1 = @intCast(b.len) });
    while (todo.pop()) |whole| {
        var r = whole;
        while (r.a0 < r.a1 and r.b0 < r.b1 and a[r.a0] == b[r.b0]) {
            partner[r.b0] = r.a0;
            r.a0 += 1;
            r.b0 += 1;
        }
        while (r.a0 < r.a1 and r.b0 < r.b1 and a[r.a1 - 1] == b[r.b1 - 1]) {
            r.a1 -= 1;
            r.b1 -= 1;
            partner[r.b1] = r.a1;
        }
        const n: u64 = r.a1 - r.a0;
        const m: u64 = r.b1 - r.b0;
        if (n == 0 or m == 0 or n + m > budget) continue;
        budget -= n + m;

        for (a[r.a0..r.a1]) |id| seen[id] = .{};
        for (b[r.b0..r.b1]) |id| seen[id] = .{};
        for (a[r.a0..r.a1]) |id| seen[id].a +|= 1;
        for (b[r.b0..r.b1], r.b0..) |id, j| {
            seen[id].b +|= 1;
            seen[id].at_b = @intCast(j);
        }
        const anchors = try longestRun(arena, a, seen, r);
        if (anchors.len > 0) {
            var from_a = r.a0;
            var from_b = r.b0;
            for (anchors) |p| {
                partner[p.b] = p.a;
                try todo.append(arena, .{ .a0 = from_a, .a1 = p.a, .b0 = from_b, .b1 = p.b });
                from_a = p.a + 1;
                from_b = p.b + 1;
            }
            try todo.append(arena, .{ .a0 = from_a, .a1 = r.a1, .b0 = from_b, .b1 = r.b1 });
        } else if (n * m <= table_limit and n * m <= budget) {
            budget -= n * m;
            try table(gpa, a[r.a0..r.a1], b[r.b0..r.b1], r, partner);
        }
    }
    return partner;
}

fn number(arena: Allocator, ids: *std.StringHashMapUnmanaged(u32), text: []const u8) error{OutOfMemory}![]u32 {
    var out: std.ArrayList(u32) = .empty;
    var at: usize = 0;
    while (at < text.len) {
        const end = if (std.mem.indexOfScalarPos(u8, text, at, '\n')) |nl| nl + 1 else text.len;
        const next = ids.count();
        const entry = try ids.getOrPut(arena, text[at..end]);
        if (!entry.found_existing) entry.value_ptr.* = next;
        try out.append(arena, entry.value_ptr.*);
        at = end;
    }
    return out.items;
}

const Pair = struct { a: u32, b: u32 };

/// The longest chain, increasing on both sides, of the lines that occur once
/// in each side of the region.
fn longestRun(arena: Allocator, a: []const u32, seen: []const Seen, r: Region) error{OutOfMemory}![]const Pair {
    var pairs: std.ArrayList(Pair) = .empty;
    for (a[r.a0..r.a1], r.a0..) |id, i| {
        const s = seen[id];
        if (s.a == 1 and s.b == 1) try pairs.append(arena, .{ .a = @intCast(i), .b = s.at_b });
    }
    if (pairs.items.len == 0) return &.{};
    // ends[k]: the pair ending the chain of length k+1 whose `b` is smallest.
    var ends: std.ArrayList(u32) = .empty;
    const before = try arena.alloc(u32, pairs.items.len);
    for (pairs.items, 0..) |p, i| {
        var lo: usize = 0;
        var hi = ends.items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (pairs.items[ends.items[mid]].b < p.b) lo = mid + 1 else hi = mid;
        }
        before[i] = if (lo == 0) unmatched else ends.items[lo - 1];
        if (lo == ends.items.len) try ends.append(arena, @intCast(i)) else ends.items[lo] = @intCast(i);
    }
    const chain = try arena.alloc(Pair, ends.items.len);
    var i = ends.items[ends.items.len - 1];
    var k = chain.len;
    while (k > 0) {
        k -= 1;
        chain[k] = pairs.items[i];
        i = before[i];
    }
    return chain;
}

fn table(gpa: Allocator, a: []const u32, b: []const u32, r: Region, partner: []u32) error{OutOfMemory}!void {
    const width = b.len + 1;
    // len[i*width+j]: common lines of a[i..] and b[j..].
    const len = try gpa.alloc(u32, (a.len + 1) * width);
    defer gpa.free(len);
    @memset(len, 0);
    var i = a.len;
    while (i > 0) {
        i -= 1;
        var j = b.len;
        while (j > 0) {
            j -= 1;
            len[i * width + j] = if (a[i] == b[j])
                len[(i + 1) * width + j + 1] + 1
            else
                @max(len[(i + 1) * width + j], len[i * width + j + 1]);
        }
    }
    i = 0;
    var j: usize = 0;
    while (i < a.len and j < b.len) {
        if (a[i] == b[j]) {
            partner[r.b0 + j] = r.a0 + @as(u32, @intCast(i));
            i += 1;
            j += 1;
        } else if (len[(i + 1) * width + j] >= len[i * width + j + 1]) i += 1 else j += 1;
    }
}

test "anchors, repeated lines and a missing newline" {
    const gpa = std.testing.allocator;
    const x = unmatched;
    const cases = [_]struct { old: []const u8, new: []const u8, want: []const u32 }{
        .{ .old = "", .new = "a\n", .want = &.{x} },
        .{ .old = "a\n", .new = "", .want = &.{} },
        .{ .old = "a\nb\n", .new = "a\nb\nb\n", .want = &.{ 0, 1, x } },
        .{ .old = "a\nb\n", .new = "a\nb", .want = &.{ 0, x } },
        .{ .old = "x\ny\nx\ny\n", .new = "q\ny\nx\nq\n", .want = &.{ x, 1, 2, x } },
        .{ .old = "1\n2\n3\n4\n", .new = "3\n4\n1\n2\n", .want = &.{ 2, 3, x, x } },
    };
    for (cases) |c| {
        const got = try match(gpa, c.old, c.new);
        defer gpa.free(got);
        try std.testing.expectEqualSlices(u32, c.want, got);
    }
}

// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! The files `tree` reads about what it lists: ignore rules in the format of
//! .gitignore, and comments in the format of tree's .info files.

const std = @import("std");
const fnmatch = @import("../fnmatch.zig");

pub const Rule = struct {
    pattern: []const u8,
    /// "!pattern": what matches is listed after all.
    negated: bool = false,
    /// "pattern/": directories only.
    directories: bool = false,
    /// The pattern holds a '/', so it is matched against the whole path from
    /// the directory of its file, not against the name alone.
    anchored: bool = false,
};

/// The rules of a .gitignore file, appended to `into`. They point into `text`.
pub fn parseIgnore(gpa: std.mem.Allocator, text: []const u8, into: *std.ArrayList(Rule)) !void {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        var line = std.mem.trimEnd(u8, raw, "\r");
        // Trailing blanks do not count unless a backslash keeps them.
        while (line.len > 0 and line[line.len - 1] == ' ') {
            if (line.len > 1 and line[line.len - 2] == '\\') break;
            line = line[0 .. line.len - 1];
        }
        if (line.len == 0 or line[0] == '#') continue;
        var r: Rule = .{ .pattern = line };
        if (line[0] == '!') {
            r.negated = true;
            r.pattern = line[1..];
        }
        if (std.mem.endsWith(u8, r.pattern, "/")) {
            r.directories = true;
            r.pattern = r.pattern[0 .. r.pattern.len - 1];
        }
        r.anchored = std.mem.indexOfScalar(u8, r.pattern, '/') != null;
        if (std.mem.startsWith(u8, r.pattern, "/")) r.pattern = r.pattern[1..];
        if (r.pattern.len > 0) try into.append(gpa, r);
    }
}

/// Whether `rule` speaks of `path`, which is relative to the directory of the
/// rule's file.
pub fn ruleMatches(rule: Rule, path: []const u8, is_dir: bool) bool {
    if (rule.directories and !is_dir) return false;
    if (!rule.anchored) {
        const name = if (std.mem.lastIndexOfScalar(u8, path, '/')) |i| path[i + 1 ..] else path;
        return fnmatch.match(rule.pattern, name, .{});
    }
    return matchPath(rule.pattern, path);
}

/// Match component by component: '*' stays inside one, "**" takes any number.
pub fn matchPath(pattern: []const u8, path: []const u8) bool {
    const p_end = std.mem.indexOfScalar(u8, pattern, '/') orelse pattern.len;
    const head = pattern[0..p_end];
    var rest: ?[]const u8 = if (p_end < pattern.len) pattern[p_end + 1 ..] else null;
    if (std.mem.eql(u8, head, "**")) {
        while (rest) |r| {
            if (!std.mem.eql(u8, r, "**") and !std.mem.startsWith(u8, r, "**/")) break;
            rest = if (r.len > 2) r[3..] else null;
        }
        // A final "**" is everything inside, not the directory itself.
        const after = rest orelse return path.len > 0;
        var from: usize = 0;
        while (true) {
            if (matchPath(after, path[from..])) return true;
            from = (std.mem.indexOfScalarPos(u8, path, from, '/') orelse return false) + 1;
        }
    }
    const s_end = std.mem.indexOfScalar(u8, path, '/') orelse path.len;
    if (!fnmatch.match(head, path[0..s_end], .{})) return false;
    if (rest) |r| return s_end < path.len and matchPath(r, path[s_end + 1 ..]);
    return s_end == path.len;
}

pub const Comment = struct {
    patterns: []const []const u8,
    /// The comment's lines, joined by '\n'.
    text: []const u8,
};

/// The comments of a .info file, appended to `into`: patterns one to a line,
/// then the tab-indented comment they share. Allocate with an arena; the
/// result points into `text` too.
pub fn parseInfo(arena: std.mem.Allocator, text: []const u8, into: *std.ArrayList(Comment)) !void {
    var patterns: std.ArrayList([]const u8) = .empty;
    var comment: std.ArrayList(u8) = .empty;
    var commented = false;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (true) {
        const line = lines.next();
        if (line) |l| {
            if (std.mem.startsWith(u8, l, "#")) continue;
            if (std.mem.startsWith(u8, l, "\t")) {
                if (patterns.items.len == 0) continue;
                if (commented) try comment.append(arena, '\n');
                try comment.appendSlice(arena, std.mem.trimEnd(u8, l[1..], "\r"));
                commented = true;
                continue;
            }
        }
        if (commented) {
            try into.append(arena, .{ .patterns = try patterns.toOwnedSlice(arena), .text = try comment.toOwnedSlice(arena) });
            commented = false;
        }
        const l = line orelse return;
        const pattern = std.mem.trimEnd(u8, l, "\r");
        // A blank line ends the patterns gathered for a comment.
        if (pattern.len == 0) patterns.clearRetainingCapacity() else try patterns.append(arena, pattern);
    }
}

test "tree: ignore rules follow gitignore" {
    const gpa = std.testing.allocator;
    var rules: std.ArrayList(Rule) = .empty;
    defer rules.deinit(gpa);
    try parseIgnore(gpa, "# c\n*.o\n!keep.o\nskip/\n/top\na/*/c  \n**/deep\nx/**\nsp\\ \n", &rules);
    try std.testing.expectEqual(8, rules.items.len);
    const r = rules.items;
    try std.testing.expect(ruleMatches(r[0], "a/b.o", false));
    try std.testing.expect(r[1].negated and ruleMatches(r[1], "keep.o", false));
    try std.testing.expect(ruleMatches(r[2], "a/skip", true));
    try std.testing.expect(!ruleMatches(r[2], "a/skip", false));
    try std.testing.expect(ruleMatches(r[3], "top", false));
    try std.testing.expect(!ruleMatches(r[3], "a/top", false));
    try std.testing.expect(ruleMatches(r[4], "a/b/c", false));
    try std.testing.expect(!ruleMatches(r[4], "a/b/b/c", false));
    try std.testing.expect(ruleMatches(r[5], "deep", false) and ruleMatches(r[5], "q/r/deep", false));
    try std.testing.expect(ruleMatches(r[6], "x/y/z", false) and !ruleMatches(r[6], "x", true));
    try std.testing.expect(ruleMatches(r[7], "sp ", false));
}

test "tree: info files" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var list: std.ArrayList(Comment) = .empty;
    try parseInfo(arena.allocator(), "# x\none\ntwo\n\tboth\n\tlines\n\n\tstray\nlast\n\tl\n", &list);
    try std.testing.expectEqual(2, list.items.len);
    try std.testing.expectEqual(2, list.items[0].patterns.len);
    try std.testing.expectEqualStrings("both\nlines", list.items[0].text);
    try std.testing.expectEqualStrings("last", list.items[1].patterns[0]);
}

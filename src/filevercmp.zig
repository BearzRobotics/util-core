// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Version order of file names (ls -v, tree -v).
//!
//! Written from the GNU coreutils manual, "Version sort ordering", and checked
//! against the observed order of `sort -V` and `ls -v`.

const std = @import("std");

/// -1, 0 or 1 as `a` comes before, with or after `b`. Different strings can
/// compare equal ("a1" and "a01").
pub fn cmp(a: []const u8, b: []const u8) i32 {
    // The empty string, ".", "..", then the other names that start with a dot,
    // then the rest.
    const rank_a = rank(a);
    const rank_b = rank(b);
    if (rank_a != rank_b) return if (rank_a < rank_b) -1 else 1;

    // Extensions only decide between names that are equal without them.
    const stem = compare(a[0..stemLength(a)], b[0..stemLength(b)]);
    return if (stem != 0) stem else compare(a, b);
}

fn rank(s: []const u8) u8 {
    if (s.len == 0) return 0;
    if (s[0] != '.') return 4;
    if (s.len == 1) return 1;
    if (s.len == 2 and s[1] == '.') return 2;
    return 3;
}

/// The length of `s` without its extensions: the longest ending that matches
/// (\.[A-Za-z~][A-Za-z0-9~]*)* and is not all of `s`.
fn stemLength(s: []const u8) usize {
    var stem: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        i += 1;
        stem = i;
        while (i + 1 < s.len and s[i] == '.' and (std.ascii.isAlphabetic(s[i + 1]) or s[i + 1] == '~')) {
            i += 2;
            while (i < s.len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '~')) i += 1;
        }
    }
    return stem;
}

/// Where the byte at `i` stands among the non-digits: '~' before the end of
/// the run, which comes before the letters, which come before all else.
fn weight(s: []const u8, i: usize) i32 {
    if (i >= s.len) return 0;
    const c = s[i];
    if (std.ascii.isDigit(c)) return 0;
    if (std.ascii.isAlphabetic(c)) return c;
    if (c == '~') return -1;
    return @as(i32, c) + 256;
}

fn digitsEnd(s: []const u8, from: usize) usize {
    var i = from;
    while (i < s.len and std.ascii.isDigit(s[i])) i += 1;
    return i;
}

/// Alternating runs of non-digits and of digits, the latter by value.
fn compare(a: []const u8, b: []const u8) i32 {
    var i: usize = 0;
    var j: usize = 0;
    while (i < a.len or j < b.len) {
        while (true) {
            const x = weight(a, i);
            const y = weight(b, j);
            if (x != y) return if (x < y) -1 else 1;
            // Equal and nothing: both runs have ended.
            if (x == 0) break;
            i += 1;
            j += 1;
        }
        while (i < a.len and a[i] == '0') i += 1;
        while (j < b.len and b[j] == '0') j += 1;
        const i_end = digitsEnd(a, i);
        const j_end = digitsEnd(b, j);
        // Without leading zeros the longer number is the larger.
        if (i_end - i != j_end - j) return if (i_end - i < j_end - j) -1 else 1;
        switch (std.mem.order(u8, a[i..i_end], b[j..j_end])) {
            .lt => return -1,
            .gt => return 1,
            .eq => {},
        }
        i = i_end;
        j = j_end;
    }
    return 0;
}

test "examples from the manual" {
    const ordered = [_][]const u8{
        "",         ".",         "..",          ".d3",           ".d20",          "~",
        "1~",       "1",         "1%",          "1.2",           "8.01",          "8.5",
        "8.010",    "8.49",      "8.100",       "a1",            "a2",            "a13",
        "a120",     "a%",        "foo7a.7z",    "foo07.7z",      "gcc_10.fc9.gz", "gcc_10.8.fc9.bz2",
        "hello.f4", "hello.f65", "hello-8.txt", "hello-8.2.txt",
    };
    for (ordered, 0..) |a, i| {
        for (ordered[i + 1 ..]) |b| {
            std.testing.expectEqual(@as(i32, -1), cmp(a, b)) catch |e| {
                std.debug.print("{s} !< {s}\n", .{ a, b });
                return e;
            };
            try std.testing.expectEqual(@as(i32, 1), cmp(b, a));
        }
    }
    try std.testing.expectEqual(@as(i32, 0), cmp("123", "00123"));
}

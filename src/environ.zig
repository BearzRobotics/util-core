// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Environment maps that hold what a process was really given.
//!
//! An environment may have entries with an empty name ("=value"): execve(2)
//! takes any strings, and GNU env sets and passes them on. std's Environ.Map
//! asserts that a name is not empty in `put`, so copying such an environment
//! the usual way (std's own start-up included) stops the program. These
//! functions store the entry directly. Windows has its own meaning for names
//! beginning with '=', and std's handling is kept there.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
pub const Map = std.process.Environ.Map;

/// `Map.put` that also takes an empty name (not on Windows, where such a
/// request is ignored).
pub fn put(map: *Map, name: []const u8, value: []const u8) Allocator.Error!void {
    if (name.len != 0) return map.put(name, value);
    if (builtin.os.tag == .windows) return;
    const gpa = map.allocator;
    const copy = try gpa.dupe(u8, value);
    errdefer gpa.free(copy);
    const slot = try map.array_hash_map.getOrPut(gpa, name);
    if (slot.found_existing) {
        gpa.free(slot.value_ptr.*);
    } else {
        // An empty slice owns no memory, so there is nothing to duplicate.
        slot.key_ptr.* = "";
    }
    slot.value_ptr.* = copy;
}

/// Add every entry of `source` to `map`.
pub fn putAll(map: *Map, source: *const Map) Allocator.Error!void {
    for (source.keys(), source.values()) |name, value| try put(map, name, value);
}

/// `Map.clone` for any environment.
pub fn clone(source: *const Map, gpa: Allocator) Allocator.Error!Map {
    var map = Map.init(gpa);
    errdefer map.deinit();
    try putAll(&map, source);
    return map;
}

/// The map of the environment the process was started with.
pub fn create(environ: std.process.Environ, gpa: Allocator) !Map {
    if (builtin.os.tag == .windows or (builtin.os.tag == .wasi and !builtin.link_libc))
        return environ.createMap(gpa);
    var map = Map.init(gpa);
    errdefer map.deinit();
    for (environ.block.view().slice) |line| {
        const entry = std.mem.span(line);
        // As std: a name ends at the first '='.
        const eq = std.mem.indexOfScalar(u8, entry, '=') orelse entry.len;
        try put(&map, entry[0..eq], entry[@min(eq + 1, entry.len)..]);
    }
    return map;
}

test "an empty name is stored, replaced and copied" {
    if (builtin.os.tag == .windows) return;
    const gpa = std.testing.allocator;
    var map = Map.init(gpa);
    defer map.deinit();
    try put(&map, "", "x");
    try put(&map, "", "y");
    try put(&map, "A", "1");
    var copy = try clone(&map, gpa);
    defer copy.deinit();
    try std.testing.expectEqualStrings("y", copy.get("").?);
    try std.testing.expectEqual(@as(usize, 2), copy.count());
}

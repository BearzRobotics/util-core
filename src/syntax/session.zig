// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Grammar discovery for a command-line tool: reads `.sublime-syntax` files
//! from directories and picks a grammar for a file or a user-given name.

const std = @import("std");
const Io = std.Io;
const def = @import("definition.zig");
const Theme = @import("theme.zig").Theme;
const builtin_set = @import("builtin.zig");

pub const Session = struct {
    gpa: std.mem.Allocator,
    reg: def.Registry,
    theme: Theme = .{},
    /// Files that could not be read or parsed, across all loadDir calls.
    failed: usize = 0,

    pub fn init(gpa: std.mem.Allocator) Session {
        return .{ .gpa = gpa, .reg = def.Registry.init(gpa) };
    }

    pub fn deinit(s: *Session) void {
        s.theme.deinit(s.gpa);
        s.reg.deinit();
    }

    /// Load every `*.sublime-syntax` file in `dir_path` and its directories
    /// (Sublime keeps a package per directory), so that includes between
    /// them resolve whatever the order. Directory links are not followed.
    /// A missing directory is not an error. Returns the number loaded.
    pub fn loadDir(s: *Session, io: Io, dir_path: []const u8) !usize {
        return s.loadTree(io, dir_path, 0);
    }

    const max_dir_depth = 4;

    fn loadTree(s: *Session, io: Io, dir_path: []const u8, depth: u32) error{OutOfMemory}!usize {
        var dir = Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return 0;
        defer dir.close(io);
        var names: std.ArrayList(struct { name: []const u8, dir: bool }) = .empty;
        defer {
            for (names.items) |n| s.gpa.free(n.name);
            names.deinit(s.gpa);
        }
        var it = dir.iterate();
        while (it.next(io) catch null) |entry| {
            const sub = entry.kind == .directory;
            if (!sub and entry.kind != .file and entry.kind != .sym_link) continue;
            if (!sub and !std.mem.endsWith(u8, entry.name, ".sublime-syntax")) continue;
            const name = try s.gpa.dupe(u8, entry.name);
            errdefer s.gpa.free(name);
            try names.append(s.gpa, .{ .name = name, .dir = sub });
        }
        // By name, so that which of two grammars wins does not depend on the
        // file system.
        const byName = struct {
            fn less(_: void, a: @TypeOf(names.items[0]), b: @TypeOf(names.items[0])) bool {
                return std.mem.lessThan(u8, a.name, b.name);
            }
        };
        std.mem.sort(@TypeOf(names.items[0]), names.items, {}, byName.less);
        var loaded: usize = 0;
        for (names.items) |entry| {
            const full = try std.Io.Dir.path.join(s.gpa, &.{ dir_path, entry.name });
            defer s.gpa.free(full);
            if (entry.dir) {
                if (depth < max_dir_depth) loaded += try s.loadTree(io, full, depth + 1);
                continue;
            }
            const text = dir.readFileAlloc(io, entry.name, s.gpa, .limited(8 << 20)) catch {
                s.failed += 1;
                continue;
            };
            defer s.gpa.free(text);
            _ = s.reg.load(text, full) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {
                    s.failed += 1;
                    continue;
                },
            };
            loaded += 1;
        }
        return loaded;
    }

    /// Load the grammars built into the binary. Call after `loadDir` so a
    /// user's grammar is found first. Returns the number loaded.
    pub fn loadBuiltin(s: *Session) !usize {
        var loaded: usize = 0;
        for (builtin_set.grammars) |g| {
            _ = s.reg.load(g.text, g.file) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                else => {
                    s.failed += 1;
                    continue;
                },
            };
            loaded += 1;
        }
        return loaded;
    }

    /// Find a grammar by what the user typed: full name ("Rust Enhanced"),
    /// scope ("source.rust"), the last part of the scope ("rust") or a file
    /// extension ("rs"), case-insensitively, in that order.
    pub fn byUserName(s: *Session, name: []const u8) ?*def.Syntax {
        if (s.reg.byName(name)) |x| return x;
        if (s.reg.byScope(name)) |x| return x;
        for (s.reg.syntaxes.items) |syn| {
            const dot = std.mem.lastIndexOfScalar(u8, syn.scope_name, '.') orelse continue;
            if (std.ascii.eqlIgnoreCase(syn.scope_name[dot + 1 ..], name)) return syn;
        }
        for (s.reg.syntaxes.items) |syn| for (syn.extensions) |e| {
            if (std.ascii.eqlIgnoreCase(e, name)) return syn;
        };
        return null;
    }
};

test "user-supplied names resolve by name, scope, scope tail and extension" {
    const gpa = std.testing.allocator;
    var s = Session.init(gpa);
    defer s.deinit();
    const syn = try s.reg.load(
        \\name: Rust Enhanced
        \\scope: source.rust
        \\file_extensions: [rs]
        \\contexts:
        \\  main: []
    , "R.sublime-syntax");
    try std.testing.expect(s.byUserName("rust enhanced") == syn);
    try std.testing.expect(s.byUserName("source.rust") == syn);
    try std.testing.expect(s.byUserName("Rust") == syn);
    try std.testing.expect(s.byUserName("RS") == syn);
    try std.testing.expect(s.byUserName("go") == null);
}

test "every built-in grammar loads without warnings, and common files are detected" {
    const gpa = std.testing.allocator;
    var s = Session.init(gpa);
    defer s.deinit();
    const n = try s.loadBuiltin();
    try std.testing.expectEqual(builtin_set.grammars.len, n);
    try std.testing.expectEqual(@as(usize, 0), s.failed);
    for (s.reg.syntaxes.items) |syn| {
        if (syn.warnings.items.len != 0) {
            std.debug.print("{s}: {s}\n", .{ syn.name, syn.warnings.items[0] });
            return error.GrammarHasWarnings;
        }
    }
    const cases = [_]struct { path: []const u8, scope: []const u8 }{
        .{ .path = "main.zig", .scope = "source.zig" },
        .{ .path = "lib.rs", .scope = "source.rust" },
        .{ .path = "x.py", .scope = "source.python" },
        .{ .path = "a.c", .scope = "source.c" },
        .{ .path = "a.hpp", .scope = "source.cpp" },
        .{ .path = "a.ts", .scope = "source.ts" },
        .{ .path = "a.tsx", .scope = "source.tsx" },
        .{ .path = "Makefile", .scope = "source.makefile" },
        .{ .path = "x.json", .scope = "source.json" },
        .{ .path = "README.md", .scope = "text.html.markdown" },
    };
    for (cases) |c| {
        const syn = s.reg.detect(c.path, "") orelse {
            std.debug.print("no grammar for {s}\n", .{c.path});
            return error.NotDetected;
        };
        if (!std.mem.startsWith(u8, syn.scope_name, c.scope[0..@min(c.scope.len, 8)])) {
            std.debug.print("{s}: got {s}, wanted {s}\n", .{ c.path, syn.scope_name, c.scope });
            return error.WrongGrammar;
        }
    }
}

// Patterns are compiled, and contexts looked up, only when first used.
test "every rule of the built-in grammars compiles and finds its contexts" {
    const gpa = std.testing.allocator;
    var s = Session.init(gpa);
    defer s.deinit();
    _ = try s.loadBuiltin();
    var bad: usize = 0;
    var i: usize = 0;
    while (i < s.reg.rules.items.len) : (i += 1) {
        const rule = s.reg.rules.items[i];
        const ok = if (rule.wants_captures) ok: {
            const made = (try s.reg.substitute(rule, &.{ "", "a", "a", "a", "a" })).?;
            break :ok try s.reg.runtime(rule, made, s.reg.substitutedPattern(made), false) != null;
        } else try s.reg.runtime(rule, &rule.compiled, null, false) != null and
            try s.reg.runtime(rule, &rule.compiled, null, true) != null;
        if (!ok) bad += 1;
        const refs: []const def.ContextRef = switch (rule.action) {
            .none => &.{},
            .push, .set => |r| r,
            .embed => |e| &.{e.target},
        };
        for (refs) |ref| if (s.reg.resolve(ref, rule.syntax) == null) {
            std.debug.print("{s}: no context '{s}'\n", .{ rule.syntax.name, ref.name });
            bad += 1;
        };
    }
    for (s.reg.syntaxes.items) |syn| {
        var it = syn.contexts.valueIterator();
        while (it.next()) |ctx| for (ctx.*.rules) |r| switch (r) {
            .include => |inc| if (s.reg.resolve(inc.ref, syn) == null) {
                std.debug.print("{s}: no include '{s}'\n", .{ syn.name, inc.ref.name });
                bad += 1;
            },
            .match => {},
        };
        for (syn.warnings.items) |w| std.debug.print("{s}: {s}\n", .{ syn.name, w });
    }
    try std.testing.expectEqual(@as(usize, 0), bad);
}

// Every grammar over shuffled pieces of one another's syntax: tokens must
// cover each line exactly, and nothing may leak or crash.
test "built-in grammars take any mixture of openers and closers" {
    const gpa = std.testing.allocator;
    var s = Session.init(gpa);
    defer s.deinit();
    _ = try s.loadBuiltin();
    const pieces = [_][]const u8{
        "<<EOF",    "EOF",       "<<-'X'",  "X",        "R\"ab(", ")ab\"", "r#\"", "\"#",               "[==[",   "]==]",
        "<script>", "</script>", "<style>", "</style>", "```py",  "```",   "~~~",  "\"SELECT a FROM t", "\"\"\"", "'",
        "\"",       "`",         "${",      "}",        "{",      "(",     ")",    "[",                 "]",      "/*",
        "*/",       "- k: |",    "  ",      "<div a=",  ">",      "</",    "?>",   "<?php",             " ",      "x",
        "é",
        "日",
        "\xff",     "$((",       "))",      "=",        "#",      "\\",    "%w[",  ";",
    };
    const Cover = struct {
        at: usize = 0,
        ok: bool = true,
        pub fn token(c: *@This(), a: usize, b: usize, _: []const def.ScopeId) void {
            if (a != c.at or b < a) c.ok = false;
            c.at = b;
        }
    };
    var prng = std.Random.DefaultPrng.init(1);
    const random = prng.random();
    var hl = @import("engine.zig").Highlighter.init(&s.reg);
    defer hl.deinit();
    var line: std.ArrayList(u8) = .empty;
    defer line.deinit(gpa);
    for (s.reg.syntaxes.items) |syn| {
        try s.reg.link(syn, 0);
        var st = try @import("engine.zig").State.init(gpa, syn);
        defer st.deinit(gpa);
        for (0..40) |_| {
            line.clearRetainingCapacity();
            for (0..random.uintLessThan(usize, 8)) |_| try line.appendSlice(gpa, pieces[random.uintLessThan(usize, pieces.len)]);
            try line.append(gpa, '\n');
            var cover: Cover = .{};
            try hl.highlightLine(&st, line.items, &cover);
            if (!cover.ok or cover.at != line.items.len) {
                std.debug.print("{s}: {s}", .{ syn.name, line.items });
                return error.LineNotCovered;
            }
        }
    }
}

test "many different closers: the pattern cache is emptied and refilled" {
    const gpa = std.testing.allocator;
    var s = Session.init(gpa);
    defer s.deinit();
    _ = try s.loadBuiltin();
    const engine = @import("engine.zig");
    var st = try engine.State.init(gpa, s.byUserName("shell").?);
    defer st.deinit(gpa);
    var hl = engine.Highlighter.init(&s.reg);
    defer hl.deinit();
    const Ignore = struct {
        pub fn token(_: *@This(), _: usize, _: usize, _: []const def.ScopeId) void {}
    };
    var sink: Ignore = .{};
    var buf: [64]u8 = undefined;
    for (0..700) |i| {
        try hl.highlightLine(&st, try std.fmt.bufPrint(&buf, "cat <<W{d}\n", .{i}), &sink);
        try std.testing.expectEqual(2, st.stack.items.len);
        try hl.highlightLine(&st, try std.fmt.bufPrint(&buf, "W{d}\n", .{i}), &sink);
        try std.testing.expectEqual(1, st.stack.items.len);
    }
    try std.testing.expect(s.reg.substituted.count() <= 256);
}

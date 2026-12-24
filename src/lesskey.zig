// SPDX-License-Identifier: GPL-3.0-or-later
//! lesskey source files, as lesskey(1) (less 668) describes them: key
//! bindings and variables. Used by `less` alone, as both can name programs to
//! run. The `#line-edit` section is read over, not used.

const std = @import("std");
const pager_ui = @import("pager_ui.zig");

const Binding = pager_ui.Binding;

pub const Variable = struct { name: []const u8, value: []const u8 };

pub const File = struct {
    bindings: std.ArrayList(Binding) = .empty,
    variables: std.ArrayList(Variable) = .empty,

    pub fn variable(f: *const File, name: []const u8) ?[]const u8 {
        var i = f.variables.items.len;
        while (i > 0) {
            i -= 1;
            if (std.mem.eql(u8, f.variables.items[i].name, name)) return f.variables.items[i].value;
        }
        return null;
    }
};

/// The keys that do what each action does.
const actions = [_]struct { []const u8, []const u8 }{
    .{ "forw-line", "j" },             .{ "back-line", "k" },
    .{ "forw-line-force", "J" },       .{ "back-line-force", "K" },
    .{ "forw-scroll", "d" },           .{ "back-scroll", "u" },
    .{ "forw-screen", " " },           .{ "back-screen", "b" },
    .{ "forw-window", "z" },           .{ "back-window", "w" },
    .{ "forw-screen-force", "\x1b " }, .{ "forw-forever", "F" },
    .{ "forw-until-hilite", "\x1bF" }, .{ "repaint-flush", "R" },
    .{ "repaint", "r" },               .{ "undo-hilite", "\x1bu" },
    .{ "goto-line", "g" },             .{ "percent", "p" },
    .{ "left-scroll", "\x1b(" },       .{ "right-scroll", "\x1b)" },
    .{ "goto-end", "G" },              .{ "goto-end-buffered", "G" },
    .{ "status", "=" },                .{ "forw-search", "/" },
    .{ "back-search", "?" },           .{ "repeat-search", "n" },
    .{ "reverse-search", "N" },        .{ "filter", "&" },
    .{ "set-mark", "m" },              .{ "goto-mark", "'" },
    .{ "next-file", ":n" },            .{ "prev-file", ":p" },
    .{ "index-file", ":x" },           .{ "next-tag", "t" },
    .{ "prev-tag", "T" },              .{ "toggle-option", "-" },
    .{ "visual", "v" },                .{ "shell", "!" },
    .{ "pshell", "#" },                .{ "pipe", "|" },
    .{ "quit", "q" },                  .{ "help", "h" },
};

/// The keys a terminal may send for `\kX`.
fn special(c: u8) []const []const u8 {
    return switch (c) {
        'u' => &.{ "\x1b[A", "\x1bOA" },
        'd' => &.{ "\x1b[B", "\x1bOB" },
        'r' => &.{ "\x1b[C", "\x1bOC" },
        'l' => &.{ "\x1b[D", "\x1bOD" },
        'U' => &.{"\x1b[5~"},
        'D' => &.{"\x1b[6~"},
        'h' => &.{ "\x1b[H", "\x1bOH", "\x1b[1~" },
        'e' => &.{ "\x1b[F", "\x1bOF", "\x1b[4~" },
        'i' => &.{"\x1b[2~"},
        'x' => &.{"\x1b[3~"},
        'b' => &.{"\x7f"},
        't' => &.{"\x1b[Z"},
        '1' => &.{"\x1bOP"},
        else => &.{},
    };
}

/// One character of a key string or extra string at `s[i.*]`: a literal, ^X
/// or a backslash escape.
fn character(s: []const u8, i: *usize) u8 {
    const c = s[i.*];
    i.* += 1;
    if (c == '^' and i.* < s.len) {
        const x = s[i.*];
        i.* += 1;
        return if (x == '?') 0x7f else x & 0x1f;
    }
    if (c != '\\' or i.* >= s.len) return c;
    const e = s[i.*];
    i.* += 1;
    switch (e) {
        'b' => return 8,
        'e' => return 0x1b,
        'n' => return '\n',
        'r' => return '\r',
        't' => return '\t',
        '0'...'7' => {
            var v: u32 = e - '0';
            var n: usize = 1;
            while (n < 3 and i.* < s.len and s[i.*] >= '0' and s[i.*] <= '7') : (n += 1) {
                v = v * 8 + (s[i.*] - '0');
                i.* += 1;
            }
            return @truncate(v);
        },
        else => return e,
    }
}

/// Add what `text` says to `into`; `newline` ends a line (';' in
/// LESSKEY_CONTENT). Everything is allocated in `arena`.
pub fn parse(arena: std.mem.Allocator, into: *File, text: []const u8, newline: u8) !void {
    var section: enum { command, line_edit, env, stop } = .command;
    var lines = std.mem.splitScalar(u8, text, newline);
    while (lines.next()) |raw| {
        const line = std.mem.trimStart(u8, std.mem.trimEnd(u8, raw, "\r"), " \t");
        if (line.len == 0) continue;
        if (line[0] == '#') {
            const word = std.mem.trimEnd(u8, line, " \t");
            if (std.mem.eql(u8, word, "#command")) section = .command;
            if (std.mem.eql(u8, word, "#line-edit")) section = .line_edit;
            if (std.mem.eql(u8, word, "#env")) section = .env;
            if (std.mem.eql(u8, word, "#stop")) section = .stop;
            continue;
        }
        switch (section) {
            .command => try binding(arena, into, line),
            .env => try variableLine(arena, into, line),
            .line_edit => {},
            .stop => return,
        }
    }
}

fn variableLine(arena: std.mem.Allocator, into: *File, line: []const u8) !void {
    const eq = std.mem.indexOfScalar(u8, line, '=') orelse return;
    var name = std.mem.trimEnd(u8, line[0..eq], " \t");
    const add = std.mem.endsWith(u8, name, "+");
    if (add) name = std.mem.trimEnd(u8, name[0 .. name.len - 1], " \t");
    if (name.len == 0) return;
    var value = std.mem.trimStart(u8, line[eq + 1 ..], " \t");
    if (add) value = try std.mem.concat(arena, u8, &.{ into.variable(name) orelse "", value });
    try into.variables.append(arena, .{ .name = try arena.dupe(u8, name), .value = try arena.dupe(u8, value) });
}

fn binding(arena: std.mem.Allocator, into: *File, line: []const u8) !void {
    // The key string, up to the first blank that is not escaped.
    var keys: std.ArrayList(std.ArrayList(u8)) = .empty;
    try keys.append(arena, .empty);
    var i: usize = 0;
    while (i < line.len and line[i] != ' ' and line[i] != '\t') {
        if (std.mem.startsWith(u8, line[i..], "\\k") and i + 2 < line.len) {
            // Every form the terminal may send.
            const forms = special(line[i + 2]);
            i += 3;
            if (forms.len == 0) return;
            var all: std.ArrayList(std.ArrayList(u8)) = .empty;
            for (keys.items) |k| for (forms) |f| {
                var n: std.ArrayList(u8) = .empty;
                try n.appendSlice(arena, k.items);
                try n.appendSlice(arena, f);
                try all.append(arena, n);
            };
            if (all.items.len > 16) return;
            keys = all;
            continue;
        }
        const c = character(line, &i);
        for (keys.items) |*k| try k.append(arena, c);
    }
    while (i < line.len and (line[i] == ' ' or line[i] == '\t')) i += 1;
    const start = i;
    while (i < line.len and line[i] != ' ' and line[i] != '\t') i += 1;
    const action = line[start..i];
    if (action.len == 0) return;
    while (i < line.len and (line[i] == ' ' or line[i] == '\t')) i += 1;
    var extra: std.ArrayList(u8) = .empty;
    while (i < line.len) try extra.append(arena, character(line, &i));

    var out: std.ArrayList(u8) = .empty;
    var status: u8 = 0;
    for (actions) |a| {
        if (!std.mem.eql(u8, a[0], action)) continue;
        try out.appendSlice(arena, a[1]);
        if (std.mem.eql(u8, action, "quit")) {
            if (extra.items.len > 0) status = extra.items[0];
        } else try out.appendSlice(arena, extra.items);
        break;
    }
    // An action that is not here (or `invalid`, `noaction`) does nothing.
    for (keys.items) |k| {
        if (k.items.len == 0) continue;
        // A later line for the same keys wins.
        var n: usize = 0;
        while (n < into.bindings.items.len) {
            if (std.mem.eql(u8, into.bindings.items[n].keys, k.items)) _ = into.bindings.orderedRemove(n) else n += 1;
        }
        try into.bindings.append(arena, .{ .keys = k.items, .out = out.items, .status = status });
    }
}

test "lesskey: bindings and variables" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var f: File = .{};
    try parse(arena.allocator(), &f, "#command\nX forw-line 3\n^A goto-end\n\\kd quit c\n\\40 invalid\n#env\nA = x\nA += y\n#stop\nB=1\n", '\n');
    try std.testing.expectEqualStrings("j3", f.bindings.items[0].out);
    try std.testing.expectEqualStrings("\x01", f.bindings.items[1].keys);
    try std.testing.expectEqual(@as(u8, 'c'), f.bindings.items[2].status);
    try std.testing.expectEqual(@as(usize, 5), f.bindings.items.len);
    try std.testing.expectEqualStrings("xy", f.variable("A").?);
    try std.testing.expect(f.variable("B") == null);
}

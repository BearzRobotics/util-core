// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! POSIX basic and extended regular expressions (with the GNU extensions
//! \| \+ \? in BRE), translated into the Perl dialect of the regex package
//! (~/de/regex-zig), which has no POSIX dialect yet.
//!
//! Perl alternation is leftmost-first and POSIX is leftmost-longest; `Finder`
//! makes up the difference (see `Longest` for when it cannot). Everything else
//! (anchors, intervals, back-references, bracket expressions with character
//! classes) is translated faithfully.
//! References: POSIX.1-2024 XBD 9 (Regular Expressions); GNU grep manual
//! "Regular Expressions".

const std = @import("std");
const rx = @import("regexutil.zig");
const regex = @import("regex");
const unicode = @import("unicode.zig");

pub const Error = error{ OutOfMemory, BadPattern };

/// UTF-8 classes make large patterns; the package defaults are too small.
/// Capture memory is not capped: the patterns are the command's own user's,
/// and the default refuses an alternation of a few hundred groups.
pub const big_limits: regex.Limits = .{
    .max_pattern_len = 1 << 22,
    .max_program_len = 1 << 21,
    .max_capture_bytes = std.math.maxInt(usize),
};

/// Perl-dialect source equivalent to the BRE (or ERE) in `pat`.
pub fn translate(gpa: std.mem.Allocator, pat: []const u8, ere: bool) Error![]u8 {
    return translateOpts(gpa, pat, ere, .{});
}

pub const Opts = struct {
    /// UTF-8 locale: `.`, bracket expressions and classes work on characters.
    utf8: bool = false,
    /// Case-insensitive matching (needed here only for non-ASCII literals).
    icase: bool = false,
    /// GNU grep -E: a `{` that does not start a valid interval is literal.
    lenient_brace: bool = false,
    /// `compileFull` only: `.` also matches a newline, as in POSIX. Not the
    /// default because GNU's other users of these patterns (ptx, for one)
    /// ask glibc for the opposite.
    dot_newline: bool = false,
    /// BRE: accept "a**" and the like, as glibc does for expr.
    stacked_ok: bool = false,
    /// BRE: refuse a "\{" with nothing to repeat, as sed does; elsewhere it
    /// is the character "{".
    strict_interval_start: bool = false,
    /// Ranges as glibc reads them for expr: one that runs backwards is empty,
    /// and a "-" right after a range (not closing the bracket) is an error.
    loose_ranges: bool = false,
    /// sed --posix: the GNU escapes (\w \s \b \< \` and, in a BRE, \| \+ \?)
    /// are the characters themselves.
    posix: bool = false,
    /// sed's M flag on newline-separated text: `.` and a negated bracket
    /// expression do not match a newline.
    newline_stops: bool = false,
    /// GNU grep -E as glibc reads it (the -o and colour search): a "{" where
    /// there is nothing to repeat is dropped and the text after it kept, and
    /// an operator on an assertion is dropped, not applied.
    glibc_brace: bool = false,
};

/// The text between the braces of an interval, which must be "n", "n,",
/// ",m", "n,m" or ",", with no number too large or out of order.
fn badInterval(body: []const u8) bool {
    return body.len == 0 or intervalProblem(body) != null;
}

/// `rest` follows a `{`: true for `n}`, `n,}`, `,m}` and `n,m}`.
fn validInterval(rest: []const u8) bool {
    var i: usize = 0;
    var digits1: usize = 0;
    while (i < rest.len and std.ascii.isDigit(rest[i])) : (i += 1) digits1 += 1;
    var digits2: usize = 0;
    var comma = false;
    if (i < rest.len and rest[i] == ',') {
        comma = true;
        i += 1;
        while (i < rest.len and std.ascii.isDigit(rest[i])) : (i += 1) digits2 += 1;
    }
    if (i >= rest.len or rest[i] != '}') return false;
    if (!comma) return digits1 > 0;
    return digits1 > 0 or digits2 > 0;
}

/// What the pattern contains that matters for longest-match emulation.
pub const Flags = struct {
    /// The pattern itself has an alternation.
    alt: bool = false,
    /// The match depends on the text right of it (`$`, word boundaries, `\'`).
    right: bool = false,
    /// Uses a construct glibc treats as multibyte-aware (`.`, bracket
    /// expressions, \\w \\s, word boundaries) in a UTF-8 locale.
    mb: bool = false,
    /// First operator ignored at the start of an ERE (grep warns about it).
    leading_op: u8 = 0,
    /// The pattern has a repetition with nothing to repeat, which glibc reads
    /// differently from GNU grep's line matcher (`Opts.glibc_brace`).
    reads_twice: bool = false,
    /// The ones after the first, which grep warns about too; 0 where unused.
    more_ops: [3]u8 = .{ 0, 0, 0 },

    fn noteLeading(f: *Flags, op: u8) void {
        if (f.leading_op == 0) {
            f.leading_op = op;
        } else for (&f.more_ops) |*slot| {
            if (slot.* != 0) continue;
            slot.* = op;
            break;
        }
    }
};

pub fn translateOpts(gpa: std.mem.Allocator, pat: []const u8, ere: bool, opts: Opts) Error![]u8 {
    var flags: Flags = .{};
    return translateFlags(gpa, pat, ere, opts, &flags);
}

pub fn translateFlags(gpa: std.mem.Allocator, pat: []const u8, ere: bool, opts: Opts, flags: *Flags) Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = 0;
    // In a BRE, `*` is literal at the start of an expression, and `^`/`$` are
    // anchors only at the edges of (sub)expressions.
    var at_start = true;
    var next_caret = true;
    var depth: usize = 0;
    // Where in `out` the anchor just written starts, and whether the last
    // thing was a repetition.
    var next_anchor: ?usize = null;
    var next_quant = false;
    // An empty alternative is put at the end of its group, where it cannot
    // shadow a longer one. A bit per group depth.
    var empty_alt: u64 = 0;
    // GNU grep says nothing of the operator after an interval it ignored.
    var dropped_interval = false;
    // Whether the word anchor just written opened the expression.
    var anchor_opens = true;
    var alt_start: usize = 0;
    // glibc refuses a repeat count stacked on a repetition in a BRE, which
    // GNU grep's own matcher and expr accept.
    const strict_stack = !opts.lenient_brace and !opts.stacked_ok;
    while (i < pat.len) {
        const c = pat[i];
        const caret = next_caret;
        const anchor = next_anchor;
        const after_quant = next_quant;
        next_caret = false;
        next_anchor = null;
        next_quant = false;
        const after_dropped = dropped_interval;
        dropped_interval = false;
        if (c == '\\' and i + 1 >= pat.len) return error.BadPattern;
        if (c == '\\' and i + 1 < pat.len) {
            const n = pat[i + 1];
            i += 2;
            if (!ere and n == '(') {
                try out.append(gpa, '(');
                alt_start = out.items.len;
                depth += 1;
                at_start = true;
                next_caret = true;
                continue;
            }
            if (!ere and n == ')') {
                if (depth == 0) return error.BadPattern;
                try closeEmptyAlt(gpa, &out, &empty_alt, depth);
                depth -= 1;
                try out.append(gpa, ')');
                at_start = false;
                continue;
            }
            if (opts.posix and std.mem.indexOfScalar(u8, "wWsSbB<>`'", n) != null or
                opts.posix and !ere and (n == '|' or n == '+' or n == '?'))
            {
                try literal(gpa, &out, n);
                at_start = false;
                continue;
            }
            // To GNU grep's line matcher an operator after a word anchor
            // that something precedes repeats the anchor; glibc, which finds
            // what -o shows, reads the character.
            if (!ere and opts.lenient_brace and anchor != null and !anchor_opens and (n == '+' or n == '?')) {
                flags.reads_twice = true;
                if (!opts.glibc_brace) {
                    if (n == '?') out.shrinkRetainingCapacity(anchor.?);
                    next_anchor = anchor;
                    continue;
                }
            }
            // GNU grep reads "a\b\{" as an interval gone wrong.
            if (!ere and n == '{' and opts.lenient_brace and anchor != null and !anchor_opens and std.mem.indexOfPos(u8, pat, i, "\\}") == null)
                return error.BadPattern;
            if (!ere and at_start and (n == '+' or n == '?' or (n == '{' and !opts.strict_interval_start))) {
                // With nothing before it to repeat, the character itself.
                try literal(gpa, &out, n);
                at_start = false;
                continue;
            }
            if (!ere and n == '{') {
                if (at_start or (after_quant and strict_stack)) return error.BadPattern;
                next_quant = true;
                // interval up to \}
                const close = std.mem.indexOfPos(u8, pat, i, "\\}") orelse return error.BadPattern;
                if (badInterval(pat[i..close])) return error.BadPattern;
                try out.append(gpa, '{');
                if (close > i and pat[i] == ',') try out.append(gpa, '0');
                try out.appendSlice(gpa, pat[i..close]);
                try out.append(gpa, '}');
                i = close + 2;
                at_start = false;
                continue;
            }
            if (!ere and n == '|') {
                flags.alt = true;
                if (out.items.len == alt_start and depth < 64) {
                    empty_alt |= @as(u64, 1) << @intCast(depth);
                } else try out.append(gpa, '|');
                alt_start = out.items.len;
                at_start = true;
                next_caret = true;
                continue;
            }
            if (!ere and (n == '+' or n == '?')) {
                next_quant = true;
                try out.append(gpa, n);
                at_start = false;
                continue;
            }
            if (std.ascii.isDigit(n) and n != '0') {
                // A back-reference is one digit. It gets a group of its own
                // so that a literal digit after it is not read as part of
                // it: the Perl dialect takes \10 for an octal escape.
                try out.appendSlice(gpa, &.{ '(', '?', ':', '\\', n, ')' });
                at_start = false;
                continue;
            }
            if (n == '<' or n == '>' or n == 'b' or n == 'B' or n == '\'') flags.right = true;
            if ((n == '<' or n == '>') and !opts.utf8) {
                next_anchor = out.items.len;
                anchor_opens = at_start;
                try out.appendSlice(gpa, if (n == '<') "[[:<:]]" else "[[:>:]]");
                if (!ere) at_start = true;
                continue;
            }
            if (opts.utf8 and (n == 'w' or n == 'W' or n == 's' or n == 'S')) {
                flags.mb = true;
                var set: unicode.Set = .{};
                defer set.deinit(gpa);
                if (n == 'w' or n == 'W') {
                    try set.addAll(gpa, unicode.classRanges(.alnum));
                    try set.add(gpa, '_', '_');
                } else try set.addAll(gpa, unicode.classRanges(.space));
                try emitSet(gpa, &out, &set, n == 'W' or n == 'S');
                at_start = false;
                continue;
            }
            if (opts.utf8 and (n == 'b' or n == 'B' or n == '<' or n == '>')) {
                flags.mb = true;
                var set: unicode.Set = .{};
                defer set.deinit(gpa);
                try set.addAll(gpa, unicode.classRanges(.alnum));
                try set.add(gpa, '_', '_');
                var w: std.ArrayList(u8) = .empty;
                defer w.deinit(gpa);
                try unicode.appendSetRegex(gpa, &w, &set);
                var fl: std.ArrayList(u8) = .empty;
                defer fl.deinit(gpa);
                try unicode.appendSetFlat(gpa, &fl, &set);
                next_anchor = out.items.len;
                anchor_opens = at_start;
                if (!ere) at_start = true;
                switch (n) {
                    'b' => try out.print(gpa, "(?:(?<={1s})(?!{0s})|(?<!{1s})(?={0s}))", .{ w.items, fl.items }),
                    // Only the second branch can hold inside a character.
                    'B' => try out.print(gpa, "(?:(?<={1s})(?={0s})|(?<!{1s})(?!{0s}){2s})", .{ w.items, fl.items, unicode.not_inside_char }),
                    '<' => try out.print(gpa, "(?:(?<!{1s})(?={0s}))", .{ w.items, fl.items }),
                    else => try out.print(gpa, "(?:(?<={1s})(?!{0s}))", .{ w.items, fl.items }),
                }
                continue;
            }
            if (n == 'w' or n == 'W' or n == 's' or n == 'S') {
                try out.appendSlice(gpa, &.{ '\\', n });
                at_start = false;
                continue;
            }
            if (n == 'b' or n == 'B' or n == '`' or n == '\'') {
                next_anchor = out.items.len;
                anchor_opens = at_start;
                try out.appendSlice(gpa, switch (n) {
                    'b' => "\\b",
                    'B' => "\\B",
                    '`' => "\\A",
                    else => "\\z",
                });
                if (!ere) at_start = true;
                continue;
            }
            // Any other escaped character is that literal character.
            try literal(gpa, &out, n);
            at_start = false;
            continue;
        }
        i += 1;
        if (!ere and c == '*' and opts.lenient_brace and anchor != null and !anchor_opens) {
            flags.reads_twice = true;
            if (!opts.glibc_brace) {
                out.shrinkRetainingCapacity(anchor.?);
                next_anchor = anchor;
                continue;
            }
        }
        if (ere and anchor != null and (c == '*' or c == '+' or c == '?' or
            (c == '{' and (validInterval(pat[i..]) or std.mem.startsWith(u8, pat[i..], ",}")))))
        {
            // To glibc an error. GNU grep repeats the assertion, which leaves
            // it in place or, if it may be left out, removes it.
            if (!opts.lenient_brace) return error.BadPattern;
            var optional = c == '*' or c == '?';
            if (c == '{') {
                optional = pat[i] == ',' or (std.fmt.parseInt(u32, pat[i..std.mem.indexOfAnyPos(u8, pat, i, ",}").?], 10) catch 1) == 0;
                i = std.mem.indexOfScalarPos(u8, pat, i, '}').? + 1;
            }
            // glibc takes no interval here.
            if (c == '{' and opts.glibc_brace) return error.BadPattern;
            if (at_start and !after_dropped) flags.noteLeading(c);
            dropped_interval = c == '{';
            flags.reads_twice = true;
            if (opts.glibc_brace) optional = false;
            if (optional) out.shrinkRetainingCapacity(anchor.?);
            next_anchor = anchor;
            continue;
        }
        switch (c) {
            '[' => {
                if (opts.utf8) flags.mb = true;
                const end = if (opts.utf8) try bracketUtf8(gpa, &out, pat, i, opts) else try bracket(gpa, &out, pat, i, opts);
                i = end;
                at_start = false;
            },
            '.' => {
                if (opts.utf8) {
                    flags.mb = true;
                    if (opts.newline_stops) {
                        var set: unicode.Set = .{};
                        defer set.deinit(gpa);
                        try set.add(gpa, '\n', '\n');
                        try emitSet(gpa, &out, &set, true);
                    } else try out.appendSlice(gpa, unicode.any_char);
                } else try out.append(gpa, '.');
                at_start = false;
            },
            '*' => {
                if (at_start and !ere) {
                    try out.appendSlice(gpa, "\\*");
                } else if (at_start and ere) {
                    if (!opts.lenient_brace) return error.BadPattern;
                    if (operatorAlone(pat, i - 1)) return error.BadPattern;
                    if (!after_dropped) flags.noteLeading('*');
                    continue;
                } else {
                    if (!ere and after_quant and strict_stack) return error.BadPattern;
                    try out.append(gpa, '*');
                    next_quant = true;
                }
                at_start = false;
            },
            '^' => {
                if (ere or caret) {
                    next_anchor = out.items.len;
                    try out.append(gpa, '^');
                    // BRE keeps "start" status so "^*" has a literal star.
                } else {
                    try out.appendSlice(gpa, "\\^");
                    at_start = false;
                }
            },
            '$' => {
                const edge = ere or i == pat.len or (!ere and (std.mem.startsWith(u8, pat[i..], "\\)") or std.mem.startsWith(u8, pat[i..], "\\|")));
                if (edge) {
                    flags.right = true;
                    next_anchor = out.items.len;
                    try out.append(gpa, '$');
                    if (!ere) at_start = false;
                } else {
                    try out.appendSlice(gpa, "\\$");
                    at_start = false;
                }
            },
            '(' => {
                if (ere) {
                    try out.append(gpa, '(');
                    alt_start = out.items.len;
                    depth += 1;
                    at_start = true;
                    next_caret = true;
                } else try out.appendSlice(gpa, "\\(");
                if (!ere) at_start = false;
            },
            ')' => {
                if (ere) {
                    if (depth == 0) {
                        if (!opts.lenient_brace) return error.BadPattern;
                        try out.appendSlice(gpa, "\\)");
                    } else {
                        try closeEmptyAlt(gpa, &out, &empty_alt, depth);
                        depth -= 1;
                        try out.append(gpa, ')');
                    }
                } else try out.appendSlice(gpa, "\\)");
                at_start = false;
            },
            '|' => {
                if (ere) {
                    flags.alt = true;
                    if (out.items.len == alt_start and depth < 64) {
                        empty_alt |= @as(u64, 1) << @intCast(depth);
                    } else try out.append(gpa, '|');
                    alt_start = out.items.len;
                    at_start = true;
                } else {
                    try out.appendSlice(gpa, "\\|");
                    at_start = false;
                }
            },
            '+', '?' => {
                if (ere and at_start) {
                    if (!opts.lenient_brace) return error.BadPattern;
                    if (operatorAlone(pat, i - 1)) return error.BadPattern;
                    if (!after_dropped) flags.noteLeading(c);
                    continue;
                }
                if (ere and !at_start) try out.append(gpa, c) else {
                    try out.append(gpa, '\\');
                    try out.append(gpa, c);
                }
                at_start = false;
            },
            '{' => {
                if (ere and at_start) flags.reads_twice = true;
                if (ere and at_start and opts.glibc_brace) continue;
                if (ere and opts.lenient_brace and !validInterval(pat[i..]) and !std.mem.startsWith(u8, pat[i..], ",}")) {
                    // Literal to GNU grep unless it can only have been meant
                    // as an interval: "{}", "{1,2,3}".
                    if (!at_start) if (std.mem.indexOfScalarPos(u8, pat, i, '}')) |close| {
                        if (std.mem.indexOfNone(u8, pat[i..close], "0123456789,") == null) return error.BadPattern;
                    };
                    try out.appendSlice(gpa, "\\{");
                } else if (ere and at_start and opts.lenient_brace) {
                    if (!after_dropped) flags.noteLeading('{');
                    dropped_interval = true;
                    i = (std.mem.indexOfScalarPos(u8, pat, i, '}') orelse pat.len - 1) + 1;
                    continue;
                } else if (ere and !at_start) {
                    const close = std.mem.indexOfScalarPos(u8, pat, i, '}') orelse return error.BadPattern;
                    if (badInterval(pat[i..close])) return error.BadPattern;
                    try out.append(gpa, '{');
                    if (close > i and pat[i] == ',') try out.append(gpa, '0');
                    try out.appendSlice(gpa, pat[i..close]);
                    try out.append(gpa, '}');
                    i = close + 1;
                } else if (ere) {
                    return error.BadPattern;
                } else try out.appendSlice(gpa, "\\{");
                at_start = false;
            },
            '}' => {
                try out.appendSlice(gpa, "\\}");
                at_start = false;
            },
            else => {
                if (opts.utf8 and (c >= 0x80 or (opts.icase and unicode.hasWideCase(c)))) {
                    const d = unicode.decode(pat, i - 1);
                    if (d.valid) {
                        try utf8Literal(gpa, &out, d.cp, opts.icase);
                        i += d.len - 1;
                        at_start = false;
                        continue;
                    }
                }
                try literal(gpa, &out, c);
                at_start = false;
            },
        }
    }
    if (depth != 0) return error.BadPattern;
    try closeEmptyAlt(gpa, &out, &empty_alt, 0);
    defer out.deinit(gpa);
    return wrapStacked(gpa, out.items);
}

/// Whether the operator at `pat[i]` is all there is between parentheses,
/// which GNU grep refuses: "(*)".
fn operatorAlone(pat: []const u8, i: usize) bool {
    return i > 0 and pat[i - 1] == '(' and i + 1 < pat.len and pat[i + 1] == ')';
}

fn closeEmptyAlt(gpa: std.mem.Allocator, out: *std.ArrayList(u8), empty_alt: *u64, depth: usize) !void {
    if (depth >= 64) return;
    const bit = @as(u64, 1) << @intCast(depth);
    if (empty_alt.* & bit == 0) return;
    empty_alt.* &= ~bit;
    try out.append(gpa, '|');
}

/// Perl treats `a*?` as lazy and `a*+` as possessive, whereas POSIX stacks
/// the quantifiers; wrap the quantified atom so that the stack is explicit.
fn wrapStacked(gpa: std.mem.Allocator, src: []const u8) Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var groups: std.ArrayList(usize) = .empty;
    defer groups.deinit(gpa);
    var atom: ?usize = null;
    var quant = false;
    var i: usize = 0;
    while (i < src.len) {
        const c = src[i];
        switch (c) {
            '\\' => {
                atom = out.items.len;
                quant = false;
                var n: usize = 2;
                if (i + 1 < src.len and src[i + 1] == 'x') n = 4;
                const e = @min(i + n, src.len);
                try out.appendSlice(gpa, src[i..e]);
                i = e;
            },
            '[' => {
                atom = out.items.len;
                quant = false;
                var j = i + 1;
                if (j < src.len and src[j] == '^') j += 1;
                if (j < src.len and src[j] == ']') j += 1;
                while (j < src.len and src[j] != ']') : (j += 1) {
                    if (src[j] == '[' and j + 1 < src.len and src[j + 1] == ':') {
                        j = std.mem.indexOfPos(u8, src, j + 2, ":]") orelse src.len - 1;
                        j += 1;
                    } else if (src[j] == '\\') j += 1;
                }
                const e = @min(j + 1, src.len);
                try out.appendSlice(gpa, src[i..e]);
                i = e;
            },
            '(' => {
                try groups.append(gpa, out.items.len);
                try out.append(gpa, '(');
                atom = null;
                quant = false;
                i += 1;
            },
            ')' => {
                const st = groups.pop() orelse return error.BadPattern;
                try out.append(gpa, ')');
                atom = st;
                quant = false;
                i += 1;
            },
            '|' => {
                try out.append(gpa, '|');
                atom = null;
                quant = false;
                i += 1;
            },
            '*', '+', '?', '{' => {
                var e = i + 1;
                if (c == '{') e = (std.mem.indexOfScalarPos(u8, src, i, '}') orelse src.len - 1) + 1;
                if (quant) if (atom) |a| {
                    try out.insertSlice(gpa, a, "(?:");
                    try out.append(gpa, ')');
                };
                try out.appendSlice(gpa, src[i..e]);
                quant = true;
                i = e;
            },
            else => {
                atom = out.items.len;
                quant = false;
                try out.append(gpa, c);
                i += 1;
            },
        }
    }
    return out.toOwnedSlice(gpa);
}

pub fn utf8Literal(gpa: std.mem.Allocator, out: *std.ArrayList(u8), cp: u32, icase: bool) !void {
    var buf: [4]u8 = undefined;
    var set: [unicode.lone_lower.len + 3]u32 = undefined;
    const all = unicode.caseSet(cp, &set);
    try out.appendSlice(gpa, "(?:");
    for (if (icase) all else all[0..1], 0..) |v, n| {
        if (n > 0) try out.append(gpa, '|');
        for (unicode.encode(v, &buf)) |b| try out.appendSlice(gpa, &hexEsc(b));
    }
    try out.append(gpa, ')');
}

fn hexEsc(b: u8) [4]u8 {
    const hex = "0123456789abcdef";
    return .{ '\\', 'x', hex[b >> 4], hex[b & 15] };
}

/// Emit `set` (or its complement among valid characters) as one unit.
fn emitSet(gpa: std.mem.Allocator, out: *std.ArrayList(u8), set: *unicode.Set, negate: bool) !void {
    set.normalize();
    var ascii_only = true;
    for (set.ranges.items) |r| {
        if (r[1] >= 0x80) ascii_only = false;
    }
    if (!negate) {
        try unicode.appendSetRegex(gpa, out, set);
        return;
    }
    if (ascii_only) {
        try out.appendSlice(gpa, "(?:[^");
        for (set.ranges.items) |r| {
            try out.appendSlice(gpa, &hexEsc(@intCast(r[0])));
            if (r[1] != r[0]) {
                try out.append(gpa, '-');
                try out.appendSlice(gpa, &hexEsc(@intCast(r[1])));
            }
        }
        try out.appendSlice(gpa, "\\x80-\\xff]|[\\xc2-\\xdf][\\x80-\\xbf]|[\\xe0-\\xef][\\x80-\\xbf][\\x80-\\xbf]|[\\xf0-\\xf4][\\x80-\\xbf][\\x80-\\xbf][\\x80-\\xbf])");
        return;
    }
    try out.appendSlice(gpa, "(?:(?!");
    try unicode.appendSetRegex(gpa, out, set);
    try out.append(gpa, ')');
    try out.appendSlice(gpa, unicode.any_char);
    try out.append(gpa, ')');
}

/// Bracket expression in a UTF-8 locale. Returns the index after the ']'.
fn bracketUtf8(gpa: std.mem.Allocator, out: *std.ArrayList(u8), pat: []const u8, start: usize, opts: Opts) Error!usize {
    if (danglingRange(pat, start)) return error.BadPattern;
    var set: unicode.Set = .{};
    defer set.deinit(gpa);
    var i = start;
    var negate = false;
    if (i < pat.len and pat[i] == '^') {
        negate = true;
        i += 1;
    }
    var first = true;
    var has_class = false;
    while (i < pat.len) {
        var c = pat[i];
        if (c == ']' and !first) {
            if (opts.icase) {
                // A capital whose small letter is in a class belongs to it too.
                if (has_class) for ([_]u32{ 0x130, 0x3f4, 0x1e9e, 0x2126, 0x212a, 0x212b }) |capital| {
                    const small = unicode.toLower(capital);
                    for (set.ranges.items) |r| {
                        if (small < r[0] or small > r[1]) continue;
                        try set.add(gpa, capital, capital);
                        break;
                    }
                };
                try addCaseVariants(gpa, &set);
            }
            if (negate and opts.newline_stops) try set.add(gpa, '\n', '\n');
            try emitSet(gpa, out, &set, negate);
            return i + 1;
        }
        first = false;
        if (c == '[' and i + 1 < pat.len and (pat[i + 1] == ':' or pat[i + 1] == '.' or pat[i + 1] == '=')) {
            const kind = pat[i + 1];
            const close = std.mem.indexOfPos(u8, pat, i + 2, &[_]u8{ kind, ']' }) orelse return error.BadPattern;
            const name = pat[i + 2 .. close];
            i = close + 2;
            if (kind == ':') {
                const cl = unicode.classFromName(name) orelse return error.BadPattern;
                try set.addAll(gpa, unicode.classRanges(cl));
                has_class = true;
                continue;
            }
            if (name.len == 0) return error.BadPattern;
            const d = unicode.decode(name, 0);
            try set.add(gpa, d.cp, d.cp);
            continue;
        }
        const d = unicode.decode(pat, i);
        if (!d.valid) {
            // a stray byte of an invalid sequence matches nothing
            i += 1;
            continue;
        }
        var lo = d.cp;
        i += d.len;
        _ = &c;
        var hi = lo;
        if (i + 1 < pat.len and pat[i] == '-' and pat[i + 1] != ']') {
            const d2 = unicode.decode(pat, i + 1);
            hi = d2.cp;
            i += 1 + d2.len;
            if (opts.loose_ranges and hi < lo) continue;
            if (hi < lo) return error.BadPattern;
            // glibc's C.UTF-8 has no collation order for non-ASCII ranges.
            if (hi >= 0x80 or lo >= 0x80) return error.BadPattern;
        }
        if (lo > hi) {
            const t = lo;
            lo = hi;
            hi = t;
        }
        try set.add(gpa, lo, hi);
    }
    return error.BadPattern;
}

fn addCaseVariants(gpa: std.mem.Allocator, set: *unicode.Set) !void {
    const n = set.ranges.items.len;
    for (0..n) |k| {
        const r = set.ranges.items[k];
        if (r[1] - r[0] > 0x500) continue;
        var cp = r[0];
        while (cp <= r[1]) : (cp += 1) {
            const u = unicode.toUpper(cp);
            const l = unicode.toLower(cp);
            if (u != cp) {
                try set.add(gpa, u, u);
                const small = unicode.toLower(u);
                if (small != cp) try set.add(gpa, small, small);
            }
            if (l != cp) try set.add(gpa, l, l);
        }
    }
    for (unicode.lone_lower) |lone| {
        const up = unicode.toUpper(lone);
        for (set.ranges.items) |r| {
            if (up < r[0] or up > r[1]) continue;
            try set.add(gpa, lone, lone);
            break;
        }
    }
}

/// Append `c` so that the Perl dialect reads it as that literal byte.
fn literal(gpa: std.mem.Allocator, out: *std.ArrayList(u8), c: u8) !void {
    if (std.mem.indexOfScalar(u8, "\\^$.|?*+()[]{}/#", c) != null) try out.append(gpa, '\\');
    if (c < 0x20 or c >= 0x7f) {
        const hex = "0123456789abcdef";
        try out.appendSlice(gpa, &.{ '\\', 'x', hex[c >> 4], hex[c & 15] });
        return;
    }
    try out.append(gpa, c);
}

/// Copy the bracket expression whose body starts at `pat[i]` (after the '[').
/// Returns the index after the closing ']'.
fn bracket(gpa: std.mem.Allocator, out: *std.ArrayList(u8), pat: []const u8, start: usize, opts: Opts) Error!usize {
    if (danglingRange(pat, start)) return error.BadPattern;
    var i = start;
    const at = out.items.len;
    try out.append(gpa, '[');
    var negate = false;
    if (i < pat.len and pat[i] == '^') {
        negate = true;
        try out.append(gpa, '^');
        i += 1;
    }
    const members = out.items.len;
    var first = true;
    while (i < pat.len) {
        const c = pat[i];
        if (c == ']' and !first) {
            if (out.items.len == members) {
                // Only empty ranges: nothing, or with "^" any character.
                out.shrinkRetainingCapacity(at);
                try out.appendSlice(gpa, if (negate) "[\\x00-\\xff]" else "[^\\x00-\\xff]");
            } else {
                if (negate and opts.newline_stops) try out.appendSlice(gpa, "\n");
                try out.append(gpa, ']');
            }
            return i + 1;
        }
        const leading = first;
        first = false;
        if (opts.loose_ranges and i + 2 < pat.len and pat[i + 1] == '-' and pat[i + 2] != ']' and pat[i + 2] != '[' and c != '[') {
            const hi = pat[i + 2];
            if (c <= hi) {
                try bracketLiteral(gpa, out, c);
                try out.append(gpa, '-');
                try bracketLiteral(gpa, out, hi);
            }
            i += 3;
            if (i + 1 < pat.len and pat[i] == '-' and pat[i + 1] != ']') return error.BadPattern;
            continue;
        }
        if (c == '[' and i + 1 < pat.len and (pat[i + 1] == ':' or pat[i + 1] == '.' or pat[i + 1] == '=')) {
            const kind = pat[i + 1];
            const close = std.mem.indexOfPos(u8, pat, i + 2, &[_]u8{ kind, ']' }) orelse return error.BadPattern;
            if (kind == ':') {
                try out.appendSlice(gpa, pat[i .. close + 2]); // [:alpha:]
            } else {
                // [.x.] and [=x=] name a single character.
                for (pat[i + 2 .. close]) |ch| try bracketLiteral(gpa, out, ch);
            }
            i = close + 2;
            continue;
        }
        if (c == '-') {
            // Two in a row would subtract a set: the one that stands for
            // itself is escaped.
            if (i + 1 < pat.len and pat[i + 1] == '-') {
                try out.appendSlice(gpa, if (leading) "\\-" else "-\\-");
                i += if (leading) 1 else 2;
            } else {
                try out.append(gpa, '-');
                i += 1;
            }
            continue;
        }
        try bracketLiteral(gpa, out, c);
        i += 1;
    }
    return error.BadPattern;
}

fn bracketLiteral(gpa: std.mem.Allocator, out: *std.ArrayList(u8), c: u8) !void {
    // Backslash is an ordinary character in a POSIX bracket expression.
    // '&' and '~' would else combine sets when doubled.
    if (c == '\\' or c == '[' or c == ']' or c == '^' or c == '&' or c == '~') try out.append(gpa, '\\');
    try out.append(gpa, c);
}

pub const Compiled = struct {
    re: regex.Regex,
    groups: u32,
    /// Set for patterns with alternation, for POSIX leftmost-longest.
    longest: ?Longest = null,

    pub fn deinit(c: *Compiled, gpa: std.mem.Allocator) void {
        c.re.deinit(gpa);
        if (c.longest) |*l| l.deinit(gpa);
    }
};

/// What it takes to turn the leftmost-first match of the translated pattern
/// into the longest one that starts at the same place.
pub const Longest = struct {
    /// `(?:body)\z` in the translation's dialect: the match, with its
    /// groups, that ends at the end of the text given.
    ends_here: regex.Regex,
    /// The untranslated pattern in the package's own POSIX dialect, which is
    /// leftmost-longest and so says in one pass where the match ends. Null
    /// when that parser rejects the pattern (it has less of GNU's leniency).
    oracle: ?regex.Regex,
    /// `^` also matches after a newline (sed's M flag).
    multiline: bool,
    /// The pattern looks right of its match (`$`, a word anchor), so a
    /// longer one is tried against the whole text and `ends_here` is not used.
    looks_right: bool = false,

    pub const Source = struct {
        /// The POSIX pattern and which kind it is.
        pattern: []const u8,
        ere: bool,
        /// Its translation, and the flag group to put before that.
        body: []const u8,
        prefix: []const u8 = "",
        flags: Flags,
        ignore_case: bool = false,
        utf8: bool = false,
        multiline: bool = false,
    };

    /// Null for patterns that need no such help: those without an
    /// alternation of their own.
    pub fn compile(gpa: std.mem.Allocator, src: Source) error{OutOfMemory}!?Longest {
        if (!src.flags.alt) return null;
        const text = try std.fmt.allocPrint(gpa, "{s}(?:{s})\\z", .{ src.prefix, src.body });
        defer gpa.free(text);
        var ends_here = regex.Regex.compile(gpa, text, .{ .dialect = .perl, .ignore_case = src.ignore_case, .limits = big_limits }, null) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return null,
        };
        errdefer ends_here.deinit(gpa);
        const native = try oracleSource(gpa, src.pattern, src.ere);
        defer gpa.free(native);
        const oracle: ?regex.Regex = regex.Regex.compile(gpa, native, .{
            .dialect = if (src.ere) .posix_ere else .posix_bre,
            .ignore_case = src.ignore_case,
            .utf8 = src.utf8,
            .limits = big_limits,
        }, null) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => null,
        };
        return .{ .ends_here = ends_here, .oracle = oracle, .multiline = src.multiline, .looks_right = src.flags.right };
    }

    pub fn deinit(l: *Longest, gpa: std.mem.Allocator) void {
        l.ends_here.deinit(gpa);
        if (l.oracle) |*o| o.deinit(gpa);
    }
};

/// `pat` for the package's POSIX parser, which reads GNU's `{,n}` as text:
/// written `{0,n}`. Bracket expressions are copied as they are.
fn oracleSource(gpa: std.mem.Allocator, pat: []const u8, ere: bool) error{OutOfMemory}![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = 0;
    while (i < pat.len) {
        const start = i;
        var interval = false;
        if (pat[i] == '\\' and i + 1 < pat.len) {
            interval = !ere and pat[i + 1] == '{';
            i += 2;
        } else if (pat[i] == '[') {
            i += 1;
            if (i < pat.len and pat[i] == '^') i += 1;
            if (i < pat.len and pat[i] == ']') i += 1;
            while (i < pat.len and pat[i] != ']') {
                // "[:alpha:]" and the like have their own closing bracket.
                if (pat[i] == '[' and i + 1 < pat.len and (pat[i + 1] == ':' or pat[i + 1] == '.' or pat[i + 1] == '=')) {
                    if (std.mem.indexOfPos(u8, pat, i + 2, &.{ pat[i + 1], ']' })) |close| i = close + 1;
                }
                i += 1;
            }
            i = @min(i + 1, pat.len);
        } else {
            interval = ere and pat[i] == '{';
            i += 1;
        }
        try out.appendSlice(gpa, pat[start..i]);
        if (interval and i + 1 < pat.len and pat[i] == ',' and std.ascii.isDigit(pat[i + 1])) try out.append(gpa, '0');
    }
    return out.toOwnedSlice(gpa);
}

/// Without the oracle every end has to be tried in turn, which costs the
/// square of this per match, so only this far from the start of the match.
const search_window = 512;

/// Finds POSIX leftmost-longest matches on top of the leftmost-first engine.
pub const Finder = struct {
    sr: regex.Searcher,
    ends_here: ?regex.Searcher,
    oracle: ?regex.Searcher,
    multiline: bool,
    looks_right: bool = false,

    pub fn init(gpa: std.mem.Allocator, c: *const Compiled) !Finder {
        return initParts(gpa, &c.re, if (c.longest) |*l| l else null);
    }

    pub fn initParts(gpa: std.mem.Allocator, re: *const regex.Regex, longest: ?*const Longest) !Finder {
        var f: Finder = .{ .sr = try rx.searcher(re, gpa), .ends_here = null, .oracle = null, .multiline = false };
        errdefer f.deinit();
        if (longest) |l| {
            f.multiline = l.multiline;
            f.looks_right = l.looks_right;
            f.ends_here = try rx.searcher(if (l.looks_right) re else &l.ends_here, gpa);
            if (l.oracle) |*o| f.oracle = try rx.searcher(o, gpa);
        }
        return f;
    }

    pub fn deinit(f: *Finder) void {
        f.sr.deinit();
        if (f.ends_here) |*x| x.deinit();
        if (f.oracle) |*x| x.deinit();
    }

    pub fn find(f: *Finder, hay: []const u8, from: usize) regex.MatchError!?regex.Match {
        const m = (try f.sr.find(hay, from)) orelse return null;
        const ends_here = if (f.ends_here) |*x| x else return m;
        const s0 = m.start();
        const e0 = m.end();
        if (e0 == hay.len) return m;
        // The oracle's `.` takes a newline, which with M it must not, so its
        // answer is only used when the translation agrees.
        if (f.oracle) |*oracle| {
            // The oracle's `^` is the start of its text only.
            const cut: usize = if (f.multiline and s0 > 0 and hay[s0 - 1] == '\n') s0 else 0;
            const best = oracle.find(hay[cut..], s0 - cut) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                // Back-references can exhaust its limits.
                else => return m,
            };
            const found = best orelse return m;
            const end = cut + found.end();
            if (cut + found.start() != s0 or end <= e0) return m;
            if (try f.endingWith(ends_here, hay, s0, end)) |longer| return longer;
            if (!f.multiline) return m;
        }
        var e = @min(hay.len, s0 +| search_window);
        while (e > e0) : (e -= 1) {
            if (try f.endingWith(ends_here, hay, s0, e)) |longer| return longer;
        }
        return m;
    }

    fn endingWith(f: *const Finder, sr: *regex.Searcher, hay: []const u8, start: usize, end: usize) regex.MatchError!?regex.Match {
        if (f.looks_right) return sr.matchSpan(hay, start, end);
        return endingAt(sr, hay, start, end);
    }

    fn endingAt(sr: *regex.Searcher, hay: []const u8, start: usize, end: usize) regex.MatchError!?regex.Match {
        const m = (try sr.find(hay[0..end], start)) orelse return null;
        return if (m.start() == start) m else null;
    }
};

pub fn compile(gpa: std.mem.Allocator, pat: []const u8, ere: bool, ignore_case: bool) Error!Compiled {
    return compileMode(gpa, pat, ere, ignore_case, false);
}

/// `anchored` demands a match at the start of the subject (expr's `:`).
pub fn compileMode(gpa: std.mem.Allocator, pat: []const u8, ere: bool, ignore_case: bool, anchored: bool) Error!Compiled {
    return compileFull(gpa, pat, ere, ignore_case, anchored, .{});
}

pub fn compileFull(gpa: std.mem.Allocator, pat: []const u8, ere: bool, ignore_case: bool, anchored: bool, opts_in: Opts) Error!Compiled {
    var opts = opts_in;
    opts.icase = ignore_case;
    var flags: Flags = .{};
    const body = try translateFlags(gpa, pat, ere, opts, &flags);
    defer gpa.free(body);
    const prefix = if (opts.dot_newline) "(?s)" else "";
    const src = if (anchored) try std.fmt.allocPrint(gpa, "{s}^(?:{s})", .{ prefix, body }) else try std.fmt.allocPrint(gpa, "{s}{s}", .{ prefix, body });
    defer gpa.free(src);
    var re = regex.Regex.compile(gpa, src, .{ .dialect = .perl, .ignore_case = ignore_case, .limits = big_limits }, null) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.BadPattern,
    };
    errdefer re.deinit(gpa);
    // An anchored match starts at the start, so the oracle needs no anchor.
    const longest = try Longest.compile(gpa, .{ .pattern = pat, .ere = ere, .body = body, .prefix = prefix, .flags = flags, .ignore_case = ignore_case, .utf8 = opts.utf8 });
    return .{ .re = re, .groups = re.groupCount(), .longest = longest };
}

test "a digit after a back-reference is a literal" {
    const gpa = std.testing.allocator;
    for ([_]bool{ false, true }) |ere| {
        var c = try compile(gpa, if (ere) "(a)\\10" else "\\(a\\)\\10", ere, false);
        defer c.deinit(gpa);
        var sr = try rx.searcher(&c.re, gpa);
        defer sr.deinit();
        try std.testing.expect(try sr.find("aa0", 0) != null);
        try std.testing.expect(try sr.find("a\x08", 0) == null);
    }
}

test "translate basic forms" {
    const t = std.testing;
    const gpa = t.allocator;
    const cases = [_][3][]const u8{
        .{ "a\\(b\\)c", "BRE", "a(b)c" },
        .{ "a*", "BRE", "a*" },
        .{ "*a", "BRE", "\\*a" },
        .{ "a+b", "BRE", "a\\+b" },
        .{ "a\\+b", "BRE", "a+b" },
        .{ "a|b", "BRE", "a\\|b" },
        .{ "a\\|b", "BRE", "a|b" },
        .{ "a{2}", "BRE", "a\\{2\\}" },
        .{ "a\\{2,3\\}", "BRE", "a{2,3}" },
        .{ "a(b)+", "ERE", "a(b)+" },
        .{ "^a$", "BRE", "^a$" },
        .{ "a^b", "BRE", "a\\^b" },
        .{ "a$b", "BRE", "a\\$b" },
        .{ "[[:digit:]]", "BRE", "[[:digit:]]" },
        .{ "[\\.]", "BRE", "[\\\\.]" },
    };
    for (cases) |c| {
        const got = try translate(gpa, c[0], std.mem.eql(u8, c[1], "ERE"));
        defer gpa.free(got);
        try t.expectEqualStrings(c[2], got);
    }
}

/// glibc's wording for the common malformed basic regular expressions;
/// posixre only reports that the pattern is bad.
pub fn diagnose(pat: []const u8) []const u8 {
    return diagnoseMode(pat, false);
}

pub fn diagnoseMode(pat: []const u8, ere: bool) []const u8 {
    if (nonAsciiRange(pat)) return "Invalid collation character";
    // glibc reports a lone '[' with the generic message.
    if (std.mem.eql(u8, pat, "[")) return "Invalid regular expression";
    // The first problem met reading from the left, as regcomp reports it.
    var at_start = true;
    var caret = true;
    var quant = false;
    var open: [32]u8 = undefined;
    var depth: usize = 0;
    var groups: usize = 0;
    var closed: u32 = 0;
    var i: usize = 0;
    while (i < pat.len) : (i += 1) {
        var c = pat[i];
        const here = caret;
        const after_quant = quant;
        caret = false;
        quant = false;
        var escaped = false;
        if (c == '\\') {
            if (i + 1 >= pat.len) return "Trailing backslash";
            i += 1;
            c = pat[i];
            escaped = true;
            if (c >= '1' and c <= '9') {
                if (closed & (@as(u32, 1) << @intCast(c - '0')) == 0) return "Invalid back reference";
                at_start = false;
                continue;
            }
            if (std.mem.indexOfScalar(u8, "bB<>`'", c) != null) {
                at_start = true;
                continue;
            }
        }
        // Operators are written with a backslash in a BRE, without in an ERE.
        const operator = if (ere) !escaped else escaped == (c != '*' and c != '^' and c != '$' and c != '[');
        if (!operator) {
            at_start = false;
            continue;
        }
        switch (c) {
            '(' => {
                groups += 1;
                if (depth < open.len) open[depth] = @intCast(@min(groups, 31));
                depth += 1;
                at_start = true;
                caret = true;
            },
            ')' => {
                if (depth == 0) return "Unmatched ) or \\)";
                depth -= 1;
                if (depth < open.len and open[depth] < 10) closed |= @as(u32, 1) << @intCast(open[depth]);
                at_start = false;
            },
            '|' => {
                at_start = true;
                caret = true;
            },
            '^' => {
                if (ere) at_start = true else if (!here) at_start = false;
            },
            '$' => at_start = ere,
            '*', '+', '?' => {
                if (at_start) {
                    if (ere) return "Invalid preceding regular expression";
                    at_start = false;
                } else {
                    if (!ere and after_quant and c == '*') return "Invalid preceding regular expression";
                    quant = true;
                }
            },
            '{' => {
                if (at_start or (!ere and after_quant)) return "Invalid preceding regular expression";
                const end = if (ere) "}" else "\\}";
                // glibc reads a count up to a comma or the closing brace,
                // and complains of the pattern ending only when it must.
                const unmatched = "Unmatched \\{";
                var k = i + 1;
                while (k < pat.len and pat[k] != ',' and !std.mem.startsWith(u8, pat[k..], end)) k += 1;
                if (k == pat.len) return unmatched;
                const digits = std.mem.indexOfNone(u8, pat[i + 1 .. k], "0123456789") == null;
                if (!digits) return "Invalid content of \\{\\}";
                const close = std.mem.indexOfPos(u8, pat, k, end) orelse return unmatched;
                if (intervalProblem(pat[i + 1 .. close])) |m| return m;
                i = close + end.len - 1;
                quant = true;
            },
            '[' => {
                const b = bracketProblem(pat, i);
                if (b.message) |m| return m;
                i = b.end;
                at_start = false;
            },
            else => at_start = false,
        }
    }
    if (depth > 0) return "Unmatched ( or \\(";
    return "Invalid regular expression";
}

/// What is wrong with the bracket expression opened at `pat[start]`, and
/// where its `]` is.
fn bracketProblem(pat: []const u8, start: usize) struct { message: ?[]const u8 = null, end: usize = 0 } {
    const unmatched = "Unmatched [, [^, [:, [., or [=";
    var i = start + 1;
    if (i < pat.len and pat[i] == '^') i += 1;
    const first = i;
    while (i < pat.len) : (i += 1) {
        const c = pat[i];
        if (c == ']' and i > first) return if (danglingRange(pat, start + 1)) .{ .message = "Invalid range end" } else .{ .end = i };
        if (c == '[' and i + 1 < pat.len and (pat[i + 1] == ':' or pat[i + 1] == '.' or pat[i + 1] == '=')) {
            const kind = pat[i + 1];
            const close = std.mem.indexOfPos(u8, pat, i + 2, &.{ kind, ']' }) orelse return .{ .message = unmatched };
            const name = pat[i + 2 .. close];
            if (kind == ':') {
                if (unicode.classFromName(name) == null) return .{ .message = "Invalid character class name" };
            } else if (name.len != 1) return .{ .message = "Invalid collation character" };
            i = close + 1;
            continue;
        }
        if (c == '-' and i > first and i + 1 < pat.len and pat[i + 1] != ']') {
            if (pat[i - 1] > pat[i + 1]) return .{ .message = "Invalid range end" };
        }
    }
    return .{ .message = unmatched };
}

/// A '-' right after a range, a class or an equivalence class that does not
/// end the bracket expression, which glibc refuses. `start` is after the '['.
fn danglingRange(pat: []const u8, start: usize) bool {
    var i = start;
    if (i < pat.len and pat[i] == '^') i += 1;
    const first = i;
    var closed = false;
    while (i < pat.len and (pat[i] != ']' or i == first)) {
        if (closed and pat[i] == '-' and i + 1 < pat.len and pat[i + 1] != ']') return true;
        var can_start = true;
        closed = false;
        if (bracketElement(pat, i)) |end| {
            can_start = pat[i + 1] == '.';
            closed = !can_start;
            i = end;
        } else i += 1;
        if (can_start and i + 1 < pat.len and pat[i] == '-' and pat[i + 1] != ']') {
            i = bracketElement(pat, i + 1) orelse i + 2;
            closed = true;
        }
    }
    return false;
}

/// The index after the `[:...:]`, `[.x.]` or `[=x=]` at `i`, if one is there.
fn bracketElement(pat: []const u8, i: usize) ?usize {
    if (pat[i] != '[' or i + 1 >= pat.len) return null;
    const kind = pat[i + 1];
    if (kind != ':' and kind != '.' and kind != '=') return null;
    return (std.mem.indexOfPos(u8, pat, i + 2, &.{ kind, ']' }) orelse return null) + 2;
}

/// True when a bracket expression holds a range with a non-ASCII endpoint.
fn nonAsciiRange(pat: []const u8) bool {
    var i: usize = 0;
    while (i < pat.len) : (i += 1) {
        if (pat[i] == '\\') {
            i += 1;
            continue;
        }
        if (pat[i] != '[') continue;
        var j = i + 1;
        if (j < pat.len and pat[j] == '^') j += 1;
        if (j < pat.len and pat[j] == ']') j += 1;
        while (j < pat.len and pat[j] != ']') : (j += 1) {
            if (pat[j] == '-' and j + 1 < pat.len and pat[j + 1] != ']' and j > i + 1) {
                if (pat[j - 1] >= 0x80 or pat[j + 1] >= 0x80) return true;
            }
        }
        i = j;
    }
    return false;
}

/// GNU grep's wording for malformed patterns (dfa.c and glibc regcomp).
pub fn diagnoseGrep(pat: []const u8, ere: bool) []const u8 {
    var open: i32 = 0;
    var closed: u32 = 0;
    var i: usize = 0;
    while (i < pat.len) : (i += 1) {
        const c = pat[i];
        if (c == '\\') {
            if (i + 1 >= pat.len) return "Trailing backslash";
            const n = pat[i + 1];
            i += 1;
            if (!ere and n == '(') {
                open += 1;
            } else if (!ere and n == ')') {
                if (open == 0) return "Unmatched ) or \\)";
                open -= 1;
                closed += 1;
            } else if (!ere and n == '{') {
                const before = pat[0 .. i - 1];
                // With nothing to repeat it is the character.
                if (before.len == 0 or std.mem.eql(u8, before, "^") or endsWithAny(before, &.{ "\\(", "\\|", "\\(^", "\\|^" })) continue;
                if (endsWithAny(before, &.{ "\\b", "\\B", "\\<", "\\>", "\\`", "\\'" })) {
                    if (before.len == 2) continue;
                    if (std.mem.indexOfPos(u8, pat, i, "\\}") == null) return "invalid content of \\{\\}";
                }
                const close = std.mem.indexOfPos(u8, pat, i, "\\}") orelse return "Unmatched \\{";
                if (intervalProblem(pat[i + 1 .. close])) |m| return m;
                i = close + 1;
            } else if (n >= '1' and n <= '9') {
                if (n - '0' > closed) return "Invalid back reference";
            }
            continue;
        }
        if (c == '[') {
            var j = i + 1;
            if (j < pat.len and pat[j] == '^') j += 1;
            // Nothing at all after "[" or "[^".
            if (j == pat.len) return "Invalid regular expression";
            if (pat[j] == ']') j += 1;
            var end: ?usize = null;
            var k = j;
            while (k < pat.len) : (k += 1) {
                if (pat[k] == '[' and k + 1 < pat.len and (pat[k + 1] == ':' or pat[k + 1] == '.' or pat[k + 1] == '=')) {
                    const kind = pat[k + 1];
                    const cl = std.mem.indexOfPos(u8, pat, k + 2, &[_]u8{ kind, ']' }) orelse return "Unmatched [, [^, [:, [., or [=";
                    if (kind == ':') {
                        const name = pat[k + 2 .. cl];
                        const known = [_][]const u8{ "alpha", "digit", "alnum", "upper", "lower", "space", "blank", "punct", "print", "graph", "cntrl", "xdigit" };
                        var ok = false;
                        for (known) |kn| if (std.mem.eql(u8, kn, name)) {
                            ok = true;
                        };
                        if (!ok) return "Invalid character class name";
                    }
                    k = cl + 1;
                    continue;
                }
                if (pat[k] == ']') {
                    end = k;
                    break;
                }
                if (pat[k] == '-' and k > j and k + 1 < pat.len and pat[k + 1] != ']' and pat[k - 1] != '[') {
                    if (pat[k - 1] > pat[k + 1] and pat[k - 1] < 0x80 and pat[k + 1] < 0x80) return "Invalid range end";
                }
            }
            if (end == null) return "Unmatched [, [^, [:, [., or [=";
            if (danglingRange(pat, i + 1)) return "Invalid range end";
            i = end.?;
            continue;
        }
        if (ere) {
            if (c == '(' and i + 2 < pat.len and std.mem.indexOfScalar(u8, "*+?", pat[i + 1]) != null and pat[i + 2] == ')')
                return "Unmatched ( or \\(";
            if (c == '(') open += 1;
            if (c == ')' and open > 0) {
                open -= 1;
                closed += 1;
            }
            if (c == '{') {
                if (std.mem.indexOfScalarPos(u8, pat, i + 1, '}')) |close| {
                    const body = pat[i + 1 .. close];
                    if (std.mem.indexOfNone(u8, body, "0123456789,") == null and !std.mem.eql(u8, body, ",")) {
                        if (intervalProblem(body)) |m| return m;
                    }
                }
            }
            if (c == '{' and validInterval(pat[i + 1 ..])) {
                const close = std.mem.indexOfScalarPos(u8, pat, i, '}').?;
                if (intervalProblem(pat[i + 1 .. close])) |m| return m;
                i = close;
            }
        }
    }
    if (open > 0) return "Unmatched ( or \\(";
    return "Invalid regular expression";
}

fn endsWithAny(text: []const u8, ends: []const []const u8) bool {
    for (ends) |end| {
        if (std.mem.endsWith(u8, text, end)) return true;
    }
    return false;
}

fn intervalProblem(body: []const u8) ?[]const u8 {
    if (body.len == 0) return "Invalid content of \\{\\}";
    var lo: u64 = 0;
    var hi: ?u64 = null;
    var comma = false;
    var cur: u64 = 0;
    var have = false;
    for (body) |ch| {
        if (ch == ',') {
            if (comma) return "Invalid content of \\{\\}";
            comma = true;
            lo = cur;
            cur = 0;
            have = false;
        } else if (std.ascii.isDigit(ch)) {
            cur = cur *| 10 +| (ch - '0');
            have = true;
        } else return "Invalid content of \\{\\}";
    }
    if (comma) {
        if (have) hi = cur;
    } else lo = cur;
    if (lo > 0x7fff or (hi != null and hi.? > 0x7fff)) return "Regular expression too big";
    if (hi != null and hi.? < lo) return "Invalid content of \\{\\}";
    return null;
}

/// `[:class:]` written without the outer brackets (a GNU grep error).
pub fn bareClass(pat: []const u8) bool {
    var i: usize = 0;
    while (i < pat.len) : (i += 1) {
        if (pat[i] == '\\') {
            i += 1;
            continue;
        }
        const inner = i + 1 + @intFromBool(i + 1 < pat.len and pat[i + 1] == '^');
        if (pat[i] == '[' and inner < pat.len and pat[inner] == ':') {
            const close = std.mem.indexOfScalarPos(u8, pat, inner + 1, ']') orelse return false;
            if (close >= inner + 3 and pat[close - 1] == ':') return true;
            i = close;
        } else if (pat[i] == '[') {
            const close = std.mem.indexOfScalarPos(u8, pat, i + 1, ']') orelse return false;
            i = close;
        }
    }
    return false;
}

// ---- regex dialect converters shared by find and locate

/// Emacs regex syntax to POSIX ERE: groups, alternation and intervals are
/// backslashed in Emacs and plain in ERE; the postfix operators agree. In the
/// Emacs syntax proper `.` does not match a newline and bracket expressions
/// have no character classes.
pub fn emacsToEre(gpa: std.mem.Allocator, pat: []const u8, strict_emacs: bool) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    var at_start = true;
    while (i < pat.len) {
        const c = pat[i];
        if (c == '[') {
            // collect the set up to the first ']' (no [:class:] support)
            i += 1;
            var neg = false;
            if (i < pat.len and pat[i] == '^') {
                neg = true;
                i += 1;
            }
            var members: std.ArrayList(u8) = .empty;
            var has_close = false;
            var has_open = false;
            if (i < pat.len and pat[i] == ']') {
                has_close = true;
                i += 1;
            }
            while (i < pat.len and pat[i] != ']') : (i += 1) {
                if (pat[i] == '[') has_open = true else members.append(gpa, pat[i]) catch return pat;
            }
            const closed = i < pat.len;
            if (closed) i += 1;
            out.append(gpa, '[') catch return pat;
            if (neg) out.append(gpa, '^') catch return pat;
            if (has_close) out.append(gpa, ']') catch return pat;
            out.appendSlice(gpa, members.items) catch return pat;
            if (has_open) out.append(gpa, '[') catch return pat;
            if (closed) out.append(gpa, ']') catch return pat;
            at_start = false;
            continue;
        }
        if (c == '\\' and i + 1 < pat.len) {
            const n = pat[i + 1];
            i += 2;
            switch (n) {
                '(' => {
                    out.append(gpa, '(') catch return pat;
                    at_start = true;
                    continue;
                },
                '|' => {
                    out.append(gpa, '|') catch return pat;
                    at_start = true;
                    continue;
                },
                ')' => out.append(gpa, n) catch return pat,
                '{', '}' => {
                    out.append(gpa, '\\') catch return pat;
                    out.append(gpa, n) catch return pat;
                },
                else => {
                    out.append(gpa, '\\') catch return pat;
                    out.append(gpa, n) catch return pat;
                },
            }
            at_start = false;
            continue;
        }
        switch (c) {
            '.' => {
                if (strict_emacs) out.appendSlice(gpa, "[^\n]") catch return pat else out.append(gpa, '.') catch return pat;
                at_start = false;
            },
            '*', '+', '?' => {
                if (at_start) out.append(gpa, '\\') catch return pat;
                out.append(gpa, c) catch return pat;
            },
            '(', ')', '|', '{', '}' => {
                out.append(gpa, '\\') catch return pat;
                out.append(gpa, c) catch return pat;
                at_start = false;
            },
            '^' => {
                out.append(gpa, c) catch return pat;
            },
            else => {
                out.append(gpa, c) catch return pat;
                at_start = false;
            },
        }
        i += 1;
    }
    return out.items;
}

/// GNU awk syntax: ERE in which a leading repetition operator is literal and
/// (for plain `awk`) intervals are not available.
pub fn awkEre(gpa: std.mem.Allocator, pat: []const u8, no_intervals: bool) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    var at_start = true;
    var in_br = false;
    var i: usize = 0;
    while (i < pat.len) : (i += 1) {
        const c = pat[i];
        if (in_br) {
            out.append(gpa, c) catch return pat;
            if (c == ']') in_br = false;
            continue;
        }
        if (c == '\\' and i + 1 < pat.len) {
            out.append(gpa, c) catch return pat;
            i += 1;
            out.append(gpa, pat[i]) catch return pat;
            at_start = false;
            continue;
        }
        switch (c) {
            '[' => {
                in_br = true;
                out.append(gpa, c) catch return pat;
                if (i + 1 < pat.len and pat[i + 1] == '^') {
                    i += 1;
                    out.append(gpa, '^') catch return pat;
                }
                if (i + 1 < pat.len and pat[i + 1] == ']') {
                    i += 1;
                    out.append(gpa, ']') catch return pat;
                }
                at_start = false;
            },
            '*', '+', '?' => {
                if (at_start) out.append(gpa, '\\') catch return pat;
                out.append(gpa, c) catch return pat;
            },
            '{', '}' => {
                if (no_intervals or at_start) out.append(gpa, '\\') catch return pat;
                out.append(gpa, c) catch return pat;
                at_start = false;
            },
            '(', '|' => {
                out.append(gpa, c) catch return pat;
                at_start = true;
            },
            '^' => out.append(gpa, c) catch return pat,
            else => {
                out.append(gpa, c) catch return pat;
                at_start = false;
            },
        }
    }
    return out.items;
}

/// POSIX minimal basic syntax: the GNU extensions \| \+ \? are ordinary.
pub fn minimalBasic(gpa: std.mem.Allocator, pat: []const u8) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < pat.len) {
        if (pat[i] == '\\' and i + 1 < pat.len) {
            const n = pat[i + 1];
            i += 2;
            if (n == '|' or n == '+' or n == '?') {
                out.append(gpa, n) catch return pat;
            } else {
                out.append(gpa, '\\') catch return pat;
                out.append(gpa, n) catch return pat;
            }
            continue;
        }
        out.append(gpa, pat[i]) catch return pat;
        i += 1;
    }
    return out.items;
}

test "leftmost-longest agrees with trying every end" {
    const gpa = std.testing.allocator;
    const Case = struct { pattern: []const u8, ere: bool = true, utf8: bool = false };
    const cases = [_]Case{
        .{ .pattern = "a|ab|abc" },
        .{ .pattern = "(a|ab)(c|bcd)?" },
        .{ .pattern = "a|a.*c" },
        .{ .pattern = "(a|b)*c|ab{,2}" },
        .{ .pattern = "[]a{,]|x{,2}b" },
        .{ .pattern = "[[:alpha:]]+|a[^b]*b" },
        .{ .pattern = "^a|^ab|b\\w+" },
        .{ .pattern = "a\\|ab\\{,3\\}\\|\\(c\\|cc\\)", .ere = false },
        .{ .pattern = "(a)\\1|a+b" },
        .{ .pattern = "a|a.c", .utf8 = true },
        // Rejected by the native parser: every end is tried.
        .{ .pattern = "*a|abc" },
    };
    var prng = std.Random.DefaultPrng.init(7);
    const random = prng.random();
    for (cases) |case| {
        var c = try compileFull(gpa, case.pattern, case.ere, false, false, .{ .utf8 = case.utf8, .lenient_brace = true });
        defer c.deinit(gpa);
        var finder = try Finder.init(gpa, &c);
        defer finder.deinit();
        var first = try rx.searcher(&c.re, gpa);
        defer first.deinit();
        var ends_here = try rx.searcher(&c.longest.?.ends_here, gpa);
        defer ends_here.deinit();
        for (0..60) |_| {
            var buf: [14]u8 = undefined;
            const hay = buf[0..random.uintLessThan(usize, buf.len)];
            for (hay) |*h| h.* = "aaabbcccd x{,"[random.uintLessThan(usize, 13)];
            var want: ?[2]usize = null;
            if (try first.find(hay, 0)) |m| {
                const start = m.start();
                want = .{ start, m.end() };
                var end = hay.len;
                while (end > want.?[1]) : (end -= 1) {
                    const longer = try Finder.endingAt(&ends_here, hay, start, end) orelse continue;
                    want = .{ start, longer.end() };
                    break;
                }
            }
            const got = try finder.find(hay, 0);
            const span: ?[2]usize = if (got) |m| .{ m.start(), m.end() } else null;
            std.testing.expectEqual(want, span) catch |e| {
                std.debug.print("pattern {s} on '{s}'\n", .{ case.pattern, hay });
                return e;
            };
        }
    }
}

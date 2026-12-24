// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Line-at-a-time Sublime-syntax highlighter.
//!
//! Memory use does not depend on file size: the only state carried between
//! lines is the context stack (`State`), each entry with at most the text its
//! push captured. Feed lines including their trailing '\n', as Sublime
//! grammars expect.
//!
//! Matching: at each position every rule of the top context is searched; the
//! rule whose match starts earliest wins, the first listed rule on ties. A
//! rule's earliest match is cached for the rest of the line and reused while
//! it still starts at or after the current position. A line that is valid
//! UTF-8 and not pure ASCII is matched as characters (`.`, classes, `\w`,
//! `\b` and `\p{..}` follow Unicode), any other line as bytes.
//!
//! Embedding: while a context is embedded, its `escape` pattern is searched
//! first and the rules inside it see the line only up to where it matches.
//! Contexts inside cannot pop past it.
//!
//! Scope assembly (https://www.sublimetext.com/docs/syntax.html):
//!   text between matches   syntax scope + every stacked context's
//!                          embed_scope, clear_scopes, meta_scope and
//!                          meta_content_scope
//!   a pop / set match      as above without the popped context's
//!                          meta_content_scope (version 1 `set` keeps it)
//!   a push / set match     also gets the pushed contexts' meta_scope
//!   then the rule's `scope`, then capture scopes on their sub-ranges.
//! Contexts listed in push/set are pushed in order, so the last is on top.

const std = @import("std");
const def = @import("definition.zig");

const Registry = def.Registry;
const Context = def.Context;
const MatchRule = def.MatchRule;
const ScopeId = def.ScopeId;
const Flat = def.Flat;
const Proto = def.Proto;

const max_stack_depth = 256;
const max_zero_width_steps = 64;
/// Targets of one push or set.
const max_targets = 16;
/// Capture groups a pop pattern can refer to (0 is the whole match).
const max_groups = 10;
const unset = std.math.maxInt(usize);

/// The text the match that pushed a context captured, for the backreferences
/// of its pop and escape patterns. Shared by the contexts one match pushed.
const Captures = struct {
    refs: u32 = 1,
    groups: [max_groups][]const u8 = @splat(""),
    text: []u8,
    /// Patterns made from these captures, looked up once per registry
    /// generation.
    slots: std.ArrayList(struct { rule: *MatchRule, compiled: *def.Compiled, gen: u64 }) = .empty,

    fn release(c: *Captures, gpa: std.mem.Allocator) void {
        c.refs -= 1;
        if (c.refs != 0) return;
        gpa.free(c.text);
        c.slots.deinit(gpa);
        gpa.destroy(c);
    }
};

pub const Frame = struct {
    ctx: *Context,
    captures: ?*Captures = null,
    /// `with_prototype` patterns in force here.
    proto: ?*const Proto = null,
    /// Set on the first context of an embedding, with what the embedding
    /// match captured for its escape.
    embed: ?*const def.Embed = null,
    escape_captures: ?*Captures = null,

    fn release(f: Frame, gpa: std.mem.Allocator) void {
        if (f.captures) |c| c.release(gpa);
        if (f.escape_captures) |c| c.release(gpa);
    }
};

pub const State = struct {
    syntax: *def.Syntax,
    stack: std.ArrayList(Frame) = .empty,

    pub fn init(gpa: std.mem.Allocator, syntax: *def.Syntax) !State {
        var s: State = .{ .syntax = syntax };
        try s.stack.append(gpa, .{ .ctx = syntax.contexts.get("main").? });
        return s;
    }

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        for (s.stack.items) |f| f.release(gpa);
        s.stack.deinit(gpa);
    }

    fn pop(s: *State, gpa: std.mem.Allocator) void {
        s.stack.pop().?.release(gpa);
    }
};

pub const Highlighter = struct {
    reg: *Registry,
    scopes: std.ArrayList(ScopeId) = .empty,
    points: std.ArrayList(usize) = .empty,
    /// The registers of the match being applied, copied: a later search can
    /// drop the cached pattern that holds them.
    regs: std.ArrayList(usize) = .empty,
    escape_regs: std.ArrayList(usize) = .empty,

    pub fn init(reg: *Registry) Highlighter {
        return .{ .reg = reg };
    }

    pub fn deinit(h: *Highlighter) void {
        h.scopes.deinit(h.reg.gpa);
        h.points.deinit(h.reg.gpa);
        h.regs.deinit(h.reg.gpa);
        h.escape_regs.deinit(h.reg.gpa);
    }

    /// Match rules of `ctx` in priority order: the `with_prototype` patterns
    /// in force, the syntax's prototype (unless disabled), then the context's
    /// own rules with includes inlined.
    fn flatten(h: *Highlighter, ctx: *Context, proto: ?*const Proto) !Flat {
        if (proto) |p| {
            if (ctx.flat_proto.get(p)) |f| return f;
        } else if (ctx.flat) |f| return f;
        var list: std.ArrayList(*MatchRule) = .empty;
        var seen: std.AutoHashMapUnmanaged(*Context, void) = .empty;
        defer seen.deinit(h.reg.gpa);
        var link = proto;
        while (link) |p| : (link = p.parent) try h.collect(&list, p.ctx, &seen, 0);
        if (ctx.meta_include_prototype and !std.mem.eql(u8, ctx.name, "prototype")) {
            if (ctx.syntax.contexts.get("prototype")) |p| try h.collect(&list, p, &seen, 0);
        }
        try h.collect(&list, ctx, &seen, 0);
        var flat: Flat = .{ .rules = list.items, .wants_captures = false };
        for (list.items) |m| {
            if (m.wants_captures) flat.wants_captures = true;
            if (m.action == .embed and m.action.embed.escape.wants_captures) flat.wants_captures = true;
        }
        if (proto) |p| {
            if (ctx.flat_proto.count() == 0) try h.reg.flat_contexts.append(h.reg.gpa, ctx);
            try ctx.flat_proto.put(h.reg.gpa, p, flat);
        } else ctx.flat = flat;
        return flat;
    }

    /// A context is taken once: of two copies of a rule only the first can
    /// win, and contexts that include each other repeatedly would otherwise
    /// unfold without end.
    fn collect(h: *Highlighter, list: *std.ArrayList(*MatchRule), ctx: *Context, seen: *std.AutoHashMapUnmanaged(*Context, void), depth: u32) !void {
        if (depth > 32) return;
        if ((try seen.getOrPut(h.reg.gpa, ctx)).found_existing) return;
        const a = h.reg.arena_state.allocator();
        for (ctx.rules) |rule| switch (rule) {
            .match => |m| try list.append(a, m),
            .include => |inc| {
                if (h.reg.resolve(inc.ref, ctx.syntax)) |target| {
                    if (inc.apply_prototype and target.meta_include_prototype) {
                        if (target.syntax.contexts.get("prototype")) |p| try h.collect(list, p, seen, depth + 1);
                    }
                    try h.collect(list, target, seen, depth + 1);
                } else {
                    const msg = try std.fmt.allocPrint(a, "unresolved include '{s}' in context '{s}'", .{ inc.ref.name, ctx.name });
                    try h.reg.warn(ctx.syntax, msg);
                }
            },
        };
    }

    fn pushScopes(h: *Highlighter, ids: []const ScopeId) !void {
        try h.scopes.appendSlice(h.reg.gpa, ids);
    }

    fn clearScopes(h: *Highlighter, c: *const Context) void {
        if (c.clear_scopes != 0) h.scopes.shrinkRetainingCapacity(h.scopes.items.len -| c.clear_scopes);
    }

    /// Fill h.scopes with the scopes of text inside the first `depth` frames,
    /// without the meta_content_scope of the top `drop` of them.
    fn baseScopes(h: *Highlighter, st: *const State, depth: usize, drop: usize) !void {
        h.scopes.clearRetainingCapacity();
        try h.pushScopes(st.syntax.scope);
        for (st.stack.items[0..depth], 0..) |f, i| {
            if (f.embed) |e| {
                try h.pushScopes(if (e.scope.len != 0) e.scope else f.ctx.syntax.scope);
            }
            h.clearScopes(f.ctx);
            try h.pushScopes(f.ctx.meta_scope);
            if (i + drop < depth) try h.pushScopes(f.ctx.meta_content_scope);
        }
    }

    /// The next match of `rule` in `line` at or after `pos`, or null. The
    /// registers are those of the rule's runtime, valid until the next search.
    fn search(h: *Highlighter, rule: *MatchRule, captures: ?*Captures, line: []const u8, pos: usize, utf8: bool) !?[]const usize {
        var compiled = &rule.compiled;
        var pattern: ?[]const u8 = null;
        if (rule.wants_captures) {
            if (captures) |c| {
                compiled = (try h.instance(c, rule)) orelse return null;
                if (compiled.unused())
                    pattern = h.reg.substitutedPattern(compiled);
            }
        }
        const rt = (try h.reg.runtime(rule, compiled, pattern, utf8)) orelse return null;
        const line_id = h.reg.line_id;
        const fresh = rt.cacheable and rt.cache_line == line_id and rt.cache_end == line.len and
            (!rt.cache_found or rt.cache_regs[0] >= pos);
        if (!fresh) {
            rt.cache_line = if (rt.cacheable) line_id else 0;
            rt.cache_end = line.len;
            rt.cache_found = false;
            if (rt.searcher.find(line, pos)) |maybe| {
                if (maybe) |m| {
                    @memcpy(rt.cache_regs, m.regs);
                    rt.cache_found = true;
                }
            } else |err| switch (err) {
                // A runaway pattern is treated as not matching here.
                error.StepLimitExceeded, error.StackLimitExceeded => {},
                error.OutOfMemory => return error.OutOfMemory,
            }
        }
        return if (rt.cache_found) rt.cache_regs else null;
    }

    /// `rule` with `captures` put in.
    fn instance(h: *Highlighter, captures: *Captures, rule: *MatchRule) !?*def.Compiled {
        for (captures.slots.items) |*slot| {
            if (slot.rule != rule) continue;
            if (slot.gen != h.reg.substituted_gen) {
                slot.compiled = (try h.reg.substitute(rule, &captures.groups)) orelse return null;
                slot.gen = h.reg.substituted_gen;
            }
            return slot.compiled;
        }
        const compiled = (try h.reg.substitute(rule, &captures.groups)) orelse return null;
        try captures.slots.append(h.reg.gpa, .{ .rule = rule, .compiled = compiled, .gen = h.reg.substituted_gen });
        return compiled;
    }

    /// Copy the groups of a match; each is cut at `def.max_capture_len`.
    fn capture(h: *Highlighter, line: []const u8, regs: []const usize) !*Captures {
        const gpa = h.reg.gpa;
        const n = @min(regs.len / 2, max_groups);
        var parts: [max_groups][]const u8 = @splat("");
        var total: usize = 0;
        for (0..n) |i| {
            const s = regs[2 * i];
            const e = regs[2 * i + 1];
            if (s == unset or e == unset or s >= e) continue;
            var end = @min(e, s + def.max_capture_len);
            // Not in the middle of a character.
            while (end < e and end > s and line[end] & 0xc0 == 0x80) end -= 1;
            parts[i] = line[s..end];
            total += end - s;
        }
        const c = try gpa.create(Captures);
        errdefer gpa.destroy(c);
        c.* = .{ .text = try gpa.alloc(u8, total) };
        var at: usize = 0;
        for (parts, 0..) |p, i| {
            @memcpy(c.text[at..][0..p.len], p);
            c.groups[i] = c.text[at..][0..p.len];
            at += p.len;
        }
        return c;
    }

    const Found = struct { rule: *MatchRule, start: usize, end: usize };

    /// Highlight one line (with its '\n'), reporting tokens to `sink`:
    /// `sink.token(start, end, scopes)` with scopes valid only during the call.
    pub fn highlightLine(h: *Highlighter, st: *State, line: []const u8, sink: anytype) !void {
        const gpa = h.reg.gpa;
        // Counted in the registry: the rules' search caches outlive this
        // highlighter, and another must not reuse a line number.
        h.reg.line_id += 1;
        if (st.syntax.extends.len != 0) try h.reg.link(st.syntax, 0);
        const utf8 = for (line) |c| {
            if (c >= 0x80) break std.unicode.utf8ValidateSlice(line);
        } else false;
        var pos: usize = 0;
        var zero_steps: u32 = 0;

        while (pos < line.len) {
            const stack = &st.stack;
            // The nearest escape of the embeddings in force; the outer one
            // wins a tie.
            var escape: ?Found = null;
            var escape_frame: usize = 0;
            var limit = line.len;
            for (stack.items, 0..) |f, i| {
                const e = f.embed orelse continue;
                const regs = (try h.search(e.escape, f.escape_captures, line, pos, utf8)) orelse continue;
                if (escape == null or regs[0] < escape.?.start) {
                    h.escape_regs.clearRetainingCapacity();
                    try h.escape_regs.appendSlice(gpa, regs);
                    escape = .{ .rule = e.escape, .start = regs[0], .end = regs[1] };
                    escape_frame = i;
                    limit = regs[0];
                }
            }
            const seen = line[0..limit];

            const top = stack.items[stack.items.len - 1];
            const flat = try h.flatten(top.ctx, top.proto);
            var best: ?Found = null;
            for (flat.rules) |rule| {
                const regs = (try h.search(rule, top.captures, seen, pos, utf8)) orelse continue;
                if (best == null or regs[0] < best.?.start) {
                    best = .{ .rule = rule, .start = regs[0], .end = regs[1] };
                    h.regs.clearRetainingCapacity();
                    try h.regs.appendSlice(gpa, regs);
                    if (regs[0] == pos) break; // cannot be beaten
                }
            }

            if (best == null or (escape != null and best.?.start >= limit)) {
                const esc = escape orelse {
                    try h.baseScopes(st, stack.items.len, 0);
                    sink.token(pos, line.len, h.scopes.items);
                    return;
                };
                if (esc.start > pos) {
                    try h.baseScopes(st, stack.items.len, 0);
                    sink.token(pos, esc.start, h.scopes.items);
                }
                try h.baseScopes(st, escape_frame, 0);
                try h.emitMatch(esc.rule, h.escape_regs.items, sink);
                while (stack.items.len > escape_frame) st.pop(gpa);
                try h.progress(st, &pos, esc.end, &zero_steps, sink);
                continue;
            }

            const rule = best.?.rule;
            const best_regs: []const usize = h.regs.items;
            const ms = best.?.start;
            const me = best.?.end;
            if (ms > pos) {
                try h.baseScopes(st, stack.items.len, 0);
                sink.token(pos, ms, h.scopes.items);
            }

            // Contexts to push, resolved before touching the stack.
            var targets: [max_targets]*Context = undefined;
            var ntargets: usize = 0;
            var replacing = false;
            var embed: ?*const def.Embed = null;
            switch (rule.action) {
                .none => {},
                .push, .set => |refs| {
                    replacing = rule.action == .set;
                    for (refs) |ref| {
                        const c = (try h.pushTarget(rule, ref)) orelse continue;
                        if (ntargets < targets.len) {
                            targets[ntargets] = c;
                            ntargets += 1;
                        }
                    }
                },
                .embed => |e| if (try h.pushTarget(rule, e.target)) |c| {
                    targets[0] = c;
                    ntargets = 1;
                    embed = e;
                },
            }

            // What can be popped: nothing at or below an embedding's first
            // context, which only its escape removes.
            var floor: usize = stack.items.len;
            while (floor > 1 and stack.items[floor - 1].embed == null) floor -= 1;
            const popping = @min(rule.pop, stack.items.len - floor);

            // A match that pops and pushes gets nothing of the popped
            // contexts, as if it only looked ahead. Otherwise a popped
            // context's meta_content_scope alone is left out (and a replaced
            // one's, except in version 1).
            if (popping > 0 and ntargets > 0) {
                try h.baseScopes(st, stack.items.len - popping, 0);
            } else {
                const replaced: usize = @intFromBool(replacing and st.syntax.version >= 2);
                try h.baseScopes(st, stack.items.len, @max(popping, replaced));
            }
            for (targets[0..ntargets]) |c| {
                h.clearScopes(c);
                try h.pushScopes(c.meta_scope);
            }
            try h.pushScopes(rule.scope);
            try h.emitMatch(rule, best_regs, sink);

            // What the pushed contexts get, made before frames are released.
            var proto = stack.items[stack.items.len - 1 - popping].proto;
            if (rule.with_prototype) |w| proto = try h.reg.proto(w, proto);
            var captures: ?*Captures = null;
            defer if (captures) |c| c.release(gpa);
            if (ntargets > 0) {
                var wanted = embed != null and embed.?.escape.wants_captures;
                for (targets[0..ntargets]) |c| wanted = wanted or (try h.flatten(c, proto)).wants_captures;
                if (wanted) captures = try h.capture(line, best_regs);
            }

            // Apply the stack change.
            for (0..popping) |_| st.pop(gpa);
            var inherited: ?*const def.Embed = null;
            var inherited_captures: ?*Captures = null;
            defer if (inherited_captures) |c| c.release(gpa);
            if (replacing) {
                const last = stack.items[stack.items.len - 1];
                // The first context of an embedding is replaced, its escape
                // stays; `main` alone stays when nothing takes its place.
                if (ntargets > 0 and last.embed != null) {
                    inherited = last.embed;
                    if (last.escape_captures) |c| {
                        c.refs += 1;
                        inherited_captures = c;
                    }
                    st.pop(gpa);
                } else if (last.embed == null and (stack.items.len > 1 or ntargets > 0)) st.pop(gpa);
            }
            for (targets[0..ntargets], 0..) |c, i| {
                if (stack.items.len >= max_stack_depth) break;
                try stack.ensureUnusedCapacity(gpa, 1);
                var frame: Frame = .{ .ctx = c, .proto = proto };
                if (captures) |mine| {
                    mine.refs += 1;
                    frame.captures = mine;
                }
                if (i == 0) {
                    frame.embed = embed orelse inherited;
                    const for_escape = if (embed != null) captures else inherited_captures;
                    if (for_escape) |mine| {
                        mine.refs += 1;
                        frame.escape_captures = mine;
                    }
                }
                stack.appendAssumeCapacity(frame);
            }
            if (stack.items.len == 0) try stack.append(gpa, .{ .ctx = st.syntax.contexts.get("main").? });

            try h.progress(st, &pos, me, &zero_steps, sink);
        }
    }

    /// Move to the end of a match, breaking a grammar loop that never
    /// consumes input.
    fn progress(h: *Highlighter, st: *State, pos: *usize, end: usize, zero_steps: *u32, sink: anytype) !void {
        if (end > pos.*) {
            zero_steps.* = 0;
            pos.* = end;
            return;
        }
        zero_steps.* += 1;
        if (zero_steps.* <= max_zero_width_steps) return;
        try h.baseScopes(st, st.stack.items.len, 0);
        sink.token(pos.*, pos.* + 1, h.scopes.items);
        pos.* += 1;
        zero_steps.* = 0;
    }

    fn pushTarget(h: *Highlighter, rule: *MatchRule, ref: def.ContextRef) !?*Context {
        if (h.reg.resolve(ref, rule.syntax)) |c| return c;
        const a = h.reg.arena_state.allocator();
        try h.reg.warn(rule.syntax, try std.fmt.allocPrint(a, "unresolved context '{s}'", .{ref.name}));
        return null;
    }

    /// Emit the match in `regs` with h.scopes plus any capture scopes on
    /// sub-ranges.
    fn emitMatch(h: *Highlighter, rule: *MatchRule, regs: []const usize, sink: anytype) !void {
        const gpa = h.reg.gpa;
        const ms = regs[0];
        const me = regs[1];
        if (me == ms) return;
        if (rule.captures.len == 0) {
            sink.token(ms, me, h.scopes.items);
            return;
        }
        h.points.clearRetainingCapacity();
        try h.points.append(gpa, ms);
        try h.points.append(gpa, me);
        for (rule.captures) |c| {
            if (c.index >= regs.len / 2) continue;
            const s = regs[2 * c.index];
            const e = regs[2 * c.index + 1];
            if (s == unset or e == unset or s >= e) continue;
            try h.points.append(gpa, std.math.clamp(s, ms, me));
            try h.points.append(gpa, std.math.clamp(e, ms, me));
        }
        std.mem.sort(usize, h.points.items, {}, std.sort.asc(usize));

        const base_len = h.scopes.items.len;
        var prev = h.points.items[0];
        for (h.points.items[1..]) |p| {
            if (p == prev) continue;
            h.scopes.shrinkRetainingCapacity(base_len);
            for (rule.captures) |c| {
                if (c.index >= regs.len / 2) continue;
                const s = regs[2 * c.index];
                const e = regs[2 * c.index + 1];
                if (s == unset or e == unset) continue;
                if (s <= prev and p <= e) try h.pushScopes(c.scopes);
            }
            sink.token(prev, p, h.scopes.items);
            prev = p;
        }
        h.scopes.shrinkRetainingCapacity(base_len);
    }
};

// ---- tests ---------------------------------------------------------------

const Collector = struct {
    reg: *Registry,
    out: *std.ArrayList(u8),
    line: []const u8 = "",
    gpa: std.mem.Allocator,

    pub fn token(c: *Collector, s: usize, e: usize, scopes: []const ScopeId) void {
        c.out.print(c.gpa, "[{s}|", .{c.line[s..e]}) catch return;
        for (scopes, 0..) |id, i| {
            if (i > 0) c.out.append(c.gpa, ' ') catch return;
            c.out.appendSlice(c.gpa, c.reg.scopeName(id)) catch return;
        }
        c.out.append(c.gpa, ']') catch return;
    }
};

const toy =
    \\%YAML 1.2
    \\---
    \\name: Toy
    \\scope: source.toy
    \\file_extensions: [toy]
    \\variables:
    \\  ident: '[a-z]+'
    \\contexts:
    \\  main:
    \\    - match: '\b(if|else)\b'
    \\      scope: keyword.control
    \\    - match: '"'
    \\      scope: punctuation.begin
    \\      push: string
    \\    - match: '({{ident}})(\()'
    \\      captures:
    \\        1: entity.function
    \\        2: punctuation.paren
    \\  string:
    \\    - meta_scope: string.quoted
    \\    - match: '\\.'
    \\      scope: constant.escape
    \\    - match: '"'
    \\      scope: punctuation.end
    \\      pop: true
;

fn run(reg: *Registry, st: *State, h: *Highlighter, line: []const u8, out: *std.ArrayList(u8)) !void {
    var c: Collector = .{ .reg = reg, .out = out, .line = line, .gpa = std.testing.allocator };
    try h.highlightLine(st, line, &c);
}

test "toy grammar: keywords, strings, captures, state across lines" {
    const gpa = std.testing.allocator;
    var reg = Registry.init(gpa);
    defer reg.deinit();
    const syn = try reg.load(toy, "Toy.sublime-syntax");
    var st = try State.init(gpa, syn);
    defer st.deinit(gpa);
    var h = Highlighter.init(&reg);
    defer h.deinit();

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try run(&reg, &st, &h, "if foo(\n", &out);
    try std.testing.expectEqualStrings(
        "[if|source.toy keyword.control][ |source.toy]" ++
            "[foo|source.toy entity.function][(|source.toy punctuation.paren][\n|source.toy]",
        out.items,
    );

    out.clearRetainingCapacity();
    try run(&reg, &st, &h, "\"a\\nb\n", &out);
    try std.testing.expectEqualStrings(
        "[\"|source.toy string.quoted punctuation.begin][a|source.toy string.quoted]" ++
            "[\\n|source.toy string.quoted constant.escape][b\n|source.toy string.quoted]",
        out.items,
    );
    try std.testing.expectEqual(@as(usize, 2), st.stack.items.len); // still inside the string

    out.clearRetainingCapacity();
    try run(&reg, &st, &h, "x\" else\n", &out);
    try std.testing.expectEqualStrings(
        "[x|source.toy string.quoted][\"|source.toy string.quoted punctuation.end]" ++
            "[ |source.toy][else|source.toy keyword.control][\n|source.toy]",
        out.items,
    );
    try std.testing.expectEqual(@as(usize, 1), st.stack.items.len);
}

test "lookup by extension and scope" {
    const gpa = std.testing.allocator;
    var reg = Registry.init(gpa);
    defer reg.deinit();
    const syn = try reg.load(toy, "Toy.sublime-syntax");
    try std.testing.expect(reg.byExtension("toy") == syn);
    try std.testing.expect(reg.byScope("source.toy") == syn);
    try std.testing.expect(reg.byName("toy") == syn);
    try std.testing.expect(reg.byExtension("zz") == null);
}

test "zero-width push loop terminates" {
    const gpa = std.testing.allocator;
    var reg = Registry.init(gpa);
    defer reg.deinit();
    const syn = try reg.load(
        \\name: Loop
        \\scope: source.loop
        \\contexts:
        \\  main:
        \\    - match: '(?=.)'
        \\      push: main
    , "Loop.sublime-syntax");
    var st = try State.init(gpa, syn);
    defer st.deinit(gpa);
    var h = Highlighter.init(&reg);
    defer h.deinit();
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try run(&reg, &st, &h, "abc\n", &out);
    try std.testing.expect(out.items.len > 0);
}

test "unsupported constructs are reported, not silent" {
    const gpa = std.testing.allocator;
    var reg = Registry.init(gpa);
    defer reg.deinit();
    const syn = try reg.load(
        \\name: W
        \\scope: source.w
        \\extends: Packages/X/X.sublime-syntax
        \\contexts:
        \\  main:
        \\    - match: 'a'
        \\      branch_point: b
        \\    - match: '('
        \\      scope: word
    , "W.sublime-syntax");
    var st = try State.init(gpa, syn);
    defer st.deinit(gpa);
    var h = Highlighter.init(&reg);
    defer h.deinit();
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try run(&reg, &st, &h, "ab\n", &out);
    try std.testing.expect(syn.warnings.items.len >= 3);
}

test "detect by extension, file name and first line" {
    const gpa = std.testing.allocator;
    var reg = Registry.init(gpa);
    defer reg.deinit();
    const toy_syn = try reg.load(toy, "Toy.sublime-syntax");
    const sh = try reg.load(
        \\name: Sh
        \\scope: source.sh
        \\file_extensions: [sh, Makefile]
        \\first_line_match: '^#!.*\bsh\b'
        \\contexts:
        \\  main: []
    , "Sh.sublime-syntax");
    try std.testing.expect(reg.detect("a/b/c.toy", "") == toy_syn);
    try std.testing.expect(reg.detect("Makefile", "") == sh);
    try std.testing.expect(reg.detect("x.TOY", "") == null);
    try std.testing.expect(reg.detect("noext", "#!/bin/sh\n") == sh);
    try std.testing.expect(reg.detect("-", "#!/usr/bin/env sh\n") == sh);
    try std.testing.expect(reg.detect("noext", "plain\n") == null);
}

/// Highlight `text` with the last of `grammars` loaded first, and compare each
/// line's tokens ("[text|scope ...]").
fn expectHighlight(grammars: []const []const u8, text: []const u8, expected: []const u8) !void {
    const gpa = std.testing.allocator;
    var reg = Registry.init(gpa);
    defer reg.deinit();
    var syn: *def.Syntax = undefined;
    for (grammars, 0..) |g, i| {
        var name: [32]u8 = undefined;
        syn = try reg.load(g, try std.fmt.bufPrint(&name, "g{d}.sublime-syntax", .{i}));
    }
    var st = try State.init(gpa, syn);
    defer st.deinit(gpa);
    var h = Highlighter.init(&reg);
    defer h.deinit();
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    var at: usize = 0;
    while (at < text.len) {
        const end = if (std.mem.indexOfScalarPos(u8, text, at, '\n')) |n| n + 1 else text.len;
        try run(&reg, &st, &h, text[at..end], &out);
        at = end;
    }
    try std.testing.expectEqualStrings(expected, out.items);
}

test "a pop pattern refers to the match that pushed the context" {
    try expectHighlight(&.{
        \\scope: s
        \\contexts:
        \\  main:
        \\    - match: '<<(\S+)'
        \\      push: here
        \\  here:
        \\    - meta_content_scope: str
        \\    - match: '^\1$'
        \\      scope: end
        \\      pop: true
    }, "<<a.b\naxb\na.b\nz\n", "[<<a.b|s][\n|s str][axb\n|s str][a.b|s end][\n|s][z\n|s]");
}

test "embed: the escape cuts the line and leaves every embedded context" {
    try expectHighlight(&.{
        \\scope: inner
        \\contexts:
        \\  main:
        \\    - match: '"'
        \\      push:
        \\        - meta_scope: str
        \\        - match: '"'
        \\          pop: true
        \\    - match: 'x'
        \\      pop: true
        \\      scope: x
        ,
        \\scope: outer
        \\contexts:
        \\  main:
        \\    - match: '(\w+)\{'
        \\      embed: scope:inner
        \\      embed_scope: emb
        \\      escape: '\}\1'
        \\      escape_captures:
        \\        0: esc
    }, "ab{ x \"q}ab z\n", "[ab{|outer][ |outer emb][x|outer emb x][ |outer emb][\"|outer emb str][q|outer emb str][}ab|outer esc][ z\n|outer]");
}

test "clear_scopes, pop with push, and set in both versions" {
    const grammar =
        \\scope: s
        \\contexts:
        \\  main:
        \\    - match: 'a'
        \\      push: one
        \\  one:
        \\    - meta_scope: m
        \\    - meta_content_scope: c
        \\    - match: 'b'
        \\      pop: true
        \\      push: two
        \\    - match: 'z'
        \\      set: two
        \\  two:
        \\    - clear_scopes: 1
        \\    - meta_scope: t
        \\    - match: 'd'
        \\      pop: true
    ;
    try expectHighlight(&.{grammar}, "a-b-d\n", "[a|s m][-|s m c][b|t][-|t][d|t][\n|s]");
    try expectHighlight(&.{grammar}, "az\n", "[a|s m][z|s m t][\n|t]");
    try expectHighlight(&.{"version: 2\n" ++ grammar}, "az\n", "[a|s m][z|s t][\n|t]");
}

test "with_prototype reaches the contexts pushed from the target" {
    try expectHighlight(&.{
        \\scope: s
        \\contexts:
        \\  main:
        \\    - match: '<'
        \\      push: body
        \\      with_prototype:
        \\        - match: '(?=>)'
        \\          pop: true
        \\    - match: '>'
        \\      scope: close
        \\  body:
        \\    - meta_scope: b
        \\    - match: '\('
        \\      push:
        \\        - meta_scope: p
        \\        - match: '\)'
        \\          pop: true
    }, "<(x>y\n", "[<|s b][(|s b p][x|s b p][>|s close][y\n|s]");
}

test "extends with meta_prepend, and apply_prototype" {
    const base =
        \\name: base
        \\scope: base
        \\variables:
        \\  word: 'aa'
        \\contexts:
        \\  prototype:
        \\    - match: '#'
        \\      scope: hash
        \\  main:
        \\    - match: '{{word}}'
        \\      scope: w
        \\    - match: 'z'
        \\      scope: z
    ;
    // The child's variable changes what the parent's rule matches.
    try expectHighlight(&.{
        base,
        \\scope: child
        \\extends: Packages/X/g0.sublime-syntax
        \\variables:
        \\  word: 'bb'
        \\contexts:
        \\  main:
        \\    - meta_prepend: true
        \\    - match: 'z'
        \\      scope: mine
    }, "bbz#aa\n", "[bb|child w][z|child mine][#|child hash][aa\n|child]");
    try expectHighlight(&.{
        base,
        \\scope: inc
        \\contexts:
        \\  main:
        \\    - include: scope:base
        \\      apply_prototype: true
    }, "#z\n", "[#|inc hash][z|inc z][\n|inc]");
}

test "a line that is not ASCII is matched as characters" {
    const grammar =
        \\scope: s
        \\contexts:
        \\  main:
        \\    - match: '\b\w+\b'
        \\      scope: w
        \\    - match: '\p{Greek}'
        \\      scope: greek
        \\    - match: '«.»'
        \\      scope: q
    ;
    try expectHighlight(&.{grammar}, "né «é»\n", "[né|s w][ |s][«é»|s q][\n|s]");
    // Bytes that are not UTF-8 are still read, as bytes.
    try expectHighlight(&.{grammar}, "a\xffb\n", "[a|s w][\xff|s][b|s w][\n|s]");
}

test "hidden_file_extensions detect, and dot names" {
    const gpa = std.testing.allocator;
    var reg = Registry.init(gpa);
    defer reg.deinit();
    const syn = try reg.load(
        \\scope: h
        \\file_extensions: [vis]
        \\hidden_file_extensions: [hid, .rc]
        \\contexts:
        \\  main: []
    , "H.sublime-syntax");
    try std.testing.expect(reg.detect("a.hid", "") == syn);
    try std.testing.expect(reg.detect("x/foo.rc", "") == syn);
    try std.testing.expect(reg.detect("foorc", "") == null);
}

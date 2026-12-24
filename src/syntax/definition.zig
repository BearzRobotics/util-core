// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Sublime `.sublime-syntax` grammar model and loader.
//!
//! A Registry owns every loaded Syntax. All definition data (strings, rules,
//! contexts) lives in the registry's arena and is freed together; compiled
//! regexes use the registry's general allocator and are freed by deinit.
//!
//! Supported: variables, contexts, match / include rules (with
//! `apply_prototype`), push / set / pop (also pop together with push),
//! anonymous contexts, captures, scope / meta_scope / meta_content_scope,
//! clear_scopes, meta_include_prototype, the `prototype` context,
//! `with_prototype`, embed / escape / embed_scope / escape_captures,
//! backreferences in pop and escape patterns to the match that pushed the
//! context, `extends` with meta_prepend / meta_append, `version`, and
//! cross-syntax references (`scope:source.x`,
//! `Packages/X/X.sublime-syntax`, optional `#context`).
//!
//! Not supported (a warning is recorded and the rule is skipped, so a
//! grammar still loads and highlights approximately): `branch_point` /
//! `branch` / `fail` (they need output to be rewound).

const std = @import("std");
const regex = @import("regex");
const yaml = @import("yaml");

pub const ScopeId = u32;

pub const ContextRef = struct {
    /// Context name, "scope:..." or "Packages/...sublime-syntax[#name]" text,
    /// or empty when `anon` is set.
    name: []const u8 = "",
    anon: ?*Context = null,
};

pub const Capture = struct { index: u32, scopes: []const ScopeId };

pub const Action = union(enum) {
    none,
    push: []const ContextRef,
    set: []const ContextRef,
    embed: *const Embed,
};

/// `embed`: a context that stays until `escape` matches, whatever the
/// contexts inside it do.
pub const Embed = struct {
    target: ContextRef,
    /// A rule whose pattern is `escape` and captures `escape_captures`.
    escape: *MatchRule,
    /// `embed_scope`; empty: the embedded syntax's own scope.
    scope: []const ScopeId,
};

/// Lazily compiled regex plus the search cache the engine keeps.
pub const Runtime = struct {
    state: enum { uncompiled, ready, failed } = .uncompiled,
    re: regex.Regex = undefined,
    searcher: regex.Searcher = undefined,
    /// Rules containing \G depend on the search start, so they are not cached.
    cacheable: bool = true,
    // Search cache, valid only for `cache_line` and a line cut at `cache_end`.
    cache_line: u64 = 0,
    cache_end: usize = 0,
    cache_found: bool = false,
    cache_regs: []usize = &.{},

    fn deinit(rt: *Runtime, gpa: std.mem.Allocator) void {
        if (rt.state == .ready) {
            rt.searcher.deinit();
            rt.re.deinit(gpa);
        }
        if (rt.cache_regs.len != 0) gpa.free(rt.cache_regs);
    }
};

/// One pattern, compiled for byte matching and for UTF-8 matching. Each is
/// made on first use: most rules of the loaded grammars are never searched.
pub const Compiled = struct {
    rt: [2]?*Runtime = .{ null, null },

    pub fn unused(c: *const Compiled) bool {
        return c.rt[0] == null and c.rt[1] == null;
    }

    fn deinit(c: *Compiled, gpa: std.mem.Allocator) void {
        for (c.rt) |maybe| if (maybe) |rt| {
            rt.deinit(gpa);
            gpa.destroy(rt);
        };
    }
};

pub const MatchRule = struct {
    syntax: *Syntax,
    /// Pattern with {{variables}} not yet expanded.
    pattern: []const u8,
    scope: []const ScopeId,
    captures: []const Capture,
    action: Action,
    /// Number of contexts to pop, before any push.
    pop: u32 = 0,
    with_prototype: ?*Context = null,
    /// The pattern has `\1`..`\9` that name groups of the match that pushed
    /// the context (pop and escape patterns).
    wants_captures: bool = false,
    compiled: Compiled = .{},
};

pub const Include = struct {
    ref: ContextRef,
    apply_prototype: bool = false,
};

/// The `with_prototype` patterns in force: one link per context that added
/// some. Interned by the registry, so equal chains are the same pointer.
pub const Proto = struct {
    ctx: *Context,
    parent: ?*const Proto,
    depth: u32,
};

/// The match rules of a context, includes and prototypes inlined.
pub const Flat = struct {
    rules: []const *MatchRule,
    wants_captures: bool,
};

pub const Merge = enum { replace, prepend, append };

pub const Rule = union(enum) {
    match: *MatchRule,
    include: Include,
};

pub const Context = struct {
    name: []const u8,
    syntax: *Syntax,
    meta_scope: []const ScopeId = &.{},
    meta_content_scope: []const ScopeId = &.{},
    meta_include_prototype: bool = true,
    /// How many scopes `clear_scopes` removes (maxInt: all).
    clear_scopes: u32 = 0,
    /// How this context joins one of the same name in an `extends` parent.
    merge: Merge = .replace,
    rules: []const Rule = &.{},
    /// Engine cache, per chain of `with_prototype` in force.
    flat: ?Flat = null,
    flat_proto: std.AutoHashMapUnmanaged(*const Proto, Flat) = .empty,
};

pub const Syntax = struct {
    name: []const u8,
    file_name: []const u8,
    scope_name: []const u8,
    /// Scopes applied to every token.
    scope: []const ScopeId,
    extensions: []const []const u8,
    /// `hidden_file_extensions`: detected like the others, not listed.
    hidden_extensions: []const []const u8 = &.{},
    /// `version`: 1 (the default) keeps Sublime's older scoping of `set`.
    version: u32 = 1,
    /// `extends`: parents not yet merged in (see `Registry.link`).
    extends: []const []const u8 = &.{},
    linking: bool = false,
    first_line_match: []const u8,
    variables: std.StringHashMapUnmanaged([]const u8) = .empty,
    contexts: std.StringHashMapUnmanaged(*Context) = .empty,
    warnings: std.ArrayList([]const u8) = .empty,
};

pub const LoadError = error{ OutOfMemory, InvalidSyntax } || yaml.ParseError;

/// A YAML alias is a reference, so a small grammar can nest a context inside
/// itself, or stand for far more rules than its text holds. These bound what
/// one grammar may unfold to: how deep anonymous contexts nest, and how many
/// rules, captures and context references are read.
const max_context_depth = 32;
/// Longest chain of `extends` parents, and of nested `with_prototype`.
const max_extends_depth = 8;
pub const max_proto_depth = 8;
/// How many patterns made from captured text are kept compiled.
const max_substituted = 256;
/// Captured text longer than this is cut when put into a pattern (a heredoc
/// delimiter, a raw string's closer): it bounds what a line can make us
/// compile.
pub const max_capture_len = 128;
const max_grammar_items = 100_000;
/// What one pattern may grow to as its variables are replaced.
const max_pattern_len = 1 << 20;
const max_variable_uses = 100_000;

/// The text of a scalar (following an alias), or null for a collection.
fn str(v: yaml.Value) ?[]const u8 {
    return switch (v.deref()) {
        .scalar => |s| s.text,
        else => null,
    };
}

pub const Registry = struct {
    gpa: std.mem.Allocator,
    arena_state: std.heap.ArenaAllocator,
    scope_ids: std.StringHashMapUnmanaged(ScopeId) = .empty,
    scope_names: std.ArrayList([]const u8) = .empty,
    syntaxes: std.ArrayList(*Syntax) = .empty,
    /// Every MatchRule, so deinit can free compiled regexes.
    rules: std.ArrayList(*MatchRule) = .empty,
    diag: yaml.Diagnostic = .{},
    /// Lines highlighted so far, by any highlighter.
    line_id: u64 = 0,
    /// Contexts with a flat-rule cache of their own to free.
    flat_contexts: std.ArrayList(*Context) = .empty,
    protos: std.AutoHashMapUnmanaged(struct { ctx: *Context, parent: ?*const Proto }, *Proto) = .empty,
    /// Patterns with captured text put in, by rule and resulting pattern.
    /// Emptied (and `substituted_gen` raised) when it holds too many.
    substituted: std.StringHashMapUnmanaged(*Compiled) = .empty,
    substituted_gen: u64 = 0,
    /// Why the last load failed.
    last_error: []const u8 = "",
    /// What is left of `max_grammar_items` for the grammar being loaded.
    items_left: usize = 0,

    pub fn init(gpa: std.mem.Allocator) Registry {
        return .{ .gpa = gpa, .arena_state = std.heap.ArenaAllocator.init(gpa) };
    }

    pub fn deinit(r: *Registry) void {
        for (r.rules.items) |rule| rule.compiled.deinit(r.gpa);
        r.rules.deinit(r.gpa);
        r.clearSubstituted();
        r.substituted.deinit(r.gpa);
        r.protos.deinit(r.gpa);
        for (r.flat_contexts.items) |c| c.flat_proto.deinit(r.gpa);
        r.flat_contexts.deinit(r.gpa);
        r.scope_ids.deinit(r.gpa);
        r.scope_names.deinit(r.gpa);
        r.syntaxes.deinit(r.gpa);
        r.arena_state.deinit();
    }

    fn arena(r: *Registry) std.mem.Allocator {
        return r.arena_state.allocator();
    }

    pub fn scopeName(r: *const Registry, id: ScopeId) []const u8 {
        return r.scope_names.items[id];
    }

    pub fn intern(r: *Registry, name: []const u8) !ScopeId {
        if (r.scope_ids.get(name)) |id| return id;
        const owned = try r.arena().dupe(u8, name);
        const id: ScopeId = @intCast(r.scope_names.items.len);
        try r.scope_names.append(r.gpa, owned);
        try r.scope_ids.put(r.gpa, owned, id);
        return id;
    }

    fn scopes(r: *Registry, text: []const u8) ![]const ScopeId {
        var out: std.ArrayList(ScopeId) = .empty;
        var it = std.mem.tokenizeAny(u8, text, " \t");
        while (it.next()) |tok| try out.append(r.arena(), try r.intern(tok));
        return out.items;
    }

    // ---- lookup --------------------------------------------------------

    pub fn byScope(r: *const Registry, scope_name: []const u8) ?*Syntax {
        for (r.syntaxes.items) |s| if (std.mem.eql(u8, s.scope_name, scope_name)) return s;
        return null;
    }

    pub fn byName(r: *const Registry, name: []const u8) ?*Syntax {
        for (r.syntaxes.items) |s| if (std.ascii.eqlIgnoreCase(s.name, name)) return s;
        return null;
    }

    pub fn byExtension(r: *const Registry, ext: []const u8) ?*Syntax {
        for (r.syntaxes.items) |s| {
            for (s.extensions) |e| if (std.mem.eql(u8, e, ext)) return s;
            for (s.hidden_extensions) |e| if (std.mem.eql(u8, e, ext)) return s;
        }
        return null;
    }

    fn nameMatches(base: []const u8, ext: []const u8) bool {
        if (std.mem.eql(u8, base, ext)) return true;
        // Sublime writes an extension of a dot file with its dot (".foorc").
        const dot: usize = if (ext.len > 0 and ext[0] == '.') 0 else 1;
        return base.len >= ext.len + dot and std.mem.endsWith(u8, base, ext) and
            (dot == 0 or base[base.len - ext.len - 1] == '.') and ext.len > 0;
    }

    /// Pick a grammar for a file: first by file name / extension, then by the
    /// grammars' `first_line_match` against `first_line`.
    pub fn detect(r: *Registry, path: []const u8, first_line: []const u8) ?*Syntax {
        const base = std.Io.Dir.path.basename(path);
        if (base.len > 0 and !std.mem.eql(u8, base, "-")) {
            for (r.syntaxes.items) |s| {
                for (s.extensions) |ext| if (nameMatches(base, ext)) return s;
                for (s.hidden_extensions) |ext| if (nameMatches(base, ext)) return s;
            }
        }
        if (first_line.len == 0) return null;
        for (r.syntaxes.items) |s| {
            if (s.first_line_match.len == 0) continue;
            var re = regex.Regex.compile(r.gpa, s.first_line_match, .{ .dialect = .oniguruma }, null) catch continue;
            defer re.deinit(r.gpa);
            var se = searcherOf(re, r.gpa) catch continue;
            defer se.deinit();
            const m = se.find(first_line, 0) catch continue;
            if (m != null) return s;
        }
        return null;
    }

    fn byFile(r: *const Registry, path: []const u8) ?*Syntax {
        const base = std.Io.Dir.path.basename(path);
        for (r.syntaxes.items) |s| if (std.mem.eql(u8, std.Io.Dir.path.basename(s.file_name), base)) return s;
        return null;
    }

    /// Resolve a reference made from a rule or context of `from`.
    pub fn resolve(r: *Registry, ref: ContextRef, from: *Syntax) ?*Context {
        if (ref.anon) |a| return a;
        var name = ref.name;
        var syn = from;
        var ctx_name: []const u8 = name;
        if (std.mem.startsWith(u8, name, "scope:")) {
            const rest = name["scope:".len..];
            const hash = std.mem.indexOfScalar(u8, rest, '#');
            const scope_part = if (hash) |h| rest[0..h] else rest;
            syn = r.byScope(scope_part) orelse return null;
            ctx_name = if (hash) |h| rest[h + 1 ..] else "main";
        } else if (std.mem.indexOf(u8, name, ".sublime-syntax") != null or std.mem.startsWith(u8, name, "Packages/")) {
            const hash = std.mem.indexOfScalar(u8, name, '#');
            const file = if (hash) |h| name[0..h] else name;
            syn = r.byFile(file) orelse return null;
            ctx_name = if (hash) |h| name[h + 1 ..] else "main";
        }
        name = ctx_name;
        if (syn.extends.len != 0) r.link(syn, 0) catch return null;
        return syn.contexts.get(name);
    }

    // ---- extends -------------------------------------------------------

    fn parentSyntax(r: *Registry, name: []const u8) ?*Syntax {
        if (std.mem.startsWith(u8, name, "scope:")) return r.byScope(name["scope:".len..]);
        return r.byFile(name);
    }

    /// Merge the `extends` parents into `syn`. Done on first use, when every
    /// grammar has been loaded. The contexts of `syn` are changed in place.
    pub fn link(r: *Registry, syn: *Syntax, depth: u32) !void {
        if (syn.extends.len == 0 or syn.linking or depth >= max_extends_depth) return;
        syn.linking = true;
        defer syn.linking = false;
        const a = r.arena();
        const parents = syn.extends;
        // Once, whatever happens: a failure must not be repeated every line.
        syn.extends = &.{};
        // Later parents win over earlier ones, the child over all of them.
        var variables: std.StringHashMapUnmanaged([]const u8) = .empty;
        var inherited: std.StringHashMapUnmanaged(*Context) = .empty;
        r.items_left = max_grammar_items;
        for (parents) |name| {
            const parent = r.parentSyntax(name) orelse {
                try r.warn(syn, try std.fmt.allocPrint(a, "extends: '{s}' is not loaded", .{name}));
                continue;
            };
            try r.link(parent, depth + 1);
            var vars = parent.variables.iterator();
            while (vars.next()) |v| try variables.put(a, v.key_ptr.*, v.value_ptr.*);
            var ctxs = parent.contexts.iterator();
            while (ctxs.next()) |c| try inherited.put(a, c.key_ptr.*, c.value_ptr.*);
        }
        var own = syn.variables.iterator();
        while (own.next()) |v| try variables.put(a, v.key_ptr.*, v.value_ptr.*);
        syn.variables = variables;
        var it = inherited.iterator();
        while (it.next()) |entry| {
            const from = entry.value_ptr.*;
            const child = syn.contexts.get(entry.key_ptr.*) orelse {
                try syn.contexts.put(a, entry.key_ptr.*, try r.cloneContext(syn, from, 0));
                continue;
            };
            if (child.merge == .replace) continue;
            const base = try r.cloneContext(syn, from, 0);
            child.rules = try std.mem.concat(a, Rule, if (child.merge == .prepend)
                &.{ child.rules, base.rules }
            else
                &.{ base.rules, child.rules });
            if (child.meta_scope.len == 0) child.meta_scope = base.meta_scope;
            if (child.meta_content_scope.len == 0) child.meta_content_scope = base.meta_content_scope;
            if (child.clear_scopes == 0) child.clear_scopes = base.clear_scopes;
            if (!base.meta_include_prototype) child.meta_include_prototype = false;
        }
    }

    /// A copy of `from` for `syn`: its rules expand `syn`'s variables.
    fn cloneContext(r: *Registry, syn: *Syntax, from: *const Context, depth: u32) LoadError!*Context {
        if (depth > max_context_depth) return r.bad("contexts are nested too deeply");
        const a = r.arena();
        const c = try a.create(Context);
        c.* = from.*;
        c.syntax = syn;
        c.flat = null;
        c.flat_proto = .empty;
        const rules = try a.alloc(Rule, from.rules.len);
        for (from.rules, rules) |rule, *out| {
            try r.spend(1);
            out.* = switch (rule) {
                .include => |inc| .{ .include = .{
                    .ref = try r.cloneRef(syn, inc.ref, depth),
                    .apply_prototype = inc.apply_prototype,
                } },
                .match => |m| .{ .match = try r.cloneRule(syn, m, depth) },
            };
        }
        c.rules = rules;
        return c;
    }

    fn cloneRef(r: *Registry, syn: *Syntax, ref: ContextRef, depth: u32) LoadError!ContextRef {
        const anon = ref.anon orelse return ref;
        return .{ .anon = try r.cloneContext(syn, anon, depth + 1) };
    }

    fn cloneRule(r: *Registry, syn: *Syntax, from: *const MatchRule, depth: u32) LoadError!*MatchRule {
        const a = r.arena();
        const m = try a.create(MatchRule);
        m.* = from.*;
        m.syntax = syn;
        m.compiled = .{};
        switch (from.action) {
            .none => {},
            .push, .set => |refs| {
                const out = try a.alloc(ContextRef, refs.len);
                for (refs, out) |ref, *o| o.* = try r.cloneRef(syn, ref, depth);
                m.action = if (from.action == .push) .{ .push = out } else .{ .set = out };
            },
            .embed => |e| {
                const copy = try a.create(Embed);
                copy.* = .{ .target = try r.cloneRef(syn, e.target, depth), .escape = try r.cloneRule(syn, e.escape, depth), .scope = e.scope };
                m.action = .{ .embed = copy };
            },
        }
        if (from.with_prototype) |w| m.with_prototype = try r.cloneContext(syn, w, depth + 1);
        try r.rules.append(r.gpa, m);
        return m;
    }

    /// The chain `parent` with `ctx` added (unless it is there already).
    pub fn proto(r: *Registry, ctx: *Context, parent: ?*const Proto) !?*const Proto {
        var p = parent;
        while (p) |link_| : (p = link_.parent) if (link_.ctx == ctx) return parent;
        const depth = if (parent) |q| q.depth + 1 else 1;
        if (depth > max_proto_depth) return parent;
        const slot = try r.protos.getOrPut(r.gpa, .{ .ctx = ctx, .parent = parent });
        if (!slot.found_existing) {
            errdefer _ = r.protos.remove(.{ .ctx = ctx, .parent = parent });
            const node = try r.arena().create(Proto);
            node.* = .{ .ctx = ctx, .parent = parent, .depth = depth };
            slot.value_ptr.* = node;
        }
        return slot.value_ptr.*;
    }

    // ---- loading -------------------------------------------------------

    /// Parse a grammar from text. `file_name` is used for Packages/ references
    /// and diagnostics. The returned Syntax is owned by the registry.
    pub fn load(r: *Registry, text: []const u8, file_name: []const u8) LoadError!*Syntax {
        const a = r.arena();
        var diag: yaml.Diagnostic = .{};
        // The document copies what it keeps, so the caller may free `text`
        // after load returns. It is never deinited: its arena lives in the
        // registry's, because names and patterns point into it.
        const doc = yaml.Document.parse(a, text, .{}, &diag) catch |e| {
            r.diag = diag;
            r.last_error = diag.message;
            return e;
        };
        if (doc.root != .map) return r.bad("grammar is not a mapping");
        const top = doc.root.map;
        r.items_left = max_grammar_items;

        const syn = try a.create(Syntax);
        const scope_name = top.getString("scope") orelse "";
        syn.* = .{
            .name = if (top.get("name")) |n| str(n) orelse "" else try a.dupe(u8, std.Io.Dir.path.stem(file_name)),
            .file_name = try a.dupe(u8, file_name),
            .scope_name = scope_name,
            .scope = try r.scopes(scope_name),
            .extensions = &.{},
            .first_line_match = top.getString("first_line_match") orelse "",
        };

        if (top.getString("version")) |v| syn.version = std.fmt.parseInt(u32, v, 10) catch 1;
        if (top.get("extends")) |e| {
            var parents: std.ArrayList([]const u8) = .empty;
            if (str(e)) |one| {
                try parents.append(a, one);
            } else if (e.deref() == .seq) {
                for (e.deref().seq.items.items) |item| if (str(item)) |s| try parents.append(a, s);
            }
            syn.extends = parents.items;
        }
        syn.extensions = try r.strings(top, "file_extensions");
        syn.hidden_extensions = try r.strings(top, "hidden_file_extensions");
        if (top.getMap("variables")) |vars| for (vars.keys(), vars.entries.values()) |k, e| {
            const name = str(k) orelse continue;
            if (str(e.value)) |s| try syn.variables.put(a, name, s);
        };

        const ctxs = top.get("contexts") orelse {
            if (syn.extends.len == 0) return r.bad("grammar has no contexts");
            try r.placeholderMain(syn);
            try r.syntaxes.append(r.gpa, syn);
            return syn;
        };
        if (ctxs != .map) return r.bad("contexts is not a mapping");
        // Create all named contexts first so rules can refer to any of them.
        for (ctxs.map.keys()) |k| {
            const name = str(k) orelse return r.bad("context name is not a string");
            const c = try a.create(Context);
            c.* = .{ .name = name, .syntax = syn };
            try syn.contexts.put(a, name, c);
        }
        for (ctxs.map.keys(), ctxs.map.entries.values()) |k, e| {
            try r.fillContext(syn, syn.contexts.get(str(k).?).?, e.value, 0);
        }
        if (syn.contexts.get("main") == null) {
            if (syn.extends.len == 0) return r.bad("grammar has no main context");
            try r.placeholderMain(syn);
        }

        try r.syntaxes.append(r.gpa, syn);
        return syn;
    }

    /// An empty `main` for a grammar that inherits its own: linking fills it
    /// in place, so it may be held before that.
    fn placeholderMain(r: *Registry, syn: *Syntax) !void {
        const c = try r.arena().create(Context);
        c.* = .{ .name = "main", .syntax = syn, .merge = .append };
        try syn.contexts.put(r.arena(), "main", c);
    }

    fn strings(r: *Registry, map: *const yaml.Map, key: []const u8) ![]const []const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        if (map.getSeq(key)) |seq| for (seq.items.items) |e| if (str(e)) |s| try out.append(r.arena(), s);
        return out.items;
    }

    fn bad(r: *Registry, msg: []const u8) LoadError {
        r.last_error = msg;
        return error.InvalidSyntax;
    }

    pub fn warn(r: *Registry, syn: *Syntax, msg: []const u8) !void {
        for (syn.warnings.items) |w| if (std.mem.eql(u8, w, msg)) return;
        try syn.warnings.append(r.arena(), msg);
    }

    /// Count `n` items against the grammar's allowance.
    fn spend(r: *Registry, n: usize) LoadError!void {
        if (n > r.items_left) return r.bad("grammar expands to too many items");
        r.items_left -= n;
    }

    /// A context's value is a list of rules and meta_* settings. `depth`
    /// counts the anonymous contexts around this one.
    fn fillContext(r: *Registry, syn: *Syntax, ctx: *Context, v: yaml.Value, depth: u32) LoadError!void {
        const a = r.arena();
        const list = v.deref();
        if (list != .seq) return r.bad("context is not a list");
        var rules: std.ArrayList(Rule) = .empty;
        for (list.seq.items.items) |entry| {
            try r.spend(1);
            const node = entry.deref();
            if (node != .map) return r.bad("context entry is not a mapping");
            const item = node.map;
            if (item.get("meta_scope")) |s| {
                ctx.meta_scope = try r.scopes(str(s) orelse "");
            } else if (item.get("meta_content_scope")) |s| {
                ctx.meta_content_scope = try r.scopes(str(s) orelse "");
            } else if (item.get("meta_include_prototype")) |s| {
                ctx.meta_include_prototype = !std.mem.eql(u8, str(s) orelse "true", "false");
            } else if (item.get("clear_scopes")) |s| {
                const text = str(s) orelse "";
                ctx.clear_scopes = if (std.mem.eql(u8, text, "true"))
                    std.math.maxInt(u32)
                else
                    std.fmt.parseInt(u32, text, 10) catch 0;
            } else if (item.get("meta_prepend") != null) {
                ctx.merge = .prepend;
            } else if (item.get("meta_append") != null) {
                ctx.merge = .append;
            } else if (item.get("include")) |inc| {
                const apply = item.getString("apply_prototype") orelse "false";
                try rules.append(a, .{ .include = .{
                    .ref = .{ .name = str(inc) orelse "" },
                    .apply_prototype = std.mem.eql(u8, apply, "true"),
                } });
            } else if (item.get("match")) |m| {
                if (try r.matchRule(syn, item, str(m) orelse "", depth)) |rule| try rules.append(a, .{ .match = rule });
            } else try r.warn(syn, "unknown context entry skipped");
        }
        ctx.rules = rules.items;
    }

    fn matchRule(r: *Registry, syn: *Syntax, item: *const yaml.Map, pattern: []const u8, depth: u32) LoadError!?*MatchRule {
        const a = r.arena();
        for ([_][]const u8{ "branch_point", "branch", "fail" }) |k| {
            if (item.get(k) != null) {
                try r.warn(syn, try std.fmt.allocPrint(a, "'{s}' is not supported; rule skipped", .{k}));
                return null;
            }
        }
        const caps = try r.captureList(item, "captures");

        var action: Action = .none;
        var pop: u32 = 0;
        if (item.get("pop")) |p| {
            const s = str(p) orelse "true";
            pop = if (std.mem.eql(u8, s, "true")) 1 else if (std.mem.eql(u8, s, "false")) 0 else std.fmt.parseInt(u32, s, 10) catch 1;
        }
        if (item.get("embed")) |e| {
            const escape = item.getString("escape") orelse {
                try r.warn(syn, "'embed' without 'escape'; rule skipped");
                return null;
            };
            const esc = try a.create(MatchRule);
            esc.* = .{
                .syntax = syn,
                .pattern = escape,
                .scope = &.{},
                .captures = try r.captureList(item, "escape_captures"),
                .action = .none,
                .wants_captures = hasBackref(escape),
            };
            try r.rules.append(r.gpa, esc);
            const refs = try r.contextRefs(syn, e, depth);
            if (refs.len != 1) return r.bad("'embed' takes one context");
            const embed = try a.create(Embed);
            embed.* = .{ .target = refs[0], .escape = esc, .scope = try r.scopes(item.getString("embed_scope") orelse "") };
            action = .{ .embed = embed };
        } else if (item.get("push")) |p| {
            action = .{ .push = try r.contextRefs(syn, p, depth) };
        } else if (item.get("set")) |p| {
            action = .{ .set = try r.contextRefs(syn, p, depth) };
        }

        var with: ?*Context = null;
        if (item.get("with_prototype")) |w| {
            if (depth >= max_context_depth) return r.bad("contexts are nested too deeply");
            const c = try a.create(Context);
            c.* = .{ .name = "<with_prototype>", .syntax = syn, .meta_include_prototype = false };
            try r.fillContext(syn, c, w, depth + 1);
            with = c;
        }

        const rule = try a.create(MatchRule);
        rule.* = .{
            .syntax = syn,
            .pattern = pattern,
            .scope = try r.scopes(item.getString("scope") orelse ""),
            .captures = caps,
            .action = action,
            .pop = pop,
            .with_prototype = with,
            .wants_captures = pop > 0 and hasBackref(pattern),
        };
        try r.rules.append(r.gpa, rule);
        return rule;
    }

    fn captureList(r: *Registry, item: *const yaml.Map, key: []const u8) LoadError![]const Capture {
        const a = r.arena();
        var caps: std.ArrayList(Capture) = .empty;
        if (item.getMap(key)) |c| for (c.keys(), c.entries.values()) |k, e| {
            try r.spend(1);
            const idx = std.fmt.parseInt(u32, str(k) orelse continue, 10) catch continue;
            try caps.append(a, .{ .index = idx, .scopes = try r.scopes(str(e.value) orelse "") });
        };
        return caps.items;
    }

    /// A push/set target: a name, a list of names, or an anonymous context
    /// (a list of rules). A list whose first entry is a mapping is anonymous.
    fn contextRefs(r: *Registry, syn: *Syntax, v: yaml.Value, depth: u32) LoadError![]const ContextRef {
        const a = r.arena();
        switch (v.deref()) {
            .alias => unreachable,
            .scalar => |s| {
                try r.spend(1);
                const out = try a.alloc(ContextRef, 1);
                out[0] = .{ .name = s.text };
                return out;
            },
            .seq => |q| {
                const items = q.items.items;
                try r.spend(items.len);
                var anonymous = false;
                for (items) |it| if (it.deref() == .map) {
                    anonymous = true;
                };
                if (anonymous) {
                    if (depth >= max_context_depth) return r.bad("contexts are nested too deeply");
                    const c = try a.create(Context);
                    c.* = .{ .name = "<anonymous>", .syntax = syn };
                    try r.fillContext(syn, c, v, depth + 1);
                    const out = try a.alloc(ContextRef, 1);
                    out[0] = .{ .anon = c };
                    return out;
                }
                var out: std.ArrayList(ContextRef) = .empty;
                for (items) |it| try out.append(a, .{ .name = str(it) orelse "" });
                return out.items;
            },
            .map => return r.bad("push/set target is a mapping"),
        }
    }

    /// Expand {{variables}} in `pattern` using `syn`'s variables (recursively).
    /// `uses` counts the variables replaced: variables made of each other
    /// grow exponentially, so both it and the result are bounded.
    pub fn expand(r: *Registry, syn: *Syntax, pattern: []const u8, out: *std.ArrayList(u8), uses: *u32, depth: u32) error{ OutOfMemory, TooLong }!void {
        var i: usize = 0;
        while (i < pattern.len) {
            if (out.items.len > max_pattern_len) return error.TooLong;
            if (pattern[i] == '\\' and i + 1 < pattern.len) {
                try out.appendSlice(r.gpa, pattern[i .. i + 2]);
                i += 2;
                continue;
            }
            if (std.mem.startsWith(u8, pattern[i..], "{{")) {
                if (std.mem.indexOfPos(u8, pattern, i + 2, "}}")) |end| {
                    const name = pattern[i + 2 .. end];
                    const ok = name.len > 0 and for (name) |c| {
                        if (!(std.ascii.isAlphanumeric(c) or c == '_')) break false;
                    } else true;
                    if (ok and depth < 16) {
                        if (syn.variables.get(name)) |val| {
                            uses.* += 1;
                            if (uses.* > max_variable_uses) return error.TooLong;
                            try r.expand(syn, val, out, uses, depth + 1);
                            i = end + 2;
                            continue;
                        }
                    }
                }
            }
            try out.append(r.gpa, pattern[i]);
            i += 1;
        }
    }

    /// The compiled form of `rule` for one matching mode, compiled on first
    /// use. A pattern only one mode takes (`\p{L}` needs UTF-8, raw high
    /// bytes need byte matching) is used in that mode for every line. Null
    /// when neither takes it (a warning is recorded and the rule never
    /// matches).
    pub fn runtime(r: *Registry, rule: *MatchRule, compiled: *Compiled, pattern: ?[]const u8, utf8: bool) !?*Runtime {
        const want: usize = @intFromBool(utf8);
        for ([2]usize{ want, 1 - want }) |mode| {
            const rt = compiled.rt[mode] orelse make: {
                const new = try r.gpa.create(Runtime);
                errdefer r.gpa.destroy(new);
                new.* = .{};
                try r.compile(rule, new, pattern, mode == 1);
                compiled.rt[mode] = new;
                break :make new;
            };
            if (rt.state == .ready) return rt;
        }
        const msg = try std.fmt.allocPrint(r.arena(), "pattern /{s}/ rejected: {s}", .{ rule.pattern, r.last_error });
        try r.warn(rule.syntax, msg);
        return null;
    }

    fn compile(r: *Registry, rule: *MatchRule, rt: *Runtime, given: ?[]const u8, utf8: bool) !void {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(r.gpa);
        if (given) |g| try text.appendSlice(r.gpa, g) else {
            var uses: u32 = 0;
            r.expand(rule.syntax, rule.pattern, &text, &uses, 0) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.TooLong => {
                    rt.state = .failed;
                    r.last_error = "its variables expand too far";
                    return;
                },
            };
        }

        var d: regex.Diagnostic = .{};
        var re = regex.Regex.compile(r.gpa, text.items, .{ .dialect = .oniguruma, .utf8 = utf8 }, &d) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                rt.state = .failed;
                r.last_error = try std.fmt.allocPrint(r.arena(), "{s} (at {d})", .{ d.message, d.pos });
                return;
            },
        };
        errdefer re.deinit(r.gpa);
        var s = try searcherOf(re, r.gpa);
        errdefer s.deinit();
        const regs = try r.gpa.alloc(usize, 2 * (re.groupCount() + 1));
        rt.* = .{
            .state = .ready,
            .re = re,
            .searcher = s,
            .cacheable = std.mem.indexOf(u8, text.items, "\\G") == null,
            .cache_regs = regs,
        };
    }

    /// The compiled form of a pop or escape rule with the text the pushing
    /// match captured put where `\1`..`\9` stand. Stays valid while
    /// `substituted_gen` does not change.
    pub fn substitute(r: *Registry, rule: *MatchRule, groups: []const []const u8) !?*Compiled {
        var key: std.ArrayList(u8) = .empty;
        defer key.deinit(r.gpa);
        try key.appendSlice(r.gpa, std.mem.asBytes(&rule));
        var plain: std.ArrayList(u8) = .empty;
        defer plain.deinit(r.gpa);
        var uses: u32 = 0;
        r.expand(rule.syntax, rule.pattern, &plain, &uses, 0) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.TooLong => return null,
        };
        var i: usize = 0;
        while (i < plain.items.len) : (i += 1) {
            const c = plain.items[i];
            if (c != '\\' or i + 1 == plain.items.len) {
                try key.append(r.gpa, c);
                continue;
            }
            const next = plain.items[i + 1];
            i += 1;
            if (next < '1' or next > '9') {
                try key.appendSlice(r.gpa, &.{ '\\', next });
                continue;
            }
            const n = next - '0';
            const captured = if (n < groups.len) groups[n] else "";
            try key.appendSlice(r.gpa, "(?:");
            for (captured) |b| {
                if (b == '\n') {
                    try key.appendSlice(r.gpa, "\\n");
                    continue;
                }
                // Punctuation and white space could mean something in a pattern.
                if (b < 0x80 and !std.ascii.isAlphanumeric(b)) {
                    var hex: [4]u8 = undefined;
                    try key.appendSlice(r.gpa, std.fmt.bufPrint(&hex, "\\x{x:0>2}", .{b}) catch unreachable);
                } else try key.append(r.gpa, b);
            }
            try key.append(r.gpa, ')');
        }
        if (r.substituted.get(key.items)) |c| return c;
        if (r.substituted.count() >= max_substituted) r.clearSubstituted();
        const made = try r.gpa.create(Compiled);
        errdefer r.gpa.destroy(made);
        made.* = .{};
        const owned = try r.gpa.dupe(u8, key.items);
        errdefer r.gpa.free(owned);
        try r.substituted.put(r.gpa, owned, made);
        return made;
    }

    /// The pattern a `substitute` result stands for.
    pub fn substitutedPattern(r: *Registry, compiled: *const Compiled) []const u8 {
        var it = r.substituted.iterator();
        while (it.next()) |e| if (e.value_ptr.* == compiled) return e.key_ptr.*[@sizeOf(*MatchRule)..];
        return "";
    }

    fn clearSubstituted(r: *Registry) void {
        var it = r.substituted.iterator();
        while (it.next()) |e| {
            e.value_ptr.*.deinit(r.gpa);
            r.gpa.destroy(e.value_ptr.*);
            r.gpa.free(e.key_ptr.*);
        }
        r.substituted.clearRetainingCapacity();
        r.substituted_gen += 1;
    }
};

fn hasBackref(pattern: []const u8) bool {
    var i: usize = 0;
    while (i + 1 < pattern.len) : (i += 1) {
        if (pattern[i] != '\\') continue;
        if (pattern[i + 1] >= '1' and pattern[i + 1] <= '9') return true;
        i += 1;
    }
    return false;
}

/// regex-zig 0.3.0's `searcher` can report `error.GaveUp` (DFA cache exhausted);
/// creating one failing means no working memory, i.e. out of memory.
fn searcherOf(re: anytype, gpa: std.mem.Allocator) error{OutOfMemory}!@import("regex").Searcher {
    return re.searcher(gpa) catch error.OutOfMemory;
}

test "aliases are followed" {
    var r = Registry.init(std.testing.allocator);
    defer r.deinit();
    const syn = try r.load(
        \\name: &n Aliased
        \\scope: source.aliased
        \\contexts:
        \\  main: &rules
        \\    - match: a
        \\      push: &inner
        \\        - match: b
        \\          pop: true
        \\    - match: c
        \\      push: *inner
        \\  other: *rules
    , "A.sublime-syntax");
    try std.testing.expectEqualStrings("Aliased", syn.name);
    try std.testing.expectEqual(2, syn.contexts.get("other").?.rules.len);
}

test "a context that contains itself is refused" {
    var r = Registry.init(std.testing.allocator);
    defer r.deinit();
    try std.testing.expectError(error.InvalidSyntax, r.load(
        \\contexts:
        \\  main:
        \\    - match: a
        \\      push: &loop
        \\        - match: b
        \\          push: *loop
    , "L.sublime-syntax"));
    try std.testing.expectEqualStrings("contexts are nested too deeply", r.last_error);
}

test "aliases that unfold to too much are refused" {
    var r = Registry.init(std.testing.allocator);
    defer r.deinit();
    // Each level uses the one below twice: 2^24 rules from 24 short lines.
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    try text.appendSlice(std.testing.allocator, "contexts:\n  c0: &c0\n    - match: a\n");
    for (1..24) |i| try text.print(std.testing.allocator, "  c{d}: &c{d}\n    - {{match: a, push: *c{d}}}\n    - {{match: b, push: *c{d}}}\n", .{ i, i, i - 1, i - 1 });
    try text.appendSlice(std.testing.allocator, "  main: *c23\n");
    try std.testing.expectError(error.InvalidSyntax, r.load(text.items, "B.sublime-syntax"));
    try std.testing.expectEqualStrings("grammar expands to too many items", r.last_error);
}

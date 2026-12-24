// SPDX-License-Identifier: GPL-3.0-or-later
//! What `less` does beyond showing text: the parts that run programs, open
//! more files or write them (v, !, #, |, :e, s, tags, LESSOPEN and LESSCLOSE,
//! lesskey) and
//! LESSSECURE, which turns them off. Only `less` uses this; `cat` shares the
//! pager but none of this. Behaviour: less(1) 668.
//!
//! A file name reaches a shell only through `quoteName`, which escapes every
//! character a shell reads; a name with a newline is never given to one.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const cli = @import("cli.zig");
const sys = @import("sys.zig");
const lesskey = @import("lesskey.zig");
const pager_ui = @import("pager_ui.zig");
const pager = @import("lib/pager.zig");

const is_win = builtin.os.tag == .windows;

pub const Feature = enum { edit, examine, glob, history, lesskey, lessopen, logfile, osc8, pipe, shell, stop, tags };

/// An open input of less, after any preprocessor.
pub const Source = struct {
    /// As given; "-" for standard input.
    name: []const u8,
    file: ?Io.File = null,
    owned: bool = false,
    /// The preprocessor that is writing `file`.
    child: ?std.process.Child = null,
    /// What was read to see that there was output.
    head: []const u8 = "",
    /// What LESSCLOSE is told: the replacement file, or "-" for a pipe.
    replacement: ?[]const u8 = null,

    pub fn isStdin(s: Source) bool {
        return std.mem.eql(u8, s.name, "-");
    }
};

const Tag = struct { file: []const u8, place: []const u8 };

pub const Host = struct {
    ctx: cli.Context,
    arena: std.mem.Allocator,
    user: lesskey.File = .{},
    system: lesskey.File = .{},
    secure: bool = false,
    /// -L.
    no_lessopen: bool = false,
    tags_file: []const u8 = "tags",
    /// In the order of the pager's files.
    sources: std.ArrayList(Source) = .empty,
    tags: []const Tag = &.{},
    tag_at: usize = 0,
    /// Where `s` was asked to save, until the question about it is answered.
    save_path: []const u8 = "",
    question: []const u8 = "",
    /// Tab: the names that fit what was typed, the one shown, and the line.
    completions: []const []const u8 = &.{},
    completion_at: usize = 0,
    completion_typed: []const u8 = "",
    completion_shown: []const u8 = "",
    note: [48]u8 = undefined,
    lessopen_warned: bool = false,
    closed: bool = false,

    /// A variable: from the user's lesskey file, the environment, or the
    /// system's lesskey file, in that order.
    pub fn get(h: *const Host, name: []const u8) ?[]const u8 {
        if (h.user.variable(name)) |v| return v;
        if (h.ctx.environ) |e| if (e.get(name)) |v| return v;
        return h.system.variable(name);
    }

    pub fn allowed(h: *const Host, feature: Feature) bool {
        if (!h.secure) return true;
        var it = std.mem.tokenizeAny(u8, h.get("LESSSECURE_ALLOW") orelse return false, ", ");
        while (it.next()) |word| {
            // A name may be cut short where that leaves no doubt.
            var found: ?Feature = null;
            var n: usize = 0;
            for (std.enums.values(Feature)) |f| {
                if (std.mem.startsWith(u8, @tagName(f), word)) {
                    found = f;
                    n += 1;
                }
            }
            if (n == 1 and found.? == feature) return true;
        }
        return false;
    }

    fn set(h: *const Host, name: []const u8) bool {
        const v = h.get(name) orelse return false;
        return v.len > 0;
    }

    fn read(h: *Host, path: []const u8) ?[]u8 {
        return Io.Dir.cwd().readFileAlloc(h.ctx.io, path, h.arena, .limited(1 << 30)) catch null;
    }

    /// Read the lesskey files. Call before the options are looked at, as they
    /// can set LESS.
    pub fn loadKeys(h: *Host) void {
        // Secure mode is the environment's say, or the system file's.
        h.secure = h.set("LESSSECURE");
        const system = h.get("LESSKEYIN_SYSTEM");
        const env_secure = h.secure;
        if (env_secure and !h.allowed(.lesskey)) return;
        const system_paths: []const []const u8 = if (system) |p| &.{p} else if (is_win) &.{} else &.{ "/usr/local/etc/syslesskey", "/etc/syslesskey" };
        for (system_paths) |p| if (h.read(p)) |text| {
            h.addKeys(&h.system, text, '\n');
            break;
        };
        if (h.set("LESSSECURE")) h.secure = true;
        if (!h.allowed(.lesskey)) return;
        var places: [3]?[]const u8 = .{ null, null, null };
        if (h.get("LESSKEYIN")) |p| {
            places[0] = p;
        } else {
            // (A relative one would read bindings from the current directory.)
            if (h.get("XDG_CONFIG_HOME")) |x| if (std.fs.path.isAbsolute(x)) {
                places[0] = h.join(x, "lesskey");
            };
            if (h.get("HOME")) |home| if (home.len > 0) {
                places[1] = h.join(home, ".config/lesskey");
                places[2] = h.join(home, ".lesskey");
            };
        }
        for (places) |place| if (h.read(place orelse continue)) |text| {
            h.addKeys(&h.user, text, '\n');
            break;
        };
        if (h.get("LESSKEY_CONTENT")) |text| h.addKeys(&h.user, text, ';');
    }

    fn join(h: *Host, dir: []const u8, name: []const u8) ?[]const u8 {
        if (dir.len == 0) return null;
        return std.fmt.allocPrint(h.arena, "{s}/{s}", .{ dir, name }) catch null;
    }

    fn addKeys(h: *Host, into: *lesskey.File, text: []const u8, newline: u8) void {
        // A file made by the old lesskey program is not text.
        if (std.mem.startsWith(u8, text, "\x00M+G")) return;
        lesskey.parse(h.arena, into, text, newline) catch {};
    }

    /// --lesskey-src and --lesskey-content.
    pub fn keysFrom(h: *Host, path: ?[]const u8, content: ?[]const u8) void {
        if (!h.allowed(.lesskey)) return;
        if (path) |p| {
            if (h.read(p)) |text| h.addKeys(&h.user, text, '\n') else cli.writeStderr(h.ctx, "Cannot use lesskey file \"{f}\"", .{cli.Visible{ .name = p }});
        }
        if (content) |text| h.addKeys(&h.user, text, ';');
    }

    pub fn bindings(h: *Host) []const pager_ui.Binding {
        // The user's lines are looked at first.
        var all: std.ArrayList(pager_ui.Binding) = .empty;
        all.appendSlice(h.arena, h.user.bindings.items) catch return &.{};
        all.appendSlice(h.arena, h.system.bindings.items) catch return &.{};
        return all.items;
    }

    // ------------------------------------------------------------- programs

    fn shell(h: *const Host) []const u8 {
        const s = h.get("SHELL") orelse return "sh";
        return if (s.len == 0) "sh" else s;
    }

    /// `command` in the shell, or the shell itself when it is null.
    fn spawn(h: *Host, command: ?[]const u8, stdin: std.process.SpawnOptions.StdIo, stdout: std.process.SpawnOptions.StdIo) ?std.process.Child {
        const argv: []const []const u8 = if (command) |c| &.{ h.shell(), "-c", c } else &.{h.shell()};
        return std.process.spawn(h.ctx.io, .{ .argv = argv, .stdin = stdin, .stdout = stdout, .environ_map = h.ctx.environ }) catch null;
    }

    fn wait(h: *Host, child: *std.process.Child) ?u8 {
        const term = child.wait(h.ctx.io) catch return null;
        return switch (term) {
            .exited => |code| code,
            else => null,
        };
    }

    /// `name` as one word of a shell command; null when it cannot be one.
    pub fn quoteName(h: *Host, name: []const u8) ?[]const u8 {
        if (std.mem.indexOfAny(u8, name, "\n\x00") != null) return null;
        if (name.len == 0) return "''";
        var out: std.ArrayList(u8) = .empty;
        for (name) |c| {
            if (std.mem.indexOfScalar(u8, " ;*?\t\r'\"()<>[]|&^`#\\$%=~{},!", c) != null) out.append(h.arena, '\\') catch return null;
            out.append(h.arena, c) catch return null;
        }
        return out.items;
    }

    /// `quoteName` for a file a program is to open: not to be taken for an
    /// option.
    fn quoteFile(h: *Host, name: []const u8) ?[]const u8 {
        if (name.len > 1 and (name[0] == '-' or name[0] == '+')) {
            return h.quoteName(std.fmt.allocPrint(h.arena, "./{s}", .{name}) catch return null);
        }
        return h.quoteName(name);
    }

    // ------------------------------------------------- LESSOPEN, LESSCLOSE

    /// `template` with each %s replaced by the next of `args`, and %% by %.
    /// Null unless it has from `least` to `args.len` of them.
    fn fill(h: *Host, template: []const u8, args: []const []const u8, least: usize) ?[]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var used: usize = 0;
        var i: usize = 0;
        while (i < template.len) : (i += 1) {
            if (template[i] == '%' and i + 1 < template.len and template[i + 1] == '%') {
                i += 1;
            } else if (template[i] == '%' and i + 1 < template.len and template[i + 1] == 's') {
                if (used == args.len) return null;
                out.appendSlice(h.arena, args[used]) catch return null;
                used += 1;
                i += 1;
                continue;
            }
            out.append(h.arena, template[i]) catch return null;
        }
        return if (used >= least) out.items else null;
    }

    /// What LESSOPEN makes of `name`; null when the file itself is to be read.
    pub fn preprocess(h: *Host, name: []const u8) ?Source {
        if (h.no_lessopen or !h.allowed(.lessopen)) return null;
        var t = h.get("LESSOPEN") orelse return null;
        const is_pipe = std.mem.startsWith(u8, t, "|");
        const strict = std.mem.startsWith(u8, t, "||");
        t = std.mem.trimStart(u8, t, "|");
        const on_stdin = std.mem.startsWith(u8, t, "-");
        if (on_stdin) t = t[1..];
        if (t.len == 0) return null;
        const stdin = std.mem.eql(u8, name, "-");
        if (stdin and !on_stdin) return null;
        const quoted = if (stdin) "-" else h.quoteFile(name) orelse return null;
        const command = h.fill(t, &.{quoted}, 1) orelse {
            if (!h.lessopen_warned) cli.writeStderr(h.ctx, "LESSOPEN ignored: must contain exactly one %s", .{});
            h.lessopen_warned = true;
            return null;
        };
        var child = h.spawn(command, if (stdin) .inherit else .ignore, .pipe) orelse return null;
        const out = child.stdout.?;
        var buf: [4096]u8 = undefined;
        if (is_pipe) {
            const n = cli.readChunk(h.ctx.io, out, &buf) catch 0;
            if (n == 0) {
                const status = h.wait(&child);
                // With || and success, nothing is what the file holds.
                if (strict and status == 0) return .{ .name = name, .replacement = "-" };
                return null;
            }
            const head = h.arena.dupe(u8, buf[0..n]) catch return null;
            return .{ .name = name, .file = out, .child = child, .head = head, .replacement = "-" };
        }
        // The output names a file to read instead.
        var line: std.ArrayList(u8) = .empty;
        while (line.items.len < 65536) {
            const n = cli.readChunk(h.ctx.io, out, &buf) catch break;
            if (n == 0) break;
            line.appendSlice(h.arena, buf[0..n]) catch break;
        }
        _ = h.wait(&child);
        const end = std.mem.indexOfScalar(u8, line.items, '\n') orelse line.items.len;
        const path = line.items[0..end];
        if (path.len == 0) return null;
        const f = Io.Dir.cwd().openFile(h.ctx.io, path, .{}) catch return null;
        return .{ .name = name, .file = f, .owned = true, .replacement = path };
    }

    /// Read all of `s` to `sink`, and be done with its preprocessor.
    fn drain(h: *Host, s: *Source, gpa: std.mem.Allocator, out: *std.ArrayList(u8)) !void {
        try out.appendSlice(gpa, s.head);
        var buf: [65536]u8 = undefined;
        if (s.file) |f| while (true) {
            const n = try cli.readChunk(h.ctx.io, f, &buf);
            if (n == 0) break;
            try out.appendSlice(gpa, buf[0..n]);
        };
        h.done(s);
    }

    /// The input of `s` has been read.
    pub fn done(h: *Host, s: *Source) void {
        if (s.child) |*child| {
            _ = h.wait(child);
            s.child = null;
            s.file = null;
        } else if (s.owned) {
            if (s.file) |f| f.close(h.ctx.io);
            s.file = null;
            s.owned = false;
        }
    }

    /// LESSCLOSE for one source.
    pub fn postprocess(h: *Host, s: Source) void {
        const replacement = s.replacement orelse return;
        if (!h.allowed(.lessopen)) return;
        const t = h.get("LESSCLOSE") orelse return;
        const name = if (s.isStdin()) "-" else h.quoteFile(s.name) orelse return;
        const other = if (std.mem.eql(u8, replacement, "-")) "-" else h.quoteName(replacement) orelse return;
        const command = h.fill(t, &.{ name, other }, 0) orelse return;
        var child = h.spawn(command, .ignore, .inherit) orelse return;
        _ = h.wait(&child);
    }

    /// Every input is closed: less is leaving.
    pub fn close(h: *Host) void {
        if (h.closed) return;
        h.closed = true;
        for (h.sources.items) |s| h.postprocess(s);
    }

    // ----------------------------------------------------------------- tags

    pub const TagError = error{ NoTagsFile, NoSuchTag, OutOfMemory };

    /// The places the tags file gives for `name`.
    pub fn findTag(h: *Host, name: []const u8) TagError![]const Tag {
        const text = h.read(h.tags_file) orelse return error.NoTagsFile;
        var found: std.ArrayList(Tag) = .empty;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (line.len <= name.len or line[name.len] != '\t' or !std.mem.startsWith(u8, line, name)) continue;
            const rest = line[name.len + 1 ..];
            const tab = std.mem.indexOfScalar(u8, rest, '\t') orelse continue;
            var place = std.mem.trimEnd(u8, rest[tab + 1 ..], "\r");
            if (std.mem.indexOf(u8, place, ";\"")) |end| place = place[0..end];
            try found.append(h.arena, .{ .file = rest[0..tab], .place = place });
        }
        if (found.items.len == 0) return error.NoSuchTag;
        return found.items;
    }

    /// The line (from 1) of `text` that an ex command of a tags file finds: a
    /// line number, or /pattern/ with ^ and $ for the ends.
    fn tagLine(h: *Host, place: []const u8, text: []const u8) ?usize {
        if (std.fmt.parseInt(usize, place, 10)) |n| return n else |_| {}
        if (place.len < 2 or (place[0] != '/' and place[0] != '?')) return null;
        var p = place[1 .. place.len - 1];
        const from_start = std.mem.startsWith(u8, p, "^");
        if (from_start) p = p[1..];
        const to_end = std.mem.endsWith(u8, p, "$") and !std.mem.endsWith(u8, p, "\\$");
        if (to_end) p = p[0 .. p.len - 1];
        var want: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < p.len) : (i += 1) {
            if (p[i] == '\\' and i + 1 < p.len) i += 1;
            want.append(h.arena, p[i]) catch return null;
        }
        var lines = std.mem.splitScalar(u8, text, '\n');
        var n: usize = 1;
        while (lines.next()) |raw| : (n += 1) {
            const line = std.mem.trimEnd(u8, raw, "\r");
            const hit = if (from_start and to_end)
                std.mem.eql(u8, line, want.items)
            else if (from_start)
                std.mem.startsWith(u8, line, want.items)
            else if (to_end)
                std.mem.endsWith(u8, line, want.items)
            else
                std.mem.indexOf(u8, line, want.items) != null;
            if (hit) return n;
        }
        return null;
    }

    fn goToTag(h: *Host, pg: *pager.Pager) void {
        const tag = h.tags[h.tag_at];
        const at = for (h.sources.items, 0..) |s, i| {
            if (std.mem.eql(u8, s.name, tag.file)) break i;
        } else h.addSource(pg, tag.file) orelse {
            pg.message = "Cannot open the file of the tag";
            return;
        };
        if (at != pg.file and !pg.showFile(at)) return;
        const bytes = pg.linesBytes(0, std.math.maxInt(usize));
        if (h.tagLine(tag.place, bytes)) |n| pg.goToLine(n) else pg.message = "Tag not found";
        if (h.tags.len > 1) pg.note = std.fmt.bufPrint(&h.note, "(tag {d} of {d})", .{ h.tag_at + 1, h.tags.len }) catch "";
    }

    /// Open one more file and give it to the pager. Its index.
    fn addSource(h: *Host, pg: *pager.Pager, name: []const u8) ?usize {
        var s = h.preprocess(name) orelse plain: {
            const f = Io.Dir.cwd().openFile(h.ctx.io, name, .{}) catch return null;
            break :plain Source{ .name = name, .file = f, .owned = true };
        };
        var bytes: std.ArrayList(u8) = .empty;
        h.drain(&s, h.arena, &bytes) catch return null;
        h.sources.append(h.arena, s) catch return null;
        if (pg.files.items.len == 0) pg.files.append(pg.gpa, .{ .name = pg.name, .first = 0 }) catch return null;
        pg.addFile(name) catch return null;
        _ = pg.append(bytes.items) catch return null;
        return pg.files.items.len - 1;
    }

    // ------------------------------------------------- the prompt's language

    fn current(h: *Host, pg: *const pager.Pager) ?*Source {
        return if (pg.file < h.sources.items.len) &h.sources.items[pg.file] else null;
    }

    /// Expand a prompt string that goes to a shell (LESSEDIT and #): each
    /// file name in it escaped.
    fn expand(h: *Host, fmt: []const u8, pg: *pager.Pager, editor: []const u8, out: *std.ArrayList(u8)) !void {
        const name: []const u8 = if (h.current(pg)) |s| s.name else "-";
        const next: []const u8 = if (pg.file + 1 < h.sources.items.len) h.sources.items[pg.file + 1].name else "?";
        const quoted = h.shellName(name);
        try pg.expandPrompt(fmt, .{
            .editor = editor,
            .name = quoted,
            .quoted = quoted,
            .base = h.shellName(std.fs.path.basename(name)),
            .next = if (std.mem.eql(u8, next, "?")) "?" else h.shellName(next),
        }, h.arena, out);
    }

    /// Empty for a name that cannot be given to a shell.
    fn shellName(h: *Host, name: []const u8) []const u8 {
        return if (std.mem.eql(u8, name, "-")) "-" else h.quoteFile(name) orelse "";
    }

    /// The command of !, with % for the file's name and # for the name of the
    /// one before.
    fn shellWords(h: *Host, command: []const u8, pg: *pager.Pager) ?[]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < command.len) : (i += 1) {
            const c = command[i];
            if (c != '%' and c != '#') {
                out.append(h.arena, c) catch return null;
                continue;
            }
            if (i + 1 < command.len and command[i + 1] == c) {
                out.append(h.arena, c) catch return null;
                i += 1;
                continue;
            }
            const which: ?usize = if (c == '%') pg.file else pg.previous_file;
            const at = which orelse {
                out.append(h.arena, c) catch return null;
                continue;
            };
            if (at >= h.sources.items.len) continue;
            const s = h.sources.items[at];
            out.appendSlice(h.arena, if (s.isStdin()) "-" else h.quoteFile(s.name) orelse return null) catch return null;
        }
        return out.items;
    }

    // ------------------------------------------------------------ requests

    /// What Ctrl-C does while another program has the terminal: it is that
    /// program's, not less's.
    const Quiet = struct {
        old: if (is_win) void else [3]std.posix.Sigaction = undefined,
        const sigs = if (is_win) .{} else [3]std.posix.SIG{ .INT, .QUIT, .PIPE };

        /// After the program has been started, so that it does not inherit this.
        fn start() Quiet {
            var q: Quiet = .{};
            if (comptime !is_win) for (sigs, 0..) |sig, i| {
                const ignore: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.IGN }, .mask = std.posix.sigemptyset(), .flags = 0 };
                std.posix.sigaction(sig, &ignore, &q.old[i]);
            };
            return q;
        }

        fn stop(q: *const Quiet) void {
            if (comptime !is_win) for (sigs, 0..) |sig, i| std.posix.sigaction(sig, &q.old[i], null);
        }
    };

    /// Run `command` on the terminal, with `input` for its standard input when
    /// there is some, then say `done_text` and wait.
    fn runOnTerminal(h: *Host, ui: *pager_ui.Ui, command: ?[]const u8, input: ?[]const u8, done_text: ?[]const u8) void {
        const lent = ui.lend() orelse {
            ui.pg.message = "Command not available";
            return;
        };
        var typed: ?u8 = null;
        const tty: std.process.SpawnOptions.StdIo = .{ .file = .{ .handle = ui.tty.?.handle, .flags = .{ .nonblocking = false } } };
        if (h.spawn(command, if (input != null) .pipe else tty, .inherit)) |started| {
            var child = started;
            const quiet = Quiet.start();
            if (input) |bytes| if (child.stdin) |f| {
                // A program need not read it all.
                f.writeStreamingAll(h.ctx.io, bytes) catch {};
                f.close(h.ctx.io);
                child.stdin = null;
            };
            _ = h.wait(&child);
            quiet.stop();
            if (done_text) |text| typed = ui.pause(lent, text);
        } else typed = ui.pause(lent, "Cannot run the shell  (press RETURN)");
        ui.takeBack(lent);
        // The prompt names the file again, as when it was first shown.
        ui.pg.greeted = false;
        if (typed) |b| _ = ui.parser.feed(b);
    }

    fn edit(h: *Host, ui: *pager_ui.Ui) void {
        const pg = &ui.pg;
        const src = h.current(pg) orelse return;
        if (src.isStdin()) {
            pg.message = "Cannot edit standard input";
            return;
        }
        if (!pg.eof) {
            pg.message = "The file is still being read";
            return;
        }
        if (h.quoteFile(src.name) == null) {
            pg.message = "Cannot give this file name to a command";
            return;
        }
        var editor = h.get("VISUAL") orelse "";
        if (editor.len == 0) editor = h.get("EDITOR") orelse "";
        if (editor.len == 0) editor = "vi";
        var command: std.ArrayList(u8) = .empty;
        h.expand(h.get("LESSEDIT") orelse "%E ?lm+%lm. %g", pg, editor, &command) catch return;
        if (src.replacement != null) {
            const lent = ui.lend() orelse return;
            _ = ui.pause(lent, "WARNING: This file was viewed via LESSOPEN  (press RETURN)");
            ui.takeBack(lent);
        }
        h.runOnTerminal(ui, command.items, null, null);
        // Show what the file holds now.
        var again = h.preprocess(src.name) orelse plain: {
            const f = Io.Dir.cwd().openFile(h.ctx.io, src.name, .{}) catch return;
            break :plain Source{ .name = src.name, .file = f, .owned = true };
        };
        var bytes: std.ArrayList(u8) = .empty;
        h.drain(&again, h.arena, &bytes) catch return;
        h.postprocess(src.*);
        src.* = again;
        pg.replaceFile(bytes.items) catch {};
    }

    // ------------------------------------------------------- :e and s

    /// A leading ~ is the home directory.
    fn homed(h: *Host, path: []const u8) []const u8 {
        if (path.len == 0 or path[0] != '~' or (path.len > 1 and path[1] != '/')) return path;
        const home = h.get("HOME") orelse return path;
        return std.mem.concat(h.arena, u8, &.{ home, path[1..] }) catch path;
    }

    /// The names on the line typed after :e. Blanks separate them unless in
    /// double quotes or after a backslash; % is the shown file and # the one
    /// before it, %% and ## the characters themselves. No shell is asked.
    fn names(h: *Host, pg: *pager.Pager, text: []const u8) ![]const []const u8 {
        var list: std.ArrayList([]const u8) = .empty;
        var word: std.ArrayList(u8) = .empty;
        var quoted = false;
        var i: usize = 0;
        while (i <= text.len) : (i += 1) {
            if (i == text.len or (!quoted and (text[i] == ' ' or text[i] == '\t'))) {
                if (word.items.len > 0) try list.append(h.arena, h.homed(word.items));
                word = .empty;
                continue;
            }
            const c = text[i];
            if (c == '"') {
                quoted = !quoted;
            } else if (c == '\\' and i + 1 < text.len) {
                i += 1;
                try word.append(h.arena, text[i]);
            } else if (c == '%' or c == '#') {
                if (i + 1 < text.len and text[i + 1] == c) {
                    i += 1;
                    try word.append(h.arena, c);
                } else {
                    const which: ?usize = if (c == '%') pg.file else pg.previous_file;
                    if (which) |w| if (w < h.sources.items.len) try word.appendSlice(h.arena, h.sources.items[w].name);
                }
            } else try word.append(h.arena, c);
        }
        return list.items;
    }

    fn say(h: *Host, pg: *pager.Pager, comptime format: []const u8, args: anytype) void {
        pg.message = std.fmt.allocPrint(h.arena, format, args) catch "Out of memory";
    }

    /// :e. The files go after the shown one, and the first is shown.
    fn examine(h: *Host, pg: *pager.Pager, text: []const u8) void {
        // Text that is still coming belongs to the last file of the list.
        if (!pg.eof) {
            pg.message = "The file is still being read";
            return;
        }
        const list = h.names(pg, text) catch return;
        if (list.len == 0) return;
        var first: ?usize = null;
        for (list) |name| {
            const at = for (h.sources.items, 0..) |s, k| {
                if (std.mem.eql(u8, s.name, name)) break k;
            } else h.insertSource(pg, name) orelse continue;
            // The next one goes after this one.
            if (at != pg.file and !pg.showFile(at)) continue;
            if (first == null) first = at;
        }
        if (first) |at| {
            if (at != pg.file) _ = pg.showFile(at);
            pg.greeted = false;
        }
    }

    /// Open `name`, read it and put it after the shown file. Its index; null,
    /// with the reason in the pager's message, when that cannot be done.
    fn insertSource(h: *Host, pg: *pager.Pager, name: []const u8) ?usize {
        var s = h.preprocess(name) orelse plain: {
            const st = Io.Dir.cwd().statFile(h.ctx.io, name, .{}) catch |e| {
                h.say(pg, "{s}: {s}", .{ name, cli.errText(e) });
                return null;
            };
            // (Reading a device or a pipe might never end.)
            if (st.kind != .file) {
                h.say(pg, "{s} {s}", .{ name, if (st.kind == .directory) "is a directory" else "is not a regular file" });
                return null;
            }
            const f = Io.Dir.cwd().openFile(h.ctx.io, name, .{}) catch |e| {
                h.say(pg, "{s}: {s}", .{ name, cli.errText(e) });
                return null;
            };
            break :plain Source{ .name = name, .file = f, .owned = true };
        };
        var bytes: std.ArrayList(u8) = .empty;
        defer bytes.deinit(h.ctx.gpa);
        h.sources.ensureUnusedCapacity(h.arena, 1) catch return null;
        h.drain(&s, h.ctx.gpa, &bytes) catch |e| {
            h.done(&s);
            h.say(pg, "{s}: {s}", .{ name, cli.errText(e) });
            return null;
        };
        pg.insertFile(name, bytes.items) catch {
            pg.message = "Out of memory";
            return null;
        };
        h.sources.insertAssumeCapacity(pg.file, s);
        return pg.file;
    }

    /// Tab after :e: the last word of the line becomes each name that starts
    /// with it in turn, then what was typed again.
    fn complete(h: *Host, pg: *pager.Pager) void {
        const line = pg.input.items;
        if (h.completions.len > 0 and std.mem.eql(u8, line, h.completion_shown)) {
            h.completion_at = (h.completion_at + 1) % (h.completions.len + 1);
        } else {
            h.completion_typed = h.arena.dupe(u8, line) catch return;
            h.completions = h.matches(h.completion_typed) catch return;
            h.completion_at = 0;
            if (h.completions.len == 0) return;
        }
        h.completion_shown = if (h.completion_at < h.completions.len) h.completions[h.completion_at] else h.completion_typed;
        pg.input.clearRetainingCapacity();
        pg.input.appendSlice(pg.gpa, h.completion_shown) catch {};
    }

    /// The whole lines that completing `line` can give, sorted.
    fn matches(h: *Host, line: []const u8) ![]const []const u8 {
        // Where the last word starts, and the name it stands for so far.
        var start: usize = 0;
        var word: std.ArrayList(u8) = .empty;
        var quoted = false;
        var i: usize = 0;
        while (i < line.len) : (i += 1) {
            if (line[i] == '"') {
                quoted = !quoted;
            } else if (line[i] == '\\' and i + 1 < line.len) {
                i += 1;
                try word.append(h.arena, line[i]);
            } else if (!quoted and line[i] == ' ') {
                word.clearRetainingCapacity();
                start = i + 1;
            } else try word.append(h.arena, line[i]);
        }
        const typed = word.items;
        const slash = std.mem.lastIndexOfScalar(u8, typed, '/');
        const dir_typed = if (slash) |k| typed[0 .. k + 1] else "";
        const prefix = typed[dir_typed.len..];
        var dir = Io.Dir.cwd().openDir(h.ctx.io, if (dir_typed.len == 0) "." else h.homed(dir_typed), .{ .iterate = true }) catch return &.{};
        defer dir.close(h.ctx.io);
        var found: std.ArrayList([]const u8) = .empty;
        var it = dir.iterate();
        while (it.next(h.ctx.io) catch null) |entry| {
            if (!std.mem.startsWith(u8, entry.name, prefix)) continue;
            if (entry.name[0] == '.' and (prefix.len == 0 or prefix[0] != '.')) continue;
            // Written so that `names` reads the name back.
            var out: std.ArrayList(u8) = .empty;
            try out.appendSlice(h.arena, line[0..start]);
            for ([_][]const u8{ dir_typed, entry.name }) |part| for (part) |c| {
                if (std.mem.indexOfScalar(u8, " \t\"\\%#", c) != null) try out.append(h.arena, '\\');
                try out.append(h.arena, c);
            };
            if (entry.kind == .directory) try out.append(h.arena, '/');
            try found.append(h.arena, out.items);
        }
        std.mem.sort([]const u8, found.items, {}, struct {
            fn less(_: void, a: []const u8, b: []const u8) bool {
                return std.mem.lessThan(u8, a, b);
            }
        }.less);
        return found.items;
    }

    /// s: keep a copy of standard input, what is here and what still comes.
    fn save(h: *Host, ui: *pager_ui.Ui, text: []const u8) void {
        const pg = &ui.pg;
        const src = h.current(pg) orelse return;
        if (!src.isStdin()) {
            pg.message = "Input is not a pipe";
            return;
        }
        if (ui.log != null) {
            pg.message = "Log file is already in use";
            return;
        }
        var path = std.mem.trim(u8, text, " \t");
        if (path.len >= 2 and path[0] == '"' and path[path.len - 1] == '"') path = path[1 .. path.len - 1];
        if (path.len == 0) {
            pg.message = "No log file";
            return;
        }
        h.save_path = h.homed(h.arena.dupe(u8, path) catch return);
        // Never over a file that is there without asking.
        const f = Io.Dir.cwd().createFile(h.ctx.io, h.save_path, .{ .exclusive = true }) catch |e| switch (e) {
            error.PathAlreadyExists => {
                const st = Io.Dir.cwd().statFile(h.ctx.io, h.save_path, .{}) catch null;
                if (st != null and st.?.kind == .directory) {
                    h.say(pg, "{s} is a directory", .{h.save_path});
                    return;
                }
                h.question = std.fmt.allocPrint(h.arena, "Warning: \"{f}\" exists; Overwrite, Append, Don't log, or Quit? ", .{cli.Visible{ .name = h.save_path }}) catch return;
                pg.ask(h.question);
                return;
            },
            else => {
                h.say(pg, "Cannot write to \"{s}\": {s}", .{ h.save_path, cli.errText(e) });
                return;
            },
        };
        h.startLog(ui, f);
    }

    fn answer(h: *Host, ui: *pager_ui.Ui, key: u8) void {
        const f = switch (key) {
            'o', 'O' => Io.Dir.cwd().createFile(h.ctx.io, h.save_path, .{}),
            'a', 'A' => sys.openAppend(h.save_path),
            'd', 'D' => return,
            else => return ui.pg.ask(h.question),
        } catch |e| {
            h.say(&ui.pg, "Cannot write to \"{s}\": {s}", .{ h.save_path, cli.errText(e) });
            return;
        };
        h.startLog(ui, f);
    }

    fn startLog(h: *Host, ui: *pager_ui.Ui, f: Io.File) void {
        const pg = &ui.pg;
        f.writeStreamingAll(h.ctx.io, pg.linesBytes(0, std.math.maxInt(usize))) catch |e| {
            h.say(pg, "Cannot write to \"{s}\": {s}", .{ h.save_path, cli.errText(e) });
            f.close(h.ctx.io);
            return;
        };
        ui.log = f;
        if (!pg.eof) pg.message = "Saving; what still arrives is added until less quits";
    }

    fn serve(context: *anyopaque, ui: *pager_ui.Ui) void {
        const h: *Host = @ptrCast(@alignCast(context));
        const pg = &ui.pg;
        const request = pg.request orelse return;
        const feature: Feature = switch (request) {
            .edit => .edit,
            .shell => .shell,
            .pipe => .pipe,
            .tag, .tag_step => .tags,
            .examine => .examine,
            .complete => .glob,
            .save, .answer => .logfile,
        };
        if (!h.allowed(feature)) {
            pg.message = "Command not available";
            return;
        }
        switch (request) {
            .edit => h.edit(ui),
            .shell => |s| {
                var command: ?[]const u8 = null;
                if (s.command.len > 0) {
                    if (s.prompt_style) {
                        var out: std.ArrayList(u8) = .empty;
                        h.expand(s.command, pg, "", &out) catch return;
                        command = out.items;
                    } else command = h.shellWords(s.command, pg) orelse {
                        pg.message = "Cannot give this file name to a command";
                        return;
                    };
                }
                h.runOnTerminal(ui, command, null, if (s.prompt_style) "#done  (press RETURN)" else "!done  (press RETURN)");
            },
            .pipe => |s| if (s.command.len > 0) {
                // A copy: the lines could move while the program runs.
                const bytes = h.arena.dupe(u8, pg.linesBytes(s.from, s.to)) catch return;
                h.runOnTerminal(ui, s.command, bytes, "|done  (press RETURN)");
            },
            .tag => |name| {
                if (!pg.eof) {
                    pg.message = "The file is still being read";
                    return;
                }
                h.tags = h.findTag(h.arena.dupe(u8, name) catch return) catch |e| {
                    pg.message = switch (e) {
                        error.NoTagsFile => "No tags file",
                        error.NoSuchTag => "No such tag in tags file",
                        error.OutOfMemory => "Out of memory",
                    };
                    return;
                };
                h.tag_at = 0;
                h.goToTag(pg);
            },
            .examine => |text| h.examine(pg, h.arena.dupe(u8, text) catch return),
            .complete => h.complete(pg),
            .save => |text| h.save(ui, text),
            .answer => |key| h.answer(ui, key),
            .tag_step => |n| {
                const to = @as(isize, @intCast(h.tag_at)) +| n;
                if (h.tags.len == 0 or to < 0 or to >= h.tags.len) {
                    pg.message = if (n > 0) "No next tag" else "No previous tag";
                    return;
                }
                h.tag_at = @intCast(to);
                h.goToTag(pg);
            },
        }
    }

    fn closing(context: *anyopaque) void {
        const h: *Host = @ptrCast(@alignCast(context));
        h.close();
    }

    pub fn hook(h: *Host) pager_ui.Host {
        return .{ .context = h, .serve = serve, .closing = closing };
    }
};

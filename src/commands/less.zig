// SPDX-License-Identifier: GPL-3.0-or-later
//! less — page a file or a stream on the terminal. Reference: less(1) (GNU
//! less 668 on the development machine) for options and keys.
//!
//! The model and drawing are in src/lib/pager.zig, the terminal and threads in
//! src/pager_ui.zig. This wrapper reads the inputs and feeds them to the
//! pager as they arrive, so a pipe can be scrolled while it still fills. When
//! standard output is not a terminal it copies its input like cat.

const std = @import("std");
const Io = std.Io;
const cli = @import("../cli.zig");
const getopt = @import("../getopt.zig");
const pager_ui = @import("../pager_ui.zig");
const pager = @import("../lib/pager.zig");
const sys = @import("../sys.zig");
const lesshost = @import("../lesshost.zig");

const help_text = @embedFile("../help/less.txt");

/// Options that take a value, and those only recognised.
const short_spec = "aAb:BcCdD:eEfFgGh:iIj:Jk:KLmMnNo:O:p:P:qQrRsSt:T:uUVwWx:Xy:z:~#:\"?";

const longs = [_]getopt.Long{
    .{ .name = "search-skip-screen", .id = 'a' },
    .{ .name = "SEARCH-SKIP-SCREEN", .id = 'A' },
    .{ .name = "buffers", .arg = .required, .id = 'b' },
    .{ .name = "auto-buffers", .id = 'B' },
    .{ .name = "clear-screen", .id = 'c' },
    .{ .name = "CLEAR-SCREEN", .id = 'C' },
    .{ .name = "dumb", .id = 'd' },
    .{ .name = "color", .arg = .required, .id = 'D' },
    .{ .name = "quit-at-eof", .id = 'e' },
    .{ .name = "QUIT-AT-EOF", .id = 'E' },
    .{ .name = "force", .id = 'f' },
    .{ .name = "quit-if-one-screen", .id = 'F' },
    .{ .name = "hilite-search", .id = 'g' },
    .{ .name = "HILITE-SEARCH", .id = 'G' },
    .{ .name = "max-back-scroll", .arg = .required, .id = 'h' },
    .{ .name = "ignore-case", .id = 'i' },
    .{ .name = "IGNORE-CASE", .id = 'I' },
    .{ .name = "jump-target", .arg = .required, .id = 'j' },
    .{ .name = "status-column", .id = 'J' },
    .{ .name = "lesskey-file", .arg = .required, .id = 'k' },
    .{ .name = "quit-on-intr", .id = 'K' },
    .{ .name = "no-lessopen", .id = 'L' },
    .{ .name = "long-prompt", .id = 'm' },
    .{ .name = "LONG-PROMPT", .id = 'M' },
    .{ .name = "line-numbers", .id = 'n' },
    .{ .name = "LINE-NUMBERS", .id = 'N' },
    .{ .name = "log-file", .arg = .required, .id = 'o' },
    .{ .name = "LOG-FILE", .arg = .required, .id = 'O' },
    .{ .name = "pattern", .arg = .required, .id = 'p' },
    .{ .name = "prompt", .arg = .required, .id = 'P' },
    .{ .name = "quiet", .id = 'q' },
    .{ .name = "silent", .id = 'q' },
    .{ .name = "QUIET", .id = 'Q' },
    .{ .name = "SILENT", .id = 'Q' },
    .{ .name = "raw-control-chars", .id = 'r' },
    .{ .name = "RAW-CONTROL-CHARS", .id = 'R' },
    .{ .name = "squeeze-blank-lines", .id = 's' },
    .{ .name = "chop-long-lines", .id = 'S' },
    .{ .name = "tag", .arg = .required, .id = 't' },
    .{ .name = "tag-file", .arg = .required, .id = 'T' },
    .{ .name = "underline-special", .id = 'u' },
    .{ .name = "UNDERLINE-SPECIAL", .id = 'U' },
    .{ .name = "hilite-unread", .id = 'w' },
    .{ .name = "HILITE-UNREAD", .id = 'W' },
    .{ .name = "tabs", .arg = .required, .id = 'x' },
    .{ .name = "no-init", .id = 'X' },
    .{ .name = "max-forw-scroll", .arg = .required, .id = 'y' },
    .{ .name = "window", .arg = .required, .id = 'z' },
    .{ .name = "tilde", .id = '~' },
    .{ .name = "shift", .arg = .required, .id = '#' },
    .{ .name = "quotes", .arg = .required, .id = '"' },
    .{ .name = "mouse", .id = 1100 },
    .{ .name = "MOUSE", .id = 1100 },
    .{ .name = "wheel-lines", .arg = .required, .id = 1101 },
    .{ .name = "use-color", .id = 1107 },
    .{ .name = "incsearch", .id = 1103 },
    .{ .name = "follow-name", .id = 1104 },
    .{ .name = "header", .arg = .required, .id = 1105 },
    .{ .name = "wordwrap", .id = 1106 },
    .{ .name = "no-histdups", .id = 1102 },
    .{ .name = "save-marks", .id = 1102 },
    .{ .name = "no-keypad", .id = 1102 },
    .{ .name = "redraw-on-quit", .id = 1102 },
    .{ .name = "exit-follow-on-close", .id = 1102 },
    .{ .name = "show-preproc-errors", .id = 1102 },
    .{ .name = "no-search-headers", .id = 1102 },
    .{ .name = "no-search-header-lines", .id = 1102 },
    .{ .name = "no-search-header-columns", .id = 1102 },
    .{ .name = "no-number-headers", .id = 1102 },
    .{ .name = "file-size", .id = 1102 },
    .{ .name = "status-line", .id = 1102 },
    .{ .name = "proc-backspace", .id = 1102 },
    .{ .name = "PROC-BACKSPACE", .id = 1102 },
    .{ .name = "proc-return", .id = 1102 },
    .{ .name = "PROC-RETURN", .id = 1102 },
    .{ .name = "proc-tab", .id = 1102 },
    .{ .name = "PROC-TAB", .id = 1102 },
    .{ .name = "no-vbell", .id = 1102 },
    .{ .name = "old-bot", .id = 1102 },
    .{ .name = "use-backslash", .id = 1102 },
    .{ .name = "intr", .arg = .required, .id = 1102 },
    .{ .name = "modelines", .arg = .required, .id = 1102 },
    .{ .name = "rscroll", .arg = .required, .id = 1102 },
    .{ .name = "line-num-width", .arg = .required, .id = 1102 },
    .{ .name = "match-shift", .arg = .required, .id = 1102 },
    .{ .name = "search-options", .arg = .required, .id = 1102 },
    .{ .name = "status-col-width", .arg = .required, .id = 1102 },
    .{ .name = "lesskey-content", .arg = .required, .id = 1109 },
    .{ .name = "lesskey-src", .arg = .required, .id = 1108 },
};

const Settings = struct {
    opts: pager_ui.Options = .{},
    quit_if_one: bool = false,
    follow_name: bool = false,
    log: ?[]const u8 = null,
    overwrite_log: bool = false,
    /// -f: read directories and special files too.
    force: bool = false,
    use_color: bool = false,
    /// Rows to leave when -z is negative.
    window_short: usize = 0,
    host: *lesshost.Host,
    /// -t.
    tag: ?[]const u8 = null,
};

/// Apply one option. Null to go on, or the exit status.
fn option(ctx: cli.Context, set: *Settings, commands: *std.ArrayList([]const u8), arena: std.mem.Allocator, id: u32, value: ?[]const u8) ?u8 {
    const o = &set.opts;
    switch (id) {
        'a', 'A' => o.search_skips_screen = true,
        'e' => o.quit_at_end = .second,
        'E' => o.quit_at_end = .first,
        'F' => set.quit_if_one = true,
        'f' => set.force = true,
        // Key files are not read; one that cannot be is still reported.
        'k' => if (set.host.allowed(.lesskey)) {
            // A compiled file, of the old lesskey program; not read.
            if (Io.Dir.cwd().openFile(ctx.io, value.?, .{})) |f| {
                f.close(ctx.io);
            } else |_| cli.writeStderr(ctx, "Cannot use lesskey file \"{f}\"", .{cli.Visible{ .name = value.? }});
        },
        1108 => set.host.keysFrom(value.?, null),
        1109 => set.host.keysFrom(null, value.?),
        'L' => set.host.no_lessopen = true,
        1107 => set.use_color = true,
        // Colours cannot be chosen; a choice less would refuse still is.
        'D' => if (value.?.len > 0) switch (value.?[0]) {
            'd', 'k', 's', 'u', 'n' => {},
            'B', 'C', 'E', 'H', 'M', 'N', 'P', 'R', 'S', 'W', 'A', '1'...'5' => if (!set.use_color) cli.writeStderr(ctx, "Set --use-color before changing colors", .{}),
            else => |c| cli.writeStderr(ctx, "Invalid color specifier '{c}'", .{c}),
        },
        'g' => o.highlight = .last,
        'G' => o.highlight = .none,
        'i' => o.case = .smart,
        'I' => o.case = .ignore,
        'j' => if (std.mem.startsWith(u8, value.?, ".")) {
            o.target_fraction = std.fmt.parseFloat(f32, value.?) catch return badNumber(ctx, 'j', value.?);
        } else {
            o.target_line = std.fmt.parseInt(isize, value.?, 10) catch return badNumber(ctx, 'j', value.?);
        },
        'J' => o.status_column = true,
        'P' => {
            // -P[smMh=w]STRING; a $ ends it.
            var text = value.?[0 .. std.mem.indexOfScalar(u8, value.?, '$') orelse value.?.len];
            const kind: u8 = if (text.len > 0 and std.mem.indexOfScalar(u8, "smMh=w", text[0]) != null) text[0] else 's';
            if (text.len > 0 and text[0] == kind) text = text[1..];
            const kept = arena.dupe(u8, text) catch return 1;
            switch (kind) {
                's' => o.prompts.short = kept,
                'm' => o.prompts.medium = kept,
                'M' => o.prompts.long = kept,
                '=' => o.prompts.equals = kept,
                'w' => o.prompts.waiting = kept,
                // The help here is one line, with no prompt of its own.
                else => {},
            }
        },
        'm' => o.prompt = .medium,
        'M' => o.prompt = .long,
        'N' => o.numbers = true,
        'o', 'O' => if (!set.host.allowed(.logfile)) {
            cli.writeStderr(ctx, "log file support is not available", .{});
        } else {
            set.log = value.?;
            set.overwrite_log = id == 'O';
        },
        'p' => commands.append(arena, std.fmt.allocPrint(arena, "/{s}", .{value.?}) catch return 1) catch return 1,
        'r', 'R' => o.raw = true,
        's' => o.squeeze = true,
        'S' => o.chop = true,
        't' => set.tag = arena.dupe(u8, value.?) catch return 1,
        'T' => set.host.tags_file = arena.dupe(u8, value.?) catch return 1,
        'U' => o.show_backspaces = true,
        'V' => return if (cli.printVersion(ctx)) 0 else 1,
        '?' => return if (cli.writeStdout(ctx.io, help_text)) 0 else 1,
        'w', 'W' => o.show_unread = true,
        'x' => {
            // "8", or the first stop of a list such as "9,17".
            const first = value.?[0 .. std.mem.indexOfScalar(u8, value.?, ',') orelse value.?.len];
            const n = std.fmt.parseInt(usize, first, 10) catch return badNumber(ctx, 'x', value.?);
            o.tab_width = if (n == 0 or n > 4096) 8 else n;
        },
        'X' => o.keep_screen = true,
        'z' => {
            const n = std.fmt.parseInt(isize, value.?, 10) catch return badNumber(ctx, 'z', value.?);
            if (n < 0) set.window_short = @abs(n) else o.window = @intCast(n);
        },
        '~' => o.no_tilde = true,
        '#' => o.shift_columns = std.fmt.parseInt(usize, value.?, 10) catch return badNumber(ctx, '#', value.?),
        1100 => o.mouse = true,
        1101 => o.wheel_lines = std.fmt.parseInt(usize, value.?, 10) catch return badNumber(ctx, 'w', value.?),
        1103 => o.incremental = true,
        1104 => set.follow_name = true,
        1105 => {
            // LINES[,COLUMNS]; columns are not kept.
            const first = value.?[0 .. std.mem.indexOfScalar(u8, value.?, ',') orelse value.?.len];
            o.header = if (first.len == 0) 0 else std.fmt.parseInt(usize, first, 10) catch return badNumber(ctx, 'H', value.?);
        },
        1106 => o.word_wrap = true,
        getopt.help_id => return if (cli.writeStdout(ctx.io, help_text)) 0 else 1,
        getopt.version_id => return if (cli.printVersion(ctx)) 0 else 1,
        // Accepted for compatibility, no effect here.
        else => {},
    }
    return null;
}

fn badNumber(ctx: cli.Context, letter: u8, value: []const u8) u8 {
    cli.warn(ctx, "option -{c}: invalid number {f}", .{ letter, cli.quoteNameA(ctx, value) });
    return 1;
}

/// Where the string of -P starts in a word of LESS: after `P`, among option
/// letters that take no value. The offset of the string; `--prompt=` too.
fn promptStart(word: []const u8) ?usize {
    if (std.mem.startsWith(u8, word, "--prompt=")) return "--prompt=".len;
    var i: usize = @intFromBool(std.mem.startsWith(u8, word, "-"));
    while (i < word.len) : (i += 1) {
        if (word[i] == 'P') return i + 1;
        if (std.mem.indexOfScalar(u8, "aAcCdeEfFgGiIJKLmMnNqQrRsSuUVwWX~", word[i]) == null) break;
    }
    return null;
}

/// The LESS variable holds options, with or without their dash, and +commands.
fn environmentOptions(ctx: cli.Context, set: *Settings, commands: *std.ArrayList([]const u8), arena: std.mem.Allocator) void {
    const text = set.host.get("LESS") orelse return;
    var words: std.ArrayList([:0]const u8) = .empty;
    var it = std.mem.tokenizeAny(u8, text, " \t$");
    while (it.next()) |found| {
        var word = found;
        // A prompt string holds blanks: it runs to the next $.
        if (promptStart(word)) |at| {
            const from = it.index - word.len + at;
            const end = std.mem.indexOfScalarPos(u8, text, from, '$') orelse text.len;
            it.index = end;
            // The options before the P.
            const flags = if (std.mem.startsWith(u8, word, "--")) "" else word[0 .. at - 1];
            if (flags.len > 0 and !std.mem.eql(u8, flags, "-")) {
                words.append(arena, std.fmt.allocPrintSentinel(arena, "{s}{s}", .{ if (flags[0] == '-') "" else "-", flags }, 0) catch return) catch return;
            }
            const value = text[from..end];
            words.append(arena, std.fmt.allocPrintSentinel(arena, "-P{s}", .{value}, 0) catch return) catch return;
            continue;
        }
        if (word[0] == '+') {
            commands.append(arena, std.mem.trimStart(u8, word, "+")) catch return;
            continue;
        }
        const with_dash = std.fmt.allocPrintSentinel(arena, "{s}{s}", .{ if (word[0] == '-') "" else "-", word }, 0);
        words.append(arena, with_dash catch return) catch return;
    }
    var cur = ctx;
    cur.args = words.items;
    var p = getopt.Parser.init(cur, short_spec, &longs);
    defer p.deinit();
    while (true) switch (p.next()) {
        .done, .bad => return,
        .opt => |o| _ = option(ctx, set, commands, arena, o.id, if (o.arg) |a| arena.dupe(u8, a) catch return else null),
    };
}

pub fn main(ctx: cli.Context) u8 {
    var arena_state = std.heap.ArenaAllocator.init(ctx.gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // (Not freed: the pager's key thread may be using it when less leaves.)
    const host = std.heap.page_allocator.create(lesshost.Host) catch return oom(ctx);
    host.* = .{ .ctx = ctx, .arena = arena };
    host.loadKeys();
    var set: Settings = .{ .host = host };
    var commands: std.ArrayList([]const u8) = .empty;
    environmentOptions(ctx, &set, &commands, arena);

    var p = getopt.Parser.init(ctx, short_spec, &longs);
    defer p.deinit();
    while (true) switch (p.next()) {
        .done => break,
        .bad => return 1,
        .opt => |o| if (option(ctx, &set, &commands, arena, o.id, o.arg)) |status| return status,
    };
    // Operands starting with + are commands.
    var files: std.ArrayList([]const u8) = .empty;
    for (p.operands.items) |operand| {
        if (operand.len > 1 and operand[0] == '+') {
            commands.append(arena, std.mem.trimStart(u8, operand, "+")) catch return oom(ctx);
        } else files.append(arena, operand) catch return oom(ctx);
    }
    var opts = set.opts;
    const quit_if_one = set.quit_if_one;

    const tty_out = Io.File.stdout().isTty(ctx.io) catch false;
    var names = files.items;
    const stdin_only = [_][]const u8{"-"};
    // -t: the file of the tag comes first. Off a terminal tags are not used.
    var tag: ?[]const u8 = null;
    if (set.tag) |name| if (tty_out and host.allowed(.tags)) {
        const found = host.findTag(name) catch |e| {
            cli.writeStderr(ctx, "{s}", .{switch (e) {
                error.NoTagsFile => "No tags file",
                error.NoSuchTag => "No such tag in tags file",
                error.OutOfMemory => "out of memory",
            }});
            return 1;
        };
        var with: std.ArrayList([]const u8) = .empty;
        with.append(arena, found[0].file) catch return oom(ctx);
        for (files.items) |f| if (!std.mem.eql(u8, f, found[0].file)) with.append(arena, f) catch return oom(ctx);
        names = with.items;
        tag = name;
    };
    if (names.len == 0) {
        if (Io.File.stdin().isTty(ctx.io) catch false) {
            cli.writeStderr(ctx, "Missing filename (\"less --help\" for help)", .{});
            return 1;
        }
        names = @constCast(&stdin_only);
    }
    if (!tty_out) return passThrough(ctx, host, names, set.force);

    // Open every input first, so a missing file is reported before the screen
    // is taken over.
    const inputs = &host.sources;
    defer {
        for (inputs.items) |*i| host.done(i);
        host.close();
    }
    var status: u8 = 0;
    for (names) |name| {
        if (host.preprocess(name)) |source| {
            inputs.append(arena, source) catch return oom(ctx);
            continue;
        }
        if (std.mem.eql(u8, name, "-")) {
            inputs.append(arena, .{ .name = name, .file = Io.File.stdin() }) catch return oom(ctx);
            continue;
        }
        const f = Io.Dir.cwd().openFile(ctx.io, name, .{}) catch |e| {
            cli.warn(ctx, "{f}: {s}", .{ cli.Visible{ .name = name }, cli.errText(e) });
            status = 1;
            continue;
        };
        inputs.append(arena, .{ .name = name, .file = f, .owned = true }) catch return oom(ctx);
    }
    if (inputs.items.len == 0) return 1;

    // -o keeps a copy of what is read from a pipe.
    var log: ?Io.File = null;
    defer if (log) |f| f.close(ctx.io);
    if (set.log) |path| {
        if (!inputs.items[0].isStdin()) {
            // Only a pipe is logged.
        } else if (Io.Dir.cwd().createFile(ctx.io, path, .{ .exclusive = !set.overwrite_log })) |f| {
            log = f;
        } else |e| cli.warn(ctx, "{f}: {s}; not logging", .{ cli.Visible{ .name = path }, cli.errText(e) });
    }

    if (set.window_short > 0) {
        if (sys.Tty.outputSize()) |size| opts.window = size.rows -| set.window_short;
    }
    // +F starts at once, as the input may never end.
    var later: std.ArrayList([]const u8) = .empty;
    var follow = false;
    for (commands.items) |c| {
        if (std.mem.eql(u8, c, "F")) follow = true else later.append(arena, c) catch return oom(ctx);
    }

    opts.host_commands = true;
    const first_name = shownName(inputs.items[0]);
    const ui = if (tty_out) pager_ui.Ui.start(ctx.gpa, ctx.io, opts, first_name, quit_if_one) else null;
    if (ui == null) return copyAll(ctx, host, inputs.items, status, !opts.raw, log);
    defer ui.?.deinit();
    ui.?.host = host.hook();
    ui.?.bindings = host.bindings();
    ui.?.log = log;
    if (tag) |name| ui.?.start_request = .{ .tag = name };
    if (follow) ui.?.run("F");

    var unread: ?struct { name: []const u8, err: anyerror } = null;
    var buf: [65536]u8 = undefined;
    feed: for (inputs.items) |*in| {
        if (inputs.items.len > 1) ui.?.beginFile(shownName(in.*));
        ui.?.log_input = in.isStdin();
        if (in.head.len > 0) ui.?.feed(in.head) catch break :feed;
        if (in.file) |file| while (true) {
            const n = cli.readChunk(ctx.io, file, &buf) catch |e| {
                // (Said after the pager has gone: it has the screen.)
                if (unread == null) unread = .{ .name = in.name, .err = e };
                status = 1;
                break;
            };
            if (n == 0) break;
            ui.?.feed(buf[0..n]) catch break :feed;
        };
    }
    // A file can still grow (a log being written): F then reads what is
    // added to the last one.
    const final = &inputs.items[inputs.items.len - 1];
    const regular = if (final.replacement != null or final.file == null) false else if (final.file.?.stat(ctx.io)) |st| st.kind == .file else |_| false;
    const by_name: ?[]const u8 = if (set.follow_name and regular and !final.isStdin()) final.name else null;
    // Preprocessors that have written everything are done with.
    for (inputs.items) |*in| if (in.child != null) host.done(in);
    _ = ui.?.finishWith(quit_if_one, if (regular) final.file.? else null, by_name, later.items);
    if (unread) |u| cli.warn(ctx, "{f}: {s}", .{ cli.Visible{ .name = u.name }, cli.errText(u.err) });
    return status;
}

fn shownName(source: lesshost.Source) []const u8 {
    // Standard input has no name, in the prompt as in less.
    return if (source.isStdin()) "" else source.name;
}

/// Standard output is not a terminal: copy the inputs as GNU less does. What
/// cannot be shown is said in the output, in its place, and the status stays
/// 0, also when the output cannot be written. No log file is kept.
fn passThrough(ctx: cli.Context, host: *lesshost.Host, names: []const []const u8, force: bool) u8 {
    var obuf: [8192]u8 = undefined;
    var out = Io.File.stdout().writerStreaming(ctx.io, &obuf);
    const w = &out.interface;
    var status: u8 = 0;
    var buf: [65536]u8 = undefined;
    for (names, 0..) |name, at| {
        // A name given again is the same entry of less's list.
        const again = for (names[0..at]) |earlier| {
            if (std.mem.eql(u8, earlier, name)) break true;
        } else false;
        if (again) continue;
        const stdin = std.mem.eql(u8, name, "-");
        if (host.preprocess(name)) |found| {
            var source = found;
            defer host.postprocess(source);
            defer host.done(&source);
            w.writeAll(source.head) catch return status;
            if (source.file) |f| while (true) {
                const n = cli.readChunk(ctx.io, f, &buf) catch break;
                if (n == 0) break;
                w.writeAll(buf[0..n]) catch return status;
                w.flush() catch return status;
            };
            w.flush() catch return status;
            continue;
        }
        const f = if (stdin) Io.File.stdin() else open: {
            const st = Io.Dir.cwd().statFile(ctx.io, name, .{}) catch |e| {
                w.print("{s}: {s}\n", .{ name, cli.errText(e) }) catch return status;
                continue;
            };
            if (st.kind == .directory) {
                w.print("{s}{s}\n", if (force) .{ "", "read error" } else .{ name, " is a directory" }) catch return status;
                continue;
            }
            if (st.kind != .file and !force) {
                w.print("{s} is not a regular file (use -f to see it)\n", .{name}) catch return status;
                continue;
            }
            break :open Io.Dir.cwd().openFile(ctx.io, name, .{}) catch |e| {
                w.print("{s}: {s}\n", .{ name, cli.errText(e) }) catch return status;
                continue;
            };
        };
        defer if (!stdin) f.close(ctx.io);
        while (true) {
            const n = cli.readChunk(ctx.io, f, &buf) catch |e| {
                cli.warn(ctx, "{f}: {s}", .{ cli.Visible{ .name = name }, cli.errText(e) });
                status = 1;
                break;
            };
            if (n == 0) break;
            w.writeAll(buf[0..n]) catch return status;
            // What has arrived is passed on: a pipe may stay open for long.
            w.flush() catch return status;
        }
    }
    w.flush() catch {};
    return status;
}

/// No terminal to page on, though the output is one: behave like cat. With
/// `visible` (-R was not given) control characters are shown as the pager
/// shows them.
fn copyAll(ctx: cli.Context, host: *lesshost.Host, inputs: []lesshost.Source, status_in: u8, visible: bool, log: ?Io.File) u8 {
    var status = status_in;
    var obuf: [8192]u8 = undefined;
    var out = Io.File.stdout().writerStreaming(ctx.io, &obuf);
    var buf: [65536]u8 = undefined;
    for (inputs) |*in| {
        defer host.done(in);
        writeCopy(ctx.gpa, &out.interface, in.head, visible) catch
            return copyFailed(out.err, status);
        const file = in.file orelse continue;
        // The start of a character that the last read cut off.
        var held: usize = 0;
        while (true) {
            const n = cli.readChunk(ctx.io, file, buf[held..]) catch |e| {
                cli.warn(ctx, "{f}: {s}", .{ cli.Visible{ .name = in.name }, cli.errText(e) });
                status = 1;
                break;
            };
            if (n == 0) break;
            if (log) |f| if (in.isStdin()) f.writeStreamingAll(ctx.io, buf[held..][0..n]) catch {};
            const have = held + n;
            held = if (visible) pager.partialTail(buf[0..have]) else 0;
            writeCopy(ctx.gpa, &out.interface, buf[0 .. have - held], visible) catch
                return copyFailed(out.err, status);
            std.mem.copyForwards(u8, buf[0..held], buf[have - held .. have]);
        }
        writeCopy(ctx.gpa, &out.interface, buf[0..held], visible) catch
            return copyFailed(out.err, status);
    }
    out.interface.flush() catch return copyFailed(out.err, status);
    return status;
}

/// A reader that has gone has seen all it wanted: as with less itself, that
/// is no error (SIGPIPE only arrives here as one when it is ignored).
fn copyFailed(err: ?Io.File.Writer.Error, status: u8) u8 {
    if (err) |e| if (e == error.BrokenPipe) return status;
    cli.noteStdoutFailure(cli.errText(err orelse error.WriteFailed));
    return 1;
}

fn writeCopy(gpa: std.mem.Allocator, w: *Io.Writer, bytes: []const u8, visible: bool) !void {
    if (!visible) return w.writeAll(bytes);
    var part = pager.Pager.init(gpa, .{}, 24, 80);
    defer part.deinit();
    _ = try part.append(bytes);
    try part.print(w);
}

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "out of memory", .{});
    return 1;
}

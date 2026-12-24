// SPDX-License-Identifier: GPL-3.0-or-later
//! tree: thin wrapper over `util_core.tree` (decision 0004). Parses the
//! options as tree 2.3.1 does and words its option diagnostics; the listing,
//! sorting, filtering and the XML/JSON forms are in src/lib/tree.zig.

const std = @import("std");
const numparse = @import("../numparse.zig");
const cli = @import("../cli.zig");
const getopt = @import("../getopt.zig");
const sys = @import("../sys.zig");
const tree = @import("../lib/tree.zig");
const LX = std.os.linux;
const Io = std.Io;

/// These commands have always used the general-purpose allocator without
/// leak checking (their results live until exit).
const help_text = @embedFile("../help/tree.txt");

/// What tree lists when --charset has no value.
const charset_names = "Valid charsets include:\n" ++
    "  ANSI\n" ++
    "  ISO-8859-1\n" ++
    "  ISO-8859-1:1987\n" ++
    "  ISO_8859-1\n" ++
    "  latin1\n" ++
    "  l1\n" ++
    "  IBM819\n" ++
    "  CP819\n" ++
    "  csISOLatin1\n" ++
    "  ISO-8859-3\n" ++
    "  ISO_8859-3:1988\n" ++
    "  ISO_8859-3\n" ++
    "  latin3\n" ++
    "  ls\n" ++
    "  csISOLatin3\n" ++
    "  ISO-8859-7\n" ++
    "  ISO_8859-7:1987\n" ++
    "  ISO_8859-7\n" ++
    "  ELOT_928\n" ++
    "  ECMA-118\n" ++
    "  greek\n" ++
    "  greek8\n" ++
    "  csISOLatinGreek\n" ++
    "  ISO-8859-8\n" ++
    "  ISO_8859-8:1988\n" ++
    "  iso-ir-138\n" ++
    "  ISO_8859-8\n" ++
    "  hebrew\n" ++
    "  csISOLatinHebrew\n" ++
    "  ISO-8859-9\n" ++
    "  ISO_8859-9:1989\n" ++
    "  iso-ir-148\n" ++
    "  ISO_8859-9\n" ++
    "  latin5\n" ++
    "  l5\n" ++
    "  csISOLatin5\n" ++
    "  Shift_JIS\n" ++
    "  MS_Kanji\n" ++
    "  csShiftJIS\n" ++
    "  EUC-JP\n" ++
    "  Extended_UNIX_Code_Packed_Format_for_Japanese\n" ++
    "  csEUCPkdFmtJapanese\n" ++
    "  EUC-KR\n" ++
    "  csEUCKR\n" ++
    "  ISO-2022-JP\n" ++
    "  csISO2022JP\n" ++
    "  ISO-2022-JP-2\n" ++
    "  csISO2022JP2\n" ++
    "  IBM437\n" ++
    "  cp437\n" ++
    "  437\n" ++
    "  csPC8CodePage437\n" ++
    "  IBM852\n" ++
    "  cp852\n" ++
    "  852\n" ++
    "  csPCp852\n" ++
    "  IBM863\n" ++
    "  cp863\n" ++
    "  863\n" ++
    "  csIBM863\n" ++
    "  IBM855\n" ++
    "  cp855\n" ++
    "  855\n" ++
    "  csIBM855\n" ++
    "  IBM865\n" ++
    "  cp865\n" ++
    "  865\n" ++
    "  csIBM865\n" ++
    "  IBM866\n" ++
    "  cp866\n" ++
    "  866\n" ++
    "  csIBM866\n" ++
    "  IBM850\n" ++
    "  cp850\n" ++
    "  850\n" ++
    "  csPC850Multilingual\n" ++
    "  IBM00858\n" ++
    "  CCSID00858\n" ++
    "  CP00858\n" ++
    "  PC-Multilingual-850+euro\n" ++
    "  IBM869\n" ++
    "  cp869\n" ++
    "  869\n" ++
    "  cp-gr\n" ++
    "  csIBM869\n" ++
    "  GB2312\n" ++
    "  csGB2312\n" ++
    "  UTF-8\n" ++
    "  utf8\n" ++
    "  Big5\n" ++
    "  csBig5\n" ++
    "  VISCII\n" ++
    "  csVISCII\n" ++
    "  KOI8-R\n" ++
    "  csKOI8R\n" ++
    "  KOI8-U\n" ++
    "  ISO-8859-1-Windows-3.1-Latin-1\n" ++
    "  csWindows31Latin1\n" ++
    "  ISO-8859-2-Windows-Latin-2\n" ++
    "  csWindows31Latin2\n" ++
    "  windows-1250\n" ++
    "  windows-1251\n" ++
    "  windows-1253\n" ++
    "  windows-1254\n" ++
    "  windows-1255\n" ++
    "  windows-1256\n" ++
    "  windows-1256\n" ++
    "  windows-1257\n";

fn oom(ctx: cli.Context) u8 {
    cli.warn(ctx, "memory exhausted", .{});
    return 2;
}

/// Whether to colour, as GNU decides it: never without $TERM. -C always does;
/// else -n and $NO_COLOR forbid it, and it takes a terminal (or
/// $CLICOLOR_FORCE) and a table, which $CLICOLOR also provides.
fn wantColor(ctx: cli.Context, forced: bool, forbidden: bool) bool {
    if (cli.getenv(ctx, "TERM") == null) return false;
    if (forced) return true;
    if (forbidden) return false;
    if (cli.getenv(ctx, "NO_COLOR")) |v| if (v.len > 0) return false;
    const clicolor_force = cli.getenv(ctx, "CLICOLOR_FORCE") != null;
    if (!clicolor_force and !(Io.File.stdout().isTty(ctx.io) catch false)) return false;
    const env: tree.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    return clicolor_force or cli.getenv(ctx, "CLICOLOR") != null or tree.colorSpec(env) != null;
}

pub fn main(ctx: cli.Context) u8 {
    const env: tree.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    var o: tree.Options = .{};
    var patterns: std.ArrayList([]const u8) = .empty;
    defer patterns.deinit(ctx.gpa);
    var ignores: std.ArrayList([]const u8) = .empty;
    defer ignores.deinit(ctx.gpa);
    var ignore_files: std.ArrayList([]const u8) = .empty;
    defer ignore_files.deinit(ctx.gpa);
    var info_files: std.ArrayList([]const u8) = .empty;
    defer info_files.deinit(ctx.gpa);
    var html: tree.Html = .{ .base = "" };
    var want_html = false;
    var intro: ?[]const u8 = null;
    var outro: ?[]const u8 = null;
    var out_file: ?[]const u8 = null;
    var charset: ?[]const u8 = null;
    o.utf8_locale = tree.localeIsUtf8(env);
    var p = getopt.Parser.init(ctx, "acdfghilnpqrstuvxADFI:L:NP:QSUXCJH:T:o:R", &.{
        .{ .name = "version", .id = 2000 },
        .{ .name = "help", .id = 2001 },
        .{ .name = "inodes", .id = 2002 },
        .{ .name = "device", .id = 2003 },
        .{ .name = "noreport", .id = 2004 },
        .{ .name = "nolinks", .id = 2005 },
        .{ .name = "dirsfirst", .id = 2006 },
        .{ .name = "filesfirst", .id = 2007 },
        .{ .name = "matchdirs", .id = 2008 },
        .{ .name = "metafirst", .id = 2009 },
        .{ .name = "prune", .id = 2010 },
        .{ .name = "si", .id = 2011 },
        .{ .name = "du", .id = 2012 },
        .{ .name = "ignore-case", .id = 2013 },
        .{ .name = "charset", .arg = .required, .id = 2014 },
        .{ .name = "filelimit", .arg = .required, .id = 2015 },
        .{ .name = "timefmt", .arg = .required, .id = 2016 },
        .{ .name = "sort", .arg = .required, .id = 2017 },
        .{ .name = "opt-toggle", .id = 2018 },
        .{ .name = "fromfile", .id = 2019 },
        .{ .name = "fromtabfile", .id = 2020 },
        .{ .name = "gitignore", .id = 2021 },
        .{ .name = "info", .id = 2022 },
        .{ .name = "hyperlink", .id = 2023 },
        .{ .name = "fflinks", .id = 2024 },
        .{ .name = "acl", .id = 2025 },
        .{ .name = "selinux", .id = 2026 },
        .{ .name = "condense", .id = 2027 },
        .{ .name = "compress", .arg = .required, .id = 2028 },
        .{ .name = "gitfile", .arg = .required, .id = 2029 },
        .{ .name = "infofile", .arg = .required, .id = 2030 },
        .{ .name = "hintro", .arg = .required, .id = 2031 },
        .{ .name = "houtro", .arg = .required, .id = 2032 },
        .{ .name = "scheme", .arg = .required, .id = 2033 },
        .{ .name = "authority", .arg = .required, .id = 2034 },
        .{ .name = "json", .id = 2035 },
    });
    defer p.deinit();
    p.silent = true;
    var no_color = false;
    var color_forced = false;
    var link: tree.Hyperlink = .{};
    var want_link = false;
    var authority: ?[]const u8 = null;
    // --opt-toggle: a switch given again turns it off.
    var toggle = false;
    const flag = struct {
        fn set(toggling: bool, value: *bool) void {
            value.* = if (toggling) !value.* else true;
        }
    }.set;
    while (true) switch (p.next()) {
        .done => break,
        .bad => {
            const d = p.last_diag;
            if (std.mem.startsWith(u8, d, "invalid option -- '")) {
                cli.warn(ctx, "Invalid argument -`{c}'.", .{d[d.len - 2]});
            } else if (std.mem.startsWith(u8, d, "unrecognized option '")) {
                cli.warn(ctx, "Invalid argument `{s}'.", .{d[21 .. d.len - 1]});
            } else if (std.mem.startsWith(u8, d, "option requires an argument -- '")) {
                const ch = d[d.len - 2];
                if (std.mem.indexOfScalar(u8, "LPIoTH", ch) != null) {
                    cli.warn(ctx, "Missing argument to -{c} option.", .{ch});
                    return 1;
                }
                cli.warn(ctx, "Invalid argument -`{c}'.", .{ch});
            } else if (std.mem.indexOf(u8, d, "requires an argument") != null) {
                const nm = if (std.mem.indexOfScalar(u8, d, '\'')) |k| d[k + 1 ..] else d;
                const e2 = std.mem.indexOfScalar(u8, nm, '\'') orelse nm.len;
                cli.warn(ctx, "Missing argument to {s}", .{nm[0..e2]});
                if (std.mem.eql(u8, nm[0..e2], "--charset")) cli.writeStderrNoNl(ctx, "{s}", .{charset_names});
                return 1;
            } else cli.warn(ctx, "Invalid argument `{s}'.", .{d});
            return usageErr();
        },
        .opt => |opt| switch (opt.id) {
            'a' => flag(toggle, &o.all),
            'd' => flag(toggle, &o.dirs_only),
            'l' => flag(toggle, &o.follow),
            'f' => flag(toggle, &o.full_path),
            'x' => flag(toggle, &o.xdev),
            'L' => {
                const v = numparse.parseInt(i64, opt.arg.?, 10) catch {
                    cli.warn(ctx, "Invalid level, must be greater than 0.", .{});
                    return 1;
                };
                if (v < 1) {
                    cli.warn(ctx, "Invalid level, must be greater than 0.", .{});
                    return 1;
                }
                o.max_level = v;
            },
            'P' => patterns.append(ctx.gpa, opt.arg.?) catch return oom(ctx),
            'I' => ignores.append(ctx.gpa, opt.arg.?) catch return oom(ctx),
            'o' => out_file = opt.arg.?,
            'q' => flag(toggle, &o.q),
            'N' => flag(toggle, &o.raw),
            'Q' => flag(toggle, &o.quote),
            'p' => flag(toggle, &o.perms),
            'u' => flag(toggle, &o.user),
            'g' => flag(toggle, &o.group),
            's' => flag(toggle, &o.size),
            'h' => {
                flag(toggle, &o.human);
                o.size = o.human;
            },
            'D' => flag(toggle, &o.date),
            'F' => flag(toggle, &o.classify),
            'v' => o.sort = .version,
            't' => o.sort = .mtime,
            'c' => o.sort = .ctime,
            'U' => o.sort = .none,
            'r' => flag(toggle, &o.reverse),
            'i' => flag(toggle, &o.no_indent),
            'A' => flag(toggle, &o.ansi),
            'S' => flag(toggle, &o.cp437),
            'n' => no_color = true,
            'C' => color_forced = true,
            'X' => {
                o.mode = .xml;
                want_html = false;
            },
            'J', 2035 => {
                o.mode = .json;
                want_html = false;
            },
            'H' => {
                o.mode = .text;
                want_html = true;
                html.base = opt.arg.?;
            },
            'T' => html.title = opt.arg.?,
            'R' => cli.warn(ctx, "-R is not implemented; no 00Tree.html files are written", .{}),
            2018 => toggle = !toggle,
            2023 => flag(toggle, &want_link),
            // --acl shows the permissions too.
            2025 => {
                flag(toggle, &o.acl);
                if (o.acl) o.perms = true;
            },
            2026 => cli.warn(ctx, "--selinux is not implemented; no security labels are shown", .{}),
            2027 => flag(toggle, &o.condense),
            2028 => {
                // As tree reads it: atoi, so anything else is 0, the default.
                const a = opt.arg.?;
                var k: usize = 0;
                const digits = a[@min(a.len, @intFromBool(std.mem.startsWith(u8, a, "-")))..];
                for (digits) |c| {
                    if (!std.ascii.isDigit(c)) break;
                    k = @min(k *| 10 +| (c - '0'), 4);
                }
                o.tight = std.mem.startsWith(u8, a, "-") and k > 0;
                o.narrow = if (k >= 4) 1 else @intCast(@max(k, 1));
                if (k >= 4) o.no_indent = true;
            },
            2033 => link.scheme = opt.arg.?,
            2034 => authority = opt.arg.?,
            2005 => html.links = false,
            2019 => o.from = .paths,
            2020 => o.from = .tabs,
            2021 => o.gitignore = true,
            2022 => o.info = true,
            2024 => o.from_links = true,
            2029 => {
                o.gitignore = true;
                ignore_files.append(ctx.gpa, opt.arg.?) catch return oom(ctx);
            },
            2030 => {
                o.info = true;
                info_files.append(ctx.gpa, opt.arg.?) catch return oom(ctx);
            },
            2031 => intro = opt.arg.?,
            2032 => outro = opt.arg.?,
            2000 => {
                return if (cli.printVersionCompatible(ctx, "tree 2.3.1")) 0 else 1;
            },
            2001 => {
                if (o.utf8_locale) {
                    const h = std.mem.replaceOwned(u8, ctx.gpa, help_text, "(c)", "\u{a9}") catch return 1;
                    defer ctx.gpa.free(h);
                    return if (cli.writeStdout(ctx.io, h)) 0 else 1;
                }
                return if (cli.writeStdout(ctx.io, help_text)) 0 else 1;
            },
            2002 => flag(toggle, &o.inodes),
            2003 => flag(toggle, &o.device),
            2004 => flag(toggle, &o.noreport),
            2006 => flag(toggle, &o.dirsfirst),
            2007 => flag(toggle, &o.filesfirst),
            2008 => flag(toggle, &o.matchdirs),
            2010 => flag(toggle, &o.prune),
            2011 => {
                o.si = true;
                o.human = true;
                o.size = true;
            },
            2012 => {
                flag(toggle, &o.du);
                o.size = o.du;
            },
            2013 => flag(toggle, &o.icase),
            2014 => charset = opt.arg.?,
            2015 => o.filelimit = numparse.parseInt(i64, opt.arg.?, 10) catch -1,
            2016 => {
                o.timefmt = opt.arg.?;
                o.date = true;
            },
            2017 => {
                const a = opt.arg.?;
                if (std.mem.eql(u8, a, "name")) o.sort = .name else if (std.mem.eql(u8, a, "version")) o.sort = .version else if (std.mem.eql(u8, a, "size")) o.sort = .size else if (std.mem.eql(u8, a, "mtime")) o.sort = .mtime else if (std.mem.eql(u8, a, "ctime")) o.sort = .ctime else if (std.mem.eql(u8, a, "none")) o.sort = .none else {
                    cli.writeStderrNoNl(ctx, "tree: Sort type '{s}' not valid, should be one of: ", .{a});
                    _ = cli.writeStdout(ctx.io, "name,version,size,mtime,ctime,none\n");
                    return 1;
                }
            },
            else => {},
        },
    };
    o.use_utf8_lines = o.utf8_locale;
    var uname: if (@import("builtin").os.tag == .linux) LX.utsname else void = undefined;
    if (want_link) {
        link.authority = authority orelse if (@import("builtin").os.tag == .linux and LX.errno(LX.uname(&uname)) == .SUCCESS) std.mem.sliceTo(&uname.nodename, 0) else "";
        o.hyperlink = link;
    }
    if (charset) |cs| {
        o.use_utf8_lines = std.ascii.eqlIgnoreCase(cs, "utf-8") or std.ascii.eqlIgnoreCase(cs, "utf8");
        o.entity_lines = !o.use_utf8_lines and !std.ascii.eqlIgnoreCase(cs, "ascii") and !std.ascii.eqlIgnoreCase(cs, "us-ascii");
    }
    o.color = wantColor(ctx, color_forced, no_color);
    o.patterns = patterns.items;
    o.ignores = ignores.items;
    o.ignore_files = ignore_files.items;
    o.info_files = info_files.items;
    var page_parts: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer page_parts.deinit();
    if (want_html) {
        // Colour classes are asked for with -C, not by a terminal.
        o.color = color_forced;
        for ([_]?[]const u8{ intro, outro }, [_]*?[]const u8{ &html.intro, &html.outro }) |name, into| {
            const path = name orelse continue;
            into.* = Io.Dir.cwd().readFileAlloc(ctx.io, path, page_parts.allocator(), .limited(1 << 20)) catch |e| {
                cli.warn(ctx, "cannot read {s}: {s}", .{ path, cli.errText(e) });
                return 1;
            };
        }
        o.html = html;
    }

    var out_file_handle: ?Io.File = null;
    if (out_file) |f| {
        var err: LX.E = .SUCCESS;
        const fd = sys.openFd(f, sys.O.WRONLY | sys.O.CREAT | sys.O.TRUNC, 0o666, &err) orelse {
            cli.warn(ctx, "invalid filename '{s}'", .{f});
            return 1;
        };
        out_file_handle = .{ .handle = fd, .flags = .{ .nonblocking = false } };
    }
    defer if (out_file_handle) |fh| fh.close(ctx.io);

    var buf: [8192]u8 = undefined;
    var w = (out_file_handle orelse Io.File.stdout()).writerStreaming(ctx.io, &buf);
    // tree itself ignores a failed write; a report that was cut off is not a
    // success here.
    const result = tree.run(env, o, p.operands.items, &w.interface, .{}) catch |e| switch (e) {
        error.OutOfMemory => return oom(ctx),
        error.WriteFailed => return writeFailed(ctx, w.err),
    };
    w.interface.flush() catch return writeFailed(ctx, w.err);
    return result.exit_status;
}

fn writeFailed(ctx: cli.Context, err: ?Io.File.Writer.Error) u8 {
    // A reader that has gone has seen all it wanted.
    if (err) |e| if (e == error.BrokenPipe) return 0;
    cli.warn(ctx, "write error: {s}", .{cli.errText(err orelse error.WriteFailed)});
    return 1;
}

fn usageErr() u8 {
    const cut = std.mem.indexOf(u8, help_text, "  ------- Listing options") orelse help_text.len;
    _ = sys.writeAllFd(std.Io.File.stderr().handle, help_text[0..cut]);
    return 1;
}

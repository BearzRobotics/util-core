// SPDX-License-Identifier: GPL-3.0-or-later
//! rm: thin wrapper over `util_core.rm` (decision 0004). Parses arguments the
//! way GNU rm does, asks the questions and words the diagnostics; the removal
//! walk is in src/lib/rm.zig.

const std = @import("std");
const cli = @import("../cli.zig");
const jsonin = @import("../jsonin.zig");
const rm = @import("../lib/rm.zig");
const sys = @import("../sys.zig");
const Io = std.Io;

const long_names = [_][]const u8{ "force", "interactive", "one-file-system", "no-preserve-root", "preserve-root", "recursive", "dir", "verbose", "help", "version", "json-in", "-presume-input-tty" };

const Interactive = rm.Interactive;
const Config = rm.Options;

const State = struct {
    ctx: cli.Context,
    out: *cli.Out,
};

pub fn main(ctx: cli.Context) u8 {
    var cfg: Config = .{};
    var files: std.ArrayList([]const u8) = .empty;
    defer files.deinit(ctx.gpa);
    var only_operands = false;
    var json_in = false;
    // ---presume-input-tty: GNU's hidden option for testing the prompts.
    var presume_tty = false;
    for (ctx.args) |a_z| {
        const a: []const u8 = a_z;
        if (only_operands or a.len < 2 or a[0] != '-') {
            files.append(ctx.gpa, a) catch return 1;
            continue;
        }
        if (std.mem.eql(u8, a, "--")) {
            only_operands = true;
            continue;
        }
        if (a[1] == '-') {
            const eq = std.mem.indexOfScalar(u8, a, '=');
            const m = cli.matchLong(a[2 .. eq orelse a.len], &long_names);
            const k = switch (m) {
                .found => |k| k,
                else => {
                    cli.badLong(ctx, a, m);
                    return 1;
                },
            };
            const value: ?[]const u8 = if (eq) |e| a[e + 1 ..] else null;
            // Switching the failsafe off takes the whole name.
            if (k == 3 and !std.mem.eql(u8, a[2 .. eq orelse a.len], long_names[k])) {
                cli.warn(ctx, "you may not abbreviate the --no-preserve-root option", .{});
                return 1;
            }
            if (value != null and k != 1 and k != 4) {
                cli.warn(ctx, "option '--{s}' doesn't allow an argument\nTry '{s} --help' for more information.", .{ long_names[k], ctx.name });
                return 1;
            }
            switch (k) {
                0 => {
                    cfg.force = true;
                    cfg.interactive = .never;
                },
                1 => {
                    const w = value orelse "always";
                    if (matchWord(w, &.{ "never", "no", "none" })) {
                        cfg.interactive = .never;
                    } else if (matchWord(w, &.{"once"})) {
                        cfg.interactive = .once;
                    } else if (matchWord(w, &.{ "always", "yes" })) {
                        cfg.interactive = .always;
                    } else {
                        const how = if (w.len == 0) "ambiguous" else "invalid";
                        cli.warn(ctx, "{s} argument {f} for {f}\nValid arguments are:{s}\nTry '{s} --help' for more information.", .{ how, cli.quoteArg(ctx, w), cli.quoteArg(ctx, "--interactive"), cli.quoteMarks(ctx, "\n  - 'never', 'no', 'none'\n  - 'once'\n  - 'always', 'yes'"), ctx.name });
                        return 1;
                    }
                    cfg.force = false;
                },
                2 => cfg.one_file_system = true,
                3 => {
                    cfg.preserve_root = false;
                    cfg.preserve_root_all = false;
                },
                4 => {
                    if (value) |v| {
                        if (!std.mem.eql(u8, v, "all")) {
                            cli.warn(ctx, "unrecognized --preserve-root argument: {f}", .{cli.quoteNameA(ctx, v)});
                            return 1;
                        }
                        cfg.preserve_root_all = true;
                    }
                    cfg.preserve_root = true;
                },
                5 => cfg.recursive = true,
                6 => cfg.dirs = true,
                7 => cfg.verbose = true,
                8 => return help(ctx),
                10 => json_in = true,
                11 => presume_tty = true,
                else => return if (cli.printVersion(ctx)) 0 else 1,
            }
            continue;
        }
        for (a[1..], 0..) |c, ci| switch (c) {
            'f' => {
                cfg.force = true;
                cfg.interactive = .never;
            },
            'i' => {
                cfg.force = false;
                cfg.interactive = .always;
            },
            'I' => {
                cfg.force = false;
                cfg.interactive = .once;
            },
            'r', 'R' => cfg.recursive = true,
            'd' => cfg.dirs = true,
            'v' => cfg.verbose = true,
            else => {
                if (ci == 0 and Io.Dir.cwd().statFile(ctx.io, a, .{ .follow_symlinks = false }) != error.FileNotFound) {
                    // GNU: an argument like "-a" that exists as a file is probably a file name.
                    cli.warn(ctx, "invalid option -- '{c}'\nTry '{s} ./{s}' to remove the file {f}.\nTry '{s} --help' for more information.", .{ c, ctx.name, a, cli.quoteNameA(ctx, a), ctx.name });
                } else cli.invalidShort(ctx, c);
                return 1;
            },
        };
    }
    var held: jsonin.Held = .{};
    defer held.deinit();
    if (json_in) {
        const names = held.read(ctx, files.items, true) orelse return 1;
        if (names.len == 0) return 0;
        files.appendSlice(ctx.gpa, names) catch return 1;
    }
    if (files.items.len == 0) {
        if (cfg.force) return 0;
        cli.warn(ctx, "missing operand\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }
    cfg.stdin_tty = presume_tty or (Io.File.stdin().isTty(ctx.io) catch false);

    var out = cli.Out.init(ctx.io);
    var st: State = .{ .ctx = ctx, .out = &out };

    // -I: a single prompt for more than three files or for recursion.
    if (cfg.interactive == .once and (files.items.len > 3 or cfg.recursive)) {
        var buf: [128]u8 = undefined;
        const n = files.items.len;
        const msg = std.fmt.bufPrint(&buf, "remove {d} {s}{s}? ", .{ n, if (n == 1) "argument" else "arguments", if (cfg.recursive) " recursively" else "" }) catch "";
        if (!ask(ctx, msg)) return 0;
    }

    const env: rm.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const ok = rm.run(env, cfg, files.items, .{ .context = &st, .func = report }, .{ .context = &st, .func = confirm });
    out.flush();
    if (out.failed) return 1;
    return if (ok) 0 else 1;
}

/// Word one library event the way GNU rm does.
fn report(context: ?*anyopaque, ev: rm.Event) void {
    const st: *State = @ptrCast(@alignCast(context.?));
    const ctx = st.ctx;
    // As GNU: the -v lines so far go out before anything on standard error.
    if (ev != .removed) st.out.flush();
    switch (ev) {
        .removed => |r| st.out.print("{s} {f}\n", .{ if (r.dir) "removed directory" else "removed", cli.quoteNameA(ctx, r.path) }),
        .failed => |f| cli.warn(ctx, "cannot remove {f}: {s}", .{ cli.quoteNameA(ctx, f.path), sys.errnoText(f.errno) }),
        .unreadable => |u| cli.warn(ctx, "cannot remove {f}: {s}", .{ cli.quoteNameA(ctx, u.path), sys.errnoText(u.errno) }),
        .refuse_dot => |p| cli.warn(ctx, "refusing to remove '.' or '..' directory: skipping {f}", .{cli.quoteNameA(ctx, p)}),
        .refuse_root => |r| {
            cli.warn(ctx, "it is dangerous to operate recursively on {f}{s}", .{ cli.quoteNameA(ctx, r.path), if (r.literal) "" else " (same as '/')" });
            cli.warn(ctx, "use --no-preserve-root to override this failsafe", .{});
        },
        .unknown_root => |e| cli.warn(ctx, "failed to get attributes of '/': {s}", .{sys.errnoText(e)}),
        .other_device => |p| cli.warn(ctx, "skipping {f}, since it's on a different device", .{cli.quoteNameA(ctx, p)}),
        .preserve_all => |p| {
            cli.warn(ctx, "skipping {f}, since it's on a different device", .{cli.quoteNameA(ctx, p)});
            cli.warn(ctx, "and --preserve-root=all is in effect", .{});
        },
    }
}

/// Ask the question GNU rm would ask for this removal.
fn confirm(context: ?*anyopaque, p: rm.Prompt) bool {
    const st: *State = @ptrCast(@alignCast(context.?));
    // Without memory for the question the answer is no.
    const gpa = st.ctx.gpa;
    const q = switch (p.action) {
        .descend => std.fmt.allocPrint(gpa, "descend into {s}directory {f}? ", .{ if (p.write_protected) "write-protected " else "", cli.quoteNameA(st.ctx, p.path) }) catch return false,
        .remove => if (p.inaccessible)
            std.fmt.allocPrint(gpa, "attempt removal of inaccessible directory {f}? ", .{cli.quoteNameA(st.ctx, p.path)}) catch return false
        else
            std.fmt.allocPrint(gpa, "remove {s}{s} {f}? ", .{ if (p.write_protected) "write-protected " else "", kindWords(p.kind, p.size), cli.quoteNameA(st.ctx, p.path) }) catch return false,
    };
    defer gpa.free(q);
    return ask(st.ctx, q);
}

fn matchWord(w: []const u8, options: []const []const u8) bool {
    if (w.len == 0) return false;
    for (options) |o| if (std.mem.startsWith(u8, o, w)) return true;
    return false;
}

/// Print `ctx.name: text` to stderr (no newline) and read a y/n answer.
fn ask(ctx: cli.Context, text: []const u8) bool {
    cli.writeStderrNoNl(ctx, "{s}: {s}", .{ ctx.name, text });
    return cli.readYes(ctx.io, Io.File.stdin());
}

fn kindWords(kind: Io.File.Kind, size: u64) []const u8 {
    return switch (kind) {
        .file => if (size == 0) "regular empty file" else "regular file",
        .directory => "directory",
        .sym_link => "symbolic link",
        .named_pipe => "fifo",
        .unix_domain_socket => "socket",
        .block_device => "block special file",
        .character_device => "character special file",
        else => "file",
    };
}

fn help(ctx: cli.Context) u8 {
    return if (cli.writeStdout(ctx.io, "Usage: rm [OPTION]... [FILE]...\nRemove (unlink) the FILE(s).\n\n  -f, --force           ignore nonexistent files and arguments, never prompt\n  -i                    prompt before every removal\n  -I                    prompt once before removing more than three files, or\n                          when removing recursively; less intrusive than -i,\n                          while still giving protection against most mistakes\n      --interactive[=WHEN]  prompt according to WHEN: never, once (-I), or\n                          always (-i); without WHEN, prompt always\n      --one-file-system  when removing a hierarchy recursively, skip any\n                          directory that is on a file system different from\n                          that of the corresponding command line argument\n      --no-preserve-root  do not treat '/' specially\n      --preserve-root[=all]  do not remove '/' (default);\n                              with 'all', reject any command line argument\n                              on a separate device from its parent\n  -r, -R, --recursive   remove directories and their contents recursively\n  -d, --dir             remove empty directories\n  -v, --verbose         explain what is being done\n      --json-in       take the files from JSON on standard input (not in GNU)\n      --help        display this help and exit\n      --version     output version information and exit\n")) 0 else 1;
}

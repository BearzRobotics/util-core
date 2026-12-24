// SPDX-License-Identifier: GPL-3.0-or-later
//! ln: thin wrapper over `util_core.ln` (decision 0004). Parses arguments the
//! way GNU ln does, decides what the destination is, asks the -i question and
//! words the diagnostics; links are made by src/lib/ln.zig.

const std = @import("std");
const cli = @import("../cli.zig");
const ln = @import("../lib/ln.zig");
const sys = @import("../sys.zig");
const backup_args = @import("../backup_args.zig");
const Io = std.Io;

const long_names = [_][]const u8{ "backup", "directory", "force", "interactive", "logical", "no-dereference", "physical", "relative", "symbolic", "suffix", "target-directory", "no-target-directory", "verbose", "help", "version" };

const Backup = ln.Backup;

const Config = struct {
    symbolic: bool = false,
    force: bool = false,
    interactive: bool = false,
    logical: bool = false, // -L: hard links follow a symlink source
    no_deref: bool = false,
    relative: bool = false,
    verbose: bool = false,
    no_target_dir: bool = false,
    directory: bool = false, // -d, -F
    backup: Backup = .none,
    target_dir: ?[]const u8 = null,
};

pub fn main(ctx: cli.Context) u8 {
    var cfg: Config = .{};
    var files: std.ArrayList([]const u8) = .empty;
    defer files.deinit(ctx.gpa);
    var backup_requested = false;
    var backup_arg: ?[]const u8 = null;
    var suffix_arg: ?[]const u8 = null;

    var i: usize = 0;
    var only_operands = false;
    while (i < ctx.args.len) : (i += 1) {
        const a: []const u8 = ctx.args[i];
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
            var value: ?[]const u8 = if (eq) |e| a[e + 1 ..] else null;
            const needs = k == 9 or k == 10;
            if (needs and value == null) {
                i += 1;
                if (i >= ctx.args.len) {
                    cli.warn(ctx, "option '--{s}' requires an argument\nTry '{s} --help' for more information.", .{ long_names[k], ctx.name });
                    return 1;
                }
                value = ctx.args[i];
            } else if (!needs and k != 0 and value != null) {
                cli.warn(ctx, "option '--{s}' doesn't allow an argument\nTry '{s} --help' for more information.", .{ long_names[k], ctx.name });
                return 1;
            }
            switch (k) {
                0 => {
                    backup_requested = true;
                    backup_arg = value;
                },
                1 => cfg.directory = true,
                2 => {
                    cfg.force = true;
                    cfg.interactive = false;
                },
                3 => {
                    cfg.interactive = true;
                    cfg.force = false;
                },
                4 => cfg.logical = true,
                5 => cfg.no_deref = true,
                6 => cfg.logical = false,
                7 => cfg.relative = true,
                8 => cfg.symbolic = true,
                9 => {
                    // As GNU: giving a suffix asks for backups.
                    backup_requested = true;
                    suffix_arg = value;
                },
                10 => if (!setTargetDir(ctx, &cfg, value.?)) return 1,
                11 => cfg.no_target_dir = true,
                12 => cfg.verbose = true,
                13 => return help(ctx),
                else => return if (cli.printVersion(ctx)) 0 else 1,
            }
            continue;
        }
        var j: usize = 1;
        while (j < a.len) : (j += 1) switch (a[j]) {
            'b' => backup_requested = true,
            'd', 'F' => cfg.directory = true,
            'f' => {
                cfg.force = true;
                cfg.interactive = false;
            },
            'i' => {
                cfg.interactive = true;
                cfg.force = false;
            },
            'L' => cfg.logical = true,
            'n' => cfg.no_deref = true,
            'P' => cfg.logical = false,
            'r' => cfg.relative = true,
            's' => cfg.symbolic = true,
            'T' => cfg.no_target_dir = true,
            'v' => cfg.verbose = true,
            'S', 't' => {
                var value: []const u8 = a[j + 1 ..];
                if (value.len == 0) {
                    i += 1;
                    if (i >= ctx.args.len) {
                        cli.warn(ctx, "option requires an argument -- '{c}'\nTry '{s} --help' for more information.", .{ a[j], ctx.name });
                        return 1;
                    }
                    value = ctx.args[i];
                }
                if (a[j] == 'S') {
                    backup_requested = true;
                    suffix_arg = value;
                } else if (!setTargetDir(ctx, &cfg, value)) return 1;
                break;
            },
            else => {
                cli.invalidShort(ctx, a[j]);
                return 1;
            },
        };
    }
    if (backup_requested) {
        cfg.backup = backup_args.parseVersion(ctx, "backup type", backup_arg) orelse return 1;
    }
    if (cfg.relative and !cfg.symbolic) {
        cli.warn(ctx, "cannot do --relative without --symbolic", .{});
        return 1;
    }
    if (cfg.target_dir != null and cfg.no_target_dir) {
        cli.warn(ctx, "cannot combine --target-directory and --no-target-directory", .{});
        return 1;
    }
    const n = files.items.len;
    if (n == 0) {
        cli.warn(ctx, "missing file operand\nTry '{s} --help' for more information.", .{ctx.name});
        return 1;
    }

    var dest_dir: ?[]const u8 = null;
    var sources: []const []const u8 = files.items;
    if (cfg.target_dir) |d| {
        dest_dir = d;
    } else if (cfg.no_target_dir) {
        if (n == 1) {
            cli.warn(ctx, "missing destination file operand after {f}\nTry '{s} --help' for more information.", .{ cli.quoteNameA(ctx, files.items[0]), ctx.name });
            return 1;
        }
        if (n > 2) {
            cli.warn(ctx, "extra operand {f}\nTry '{s} --help' for more information.", .{ cli.quoteNameA(ctx, files.items[2]), ctx.name });
            return 1;
        }
    } else if (n == 1) {
        dest_dir = ".";
    } else {
        const last = files.items[n - 1];
        if (isDir(ctx, last, !cfg.no_deref)) {
            dest_dir = last;
            sources = files.items[0 .. n - 1];
        } else if (n > 2) {
            if (Io.Dir.cwd().statFile(ctx.io, last, .{})) |_| {
                cli.warn(ctx, "target {f} is not a directory", .{cli.quoteNameA(ctx, last)});
            } else |e| cli.warn(ctx, "target {f}: {s}", .{ cli.quoteNameA(ctx, last), cli.errText(e) });
            return 1;
        }
    }

    const env: ln.Env = .{ .io = ctx.io, .gpa = ctx.gpa, .environ = ctx.environ };
    const options: ln.Options = .{
        .symbolic = cfg.symbolic,
        .force = cfg.force,
        .interactive = cfg.interactive,
        .logical = cfg.logical,
        .directory = cfg.directory,
        .relative = cfg.relative,
        .verbose = cfg.verbose,
        .backup = cfg.backup,
        .suffix = backup_args.simpleSuffix(ctx, suffix_arg),
    };
    const target: ln.Target = if (dest_dir) |d| .{ .dir = d } else .{ .name = files.items[1] };
    const srcs: []const []const u8 = if (dest_dir != null) sources else files.items[0..1];
    const ok = ln.run(env, options, srcs, target, .{ .context = @constCast(&ctx), .func = report }, .{ .context = @constCast(&ctx), .func = confirm }) catch return 1;
    return if (ok) 0 else 1;
}

/// -t: the directory is examined as soon as it is named, as GNU does.
fn setTargetDir(ctx: cli.Context, cfg: *Config, d: []const u8) bool {
    if (cfg.target_dir != null) {
        cli.warn(ctx, "multiple target directories specified", .{});
        return false;
    }
    if (!isDir(ctx, d, true)) {
        if (Io.Dir.cwd().statFile(ctx.io, d, .{})) |_| {
            cli.warn(ctx, "target {f} is not a directory", .{cli.quoteNameA(ctx, d)});
        } else |e| cli.warn(ctx, "failed to access {f}: {s}", .{ cli.quoteNameA(ctx, d), cli.errText(e) });
        return false;
    }
    cfg.target_dir = d;
    return true;
}

/// Word one library event the way GNU ln does.
fn report(context: ?*anyopaque, ev: ln.Event) void {
    const ctx: *const cli.Context = @ptrCast(@alignCast(context.?));
    switch (ev) {
        .linked => |l| {
            var buf: [8192]u8 = undefined;
            const arrow: []const u8 = if (l.symbolic) "->" else "=>";
            const line = if (l.backup) |b|
                std.fmt.bufPrint(&buf, "{f} ~ {f} {s} {f}\n", .{ cli.quoteNameA(ctx.*, b), cli.quoteNameA(ctx.*, l.dest), arrow, cli.quoteNameA(ctx.*, l.src) }) catch return
            else
                std.fmt.bufPrint(&buf, "{f} {s} {f}\n", .{ cli.quoteNameA(ctx.*, l.dest), arrow, cli.quoteNameA(ctx.*, l.src) }) catch return;
            _ = cli.writeStdout(ctx.io, line);
        },
        .cannot_access => |f| cli.warn(ctx.*, "failed to access {f}: {s}", .{ cli.quoteNameA(ctx.*, f.path), cli.errText(f.err) }),
        .directory_source => |p| cli.warn(ctx.*, "{f}: hard link not allowed for directory", .{cli.quoteName(ctx.*, p)}),
        .exists => |f| cli.warn(ctx.*, "failed to create {s} {f}: File exists", .{ kindName(f.symbolic), cli.quoteNameA(ctx.*, f.dest) }),
        .same_file => |f| cli.warn(ctx.*, "{f} and {f} are the same file", .{ cli.quoteNameA(ctx.*, f.src), cli.quoteNameA(ctx.*, f.dest) }),
        .backup_failed => |f| cli.warn(ctx.*, "cannot backup {f}: {s}", .{ cli.quoteNameA(ctx.*, f.dest), sys.errnoText(f.errno) }),
        .remove_failed => |f| cli.warn(ctx.*, "cannot remove {f}: {s}", .{ cli.quoteNameA(ctx.*, f.dest), cli.errText(f.err) }),
        // GNU names the target of a symbolic link only when it can be at fault.
        .link_failed => |f| if (f.symbolic and (f.errno == .NAMETOOLONG or f.src.len == 0))
            cli.warn(ctx.*, "failed to create {s} {f} -> {f}: {s}", .{ kindName(true), cli.quoteNameA(ctx.*, f.dest), cli.quoteNameA(ctx.*, f.src), sys.errnoText(f.errno) })
        else if (f.symbolic)
            cli.warn(ctx.*, "failed to create {s} {f}: {s}", .{ kindName(true), cli.quoteNameA(ctx.*, f.dest), sys.errnoText(f.errno) })
        else
            cli.warn(ctx.*, "failed to create {s} {f} => {f}: {s}", .{ kindName(false), cli.quoteNameA(ctx.*, f.dest), cli.quoteNameA(ctx.*, f.src), sys.errnoText(f.errno) }),
        .unbackup_failed => |f| cli.warn(ctx.*, "cannot un-backup {f}: {s}", .{ cli.quoteNameA(ctx.*, f.dest), sys.errnoText(f.errno) }),
    }
}

fn kindName(symbolic: bool) []const u8 {
    return if (symbolic) "symbolic link" else "hard link";
}

/// The -i question: "ln: replace 'dest'? " on stderr, a line of stdin as the answer.
fn confirm(context: ?*anyopaque, dest: []const u8) bool {
    const ctx: *const cli.Context = @ptrCast(@alignCast(context.?));
    cli.writeStderrNoNl(ctx.*, "{s}: replace {f}? ", .{ ctx.name, cli.quoteNameA(ctx.*, dest) });
    return cli.readYes(ctx.io, Io.File.stdin());
}

fn isDir(ctx: cli.Context, path: []const u8, follow: bool) bool {
    const st = Io.Dir.cwd().statFile(ctx.io, path, .{ .follow_symlinks = follow }) catch return false;
    return st.kind == .directory;
}

fn help(ctx: cli.Context) u8 {
    return if (cli.writeStdout(ctx.io, "Usage: ln [OPTION]... [-T] TARGET LINK_NAME\n  or:  ln [OPTION]... TARGET\n  or:  ln [OPTION]... TARGET... DIRECTORY\n  or:  ln [OPTION]... -t DIRECTORY TARGET...\nIn the 1st form, create a link to TARGET with the name LINK_NAME.\nIn the 2nd form, create a link to TARGET in the current directory.\nIn the 3rd and 4th forms, create links to each TARGET in DIRECTORY.\nCreate hard links by default, symbolic links with --symbolic.\nA new name must not exist yet, unless an option below says what to do then.\nThe TARGET of a hard link must exist. A symbolic link holds any text; a\nrelative one is followed from the directory the link is in.\n\n  -b                          like --backup but does not accept an argument\n      --backup[=CONTROL]      make a backup of each existing destination file\n  -d, -F, --directory         allow the superuser to attempt to hard link\n                                directories (note: will probably fail due to\n                                system restrictions, even for the superuser)\n  -f, --force                 remove existing destination files\n  -i, --interactive           prompt whether to remove destinations\n  -L, --logical               dereference TARGETs that are symbolic links\n  -n, --no-dereference        treat LINK_NAME as a normal file if\n                                it is a symbolic link to a directory\n  -P, --physical              make hard links directly to symbolic links\n  -r, --relative              with -s, create links relative to link location\n  -s, --symbolic              make symbolic links instead of hard links\n  -S, --suffix=SUFFIX         override the usual backup suffix\n  -t, --target-directory=DIRECTORY  specify the DIRECTORY in which to create\n                                the links\n  -T, --no-target-directory   treat LINK_NAME as a normal file always\n  -v, --verbose               print name of each linked file\n      --help        display this help and exit\n      --version     output version information and exit\n\nA backup gets the suffix '~', or the one given by --suffix or by\nSIMPLE_BACKUP_SUFFIX. CONTROL, or else VERSION_CONTROL, chooses the kind:\n\n  none, off       no backups, even with --backup\n  numbered, t     numbered backups\n  existing, nil   numbered if numbered backups are there, else simple\n  simple, never   simple backups\n\n-L and -P have no effect with -s. Otherwise the last of them decides what a\nTARGET that is a symbolic link means; -P is the default.\n")) 0 else 1;
}

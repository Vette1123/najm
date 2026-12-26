//! Najm's own suggestion list: a popup at the prompt with every command run
//! before that matches what is typed (`suggest.zig` does the matching). For
//! the shells that have no list of their own; PowerShell keeps PSReadLine's.
//!
//! The popup never takes the keyboard. The pane shows it to `keyPressed`
//! before the program sees a key, and nothing is taken until a row is chosen:
//! Enter with no row chosen runs what is typed, as always.
const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;

const input = @import("../../input.zig");
const global = @import("../../global.zig");
const thread_role = @import("../../sync/thread_role.zig");
const win32 = @import("../win32.zig");
const win32_session_persistence = @import("../win32_session_persistence.zig");
const win32_theme = @import("../win32_theme.zig");
const win32_types = @import("../win32_types.zig");
const win32_uia = @import("../win32_uia/mod.zig");
const c = @import("consts.zig");
const child_window = @import("child_window.zig");
const fancy_menu = @import("fancy_menu.zig");
const gdi = @import("gdi.zig");
const paint_text = @import("text.zig");
const suggest = @import("suggest.zig");
const sys = @import("sys.zig");
const win32_input = @import("input.zig");

const App = win32.App;
const Host = win32.Host;
const Surface = win32.Surface;
const HDC = win32_types.HDC;
const HWND = win32_types.HWND;
const LPARAM = win32_types.LPARAM;
const LRESULT = win32_types.LRESULT;
const RECT = sys.RECT;
const UINT = win32_types.UINT;
const WPARAM = win32_types.WPARAM;

const log = std.log.scoped(.win32);
const class_name = std.unicode.utf8ToUtf16LeStringLiteral("najm.win32.suggest");
const history_filename = "command-history.txt";
const max_history_bytes = 8 * 1024 * 1024;
/// Past this Najm's own file is cut to its newer half when it is read.
const trim_history_bytes = 1024 * 1024;

/// How long after a key the shell has echoed it, and how often to look again
/// for a slower one.
const refresh_ms = 30;
const refresh_tries = 6;

/// The commands the list offers, shared by every window.
pub const Store = struct {
    history: suggest.History = .{},
    loaded: bool = false,

    pub fn deinit(self: *Store, alloc: Allocator) void {
        self.history.deinit(alloc);
    }

    /// Read the shells' history files, then Najm's own, whose commands count
    /// as the newest. Once, at the first key that could use the list.
    fn load(self: *Store, app: *App) void {
        if (self.loaded) return;
        self.loaded = true;
        // A test must not read the history of whoever runs it.
        if (builtin.is_test) return;
        const alloc = app.core_app.alloc;
        for ([_]struct { env: []const u8, path: []const u8 }{
            .{ .env = "APPDATA", .path = "Microsoft\\Windows\\PowerShell\\PSReadLine\\ConsoleHost_history.txt" },
            .{ .env = "USERPROFILE", .path = ".zsh_history" },
            .{ .env = "USERPROFILE", .path = ".bash_history" },
        }) |file| {
            const root = global.environ().getAlloc(alloc, file.env) catch continue;
            defer alloc.free(root);
            const path = std.fs.path.join(alloc, &.{ root, file.path }) catch continue;
            defer alloc.free(path);
            const bytes = readFile(alloc, path, max_history_bytes) orelse continue;
            defer alloc.free(bytes);
            self.history.addFile(alloc, bytes) catch return;
        }
        const path = app.localAppDataPath(history_filename) orelse return;
        defer alloc.free(path);
        const bytes = readFile(alloc, path, max_history_bytes) orelse return;
        defer alloc.free(bytes);
        self.history.addFile(alloc, bytes) catch return;
        const kept = (suggest.tidied(alloc, bytes, trim_history_bytes) catch return) orelse return;
        defer alloc.free(kept);
        replaceFile(alloc, path, kept) catch |err| log.warn("command history not tidied err={}", .{err});
    }

    /// Keep a command that was just run.
    fn record(self: *Store, app: *App, command: []const u8) void {
        const alloc = app.core_app.alloc;
        if (!(self.history.add(alloc, command) catch return)) return;
        const path = app.localAppDataPath(history_filename) orelse return;
        defer alloc.free(path);
        append(alloc, path, std.mem.trim(u8, command, " \t\r\n")) catch |err| {
            log.warn("command history not saved err={}", .{err});
        };
    }
};

/// The file's newest `max` bytes, whole lines only.
fn readFile(alloc: Allocator, path: []const u8, max: u64) ?[]u8 {
    const io = global.io();
    // One attempt: this is the UI thread, and a busy file is only a shorter list.
    const file = sys.dirOpenFileOnce(std.Io.Dir.cwd(), path, .{ .allow_directory = false }) catch return null;
    defer file.close(io);
    const size = file.length(io) catch return null;
    const start = size -| max;
    const bytes = alloc.alloc(u8, @intCast(size - start)) catch return null;
    defer alloc.free(bytes);
    const read = file.readPositionalAll(io, bytes, start) catch return null;
    return alloc.dupe(u8, if (start == 0) bytes[0..read] else suggest.linesAfter(bytes[0..read], 0)) catch null;
}

/// All of it or none of it: a crash or a full disk leaves the file as it was.
fn replaceFile(alloc: Allocator, path: []const u8, bytes: []const u8) !void {
    const temporary = try std.fmt.allocPrint(alloc, "{s}.{d}.tmp", .{ path, sys.GetCurrentProcessId() });
    defer alloc.free(temporary);
    try win32_session_persistence.writeFileAtomic(path, temporary, bytes);
}

fn append(alloc: Allocator, path: []const u8, command: []const u8) !void {
    const io = global.io();
    if (std.fs.path.dirname(path)) |dir| {
        std.Io.Dir.createDirAbsolute(io, dir, .default_dir) catch |err| switch (err) {
            error.PathAlreadyExists => {},
            else => return err,
        };
    }
    const line = try std.fmt.allocPrint(alloc, "{s}\n", .{command});
    defer alloc.free(line);
    // Locked: a second Najm process that found the same end would write over
    // this line.
    const file = try std.Io.Dir.createFileAbsolute(io, path, .{ .truncate = false, .lock = .exclusive });
    defer file.close(io);
    try file.writePositionalAll(io, line, try file.length(io));
}

test "suggest popup: the history file grows by a line, is replaced whole and is read from its end" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(std.testing.io, ".", alloc);
    defer alloc.free(dir);
    const path = try std.fs.path.join(alloc, &.{ dir, "najm", history_filename });
    defer alloc.free(path);

    try append(alloc, path, "git log");
    try append(alloc, path, "git diff");
    try expectFile(alloc, path, max_history_bytes, "git log\ngit diff\n");
    // Past the limit the oldest lines go, not the whole history.
    try expectFile(alloc, path, 12, "git diff\n");
    try replaceFile(alloc, path, "git diff\n");
    try append(alloc, path, "git show");
    try expectFile(alloc, path, max_history_bytes, "git diff\ngit show\n");
}

fn expectFile(alloc: Allocator, path: []const u8, max: u64, want: []const u8) !void {
    const bytes = readFile(alloc, path, max) orelse return error.TestExpectedHistory;
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings(want, bytes);
}

/// One window's list. A row is one command; the last line says how many there
/// are and which keys do what.
pub const Popup = struct {
    hwnd: ?HWND = null,
    uia: ?*win32_uia.ChromeControlProvider = null,
    /// The pane the list is for, while it is shown or waits for the echo.
    surface: ?*Surface = null,
    visible: bool = false,
    /// What was typed when `matches` was made. Owned.
    typed: ?[:0]const u8 = null,
    matches: std.ArrayList(suggest.Match) = .empty,
    selected: ?usize = null,
    top: usize = 0,
    rows: usize = 0,
    tries: u8 = 0,
    /// Esc closed the list for this line.
    dismissed: bool = false,
    /// The release of a key whose press the list took.
    swallow_release: ?input.Key = null,

    /// Frees what the list holds. The window is the host's to destroy.
    pub fn deinit(self: *Popup, alloc: Allocator) void {
        if (self.typed) |typed| alloc.free(typed);
        self.matches.deinit(alloc);
        self.* = .{};
    }

    /// Take the list down and stop waiting for the shell.
    pub fn hide(self: *Popup) void {
        if (self.surface) |surface| {
            if (surface.hwnd) |hwnd| _ = sys.KillTimer(hwnd, c.SUGGEST_TIMER_ID);
        }
        self.surface = null;
        self.close();
    }

    fn close(self: *Popup) void {
        self.selected = null;
        self.top = 0;
        if (!self.visible) return;
        self.visible = false;
        if (self.hwnd) |hwnd| _ = sys.ShowWindow(hwnd, c.SW_HIDE);
    }

    /// `surface` lost the keyboard, scrolled or is going away.
    pub fn leave(self: *Popup, surface: *const Surface) void {
        if (self.surface == surface) self.hide();
    }

    fn select(self: *Popup, index: ?usize) void {
        self.selected = index;
        self.top = suggest.scrolledTop(self.top, index orelse 0, self.rows, self.matches.items.len);
        const hwnd = self.hwnd orelse return;
        _ = sys.InvalidateRect(hwnd, null, 0);
        if (index != null) if (self.uia) |provider| provider.raiseNameChanged();
    }
};

/// What a key press does while the list is open.
const KeyAction = union(enum) {
    /// Not the list's key.
    pass,
    select: ?usize,
    accept: struct { index: usize, run: bool },
    dismiss,
};

fn keyAction(event: input.KeyEvent, selected: ?usize, rows: usize, count: usize) KeyAction {
    if (count == 0) return .pass;
    if (event.mods.ctrl or event.mods.alt or event.mods.shift or event.mods.super) return .pass;
    const last = count - 1;
    const page = @max(rows, 1);
    switch (event.key) {
        .arrow_down => return .{ .select = if (selected) |i| @min(i + 1, last) else 0 },
        .escape => return .dismiss,
        else => {},
    }
    // Until a row is chosen these are the shell's.
    const at = selected orelse return .pass;
    return switch (event.key) {
        .arrow_up => .{ .select = if (at == 0) null else at - 1 },
        .page_down => .{ .select = @min(at + page, last) },
        .page_up => .{ .select = at -| page },
        .enter, .numpad_enter => .{ .accept = .{ .index = at, .run = true } },
        .tab => .{ .accept = .{ .index = at, .run = false } },
        else => .pass,
    };
}

test "suggest popup: no key but Down and Esc is taken until a row is chosen" {
    const expectEqual = std.testing.expectEqual;
    for ([_]input.Key{ .arrow_up, .enter, .tab, .page_down, .page_up, .arrow_right, .key_a }) |key| {
        try expectEqual(KeyAction.pass, keyAction(.{ .key = key }, null, 8, 20));
    }
    try expectEqual(KeyAction{ .select = 0 }, keyAction(.{ .key = .arrow_down }, null, 8, 20));
    try expectEqual(KeyAction.dismiss, keyAction(.{ .key = .escape }, null, 8, 20));
    try expectEqual(KeyAction.pass, keyAction(.{ .key = .arrow_down }, null, 0, 0));
}

test "suggest popup: with a row chosen the keys move, run, insert and stop at the ends" {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(KeyAction{ .select = 19 }, keyAction(.{ .key = .arrow_down }, 19, 8, 20));
    try expectEqual(KeyAction{ .select = null }, keyAction(.{ .key = .arrow_up }, 0, 8, 20));
    try expectEqual(KeyAction{ .select = 19 }, keyAction(.{ .key = .page_down }, 15, 8, 20));
    try expectEqual(KeyAction{ .select = 0 }, keyAction(.{ .key = .page_up }, 3, 8, 20));
    try expectEqual(KeyAction{ .accept = .{ .index = 3, .run = true } }, keyAction(.{ .key = .enter }, 3, 8, 20));
    try expectEqual(KeyAction{ .accept = .{ .index = 3, .run = false } }, keyAction(.{ .key = .tab }, 3, 8, 20));
    try expectEqual(KeyAction.pass, keyAction(.{ .key = .enter, .mods = .{ .ctrl = true } }, 3, 8, 20));
    try expectEqual(KeyAction.pass, keyAction(.{ .key = .arrow_down, .mods = .{ .shift = true } }, 3, 8, 20));
}

/// Whether a press edits the line at its end, so the list should follow it.
/// Every other key (an arrow, a shortcut) closes the list: recalling a command
/// with Up is not typing one.
fn typesText(event: input.KeyEvent) bool {
    if (event.key == .backspace) return !event.mods.alt;
    // AltGr is Ctrl+Alt and types text.
    if (event.mods.ctrl != event.mods.alt or event.mods.super) return false;
    if (event.mods.alt and !event.consumed_mods.alt) return false;
    return event.utf8.len > 0 and event.utf8[0] >= 0x20 and event.utf8[0] != 0x7f;
}

test "suggest popup: typing and erasing refresh the list, keys that move do not" {
    try std.testing.expect(typesText(.{ .key = .key_g, .utf8 = "g" }));
    try std.testing.expect(typesText(.{ .key = .unidentified, .utf8 = "س" }));
    try std.testing.expect(typesText(.{ .key = .backspace, .utf8 = "\x08" }));
    try std.testing.expect(!typesText(.{ .key = .arrow_up }));
    try std.testing.expect(!typesText(.{ .key = .key_c, .utf8 = "c", .mods = .{ .ctrl = true } }));
    try std.testing.expect(!typesText(.{ .key = .key_b, .utf8 = "b", .mods = .{ .alt = true } }));
    try std.testing.expect(!typesText(.{ .key = .tab, .utf8 = "\t" }));
}

/// `surface` is about to send `event` to its program. True when the list took
/// the key, and the program must not see it.
pub fn keyPressed(surface: *Surface, event: input.KeyEvent) bool {
    const host = surface.host orelse return false;
    const popup = &host.suggest;
    if (event.action == .release) {
        if (popup.swallow_release != event.key) return false;
        popup.swallow_release = null;
        return true;
    }
    if (event.key.modifier()) return false;
    popup.swallow_release = null;
    if (!offersList(surface)) return false;

    if (popup.visible and popup.surface == surface) {
        const taken = switch (keyAction(event, popup.selected, popup.rows, popup.matches.items.len)) {
            .pass => false,
            .select => |index| taken: {
                popup.select(index);
                break :taken true;
            },
            .dismiss => taken: {
                popup.dismissed = true;
                popup.hide();
                break :taken true;
            },
            .accept => |pick| accept(surface, pick.index, pick.run),
        };
        if (taken) {
            popup.swallow_release = event.key;
            return true;
        }
    }

    if (event.key == .enter or event.key == .numpad_enter) {
        recordTyped(surface);
        popup.dismissed = false;
        popup.hide();
        return false;
    }
    if (!typesText(event)) {
        popup.hide();
        return false;
    }
    if (popup.dismissed) {
        // Esc holds for the line it was pressed on. Nothing typed yet is a
        // new one: Ctrl+C, or the old one rubbed out.
        if (!atEmptyLine(surface)) return false;
        popup.dismissed = false;
    }
    // The list is a key behind until the timer: Enter in between belongs to
    // what is typed, not to the row that was chosen before it.
    if (popup.selected != null) popup.select(null);
    const hwnd = surface.hwnd orelse return false;
    if (popup.surface != surface) popup.hide();
    popup.surface = surface;
    popup.tries = refresh_tries;
    _ = sys.SetTimer(hwnd, c.SUGGEST_TIMER_ID, refresh_ms, null);
    return false;
}

fn offersList(surface: *Surface) bool {
    return surface.app.config.@"command-suggestions" and
        surface.core_initialized and
        !surface.core_surface.child_exited and
        !surface.core_surface.shellListsSuggestions();
}

fn atEmptyLine(surface: *Surface) bool {
    const alloc = surface.app.core_app.alloc;
    const typed = (surface.core_surface.typedCommand(alloc) catch return false) orelse return false;
    defer alloc.free(typed);
    return std.mem.trim(u8, typed, " ").len == 0;
}

fn recordTyped(surface: *Surface) void {
    const app = surface.app;
    const alloc = app.core_app.alloc;
    const typed = (surface.core_surface.typedCommand(alloc) catch return) orelse return;
    defer alloc.free(typed);
    app.suggestions.load(app);
    app.suggestions.record(app, typed);
}

/// Put row `index` on the shell's line, and run it when `run`.
fn accept(surface: *Surface, index: usize, run: bool) bool {
    const host = surface.host orelse return false;
    const app = surface.app;
    const alloc = app.core_app.alloc;
    if (index >= host.suggest.matches.items.len) return false;
    // What is on the line now: the list may be a key behind it.
    const typed = (surface.core_surface.typedCommand(alloc) catch return false) orelse return false;
    defer alloc.free(typed);
    const command = host.suggest.matches.items[index].command;

    var bytes: std.Io.Writer.Allocating = .init(alloc);
    defer bytes.deinit();
    suggest.writeAccept(&bytes.writer, typed, command) catch return false;
    if (run) bytes.writer.writeByte('\r') catch return false;
    surface.core_surface.sendInput(bytes.written()) catch |err| {
        log.warn("suggestion not sent err={}", .{err});
        return false;
    };
    surface.noteProgramInput();
    // Before `record`, whose table may move; the command's bytes do not.
    host.suggest.hide();
    if (run) app.suggestions.record(app, command);
    return true;
}

/// The refresh timer: match what the shell shows as typed by now.
pub fn refresh(surface: *Surface) void {
    const surface_hwnd = surface.hwnd orelse return;
    const host = surface.host orelse {
        _ = sys.KillTimer(surface_hwnd, c.SUGGEST_TIMER_ID);
        return;
    };
    const popup = &host.suggest;
    if (popup.surface != surface or popup.tries == 0 or !offersList(surface)) {
        _ = sys.KillTimer(surface_hwnd, c.SUGGEST_TIMER_ID);
        return popup.leave(surface);
    }
    popup.tries -= 1;
    const last = popup.tries == 0;
    if (last) _ = sys.KillTimer(surface_hwnd, c.SUGGEST_TIMER_ID);

    const alloc = surface.app.core_app.alloc;
    const typed = (surface.core_surface.typedCommand(alloc) catch null) orelse {
        // The shell may be in the middle of redrawing its line.
        if (last) popup.close();
        return;
    };
    if (popup.visible) if (popup.typed) |before| if (std.mem.eql(u8, before, typed)) {
        alloc.free(typed);
        return;
    };
    if (popup.typed) |before| alloc.free(before);
    popup.typed = typed;
    surface.app.suggestions.load(surface.app);
    suggest.rank(alloc, &surface.app.suggestions.history, typed, &popup.matches) catch return popup.close();
    popup.selected = null;
    popup.top = 0;
    show(host, surface, typed) catch |err| {
        log.warn("suggestion list not shown err={}", .{err});
        popup.close();
    };
}

/// Where the list goes, in the pane's own pixels.
const Place = struct { rect: RECT, rows: usize };

const Metrics = struct {
    row: i32,
    /// The surface's edge above the first row and below the last.
    edge: i32,
    width: i32,
};

/// Fit `count` rows and the key line under the prompt's line, or over it when
/// there is more room there. No more than half the pane, or ten rows when half
/// is less: what the program printed stays readable. Null when not even one
/// row fits.
fn place(pane: RECT, line_left: i32, line_top: i32, line_bottom: i32, metrics: Metrics, count: usize) ?Place {
    if (count == 0 or metrics.row <= 0) return null;
    const half = @divTrunc(@divTrunc(pane.bottom - pane.top, metrics.row), 2);
    const wanted: i32 = @intCast(@min(count, @as(usize, @intCast(@max(half, 10)))));
    const extra = metrics.row + 2 * metrics.edge;
    const below = @divTrunc(pane.bottom - line_bottom - extra, metrics.row);
    const above = @divTrunc(line_top - pane.top - extra, metrics.row);
    const under = below >= wanted or below >= above;
    const rows = @min(wanted, if (under) below else above);
    if (rows < 1) return null;
    const height = rows * metrics.row + extra;
    const top = if (under) line_bottom else line_top - height;
    const width = @min(metrics.width, pane.right - pane.left);
    const left = std.math.clamp(line_left, pane.left, pane.right - width);
    return .{
        .rect = .{ .left = left, .top = top, .right = left + width, .bottom = top + height },
        .rows = @intCast(rows),
    };
}

test "suggest popup: the list goes under the prompt, over it at the pane's end, and stays inside" {
    const expectEqual = std.testing.expectEqual;
    const pane: RECT = .{ .left = 0, .top = 0, .right = 800, .bottom = 600 };
    const metrics: Metrics = .{ .row = 20, .edge = 4, .width = 300 };

    // At the top: under the line, at most half the pane's 30 rows.
    const under = place(pane, 40, 0, 18, metrics, 200).?;
    try expectEqual(@as(usize, 15), under.rows);
    try expectEqual(RECT{ .left = 40, .top = 18, .right = 340, .bottom = 18 + 16 * 20 + 8 }, under.rect);

    // At the bottom: over the line, ending at it.
    const over = place(pane, 700, 580, 598, metrics, 3).?;
    try expectEqual(@as(usize, 3), over.rows);
    try expectEqual(@as(i32, 580), over.rect.bottom);
    try expectEqual(@as(i32, 800), over.rect.right);

    // A short pane shows what fits, a tiny one nothing.
    try expectEqual(@as(usize, 2), place(.{ .left = 0, .top = 0, .right = 200, .bottom = 90 }, 0, 0, 18, metrics, 50).?.rows);
    try expectEqual(@as(?Place, null), place(.{ .left = 0, .top = 0, .right = 200, .bottom = 40 }, 0, 0, 18, metrics, 50));
    // Narrower than the list: the pane's width.
    try expectEqual(@as(i32, 200), place(.{ .left = 0, .top = 0, .right = 200, .bottom = 600 }, 50, 0, 18, metrics, 5).?.rect.right);
}

fn show(host: *Host, surface: *Surface, typed: []const u8) !void {
    const popup = &host.suggest;
    const pane_hwnd = surface.hwnd orelse return;
    const host_hwnd = host.hwnd orelse return;
    if (popup.matches.items.len == 0 or
        sys.IsWindowVisible(pane_hwnd) == 0 or
        sys.IsIconic(host_hwnd) != 0) return popup.close();

    var pane: RECT = undefined;
    if (sys.GetWindowRect(pane_hwnd, &pane) == 0) return popup.close();
    const cursor = surface.core_surface.cursorRect();
    // Cells, as the grid counts them: a wide letter is two, a mark none.
    const cells: i32 = @intCast(@min(paint_text.displayWidth(typed), 4096));
    const spot = place(
        pane,
        pane.left + cursor.left - cells * (cursor.right - cursor.left) - host.scaled(row_padding),
        pane.top + cursor.top,
        pane.top + cursor.bottom,
        .{
            .row = host.scaled(24),
            .edge = host.scaled(4),
            .width = listWidth(host, popup.matches.items),
        },
        popup.matches.items.len,
    ) orelse return popup.close();
    popup.rows = spot.rows;

    const hwnd = popup.hwnd orelse try create(host, host_hwnd);
    if (!popup.visible) {
        const theme = listTheme(host);
        fancy_menu.stylePopup(hwnd, theme.is_dark, theme.overlay_border);
    }
    _ = sys.SetWindowPos(
        hwnd,
        null,
        spot.rect.left,
        spot.rect.top,
        spot.rect.right - spot.rect.left,
        spot.rect.bottom - spot.rect.top,
        c.SWP_NOACTIVATE,
    );
    // No motion: this follows every key.
    _ = sys.ShowWindow(hwnd, c.SW_SHOWNOACTIVATE);
    _ = sys.InvalidateRect(hwnd, null, 0);
    popup.visible = true;
}

const row_padding = 10;

/// Wide enough for the longest command, within reason, and for the key line.
fn listWidth(host: *Host, matches: []const suggest.Match) i32 {
    var longest: usize = 0;
    for (matches) |match| longest = @max(longest, match.command.len);
    const per_character = host.scaled(8);
    const text = @as(i32, @intCast(@min(longest, 90))) * per_character + 2 * host.scaled(row_padding);
    return std.math.clamp(text, host.scaled(420), host.scaled(760));
}

fn create(host: *Host, host_hwnd: HWND) !HWND {
    try ensureClass(host.app);
    const hwnd = sys.CreateWindowExW(
        c.WS_EX_NOACTIVATE | c.WS_EX_TOOLWINDOW,
        class_name,
        std.unicode.utf8ToUtf16LeStringLiteral(""),
        c.WS_POPUP,
        0,
        0,
        0,
        0,
        host_hwnd,
        null,
        host.app.hinstance,
        null,
    ) orelse return child_window.lastError();
    child_window.setWindowData(hwnd, host);
    host.suggest.hwnd = hwnd;
    host.suggest.uia = host.createChromeUiaProvider(hwnd, .{
        .ctx = @ptrCast(host),
        .role = .live_text,
        .name = &accessibleName,
    });
    return hwnd;
}

var class_registered = false;

fn ensureClass(app: *App) !void {
    if (class_registered) return;
    const wc: sys.WNDCLASSEXW = .{
        .cbSize = @sizeOf(sys.WNDCLASSEXW),
        .style = 0,
        .lpfnWndProc = &windowProc,
        .cbClsExtra = 0,
        .cbWndExtra = 0,
        .hInstance = app.hinstance,
        .hIcon = null,
        .hCursor = sys.LoadCursorW(null, c.IDC_ARROW),
        .hbrBackground = null,
        .lpszMenuName = null,
        .lpszClassName = class_name,
        .hIconSm = null,
    };
    if (sys.RegisterClassExW(&wc) == 0) return child_window.lastError();
    class_registered = true;
}

/// What a screen reader says: the chosen command and its place.
fn accessibleName(ctx: *anyopaque, _: usize, buf: []u8) []const u8 {
    const host: *Host = @ptrCast(@alignCast(ctx));
    const popup = &host.suggest;
    const count = popup.matches.items.len;
    if (!popup.visible or count == 0) return "";
    const index = popup.selected orelse
        return std.fmt.bufPrint(buf, "{d} suggested commands", .{count}) catch "";
    return chosenName(buf, popup.matches.items[index].command, index, count);
}

/// A command longer than the buffer is read cut short, never left out.
fn chosenName(buf: []u8, command: []const u8, index: usize, count: usize) []const u8 {
    var where_buf: [48]u8 = undefined;
    const where = std.fmt.bufPrint(&where_buf, ", {d} of {d}", .{ index + 1, count }) catch "";
    const spoken = paint_text.utf8BoundedPrefix(command, buf.len -| where.len);
    return std.fmt.bufPrint(buf, "{s}{s}", .{ spoken, where }) catch "";
}

test "suggest popup: a long command is read cut short, on a whole letter" {
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("git log, 1 of 9", chosenName(&buf, "git log", 0, 9));
    try std.testing.expectEqualStrings("git log , 2 of 9", chosenName(&buf, "git log --oneline", 1, 9));
    // Seven bytes are left, and each letter takes two.
    try std.testing.expectEqualStrings("سلا, 3 of 10", chosenName(&buf, "سلام عليكم", 2, 10));
}

fn windowProc(hwnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.winapi) LRESULT {
    thread_role.assertWindowProc();
    const host = child_window.windowData(Host, hwnd);
    switch (msg) {
        c.WM_ERASEBKGND => return 1,
        c.WM_MOUSEACTIVATE => return c.MA_NOACTIVATE,
        c.WM_PAINT => {
            var ps: sys.PAINTSTRUCT = undefined;
            const hdc = sys.BeginPaint(hwnd, &ps);
            defer _ = sys.EndPaint(hwnd, &ps);
            if (host) |value| paint(value, hwnd, hdc);
            return 0;
        },
        c.WM_LBUTTONUP => {
            const value = host orelse return 0;
            const popup = &value.suggest;
            const y = win32.signedHighWord(win32_input.lParamBits(lParam));
            const index = rowAt(y, value.scaled(4), value.scaled(24), popup.top, popup.rows, popup.matches.items.len) orelse return 0;
            if (popup.surface) |surface| _ = accept(surface, index, false);
            return 0;
        },
        c.WM_MOUSEWHEEL => {
            const value = host orelse return 0;
            const popup = &value.suggest;
            const down = win32_input.wheelDeltaFromWParam(wParam) < 0;
            const most = popup.matches.items.len -| popup.rows;
            popup.top = if (down) @min(popup.top + 3, most) else popup.top -| 3;
            _ = sys.InvalidateRect(hwnd, null, 0);
            return 0;
        },
        c.WM_GETOBJECT => if (host) |value| if (value.suggest.uia) |provider| {
            if (win32_uia.returnChromeControlProvider(hwnd, wParam, lParam, provider)) |result| return result;
        },
        else => {},
    }
    return sys.DefWindowProcW(hwnd, msg, wParam, lParam);
}

fn rowAt(y: i32, edge: i32, row: i32, top: usize, rows: usize, count: usize) ?usize {
    if (y < edge or row <= 0) return null;
    const line: usize = @intCast(@divTrunc(y - edge, row));
    if (line >= rows or top + line >= count) return null;
    return top + line;
}

test "suggest popup: a click names the row under it, not the key line" {
    try std.testing.expectEqual(@as(?usize, 5), rowAt(4, 4, 20, 5, 3, 50));
    try std.testing.expectEqual(@as(?usize, 7), rowAt(63, 4, 20, 5, 3, 50));
    try std.testing.expectEqual(@as(?usize, null), rowAt(64, 4, 20, 5, 3, 50));
    try std.testing.expectEqual(@as(?usize, null), rowAt(2, 4, 20, 5, 3, 50));
}

/// The list lies on its pane, so it takes the pane's background. High Contrast
/// keeps the system's colours.
fn listTheme(host: *Host) win32_theme.ThemeColors {
    const theme = &host.app.resolved_theme;
    if (win32.isHighContrastActive()) return theme.*;
    const surface = host.suggest.surface orelse return theme.*;
    return win32.terminalPopupTheme(theme, surface.tab_background);
}

const RowColors = struct { fill: u32, text: u32, matched: u32 };

/// High Contrast's chosen row is the system highlight, and only the system's
/// highlight text is sure to be read on it.
fn rowColors(theme: win32_theme.ThemeColors, chosen: bool) RowColors {
    if (chosen and win32.isHighContrastActive()) {
        const text = sys.GetSysColor(c.COLOR_HIGHLIGHTTEXT);
        return .{ .fill = sys.GetSysColor(c.COLOR_HIGHLIGHT), .text = text, .matched = text };
    }
    return .{
        .fill = fancy_menu.highlightColor(theme.overlay_bg, theme.accent, theme.is_dark),
        .text = theme.text_primary,
        .matched = theme.accent,
    };
}

fn paint(host: *Host, hwnd: HWND, screen: HDC) void {
    var client: RECT = undefined;
    if (sys.GetClientRect(hwnd, &client) == 0) return;
    // Off screen first: the list repaints on every key.
    var hdc: HDC = undefined;
    const buffer = sys.BeginBufferedPaint(screen, &client, 0, null, &hdc);
    if (buffer == null) hdc = screen;
    defer if (buffer) |value| {
        _ = sys.EndBufferedPaint(value, 1);
    };

    const popup = &host.suggest;
    const theme = listTheme(host);
    gdi.fillSolidRect(hdc, client, theme.overlay_bg);
    _ = sys.SetBkMode(hdc, c.TRANSPARENT);
    const previous = if (host.preview_font) |font| sys.SelectObject(hdc, font) else null;
    defer Host.restoreFont(hdc, previous);

    const row_height = host.scaled(24);
    const pad = host.scaled(row_padding);
    var row: RECT = .{ .left = 0, .top = host.scaled(4), .right = client.right, .bottom = host.scaled(4) + row_height };
    const items = popup.matches.items;
    const end = @min(popup.top + popup.rows, items.len);
    const typed = std.mem.trimStart(u8, popup.typed orelse "", " ");
    for (items[@min(popup.top, end)..end], popup.top..) |item, index| {
        const chosen = popup.selected == index;
        const colors = rowColors(theme, chosen);
        if (chosen) {
            const inset = host.scaled(4);
            gdi.drawRoundedRect(hdc, .{
                .left = inset,
                .top = row.top,
                .right = row.right - inset,
                .bottom = row.bottom,
            }, colors.fill, colors.fill, host.scaled(4));
        }
        drawCommand(hdc, item.command, typed, .{
            .left = row.left + pad,
            .top = row.top,
            .right = row.right - pad,
            .bottom = row.bottom,
        }, colors.text, colors.matched);
        row.top += row_height;
        row.bottom += row_height;
    }

    const font = host.selectChromeFont(hdc);
    defer Host.restoreFont(hdc, font);
    gdi.fillSolidRect(hdc, .{ .left = 0, .top = row.top, .right = client.right, .bottom = row.top + 1 }, theme.overlay_border);
    row.top += host.scaled(2);
    row.bottom = client.bottom;
    row.left += pad;
    row.right -= pad;
    var count_buf: [48]u8 = undefined;
    const count = countText(&count_buf, popup.selected, items.len);
    const count_width = drawText(hdc, count, row, theme.text_secondary, c.DT_RIGHT);
    row.right -= count_width + pad;
    const keys = if (popup.selected == null)
        "\u{2193} choose    Esc close"
    else
        "Enter run    Tab insert    Esc close";
    _ = drawText(hdc, keys, row, theme.text_secondary, c.DT_LEFT);
}

fn countText(buf: []u8, selected: ?usize, count: usize) []const u8 {
    if (selected) |index| return std.fmt.bufPrint(buf, "{d} / {d}", .{ index + 1, count }) catch "";
    const noun = if (count == 1) "match" else "matches";
    return std.fmt.bufPrint(buf, "{d} {s}", .{ count, noun }) catch "";
}

test "suggest popup: the count reads right for one, many and a chosen row" {
    var buf: [48]u8 = undefined;
    try std.testing.expectEqualStrings("1 match", countText(&buf, null, 1));
    try std.testing.expectEqualStrings("300 matches", countText(&buf, null, 300));
    try std.testing.expectEqualStrings("3 / 45", countText(&buf, 2, 45));
}

/// Draw `command` with the part that matches `typed` in the accent colour.
/// Only a plain ASCII command is drawn in parts: Arabic letters join and
/// reorder across a cut.
fn drawCommand(hdc: HDC, command: []const u8, typed: []const u8, rect: RECT, fg: u32, accent: u32) void {
    const at = matchedAt(command, typed) orelse {
        _ = drawText(hdc, command, rect, fg, c.DT_LEFT);
        return;
    };
    var rest = rect;
    rest.left += drawText(hdc, command[0..at], rest, fg, c.DT_LEFT);
    if (rest.left >= rest.right) return;
    rest.left += drawText(hdc, command[at..][0..typed.len], rest, accent, c.DT_LEFT);
    if (rest.left >= rest.right) return;
    _ = drawText(hdc, command[at + typed.len ..], rest, fg, c.DT_LEFT);
}

fn matchedAt(command: []const u8, typed: []const u8) ?usize {
    if (typed.len == 0) return null;
    for (command) |byte| if (byte >= 0x80) return null;
    return std.ascii.findIgnoreCase(command, typed);
}

test "suggest popup: the typed part is marked in ASCII commands only" {
    try std.testing.expectEqual(@as(?usize, 5), matchedAt("sudo git pull", "GIT"));
    try std.testing.expectEqual(@as(?usize, null), matchedAt("git status", "gst"));
    try std.testing.expectEqual(@as(?usize, null), matchedAt("echo سلام", "echo"));
}

/// Draw `text` on one line, cut with an ellipsis, and return its width.
fn drawText(hdc: HDC, text: []const u8, rect: RECT, color: u32, alignment: UINT) i32 {
    if (text.len == 0) return 0;
    var buf: [suggest.max_command_bytes + 1]u16 = undefined;
    const len: i32 = @intCast(paint_text.utf8ToUtf16LeBounded(&buf, text));
    const flags = c.DT_VCENTER | c.DT_SINGLELINE | c.DT_NOPREFIX;
    var measured = rect;
    _ = sys.DrawTextW(hdc, @ptrCast(&buf), len, &measured, flags | c.DT_CALCRECT);
    _ = sys.SetTextColor(hdc, color);
    var target = rect;
    _ = sys.DrawTextW(hdc, @ptrCast(&buf), len, &target, flags | alignment | c.DT_END_ELLIPSIS);
    return measured.right - measured.left;
}

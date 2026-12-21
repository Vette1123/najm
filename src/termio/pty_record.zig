//! Najm: an opt-in recorder for what one terminal receives from its pty and
//! when it resizes, written as a replay script for
//! `src/terminal/resize_replay.zig` (`size`, `pty conpty`, `send`,
//! `resize`). A screen that goes wrong in use can then be replayed through
//! the same terminal code, byte for byte.
//!
//! Set `NAJM_PTY_RECORD_DIR` to a directory to turn it on; each terminal
//! writes `najm-<pid>-<n>.vt` there. A file past `rotate_bytes` is renamed
//! to `.prev.vt` and a new one starts at the current size, so the disk use
//! stays near twice that per terminal. Off when the variable is unset.

const std = @import("std");
const global = @import("../global.zig");
const internal_os = @import("../os/main.zig");

pub const rotate_bytes: u64 = 32 * 1024 * 1024;

var next_id = std.atomic.Value(u32).init(0);

pub const Recorder = struct {
    mutex: std.Io.Mutex = .init,
    file: ?std.Io.File = null,
    path: ?[]u8 = null,
    alloc: ?std.mem.Allocator = null,
    written: u64 = 0,
    cols: u16 = 0,
    rows: u16 = 0,

    pub fn init(alloc: std.mem.Allocator, cols: u16, rows: u16) Recorder {
        const dir = (internal_os.getEnvVarOwnedTrimmedNotEmpty(alloc, "NAJM_PTY_RECORD_DIR") catch return .{}) orelse return .{};
        defer alloc.free(dir);
        return openIn(alloc, dir, cols, rows);
    }

    /// A recorder writing into `dir`, or an off one when `dir` is a share
    /// or a device: a recording holds whatever the screen showed, and a
    /// stalled share would block the pty reader on every write.
    pub fn openIn(alloc: std.mem.Allocator, dir: []const u8, cols: u16, rows: u16) Recorder {
        if (internal_os.path.isNetworkOrDevicePath(dir)) return .{};
        pruneOld(dir, std.Io.Timestamp.now(global.io(), .real).toSeconds());
        const pid = if (@import("builtin").os.tag == .windows) std.os.windows.GetCurrentProcessId() else 0;
        const name = std.fmt.allocPrint(alloc, "najm-{d}-{d}.vt", .{ pid, next_id.fetchAdd(1, .monotonic) }) catch return .{};
        defer alloc.free(name);
        const path = std.fs.path.join(alloc, &.{ dir, name }) catch return .{};
        var self: Recorder = .{ .path = path, .alloc = alloc, .cols = cols, .rows = rows };
        self.open("") catch {
            alloc.free(path);
            return .{};
        };
        return self;
    }

    pub fn deinit(self: *Recorder) void {
        self.mutex.lockUncancelable(global.io());
        if (self.file) |f| f.close(global.io());
        if (self.path) |p| self.alloc.?.free(p);
        self.* = .{};
    }

    /// Bytes the terminal is about to process. The caller holds the lock
    /// the terminal is changed under, so the file keeps the order the
    /// terminal saw output and resizes in.
    pub fn output(self: *Recorder, bytes: []const u8) void {
        self.mutex.lockUncancelable(global.io());
        defer self.mutex.unlock(global.io());
        if (self.file == null) return;
        // One write per read (up to 64 KiB of escaped lines), not one per
        // 4 KiB line: the reader waits on this write.
        var buf: [64 * 1024]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buf);
        var i: usize = 0;
        while (i < bytes.len) {
            if (buf.len - w.end < line_max) {
                self.writeRaw(w.buffered());
                w.end = 0;
            }
            const end = @min(bytes.len, i + line_bytes);
            w.writeAll("send ") catch unreachable;
            writeEscaped(&w, bytes[i..end]) catch unreachable;
            w.writeByte('\n') catch unreachable;
            i = end;
        }
        self.writeRaw(w.buffered());
        self.maybeRotate();
    }

    /// Input bytes per `send` line, and the most one escapes to (4 bytes
    /// each, the prefix, the newline).
    const line_bytes = 4096;
    const line_max = line_bytes * 4 + "send \n".len;

    pub fn resize(self: *Recorder, cols: u16, rows: u16) void {
        self.mutex.lockUncancelable(global.io());
        defer self.mutex.unlock(global.io());
        if (self.file == null) return;
        self.cols = cols;
        self.rows = rows;
        var buf: [48]u8 = undefined;
        const line = std.fmt.bufPrint(&buf, "resize {d} {d}\n", .{ cols, rows }) catch return;
        self.writeRaw(line);
    }

    fn open(self: *Recorder, note: []const u8) !void {
        const file = try std.Io.Dir.cwd().createFile(global.io(), self.path.?, .{ .truncate = true });
        self.file = file;
        self.written = 0;
        var buf: [192]u8 = undefined;
        self.writeRaw(try std.fmt.bufPrint(&buf, "# recorded by Najm\n{s}size {d} {d}\npty conpty\n", .{ note, self.cols, self.rows }));
    }

    fn maybeRotate(self: *Recorder) void {
        if (self.written < rotate_bytes) return;
        const alloc = self.alloc.?;
        const path = self.path.?;
        self.file.?.close(global.io());
        self.file = null;
        const prev = std.fmt.allocPrint(alloc, "{s}.prev.vt", .{path[0 .. path.len - ".vt".len]}) catch return;
        defer alloc.free(prev);
        // A failed rename ends the recording: reopening would truncate the
        // only copy of what was recorded.
        std.Io.Dir.cwd().rename(path, .cwd(), prev, global.io()) catch return;
        self.open("# rotated: this file starts on a blank screen, the screen before it is in .prev.vt\n") catch {};
    }

    fn writeRaw(self: *Recorder, bytes: []const u8) void {
        const file = self.file orelse return;
        file.writeStreamingAll(global.io(), bytes) catch {
            // A full disk or a removed directory ends the recording, never
            // the terminal.
            file.close(global.io());
            self.file = null;
            return;
        };
        self.written += bytes.len;
    }
};

/// Recordings are kept this long; every new terminal deletes older ones,
/// so a recording left on does not fill the disk.
pub const keep_seconds: i64 = 2 * 24 * 60 * 60;

/// Deletes this recorder's own files (`najm-*.vt`) in `dir` last written
/// before `now - keep_seconds`. Anything else in the directory is left.
pub fn pruneOld(dir_path: []const u8, now: i64) void {
    const io = global.io();
    var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch return) |entry| {
        if (entry.kind != .file or !isRecording(entry.name)) continue;
        const stat = dir.statFile(io, entry.name, .{}) catch continue;
        const written: i64 = stat.mtime.toSeconds();
        if (now - written > keep_seconds) dir.deleteFile(io, entry.name) catch {};
    }
}

pub fn isRecording(name: []const u8) bool {
    return std.mem.startsWith(u8, name, "najm-") and std.mem.endsWith(u8, name, ".vt");
}

/// Writes `bytes` with the escapes `resize_replay`'s `send` decodes: every
/// control byte, every byte past ASCII, the backslash, and spaces (the
/// replay trims a line's edges, and a run of spaces is cheaper to keep
/// exact than to reason about).
pub fn writeEscaped(w: *std.Io.Writer, bytes: []const u8) !void {
    for (bytes) |b| switch (b) {
        0x1b => try w.writeAll("\\e"),
        '\r' => try w.writeAll("\\r"),
        '\n' => try w.writeAll("\\n"),
        '\t' => try w.writeAll("\\t"),
        '\\' => try w.writeAll("\\\\"),
        0x21...0x5b, 0x5d...0x7e => try w.writeByte(b),
        else => try w.print("\\x{x:0>2}", .{b}),
    };
}

test "pruning deletes only old recordings" {
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    for ([_][]const u8{ "najm-1-0.vt", "najm-1-0.prev.vt", "notes.txt" }) |name| {
        const f = try tmp.dir.createFile(std.testing.io, name, .{});
        f.close(std.testing.io);
    }
    const path = try tmp.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(path);

    // Just written: nothing is old enough.
    pruneOld(path, std.Io.Timestamp.now(std.testing.io, .real).toSeconds());
    try tmp.dir.access(std.testing.io, "najm-1-0.vt", .{});

    // Three days on: both recordings go, the other file stays.
    pruneOld(path, std.Io.Timestamp.now(std.testing.io, .real).toSeconds() + 3 * 24 * 60 * 60);
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, "najm-1-0.vt", .{}));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, "najm-1-0.prev.vt", .{}));
    try tmp.dir.access(std.testing.io, "notes.txt", .{});
}

test "a recorded chunk escapes into what the replay decodes" {
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try writeEscaped(&w, "\x1b[2K ok\\\r\n\t\xe2\x97\x8f");
    try std.testing.expectEqualStrings("\\e[2K\\x20ok\\\\\\r\\n\\t\\xe2\\x97\\x8f", w.buffered());
}

test "a share or device directory is never recorded into" {
    var rec = Recorder.openIn(std.testing.allocator, "\\\\server\\share", 80, 24);
    defer rec.deinit();
    try std.testing.expect(rec.file == null);
}

test "a large read is recorded as whole send lines, in order with resizes" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(std.testing.io, ".", alloc);
    defer alloc.free(dir);

    var rec = Recorder.openIn(alloc, dir, 80, 24);
    try std.testing.expect(rec.file != null);
    // Every byte escapes to four: 12 lines of 16 KiB, past one 64 KiB batch.
    const read = try alloc.alloc(u8, Recorder.line_bytes * 12);
    defer alloc.free(read);
    @memset(read, 0x80);
    rec.output(read);
    rec.resize(100, 40);
    rec.output("ok");
    rec.deinit();

    var it = tmp.dir.iterate();
    const entry = (try it.next(std.testing.io)).?;
    const text = try tmp.dir.readFileAlloc(std.testing.io, entry.name, alloc, .limited(1 << 20));
    defer alloc.free(text);
    try std.testing.expect(std.mem.startsWith(u8, text, "# recorded by Najm\nsize 80 24\npty conpty\n"));
    try std.testing.expectEqual(@as(usize, 13), std.mem.count(u8, text, "send "));
    const escaped: [Recorder.line_bytes][4]u8 = @splat("\\x80".*);
    const full_line = try std.mem.concat(alloc, u8, &.{ "send ", std.mem.sliceAsBytes(&escaped), "\n" });
    defer alloc.free(full_line);
    try std.testing.expectEqual(@as(usize, 12), std.mem.count(u8, text, full_line));
    try std.testing.expect(std.mem.endsWith(u8, text, "resize 100 40\nsend ok\n"));
}

//! What the suggestion list offers: the commands run before, matched against
//! what is typed at the prompt. Pure: the pane reads the typed text and draws
//! the list, `suggest_popup.zig` shows it.

const std = @import("std");
const Allocator = std.mem.Allocator;

/// Past this a line is a pasted script, not a command to offer again.
pub const max_command_bytes = 1024;

pub const History = struct {
    /// Each command once, with when it last ran: larger is newer. Bounded by
    /// the size of the files read plus what one session types.
    entries: std.StringHashMapUnmanaged(u32) = .empty,
    next_age: u32 = 0,

    pub fn deinit(self: *History, alloc: Allocator) void {
        var keys = self.entries.keyIterator();
        while (keys.next()) |command| alloc.free(command.*);
        self.entries.deinit(alloc);
        self.* = .{};
    }

    /// Record `raw` as the newest command. False when it is not one to keep.
    pub fn add(self: *History, alloc: Allocator, raw: []const u8) Allocator.Error!bool {
        if (!keeps(raw)) return false;
        const command = std.mem.trim(u8, raw, " \t\r\n");
        if (self.entries.getPtr(command)) |age| {
            age.* = self.next_age;
        } else {
            const owned = try alloc.dupe(u8, command);
            errdefer alloc.free(owned);
            try self.entries.put(alloc, owned, self.next_age);
        }
        self.next_age += 1;
        return true;
    }

    /// Add a shell's history file, oldest line first. Reads bash's (with its
    /// `#<seconds>` lines), zsh's extended form and PSReadLine's, whose
    /// multi-line commands (a trailing backquote) are left out.
    pub fn addFile(self: *History, alloc: Allocator, bytes: []const u8) Allocator.Error!void {
        var continued = false;
        var lines = std.mem.splitScalar(u8, bytes, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trimEnd(u8, raw, "\r");
            const part_of_last = continued;
            // zsh ends such a line with a backslash. A Windows path does too, so
            // only its own form counts.
            continued = std.mem.endsWith(u8, line, "`") or
                (std.mem.startsWith(u8, line, ": ") and std.mem.endsWith(u8, line, "\\"));
            if (part_of_last or continued) continue;
            if (isTimestamp(line)) continue;
            _ = try self.add(alloc, zshCommand(line));
        }
    }
};

/// `#1700000000`, the line bash writes over each command with HISTTIMEFORMAT.
fn isTimestamp(line: []const u8) bool {
    if (line.len < 2 or line[0] != '#') return false;
    for (line[1..]) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

/// zsh's extended history writes `: 1700000000:0;command`.
fn zshCommand(line: []const u8) []const u8 {
    if (!std.mem.startsWith(u8, line, ": ")) return line;
    const end = std.mem.indexOfScalar(u8, line, ';') orelse return line;
    for (line[2..end]) |c| if (!std.ascii.isDigit(c) and c != ':') return line;
    return line[end + 1 ..];
}

/// Whether a command may be offered again. A leading space keeps a command
/// out, as in bash (`ignorespace`), and so does anything that looks like a
/// secret, as in PSReadLine: the history is a plain file.
pub fn keeps(raw: []const u8) bool {
    const command = std.mem.trim(u8, raw, " \t\r\n");
    if (command.len < 2 or command.len > max_command_bytes) return false;
    if (raw[0] == ' ') return false;
    if (!std.unicode.utf8ValidateSlice(command)) return false;
    for (command) |c| if (c < 0x20 or c == 0x7f) return false;
    for ([_][]const u8{
        "password",      "passwd",     "passphrase", "sshpass",     "secret",
        "token",         "apikey",     "api_key",    "api-key",     "bearer",
        "authorization", "credential", "access_key", "asplaintext", "connectionstring",
        "private_key",
    }) |word| {
        if (std.ascii.findIgnoreCase(command, word) != null) return false;
    }
    return !assignsSecret(command) and
        !urlHoldsSecret(command) and
        !loginHoldsSecret(command) and
        !holdsKnownToken(command);
}

/// `OPENAI_KEY=...`, `$env:PGPASS = ...`, `--pass=...`: what is assigned to a
/// name that ends like a secret's.
fn assignsSecret(command: []const u8) bool {
    var from: usize = 0;
    while (std.mem.indexOfScalarPos(u8, command, from, '=')) |at| {
        from = at + 1;
        const name = std.mem.trimEnd(u8, command[0..at], " ");
        for ([_][]const u8{ "key", "pass", "pwd", "_pat", "_auth" }) |ending| {
            if (std.ascii.endsWithIgnoreCase(name, ending)) return true;
        }
    }
    return false;
}

/// `https://user:pass@host`, and on the web a name alone as well: that is
/// where GitHub's and GitLab's access tokens go.
fn urlHoldsSecret(command: []const u8) bool {
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, command, from, "://")) |at| {
        from = at + 3;
        const rest = command[from..];
        const authority = rest[0 .. std.mem.indexOfAny(u8, rest, "/ ?#\"'") orelse rest.len];
        const login_end = std.mem.lastIndexOfScalar(u8, authority, '@') orelse continue;
        if (std.mem.indexOfScalar(u8, authority[0..login_end], ':') != null) return true;
        const scheme = command[0..at];
        if (std.ascii.endsWithIgnoreCase(scheme, "http") or std.ascii.endsWithIgnoreCase(scheme, "https")) return true;
    }
    return false;
}

/// `curl -u user:pass`. Numbers alone are docker's `-u 1000:1000`.
fn loginHoldsSecret(command: []const u8) bool {
    var words = std.mem.tokenizeScalar(u8, command, ' ');
    while (words.next()) |word| {
        if (!std.mem.eql(u8, word, "-u") and !std.mem.eql(u8, word, "--user")) continue;
        const login = std.mem.trim(u8, words.peek() orelse return false, "\"'");
        if (std.mem.indexOfScalar(u8, login, ':') == null) continue;
        for (login) |c| if (!std.ascii.isDigit(c) and c != ':') return true;
    }
    return false;
}

/// A key pasted as an argument, told by how its issuer starts it. Long, and
/// with a digit in it, so `git switch sk-login` is no key.
fn holdsKnownToken(command: []const u8) bool {
    for ([_][]const u8{
        "sk-",    "sk_live_", "ghp_",  "gho_", "ghs_", "github_pat_",
        "glpat-", "xoxb-",    "xoxp-", "AKIA", "AIza", "hf_",
        "eyJ",
    }) |prefix| {
        var from: usize = 0;
        while (std.mem.indexOfPos(u8, command, from, prefix)) |at| {
            from = at + prefix.len;
            if (at > 0 and isTokenByte(command[at - 1])) continue;
            var end = from;
            var digits: usize = 0;
            while (end < command.len and isTokenByte(command[end])) : (end += 1) {
                if (std.ascii.isDigit(command[end])) digits += 1;
            }
            if (end - from >= 16 and digits > 0) return true;
        }
    }
    return false;
}

fn isTokenByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '-';
}

/// `bytes` from the first whole line past `from`.
pub fn linesAfter(bytes: []const u8, from: usize) []const u8 {
    const end = std.mem.indexOfScalarPos(u8, bytes, from, '\n') orelse return "";
    return bytes[end + 1 ..];
}

/// What Najm's own file should hold in place of `bytes`: the newer half once
/// it is past `limit`, without the lines `keeps` refuses, which a version
/// before the rule may have written. Null when it is right as it is.
pub fn tidied(alloc: Allocator, bytes: []const u8, limit: usize) Allocator.Error!?[]u8 {
    const recent = if (bytes.len > limit) linesAfter(bytes, bytes.len / 2) else bytes;
    var out: std.ArrayList(u8) = try .initCapacity(alloc, recent.len + 1);
    errdefer out.deinit(alloc);
    var lines = std.mem.tokenizeScalar(u8, recent, '\n');
    while (lines.next()) |line| {
        if (!keeps(line)) continue;
        out.appendSliceAssumeCapacity(line);
        out.appendAssumeCapacity('\n');
    }
    if (std.mem.eql(u8, out.items, bytes)) {
        out.deinit(alloc);
        return null;
    }
    return try out.toOwnedSlice(alloc);
}

pub const Match = struct {
    command: []const u8,
    /// How well it matches, lower first.
    tier: Tier,
    /// Extra letters between the first and last typed one, for `.scattered`.
    spread: u32 = 0,
    /// Newer is larger.
    age: u32,

    fn before(_: void, a: Match, b: Match) bool {
        if (a.tier != b.tier) return @backingInt(a.tier) < @backingInt(b.tier);
        if (a.spread != b.spread) return a.spread < b.spread;
        return a.age > b.age;
    }
};

pub const Tier = enum(u8) { prefix, word, inside, scattered };

/// Every command that matches `typed`, best first: those that start with it,
/// then those with it at a word's start, then anywhere, then those that only
/// hold its letters in order. Within a tier the newest comes first. ASCII case
/// is ignored. The commands belong to `history`.
pub fn rank(alloc: Allocator, history: *const History, typed: []const u8, out: *std.ArrayList(Match)) Allocator.Error!void {
    out.clearRetainingCapacity();
    const needle = std.mem.trimStart(u8, typed, " ");
    if (needle.len == 0) return;
    var entries = history.entries.iterator();
    while (entries.next()) |entry| {
        const command = entry.key_ptr.*;
        const found = match(command, needle) orelse continue;
        // What is typed already is no suggestion.
        if (std.mem.eql(u8, command, std.mem.trimEnd(u8, needle, " "))) continue;
        try out.append(alloc, .{ .command = command, .tier = found.tier, .spread = found.spread, .age = entry.value_ptr.* });
    }
    std.mem.sortUnstable(Match, out.items, {}, Match.before);
}

const Found = struct { tier: Tier, spread: u32 = 0 };

fn match(command: []const u8, needle: []const u8) ?Found {
    if (std.ascii.startsWithIgnoreCase(command, needle)) return .{ .tier = .prefix };
    var from: usize = 0;
    var inside = false;
    while (std.ascii.findIgnoreCasePos(command, from, needle)) |at| {
        if (!std.ascii.isAlphanumeric(command[at - 1])) return .{ .tier = .word };
        inside = true;
        from = at + 1;
    }
    if (inside) return .{ .tier = .inside };
    // Two letters in order are in nearly every command.
    if (needle.len < 3) return null;
    var next: usize = 0;
    var first: usize = 0;
    for (command, 0..) |c, i| {
        if (std.ascii.toLower(c) != std.ascii.toLower(needle[next])) continue;
        if (next == 0) first = i;
        next += 1;
        if (next < needle.len) continue;
        const spread = i + 1 - first - needle.len;
        // Letters strewn over the whole line match by accident.
        if (spread > needle.len * 4) return null;
        return .{ .tier = .scattered, .spread = @intCast(spread) };
    }
    return null;
}

/// What to send the shell to turn `typed`, with the cursor at its end, into
/// `command`: the rest of it when it starts that way, else a backspace for
/// each character typed and the whole of it.
pub fn writeAccept(writer: *std.Io.Writer, typed: []const u8, command: []const u8) std.Io.Writer.Error!void {
    if (std.mem.startsWith(u8, command, typed)) return writer.writeAll(command[typed.len..]);
    const characters = std.unicode.utf8CountCodepoints(typed) catch typed.len;
    try writer.splatByteAll(0x7f, characters);
    try writer.writeAll(command);
}

/// The rows of a list `rows` tall that keeps `selected` in view, moving no
/// further than it has to from `top`.
pub fn scrolledTop(top: usize, selected: usize, rows: usize, count: usize) usize {
    if (rows == 0 or count <= rows) return 0;
    var result = @min(top, count - rows);
    if (selected < result) result = selected;
    if (selected >= result + rows) result = selected + 1 - rows;
    return result;
}

fn expectRank(history: *const History, typed: []const u8, expected: []const []const u8) !void {
    var matches: std.ArrayList(Match) = .empty;
    defer matches.deinit(std.testing.allocator);
    try rank(std.testing.allocator, history, typed, &matches);
    errdefer for (matches.items) |m| std.debug.print("got: {s} ({t})\n", .{ m.command, m.tier });
    try std.testing.expectEqual(expected.len, matches.items.len);
    for (expected, matches.items) |want, got| try std.testing.expectEqualStrings(want, got.command);
}

test "suggest: prefix, word, inside, then scattered letters, newest first in each" {
    const alloc = std.testing.allocator;
    var history: History = .{};
    defer history.deinit(alloc);
    for ([_][]const u8{ "git status", "legit check", "sudo git pull", "git push", "go install tool", "ls -la" }) |command| {
        try std.testing.expect(try history.add(alloc, command));
    }
    try expectRank(&history, "git", &.{ "git push", "git status", "sudo git pull", "legit check", "go install tool" });
    // Case does not matter, the letters in order do.
    try expectRank(&history, "GIT", &.{ "git push", "git status", "sudo git pull", "legit check", "go install tool" });
    try expectRank(&history, "gst", &.{ "git status", "go install tool" });
    try expectRank(&history, "zzz", &.{});
    // Nothing typed, or only spaces, offers nothing; the line itself neither.
    try expectRank(&history, "  ", &.{});
    try expectRank(&history, "ls -la", &.{});
    // Two letters match in one piece only.
    try expectRank(&history, "lc", &.{});
}

test "suggest: a repeated command moves to the newest place and is kept once" {
    const alloc = std.testing.allocator;
    var history: History = .{};
    defer history.deinit(alloc);
    for ([_][]const u8{ "make a", "make b", "make a", "make a" }) |command| _ = try history.add(alloc, command);
    try std.testing.expectEqual(@as(usize, 2), history.entries.count());
    try expectRank(&history, "make", &.{ "make a", "make b" });
}

test "suggest: every match is listed, past any fixed limit" {
    const alloc = std.testing.allocator;
    var history: History = .{};
    defer history.deinit(alloc);
    var buf: [32]u8 = undefined;
    for (0..300) |i| _ = try history.add(alloc, try std.fmt.bufPrint(&buf, "deploy {d}", .{i}));
    var matches: std.ArrayList(Match) = .empty;
    defer matches.deinit(alloc);
    try rank(alloc, &history, "dep", &matches);
    try std.testing.expectEqual(@as(usize, 300), matches.items.len);
    try std.testing.expectEqualStrings("deploy 299", matches.items[0].command);
}

test "suggest: secrets, a leading space and control bytes are never kept" {
    for ([_][]const u8{
        " git status",         "export API_KEY=abc",       "mysql --password=x",
        "curl -H 'Bearer x'", "git clone https://a:b@c/d", "x",
        "echo \x1b[0m",       "bad \xff",
    }) |command| try std.testing.expect(!keeps(command));
    for ([_][]const u8{ "git status", "ssh me@host", "curl https://a.b/c", "echo مرحبا" }) |command| {
        try std.testing.expect(keeps(command));
    }
}

test "suggest: a secret is told by its name, its place or its shape" {
    for ([_][]const u8{
        "set OPENAI_KEY=abc",
        "$env:STRIPE_KEY = 'abc'",
        "PGPASS=abc psql",
        "tool --pass=abc",
        "curl https://a.b/c https://me:pw@d.e/f",
        "git clone https://abcdef@github.com/me/repo",
        "curl -u me:pw https://a.b",
        "curl --user \"key:\" https://a.b",
        "sshpass -p pw ssh me@host",
        "tool login ghp_0123456789abcdefABCD",
        "tool --with sk-proj-0123456789abcdef",
    }) |command| {
        errdefer std.debug.print("kept: {s}\n", .{command});
        try std.testing.expect(!keeps(command));
    }
    for ([_][]const u8{
        "docker run -u 1000:1000 alpine",
        "git push -u origin main",
        "git clone ssh://me@host/repo",
        "git switch sk-login",
        "git switch task-0123456789abcdefgh",
        "make CFLAGS=-O2",
        "npm run build -- --keyboard=ar",
    }) |command| {
        errdefer std.debug.print("dropped: {s}\n", .{command});
        try std.testing.expect(keeps(command));
    }
}

test "suggest: Najm's own file loses its older half and the secrets in it" {
    const alloc = std.testing.allocator;
    try std.testing.expectEqual(@as(?[]u8, null), try tidied(alloc, "git log\ngit diff\n", 100));
    try std.testing.expectEqual(@as(?[]u8, null), try tidied(alloc, "", 100));
    const Case = struct { bytes: []const u8, limit: usize, want: []const u8 };
    for ([_]Case{
        .{ .bytes = "git log\nset OPENAI_KEY=abc\ngit diff\n", .limit = 100, .want = "git log\ngit diff\n" },
        .{ .bytes = "one\ntwo\nthree\nfour\nfive\n", .limit = 10, .want = "four\nfive\n" },
    }) |case| {
        const got = (try tidied(alloc, case.bytes, case.limit)) orelse return error.TestExpectedChange;
        defer alloc.free(got);
        try std.testing.expectEqualStrings(case.want, got);
    }
}

test "suggest: a file read from its middle starts at a whole line" {
    try std.testing.expectEqualStrings("three\n", linesAfter("one\ntwo\nthree\n", 5));
    // The end of a line whose start was not read may hide what it was.
    try std.testing.expectEqualStrings("", linesAfter("half of a line", 0));
}

test "suggest: shell history files are read in each shell's form" {
    const alloc = std.testing.allocator;
    var history: History = .{};
    defer history.deinit(alloc);
    try history.addFile(alloc, "#1700000000\ngit log\r\n: 1700000001:0;git diff\nfoo `\nbar\ngit add .\n");
    try std.testing.expectEqual(@as(usize, 3), history.entries.count());
    try expectRank(&history, "git", &.{ "git add .", "git diff", "git log" });
}

test "suggest: a pick sends the rest, or erases what does not begin it" {
    var buf: [64]u8 = undefined;
    const Case = struct { typed: []const u8, command: []const u8, sent: []const u8 };
    for ([_]Case{
        .{ .typed = "git s", .command = "git status", .sent = "tatus" },
        .{ .typed = "gst", .command = "git status", .sent = "\x7f\x7f\x7fgit status" },
        .{ .typed = "سل", .command = "echo سلام", .sent = "\x7f\x7fecho سلام" },
    }) |case| {
        var writer: std.Io.Writer = .fixed(&buf);
        try writeAccept(&writer, case.typed, case.command);
        try std.testing.expectEqualStrings(case.sent, writer.buffered());
    }
}

test "suggest: the list scrolls only as far as the selection needs" {
    try std.testing.expectEqual(@as(usize, 0), scrolledTop(0, 3, 8, 5));
    try std.testing.expectEqual(@as(usize, 1), scrolledTop(0, 8, 8, 20));
    try std.testing.expectEqual(@as(usize, 4), scrolledTop(4, 6, 8, 20));
    try std.testing.expectEqual(@as(usize, 2), scrolledTop(4, 2, 8, 20));
    try std.testing.expectEqual(@as(usize, 12), scrolledTop(19, 19, 8, 20));
}

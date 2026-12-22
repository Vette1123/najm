//! When each step of a launch ended, from process creation to the first
//! frame, for `scripts/najm-startup-bench.ps1`. The render trace writes it
//! beside its own file on the first swap; without a trace the marks are never
//! read and cost one counter read each.

const std = @import("std");
const builtin = @import("builtin");
const windows = std.os.windows;

const capacity = 32;
var names: [capacity][]const u8 = undefined;
var stamps: [capacity]u64 = undefined;
var len: std.atomic.Value(usize) = .init(0);

/// `name` just ended. Only the first launch's steps are kept: a later window
/// finds the list full or its marks after the first swap. Any thread.
pub fn mark(name: []const u8) void {
    if (comptime builtin.os.tag != .windows) return;
    const i = len.load(.monotonic);
    if (i >= capacity) return;
    const at = len.fetchAdd(1, .acq_rel);
    if (at >= capacity) return;
    names[at] = name;
    stamps[at] = now();
}

/// One `{"mark": ms since the process was created}` object per line.
pub fn write(writer: *std.Io.Writer) !void {
    if (comptime builtin.os.tag != .windows) return;
    var created: u64 = 0;
    var unused: [3]u64 = undefined;
    if (GetProcessTimes(windows.GetCurrentProcess(), &created, &unused[0], &unused[1], &unused[2]) == 0) return;
    for (0..@min(len.load(.acquire), capacity)) |i| {
        const us = (stamps[i] -| created) / 10;
        try writer.print("{{\"mark\":\"{s}\",\"ms\":{d}.{d:0>3}}}\n", .{ names[i], us / 1000, us % 1000 });
    }
}

/// 100 ns units since 1601, the unit of a process's creation time.
fn now() u64 {
    var value: u64 = 0;
    GetSystemTimePreciseAsFileTime(&value);
    return value;
}

// A FILETIME is two DWORDs, low first, read here as the u64 it spells.
extern "kernel32" fn GetSystemTimePreciseAsFileTime(time: *align(4) u64) callconv(.winapi) void;
extern "kernel32" fn GetProcessTimes(
    process: windows.HANDLE,
    created: *align(4) u64,
    exited: *align(4) u64,
    kernel: *align(4) u64,
    user: *align(4) u64,
) callconv(.winapi) c_int;

test "startup marks are written in order, after the process was created" {
    if (comptime builtin.os.tag != .windows) return error.SkipZigTest;
    const before = len.load(.acquire);
    defer len.store(before, .release);
    if (before + 2 > capacity) return error.SkipZigTest;
    mark("first");
    mark("second");
    try std.testing.expect(stamps[before] <= stamps[before + 1]);
    var buf: [4096]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buf);
    try write(&writer);
    const first = std.mem.indexOf(u8, writer.buffered(), "\"first\"").?;
    const second = std.mem.indexOf(u8, writer.buffered(), "\"second\"").?;
    try std.testing.expect(first < second);
    try std.testing.expect(stamps[before] > 0);
}

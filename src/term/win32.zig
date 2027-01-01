//! What `term.zig` does in the console of Windows. Zig's std has no names for these calls.

const std = @import("std");
const builtin = @import("builtin");
const windows = std.os.windows;
const Size = @import("../term.zig").Size;

pub const DWORD = windows.DWORD;
const HANDLE = windows.HANDLE;

const input_id: DWORD = @bitCast(@as(i32, -10));
const output_id: DWORD = @bitCast(@as(i32, -11));

const processed_input: DWORD = 0x0001;
const line_input: DWORD = 0x0002;
const echo_input: DWORD = 0x0004;
const virtual_terminal_input: DWORD = 0x0200;

const file_type_pipe: DWORD = 0x0003;

const Coordinates = extern struct { x: i16, y: i16 };

const ScreenBufferInfo = extern struct {
    size: Coordinates,
    cursor: Coordinates,
    attributes: u16,
    window: extern struct { left: i16, top: i16, right: i16, bottom: i16 },
    window_max: Coordinates,
};

extern "kernel32" fn GetStdHandle(id: DWORD) callconv(.winapi) ?HANDLE;
extern "kernel32" fn GetConsoleMode(console: HANDLE, mode: *DWORD) callconv(.winapi) c_int;
extern "kernel32" fn SetConsoleMode(console: HANDLE, mode: DWORD) callconv(.winapi) c_int;
extern "kernel32" fn GetConsoleScreenBufferInfo(
    console: HANDLE,
    info: *ScreenBufferInfo,
) callconv(.winapi) c_int;
extern "kernel32" fn GetFileType(file: HANDLE) callconv(.winapi) DWORD;
extern "kernel32" fn WaitForSingleObject(
    handle: HANDLE,
    milliseconds: DWORD,
) callconv(.winapi) DWORD;
extern "kernel32" fn PeekNamedPipe(
    pipe: HANDLE,
    buffer: ?*anyopaque,
    buffer_size: DWORD,
    read: ?*DWORD,
    available: ?*DWORD,
    left: ?*DWORD,
) callconv(.winapi) c_int;
extern "kernel32" fn ReadFile(
    file: HANDLE,
    buffer: [*]u8,
    size: DWORD,
    read: ?*DWORD,
    overlapped: ?*anyopaque,
) callconv(.winapi) c_int;

fn standard(id: DWORD) ?HANDLE {
    const handle = GetStdHandle(id) orelse return null;
    return if (handle == windows.INVALID_HANDLE_VALUE) null else handle;
}

/// The part of the buffer that the window shows.
pub fn consoleSize() ?Size {
    var info: ScreenBufferInfo = undefined;
    if (GetConsoleScreenBufferInfo(standard(output_id) orelse return null, &info) == 0) return null;
    const window = info.window;
    return .{
        .cols = std.math.cast(u16, @as(i32, window.right) - window.left + 1) orelse return null,
        .rows = std.math.cast(u16, @as(i32, window.bottom) - window.top + 1) orelse return null,
    };
}

/// Returns the mode that the console had.
pub fn enterRawMode(console: HANDLE) ?DWORD {
    var original: DWORD = undefined;
    if (GetConsoleMode(console, &original) == 0) return null;
    const raw = original & ~(processed_input | line_input | echo_input) | virtual_terminal_input;
    return if (SetConsoleMode(console, raw) == 0) null else original;
}

pub fn setMode(console: HANDLE, mode: DWORD) void {
    _ = SetConsoleMode(console, mode);
}

pub fn readByte(io: std.Io, timeout_ms: u32) !?u8 {
    const input = standard(input_id) orelse return error.EndOfStream;
    if (GetFileType(input) == file_type_pipe) {
        // To wait for a pipe ends at once, also when it is empty.
        if (!try waitForPipe(io, input, timeout_ms)) return null;
    } else if (WaitForSingleObject(input, timeout_ms) != 0) {
        return null;
    }
    var buffer: [1]u8 = undefined;
    var count: DWORD = 0;
    if (ReadFile(input, &buffer, 1, &count, null) == 0) return error.InputOutput;
    return if (count == 0) error.EndOfStream else buffer[0];
}

fn waitForPipe(io: std.Io, pipe: HANDLE, timeout_ms: u32) !bool {
    const start = std.Io.Clock.awake.now(io);
    // Also when the clock stands still, this ends.
    for (0..@as(u64, timeout_ms) + 2) |_| {
        var available: DWORD = 0;
        if (PeekNamedPipe(pipe, null, 0, null, &available, null) == 0) return error.EndOfStream;
        if (available > 0) return true;
        if (start.untilNow(io, .awake).toMilliseconds() >= timeout_ms) return false;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    return false;
}

extern "kernel32" fn SetStdHandle(id: DWORD, handle: HANDLE) callconv(.winapi) c_int;
extern "kernel32" fn CreatePipe(
    read: *HANDLE,
    write: *HANDLE,
    attributes: ?*anyopaque,
    size: DWORD,
) callconv(.winapi) c_int;

test "readByte of a pipe" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var read: HANDLE = undefined;
    var write: HANDLE = undefined;
    try std.testing.expect(CreatePipe(&read, &write, null, 0) != 0);
    defer windows.CloseHandle(read);
    const original = standard(input_id);
    defer if (original) |handle| {
        _ = SetStdHandle(input_id, handle);
    };
    _ = SetStdHandle(input_id, read);

    const start = std.Io.Clock.awake.now(io);
    try std.testing.expectEqual(null, try readByte(io, 50));
    // A read would have waited without an end.
    try std.testing.expect(start.untilNow(io, .awake).toMilliseconds() < 5000);

    const file: std.Io.File = .{ .handle = write, .flags = .{ .nonblocking = false } };
    try file.writeStreamingAll(io, "x");
    try std.testing.expectEqual('x', try readByte(io, 50));
    windows.CloseHandle(write);
    try std.testing.expectError(error.EndOfStream, readByte(io, 50));
}

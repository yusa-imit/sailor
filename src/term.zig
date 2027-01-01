//! The terminal itself: its size, its raw mode, and the bytes that it sends.

const std = @import("std");
const builtin = @import("builtin");
const posix = std.posix;
const File = std.Io.File;

const is_windows = builtin.os.tag == .windows;
const win32 = @import("term/win32.zig");

pub const Size = struct { cols: u16, rows: u16 };

/// The size of the terminal that stdout is.
pub fn getSize() error{TerminalSizeUnavailable}!Size {
    const size = (if (is_windows) win32.consoleSize() else sizeOf(posix.STDOUT_FILENO)) orelse
        return error.TerminalSizeUnavailable;
    // A terminal that does not know its size says 0.
    if (size.cols == 0 or size.rows == 0) return error.TerminalSizeUnavailable;
    return size;
}

fn sizeOf(fd: posix.fd_t) ?Size {
    var size: posix.winsize = undefined;
    const result = posix.system.ioctl(fd, posix.T.IOCGWINSZ, @intFromPtr(&size));
    if (posix.errno(result) != .SUCCESS) return null;
    return .{ .cols = size.col, .rows = size.row };
}

/// A terminal that gives each key at once, and shows none. Ctrl+C is a key too.
pub const RawMode = struct {
    fd: posix.fd_t,
    original: if (is_windows) win32.DWORD else posix.termios,
    /// Whether `deinit` keeps what was typed and not read. A program for the whole screen leaves
    /// this off, so that the shell does not get its keys.
    keep_input: bool = false,

    /// `deinit` gives the terminal its mode back.
    pub fn enter(io: std.Io, fd: posix.fd_t) (error{NotATty} || std.Io.Cancelable)!RawMode {
        const file: File = .{ .handle = fd, .flags = .{ .nonblocking = false } };
        if (!try file.isTty(io)) return error.NotATty;
        if (is_windows) {
            const original = win32.enterRawMode(fd) orelse return error.NotATty;
            return .{ .fd = fd, .original = original };
        }

        const original = posix.tcgetattr(fd) catch return error.NotATty;
        var raw = original;
        raw.lflag.ECHO = false;
        raw.lflag.ICANON = false;
        raw.lflag.ISIG = false;
        raw.lflag.IEXTEN = false;
        raw.iflag.IXON = false;
        raw.iflag.ICRNL = false;
        raw.iflag.BRKINT = false;
        raw.iflag.INPCK = false;
        raw.iflag.ISTRIP = false;
        raw.oflag.OPOST = false;
        raw.cflag.CSIZE = .CS8;
        // A read waits for one byte. With none, a read without a byte looks like the end.
        raw.cc[@backingInt(posix.V.MIN)] = 1;
        raw.cc[@backingInt(posix.V.TIME)] = 0;
        // What was typed before stays.
        posix.tcsetattr(fd, .DRAIN, raw) catch return error.NotATty;
        return .{ .fd = fd, .original = original };
    }

    pub fn deinit(self: *RawMode) void {
        if (is_windows) return win32.setMode(self.fd, self.original);
        const when: posix.TCSA = if (self.keep_input) .DRAIN else .FLUSH;
        posix.tcsetattr(self.fd, when, self.original) catch {};
    }
};

/// Lets the terminal write `ESC[200~` before a text that is pasted, and `ESC[201~` behind it. So a
/// line end in it is no Enter.
pub const BracketedPaste = struct {
    writer: *std.Io.Writer,

    pub fn enable(writer: *std.Io.Writer) std.Io.Writer.Error!BracketedPaste {
        try writer.writeAll("\x1b[?2004h");
        return .{ .writer = writer };
    }

    pub fn deinit(self: BracketedPaste) void {
        self.writer.writeAll("\x1b[?2004l") catch {};
    }
};

/// Writes a text that opens `url` when it is clicked, in a terminal that knows links (OSC 8).
/// Neither may have control characters.
pub fn writeHyperlink(
    writer: *std.Io.Writer,
    url: []const u8,
    text: []const u8,
) std.Io.Writer.Error!void {
    try writer.print("\x1b]8;;{s}\x1b\\{s}\x1b]8;;\x1b\\", .{ url, text });
}

/// The next byte of stdin, or null when none comes in that time. `error.EndOfStream` says that none
/// will, because the terminal or the pipe is closed.
pub fn readByte(io: std.Io, timeout_ms: u32) !?u8 {
    if (is_windows) return win32.readByte(io, timeout_ms);
    var fds = [_]posix.pollfd{.{
        .fd = posix.STDIN_FILENO,
        .events = posix.POLL.IN,
        .revents = 0,
    }};
    const wait = std.math.cast(i32, timeout_ms) orelse std.math.maxInt(i32);
    if (try posix.poll(&fds, wait) == 0) return null;
    var buffer: [1]u8 = undefined;
    const count = posix.read(posix.STDIN_FILENO, &buffer) catch |err| switch (err) {
        // A terminal that closes fails for a short time, until a read finds the end.
        error.InputOutput => 0,
        else => return err,
    };
    return if (count == 0) error.EndOfStream else buffer[0];
}

test "what is no terminal has no size and no raw mode" {
    // There is a test with a terminal in `tests/terminal_test.zig`.
    if (!try File.stdout().isTty(std.testing.io)) {
        try std.testing.expectError(error.TerminalSizeUnavailable, getSize());
    }
    const nothing: posix.fd_t = if (is_windows) @ptrFromInt(0xdeadbee0) else 9999;
    try std.testing.expectError(error.NotATty, RawMode.enter(std.testing.io, nothing));
    if (!is_windows) try std.testing.expectEqual(null, sizeOf(nothing));
}

test "BracketedPaste and writeHyperlink" {
    var buffer: [64]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    const paste: BracketedPaste = try .enable(&writer);
    paste.deinit();
    try std.testing.expectEqualStrings("\x1b[?2004h\x1b[?2004l", writer.buffered());

    writer = .fixed(&buffer);
    try writeHyperlink(&writer, "https://example.com", "here");
    try std.testing.expectEqualStrings(
        "\x1b]8;;https://example.com\x1b\\here\x1b]8;;\x1b\\",
        writer.buffered(),
    );
}

test {
    if (is_windows) _ = win32;
}

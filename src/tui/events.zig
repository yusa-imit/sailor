//! Waits for what the person at the terminal does.

const std = @import("std");
const term = @import("../term.zig");
const Decoder = @import("input.zig").Decoder;
const Event = @import("tui.zig").Event;

/// How long the rest of a sequence can take before an escape is a key of its own.
const sequence_wait_ms = 20;
/// How long a wait goes on without a look at the size of the terminal.
const size_wait_ms = 250;

/// The keys, the mouse, and a new size of the terminal. It has to be in raw mode.
pub const Events = struct {
    io: std.Io,
    decoder: Decoder = .{},
    /// The size that the last look found.
    size: ?term.Size = null,
    /// A test can have its own terminal.
    readByte: *const fn (io: std.Io, timeout_ms: u32) anyerror!?u8 = term.readByte,
    getSize: *const fn () error{TerminalSizeUnavailable}!term.Size = term.getSize,

    /// The next event, or null when none comes in that time. Without a time, it waits for one.
    /// `error.EndOfStream` says that the terminal is closed.
    pub fn next(self: *Events, timeout_ms: ?u32) !?Event {
        const start = std.Io.Clock.awake.now(self.io);
        // top-level loop: ends on an event, the end of the time, or an error of the terminal.
        while (true) {
            if (self.decoder.next()) |event| return event;
            if (self.newSize()) |size| {
                return .{ .resize = .{ .width = size.cols, .height = size.rows } };
            }
            const rest: u64 = if (timeout_ms) |time| rest: {
                const elapsed = start.untilNow(self.io, .awake).toMilliseconds();
                break :rest time -| @as(u64, @intCast(@max(0, elapsed)));
            } else std.math.maxInt(u64);
            // The rest of a sequence is there at once, or it is no sequence.
            const in_sequence = !self.decoder.isEmpty();
            const wait = if (in_sequence) sequence_wait_ms else @min(rest, size_wait_ms);
            if (try self.readByte(self.io, @intCast(wait))) |byte| {
                self.decoder.add(byte);
            } else if (in_sequence) {
                if (self.decoder.finish()) |event| return event;
            } else if (rest <= wait) {
                return null;
            }
        }
    }

    fn newSize(self: *Events) ?term.Size {
        const size = self.getSize() catch return null;
        const before = self.size;
        self.size = size;
        return if (std.meta.eql(before orelse return null, size)) null else size;
    }
};

/// A terminal that sends `bytes`, where 0 is a time without one, and then is closed.
const Typist = struct {
    threadlocal var bytes: []const u8 = "";
    threadlocal var width: u16 = 80;
    threadlocal var waited_ms: u64 = 0;

    fn start(text: []const u8) Events {
        bytes = text;
        width = 80;
        waited_ms = 0;
        return .{ .io = std.testing.io, .readByte = readByte, .getSize = getSize };
    }

    fn readByte(_: std.Io, timeout_ms: u32) anyerror!?u8 {
        if (bytes.len == 0) return error.EndOfStream;
        defer bytes = bytes[1..];
        if (bytes[0] != 0) return bytes[0];
        waited_ms += timeout_ms;
        return null;
    }

    fn getSize() error{TerminalSizeUnavailable}!term.Size {
        return .{ .cols = width, .rows = 24 };
    }
};

test "Events: letters, sequences and the mouse, until the terminal is closed" {
    var events = Typist.start("한\x1b[A\x1b[<0;5;3M\x1b" ++ .{0} ++ "x\x00\x00y");
    try std.testing.expectEqual('한', (try events.next(null)).?.key.code.char);
    try std.testing.expectEqual(.up, (try events.next(1_000)).?.key.code);
    const press = (try events.next(0)).?.mouse;
    try std.testing.expectEqual(.press, press.event_type);
    try std.testing.expectEqual(4, press.x);
    try std.testing.expectEqual(2, press.y);
    try std.testing.expectEqual(.esc, (try events.next(null)).?.key.code);
    // It does not wait long for what follows an escape.
    try std.testing.expectEqual(sequence_wait_ms, Typist.waited_ms);
    try std.testing.expectEqual('x', (try events.next(null)).?.key.code.char);
    // Without a time it goes on waiting.
    try std.testing.expectEqual('y', (try events.next(null)).?.key.code.char);
    try std.testing.expectError(error.EndOfStream, events.next(null));
}

test "Events: a time without an event" {
    var events = Typist.start("\x00a\x00");
    try std.testing.expectEqual(null, try events.next(0));
    try std.testing.expectEqual(0, Typist.waited_ms);
    try std.testing.expectEqual('a', (try events.next(0)).?.key.code.char);
    try std.testing.expectEqual(null, try events.next(100));
    try std.testing.expect(Typist.waited_ms <= 100);
}

test "Events: a new size of the terminal" {
    var events = Typist.start("a\x00b");
    try std.testing.expectEqual('a', (try events.next(null)).?.key.code.char);
    Typist.width = 100;
    const size: Event = .{ .resize = .{ .width = 100, .height = 24 } };
    try std.testing.expectEqual(size, try events.next(null));
    try std.testing.expectEqual('b', (try events.next(null)).?.key.code.char);
}

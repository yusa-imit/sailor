//! Turns the bytes that a terminal sends into keys and mouse events.

const std = @import("std");
const assert = std.debug.assert;
const tui = @import("tui.zig");
const Event = tui.Event;
const KeyCode = tui.KeyCode;
const Modifiers = tui.Modifiers;
const parseMouse = @import("mouse.zig").parseSGR;

const escape = 0x1b;
/// Longer than any sequence that has a meaning here.
const sequence_max = 64;

/// Takes bytes as they come, and gives the events in them.
///
/// An escape alone is a key, but it also begins a sequence. When no byte follows for some
/// milliseconds, `finish` says which it was.
pub const Decoder = struct {
    bytes: [sequence_max]u8 = undefined,
    len: usize = 0,

    /// Takes a byte. `next` must have returned null before.
    pub fn add(self: *Decoder, byte: u8) void {
        assert(self.len < self.bytes.len);
        self.bytes[self.len] = byte;
        self.len += 1;
    }

    /// The next event, or null when that takes more bytes.
    pub fn next(self: *Decoder) ?Event {
        while (decode(self.bytes[0..self.len])) |decoded| {
            self.drop(decoded.length);
            if (decoded.event) |event| return event;
        }
        // What has no end is no sequence.
        if (self.len == self.bytes.len) self.len = 0;
        return null;
    }

    /// The next event when no more bytes come, or null when there is none.
    pub fn finish(self: *Decoder) ?Event {
        while (self.len > 0) {
            if (self.next()) |event| return event;
            const rest = self.bytes[0..self.len];
            const is_escape = rest.len > 0 and rest[0] == escape;
            if (is_escape and rest.len == 1) {
                self.len = 0;
                return keyEvent(.esc, .{});
            }
            if (is_escape and rest.len == 2 and rest[1] < 0x80) {
                const char = rest[1];
                self.len = 0;
                return keyEvent(.{ .char = char }, .{ .alt = true });
            }
            // The start of a sequence means nothing. The bytes behind that of a letter may.
            if (rest.len > 0) self.drop(if (is_escape) rest.len else 1);
        }
        return null;
    }

    pub fn isEmpty(self: Decoder) bool {
        return self.len == 0;
    }

    fn drop(self: *Decoder, length: usize) void {
        assert(length > 0 and length <= self.len);
        self.len -= length;
        @memmove(self.bytes[0..self.len], self.bytes[length..][0..self.len]);
    }
};

/// What the first `length` bytes are. Null for bytes that mean nothing here.
pub const Decoded = struct { event: ?Event, length: usize };

fn keyEvent(code: KeyCode, modifiers: Modifiers) Event {
    return .{ .key = .{ .code = code, .modifiers = modifiers } };
}

/// Decodes the first event of `bytes`, or returns null when more bytes must come.
pub fn decode(bytes: []const u8) ?Decoded {
    if (bytes.len == 0) return null;
    if (bytes[0] != escape) return decodeKey(bytes);
    if (bytes.len == 1) return null;
    switch (bytes[1]) {
        escape => return .{ .event = keyEvent(.esc, .{}), .length = 1 },
        '[' => return decodeSequence(bytes),
        'O' => {
            if (bytes.len == 2) return null;
            const code = codeOfLetter(bytes[2]) orelse return .{ .event = null, .length = 3 };
            return .{ .event = keyEvent(code, .{}), .length = 3 };
        },
        else => {
            var decoded = decodeKey(bytes[1..]) orelse return null;
            if (decoded.event) |*event| event.key.modifiers.alt = true;
            decoded.length += 1;
            return decoded;
        },
    }
}

/// A key without a sequence: a letter, or a control character.
fn decodeKey(bytes: []const u8) ?Decoded {
    const byte = bytes[0];
    const ctrl: Modifiers = .{ .ctrl = true };
    const event = switch (byte) {
        '\r', '\n' => keyEvent(.enter, .{}),
        '\t' => keyEvent(.tab, .{}),
        0x08, 0x7f => keyEvent(.backspace, .{}),
        0 => keyEvent(.{ .char = ' ' }, ctrl),
        0x01...0x07, 0x0b, 0x0c, 0x0e...0x1a => keyEvent(.{ .char = byte + 'a' - 1 }, ctrl),
        0x1b...0x1f => keyEvent(.{ .char = byte + '@' }, ctrl),
        else => {
            const length = std.unicode.utf8ByteSequenceLength(byte) catch
                return .{ .event = null, .length = 1 };
            for (bytes[1..@min(length, bytes.len)]) |more| {
                if (more & 0xc0 != 0x80) return .{ .event = null, .length = 1 };
            }
            if (bytes.len < length) return null;
            const char = std.unicode.utf8Decode(bytes[0..length]) catch
                return .{ .event = null, .length = 1 };
            return .{ .event = keyEvent(.{ .char = char }, .{}), .length = length };
        },
    };
    return .{ .event = event, .length = 1 };
}

/// Decodes `ESC [`, parameters, and a last byte.
fn decodeSequence(bytes: []const u8) ?Decoded {
    var end: usize = 2;
    while (end < bytes.len and bytes[end] >= 0x20 and bytes[end] < 0x40) end += 1;
    if (end == bytes.len) return null;
    const last = bytes[end];
    // Something else begins there.
    if (last < 0x40 or last > 0x7e) return .{ .event = null, .length = end };
    const parameters = bytes[2..end];
    if (parameters.len == 0 and (last == 'M' or last == '[')) return decodeOldSequence(bytes);
    const length = end + 1;
    if (std.mem.startsWith(u8, parameters, "<")) {
        const mouse = parseMouse(bytes[2..length]) orelse
            return .{ .event = null, .length = length };
        return .{ .event = .{ .mouse = mouse }, .length = length };
    }

    var numbers = std.mem.splitScalar(u8, parameters, ';');
    const first = std.fmt.parseInt(u8, numbers.first(), 10) catch 1;
    const second = std.fmt.parseInt(u8, numbers.next() orelse "", 10) catch 1;
    var modifiers = modifiersOf(second);
    if (last == 'Z') modifiers.shift = true;
    const code = switch (last) {
        '~' => codeOfNumber(first),
        'Z' => .tab,
        else => codeOfLetter(last),
    } orelse return .{ .event = null, .length = length };
    return .{ .event = keyEvent(code, modifiers), .length = length };
}

/// Sequences that go on behind their last byte: a mouse event as terminals sent it before they knew
/// `CSI ? 1006 h`, which is left out, and F1 to F5 on the console of Linux.
fn decodeOldSequence(bytes: []const u8) ?Decoded {
    const length: usize = if (bytes[2] == 'M') 6 else 4;
    if (bytes.len < length) return null;
    const byte = bytes[3];
    if (length == 6 or byte < 'A' or byte > 'E') return .{ .event = null, .length = length };
    return .{ .event = keyEvent(.{ .f = byte - 'A' + 1 }, .{}), .length = length };
}

/// The key of `ESC [ letter` and `ESC O letter`.
fn codeOfLetter(letter: u8) ?KeyCode {
    return switch (letter) {
        'A' => .up,
        'B' => .down,
        'C' => .right,
        'D' => .left,
        'H' => .home,
        'F' => .end,
        'P'...'S' => .{ .f = letter - 'P' + 1 },
        else => null,
    };
}

/// The key of `ESC [ number ~`.
fn codeOfNumber(number: u8) ?KeyCode {
    return switch (number) {
        1, 7 => .home,
        2 => .insert,
        3 => .delete,
        4, 8 => .end,
        5 => .page_up,
        6 => .page_down,
        11...15 => .{ .f = number - 10 },
        17...21 => .{ .f = number - 11 },
        23, 24 => .{ .f = number - 12 },
        else => null,
    };
}

/// Terminals send one more than the sum of 1 for shift, 2 for alt and 4 for control.
fn modifiersOf(number: u8) Modifiers {
    const bits = number -| 1;
    return .{ .shift = bits & 1 != 0, .alt = bits & 2 != 0, .ctrl = bits & 4 != 0 };
}

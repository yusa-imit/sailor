//! The mouse. The terminal says nothing of it until a program asks with `enableTracking`.

const std = @import("std");
const Modifiers = @import("tui.zig").Modifiers;

/// Mouse button types
pub const MouseButton = enum {
    left,
    middle,
    right,
    none, // For move events
};

/// Mouse event types
pub const MouseEventType = enum {
    press, // Button pressed
    release, // Button released
    drag, // Button held while moving
    move, // Mouse moved without button
    scroll_up,
    scroll_down,
};

/// Mouse event with position and button info
pub const MouseEvent = struct {
    event_type: MouseEventType,
    button: MouseButton,
    x: u16, // Column (0-based)
    y: u16, // Row (0-based)
    modifiers: Modifiers = .{},
};

/// Mouse tracking mode
pub const TrackingMode = enum {
    off, // No mouse tracking
    click, // Track clicks only (press/release)
    drag, // Track clicks and drags
    move, // Track all mouse movement
};

/// Enable mouse tracking
pub fn enableTracking(writer: *std.Io.Writer, mode: TrackingMode) !void {
    switch (mode) {
        .off => try writer.writeAll("\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l"),
        .click => try writer.writeAll("\x1b[?1000h\x1b[?1006h"),
        .drag => try writer.writeAll("\x1b[?1002h\x1b[?1006h"),
        .move => try writer.writeAll("\x1b[?1003h\x1b[?1006h"),
    }
}

/// Disable mouse tracking
pub fn disableTracking(writer: *std.Io.Writer) !void {
    try enableTracking(writer, .off);
}

/// Parse SGR (1006) mouse event from escape sequence
/// Format: CSI < Cb ; Cx ; Cy (M or m), where `seq` begins at `<`
/// M = press, m = release
/// Returns null if not a valid mouse sequence
pub fn parseSGR(seq: []const u8) ?MouseEvent {
    if (seq.len < 6) return null; // Minimum: "<0;0;0M"
    if (seq[0] != '<') return null;
    const end = std.mem.findAny(u8, seq, "Mm") orelse return null;

    var numbers = std.mem.splitScalar(u8, seq[1..end], ';');
    const code = std.fmt.parseInt(u8, numbers.first(), 10) catch return null;
    const x = std.fmt.parseInt(u16, numbers.next() orelse return null, 10) catch return null;
    const y = std.fmt.parseInt(u16, numbers.next() orelse return null, 10) catch return null;

    var event: MouseEvent = .{
        .event_type = if (seq[end] == 'M') .press else .release,
        .button = switch (code & 0x03) {
            0 => .left,
            1 => .middle,
            2 => .right,
            else => .none,
        },
        .x = x -| 1, // Convert 1-based to 0-based
        .y = y -| 1,
        .modifiers = .{
            .shift = code & 0x04 != 0,
            .alt = code & 0x08 != 0,
            .ctrl = code & 0x10 != 0,
        },
    };
    if (code & 0x40 != 0) {
        event.event_type = switch (event.button) {
            .left => .scroll_up,
            .middle => .scroll_down,
            // To the left and to the right.
            .right, .none => return null,
        };
        event.button = .none;
    } else if (code & 0x20 != 0) {
        event.event_type = if (event.button == .none) .move else .drag;
    }
    return event;
}

test "parseSGR" {
    const Case = struct { []const u8, MouseEventType, MouseButton, u16, u16, Modifiers };
    const cases = [_]Case{
        // The terminal counts from 1.
        .{ "<0;1;1M", .press, .left, 0, 0, .{} },
        .{ "<0;15;8M", .press, .left, 14, 7, .{} },
        .{ "<0;15;8m", .release, .left, 14, 7, .{} },
        .{ "<1;20;10M", .press, .middle, 19, 9, .{} },
        .{ "<2;65535;65535M", .press, .right, 65534, 65534, .{} },
        .{ "<64;10;5M", .scroll_up, .none, 9, 4, .{} },
        .{ "<65;10;5M", .scroll_down, .none, 9, 4, .{} },
        .{ "<32;25;12M", .drag, .left, 24, 11, .{} },
        .{ "<35;25;12M", .move, .none, 24, 11, .{} },
        .{ "<4;10;5M", .press, .left, 9, 4, .{ .shift = true } },
        .{ "<8;10;5M", .press, .left, 9, 4, .{ .alt = true } },
        .{ "<16;10;5M", .press, .left, 9, 4, .{ .ctrl = true } },
        .{ "<80;10;5M", .scroll_up, .none, 9, 4, .{ .ctrl = true } },
    };
    for (cases) |case| {
        const text, const event_type, const button, const x, const y, const modifiers = case;
        const expected: MouseEvent = .{
            .event_type = event_type,
            .button = button,
            .x = x,
            .y = y,
            .modifiers = modifiers,
        };
        try std.testing.expectEqual(expected, parseSGR(text));
    }

    const nothing = [_][]const u8{
        "",       "<",          "<0",        "<0;",      "<0;10",         "<0;10;",
        "<0;1;1", "<999;10;5M", "<-1;10;5M", "invalid",  "<abc;def;ghiM", "<0;65536;1M",
        "0;1;1M", "<0;1M0000",  "<66;10;5M", "<67;1;1M",
    };
    for (nothing) |text| try std.testing.expectEqual(null, parseSGR(text));
}

test "enableTracking and disableTracking" {
    const cases = [_]struct { TrackingMode, []const u8 }{
        .{ .click, "\x1b[?1000h\x1b[?1006h" },
        .{ .drag, "\x1b[?1002h\x1b[?1006h" },
        .{ .move, "\x1b[?1003h\x1b[?1006h" },
        .{ .off, "\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l" },
    };
    var buffer: [64]u8 = undefined;
    for (cases) |case| {
        const mode, const expected = case;
        var writer: std.Io.Writer = .fixed(&buffer);
        try enableTracking(&writer, mode);
        try std.testing.expectEqualStrings(expected, writer.buffered());
    }
    var writer: std.Io.Writer = .fixed(&buffer);
    try disableTracking(&writer);
    try std.testing.expectEqualStrings(cases[3][1], writer.buffered());
}

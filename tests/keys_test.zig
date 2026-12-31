//! What a terminal sends becomes keys and mouse events, however it is cut into pieces.

const std = @import("std");
const sailor = @import("sailor");
const input = sailor.tui.input;
const Event = sailor.tui.Event;
const KeyCode = sailor.tui.KeyCode;
const Modifiers = sailor.tui.Modifiers;

fn key(code: KeyCode, modifiers: Modifiers) Event {
    return .{ .key = .{ .code = code, .modifiers = modifiers } };
}

fn char(value: u21) Event {
    return key(.{ .char = value }, .{});
}

/// Expects exactly these events for `bytes`, which come one by one.
fn expectEvents(expected: []const Event, bytes: []const u8) !void {
    var decoder: input.Decoder = .{};
    var count: usize = 0;
    for (bytes) |byte| {
        decoder.add(byte);
        while (decoder.next()) |event| : (count += 1) {
            if (count == expected.len) return error.TooManyEvents;
            try std.testing.expectEqualDeep(expected[count], event);
        }
    }
    while (decoder.finish()) |event| : (count += 1) {
        if (count == expected.len) return error.TooManyEvents;
        try std.testing.expectEqualDeep(expected[count], event);
    }
    try std.testing.expectEqual(expected.len, count);
    try std.testing.expect(decoder.isEmpty());
}

test "input: letters of any script" {
    try expectEvents(&.{ char('a'), char('한'), char('é'), char(' '), char(0x1f600) }, "a한é \u{1f600}");
    // What is no UTF-8 is left out, and what follows is not lost.
    try expectEvents(&.{ char('a'), char('b') }, "\xffa\xed\x95b");
}

test "input: keys with a byte of their own" {
    const ctrl: Modifiers = .{ .ctrl = true };
    try expectEvents(&.{ key(.enter, .{}), key(.enter, .{}), key(.tab, .{}) }, "\r\n\t");
    try expectEvents(&.{ key(.backspace, .{}), key(.backspace, .{}) }, "\x7f\x08");
    try expectEvents(&.{ key(.{ .char = 'a' }, ctrl), key(.{ .char = 'z' }, ctrl) }, "\x01\x1a");
    try expectEvents(&.{ key(.{ .char = ' ' }, ctrl), key(.{ .char = '_' }, ctrl) }, "\x00\x1f");
}

test "input: escape alone, and in front of other keys" {
    const alt: Modifiers = .{ .alt = true };
    try expectEvents(&.{key(.esc, .{})}, "\x1b");
    try expectEvents(&.{ key(.{ .char = 'b' }, alt), key(.{ .char = '한' }, alt) }, "\x1bb\x1b한");
    try expectEvents(&.{ key(.enter, alt), key(.{ .char = 'c' }, .{ .alt = true, .ctrl = true }) }, "\x1b\r\x1b\x03");
    try expectEvents(&.{ key(.esc, .{}), key(.up, .{}) }, "\x1b\x1b[A");
}

test "input: arrows and other keys that are a sequence" {
    const cases = [_]struct { []const u8, KeyCode, Modifiers }{
        .{ "\x1b[A", .up, .{} },
        .{ "\x1bOA", .up, .{} },
        .{ "\x1b[B", .down, .{} },
        .{ "\x1b[C", .right, .{} },
        .{ "\x1b[D", .left, .{} },
        .{ "\x1b[H", .home, .{} },
        .{ "\x1bOF", .end, .{} },
        .{ "\x1b[1~", .home, .{} },
        .{ "\x1b[7~", .home, .{} },
        .{ "\x1b[2~", .insert, .{} },
        .{ "\x1b[3~", .delete, .{} },
        .{ "\x1b[4~", .end, .{} },
        .{ "\x1b[8~", .end, .{} },
        .{ "\x1b[5~", .page_up, .{} },
        .{ "\x1b[6~", .page_down, .{} },
        .{ "\x1bOP", .{ .f = 1 }, .{} },
        .{ "\x1bOS", .{ .f = 4 }, .{} },
        .{ "\x1b[15~", .{ .f = 5 }, .{} },
        .{ "\x1b[17~", .{ .f = 6 }, .{} },
        .{ "\x1b[21~", .{ .f = 10 }, .{} },
        .{ "\x1b[23~", .{ .f = 11 }, .{} },
        .{ "\x1b[24~", .{ .f = 12 }, .{} },
        .{ "\x1b[Z", .tab, .{ .shift = true } },
        .{ "\x1b[1;5C", .right, .{ .ctrl = true } },
        .{ "\x1b[1;2A", .up, .{ .shift = true } },
        .{ "\x1b[1;8D", .left, .{ .shift = true, .alt = true, .ctrl = true } },
        .{ "\x1b[1;5P", .{ .f = 1 }, .{ .ctrl = true } },
        .{ "\x1b[3;3~", .delete, .{ .alt = true } },
    };
    for (cases) |case| try expectEvents(&.{key(case[1], case[2])}, case[0]);
}

test "input: the mouse" {
    try expectEvents(&.{
        .{ .mouse = .{ .event_type = .press, .button = .left, .x = 119, .y = 39 } },
        .{ .mouse = .{ .event_type = .release, .button = .left, .x = 119, .y = 39 } },
        .{ .mouse = .{ .event_type = .scroll_down, .button = .none, .x = 0, .y = 4 } },
        char('q'),
    }, "\x1b[<0;120;40M\x1b[<0;120;40m\x1b[<65;1;5Mq");
}

test "input: the mouse with keys held, and without a button" {
    const ctrl: sailor.tui.mouse.Modifiers = .{ .ctrl = true };
    const shift: sailor.tui.mouse.Modifiers = .{ .shift = true };
    try expectEvents(&.{
        .{ .mouse = .{ .event_type = .drag, .button = .left, .x = 1, .y = 2, .modifiers = ctrl } },
        .{ .mouse = .{ .event_type = .move, .button = .none, .x = 1, .y = 2 } },
        .{ .mouse = .{
            .event_type = .scroll_up,
            .button = .none,
            .x = 1,
            .y = 2,
            .modifiers = shift,
        } },
    }, "\x1b[<48;2;3M\x1b[<35;2;3M\x1b[<68;2;3M");
    // A wheel that turns sideways has no event, and it is no click.
    try expectEvents(&.{}, "\x1b[<66;2;3M");
}

test "input: what the terminal is asked for is taken back" {
    var buffer: [64]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try sailor.tui.mouse.disableTracking(&writer);
    try std.testing.expect(std.mem.find(u8, writer.buffered(), "\x1b[?1006l") != null);
}

test "input: a sequence that means nothing here is no key" {
    // The focus of the window, the marks of a paste, and one that does not exist.
    try expectEvents(&.{ char('a'), char('b') }, "\x1b[Ia\x1b[O\x1b[200~\x1b[201~\x1b[99;99;99yb");
    // The old form of mouse events has three bytes behind its end.
    try expectEvents(&.{char('a')}, "\x1b[M !!a");
    // One that never ends does not hold up the rest for good.
    var long: [200]u8 = @splat('1');
    long[0] = 0x1b;
    long[1] = '[';
    var decoder: input.Decoder = .{};
    for (long) |byte| {
        decoder.add(byte);
        while (decoder.next()) |event| try std.testing.expectEqualDeep(char('1'), event);
    }
    decoder.add('x');
    var last: ?Event = null;
    while (decoder.finish()) |event| last = event;
    try std.testing.expectEqualDeep(char('x'), last.?);
}

test "input: any bytes come to an end" {
    var random: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const likely = "\x1b[O<;0123456789~ABCMm\xed\x95\x9c a";
    for (0..5_000) |_| {
        var decoder: input.Decoder = .{};
        for (0..random.random().uintAtMost(usize, 100)) |_| {
            const byte = if (random.random().boolean())
                likely[random.random().uintLessThan(usize, likely.len)]
            else
                random.random().int(u8);
            decoder.add(byte);
            while (decoder.next()) |_| {}
        }
        while (decoder.finish()) |_| {}
        try std.testing.expect(decoder.isEmpty());
    }
}

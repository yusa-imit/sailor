//! Text of characters with several bytes, of which some take two cells. The pictures of the widgets
//! have more of it.

const std = @import("std");
const sailor = @import("sailor");
const Buffer = sailor.tui.Buffer;
const Line = sailor.tui.style.Line;
const UnicodeWidth = sailor.unicode.UnicodeWidth;

const gpa = std.testing.allocator;

test "letters and their marks, as macOS writes the names of files" {
    const korean = "\u{1112}\u{1161}\u{11ab}\u{1100}\u{1173}\u{11af}.txt";
    try std.testing.expectEqual(8, UnicodeWidth.stringWidth(korean));
    // A cut does not part them.
    try std.testing.expectEqualStrings(korean[0..9], korean[0..UnicodeWidth.truncate(korean, 3)]);
}

test "the width of a line" {
    const line: Line = .{ .spans = &.{ .{ .content = "한글" }, .{ .content = "é" } } };
    try std.testing.expectEqual(5, line.width());
}

test "a cell never holds what moves a terminal" {
    var buffer = try Buffer.init(gpa, 4, 1);
    defer buffer.deinit();
    for ([_]u21{ '\t', 0x1b, 0x7f, 0x9b }, 0..) |char, x| {
        buffer.set(@intCast(x), 0, .{ .char = char });
        try std.testing.expectEqual(' ', buffer.getChar(@intCast(x), 0));
    }
}

test "Buffer.drawText returns the cells that it takes" {
    var buffer = try Buffer.init(gpa, 6, 1);
    defer buffer.deinit();
    try std.testing.expectEqual(4, buffer.drawText(1, 0, "한글", .{}, 5));
    try std.testing.expectEqual(2, buffer.drawText(1, 0, "한글", .{}, 3));
    try std.testing.expectEqual(1, buffer.drawText(5, 0, "ab", .{}, 9));
    try std.testing.expectEqual(0, buffer.drawText(5, 0, "한", .{}, 9));
    try std.testing.expectEqual(0, buffer.drawText(7, 0, "a", .{}, 9));
    // What is no UTF-8 shows as that, one for each byte.
    try std.testing.expectEqual(3, buffer.drawText(0, 0, "\xff\xed\x95", .{}, 9));
    try std.testing.expectEqual(0xfffd, buffer.getChar(0, 0));
}

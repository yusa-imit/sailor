//! Compares what a widget draws with a picture of it: a line of text for each row, with a dot for a
//! cell that the widget leaves alone.

const std = @import("std");
const sailor = @import("sailor");
const Buffer = sailor.tui.Buffer;
const Rect = sailor.tui.Rect;
const Style = sailor.tui.Style;
const UnicodeWidth = sailor.unicode.UnicodeWidth;

const gpa = std.testing.allocator;

/// The letter of a style. In each list, the first one counts.
pub const Letter = struct { u8, Style };

/// Draws `widget` on a screen of the size of `picture` and compares them.
pub fn expectDrawn(widget: anytype, picture: []const u8) !void {
    const size = sizeOf(picture);
    const found = try draw(widget, size.width, size.height);
    defer gpa.free(found);
    try std.testing.expectEqualStrings(picture, found);
}

/// Like `expectDrawn`, with the letter of its style for each cell. The dot is no style, and a
/// question mark is one that `letters` does not have.
pub fn expectStyles(widget: anytype, letters: []const Letter, picture: []const u8) !void {
    const size = sizeOf(picture);
    const found = try drawStyles(widget, size.width, size.height, letters);
    defer gpa.free(found);
    try std.testing.expectEqualStrings(picture, found);
}

fn sizeOf(picture: []const u8) Rect {
    const first = std.mem.sliceTo(picture, '\n');
    const height = std.mem.countScalar(u8, picture, '\n') + 1;
    return .fromSize(@intCast(UnicodeWidth.stringWidth(first)), @intCast(height));
}

/// Draws it with one empty cell on each side, which it has to leave alone.
fn render(widget: anytype, width: u16, height: u16) !Buffer {
    var buffer: Buffer = try .init(gpa, width + 2, height + 2);
    errdefer buffer.deinit();
    buffer.fill(.fromSize(buffer.width, buffer.height), '.', .{});
    const area: Rect = .{ .x = 1, .y = 1, .width = width, .height = height };
    widget.render(&buffer, area);
    for (0..buffer.height) |y| for (0..buffer.width) |x| {
        if (area.contains(@intCast(x), @intCast(y))) continue;
        const cell = buffer.get(@intCast(x), @intCast(y)).?;
        if (!std.meta.eql(cell, .{ .char = '.' })) return error.DrawnOutsideOfItsArea;
    };
    return buffer;
}

/// The caller frees the picture.
pub fn draw(widget: anytype, width: u16, height: u16) ![]u8 {
    var buffer = try render(widget, width, height);
    defer buffer.deinit();
    var text: std.ArrayList(u8) = .empty;
    errdefer text.deinit(gpa);
    for (1..height + 1) |y| {
        if (y > 1) try text.append(gpa, '\n');
        var x: u16 = 1;
        while (x <= width) {
            const char = buffer.get(x, @intCast(y)).?.char;
            try text.print(gpa, "{u}", .{char});
            x += @max(1, UnicodeWidth.charWidth(char));
        }
    }
    return text.toOwnedSlice(gpa);
}

/// The caller frees the picture.
pub fn drawStyles(widget: anytype, width: u16, height: u16, letters: []const Letter) ![]u8 {
    var buffer = try render(widget, width, height);
    defer buffer.deinit();
    var text: std.ArrayList(u8) = .empty;
    errdefer text.deinit(gpa);
    for (1..height + 1) |y| {
        if (y > 1) try text.append(gpa, '\n');
        for (1..width + 1) |x| {
            const style = buffer.get(@intCast(x), @intCast(y)).?.style;
            const letter: u8 = for (letters) |one| {
                if (std.meta.eql(one[1], style)) break one[0];
            } else if (std.meta.eql(style, Style{})) '.' else '?';
            try text.append(gpa, letter);
        }
    }
    return text.toOwnedSlice(gpa);
}

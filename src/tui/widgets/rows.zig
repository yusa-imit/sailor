//! What the widgets share that have one entry in each row.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;

pub const Window = struct { start: usize, end: usize };

/// Which of `count` entries stand in `height` rows. They begin at `offset`, or so much before or
/// after it that the selected one is there and no row stays empty while there are more entries.
pub fn window(count: usize, height: u16, offset: usize, selected: ?usize) Window {
    if (height == 0) return .{ .start = 0, .end = 0 };
    var start = @min(offset, count -| height);
    if (selected) |index| if (index < count) {
        start = std.math.clamp(start, (index + 1) -| height, index);
    };
    return .{ .start = start, .end = @min(start +| height, count) };
}

/// A row that is written from the left to the right, and cut off at its end.
pub const Row = struct {
    buffer: *Buffer,
    x: u16,
    y: u16,
    left: u16,

    /// The row of `area` with that number, counted from 0.
    pub fn of(buffer: *Buffer, area: Rect, number: usize) Row {
        return .{
            .buffer = buffer,
            .x = area.x,
            .y = area.y +| @as(u16, @intCast(number)),
            .left = area.width,
        };
    }

    pub fn write(self: *Row, text: []const u8, style: Style) void {
        self.skip(self.buffer.drawText(self.x, self.y, text, style, self.left));
    }

    /// Writes a character of that many cells, unless it has none or there is no room for it.
    pub fn put(self: *Row, char: u21, cells: u16, style: Style) void {
        if (cells == 0 or cells > self.left) return;
        self.buffer.set(self.x, self.y, .{ .char = char, .style = style });
        self.skip(cells);
    }

    /// Leaves as many cells as they are.
    pub fn skip(self: *Row, cells: usize) void {
        const count: u16 = @intCast(@min(cells, self.left));
        self.x +|= count;
        self.left -= count;
    }

    /// As many cells as `text` takes.
    pub fn skipText(self: *Row, text: []const u8) void {
        self.skip(UnicodeWidth.stringWidth(text));
    }

    /// Writes spaces up to the end of the row.
    pub fn fill(self: *Row, style: Style) void {
        const rest: Rect = .{ .x = self.x, .y = self.y, .width = self.left, .height = 1 };
        self.buffer.fill(rest, ' ', style);
        self.skip(self.left);
    }
};

/// What stands before an item that is chosen in place of the others, and before one that is not.
pub const radio_marks = [2][]const u8{ "○ ", "● " };
/// The same for an item that is chosen beside the others.
pub const check_marks = [2][]const u8{ "[ ] ", "[✓] " };

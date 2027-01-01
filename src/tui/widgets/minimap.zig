//! `MiniMap`: where a text has lines, and which of them are shown.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;

pub const MiniMap = struct {
    /// A row stands for one of them, or for as many as it takes to show all.
    lines: []const []const u8,
    /// Which of them are shown elsewhere.
    viewport_top: usize = 0,
    viewport_height: usize = 10,
    style: Style = .{},
    /// For rows with a line that is shown elsewhere.
    viewport_style: Style = .{},
    /// For rows with a line that is not empty.
    highlight_char: u21 = '▌',
    empty_char: u21 = ' ',
    block: ?Block = null,

    pub fn render(self: MiniMap, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        if (inside.height == 0) return;
        const step = @max(1, std.math.divCeil(usize, self.lines.len, inside.height) catch 1);
        const viewport_end = self.viewport_top +| self.viewport_height;
        for (0..inside.height) |number| {
            const start = number * step;
            const end = @min(start + step, self.lines.len);
            const is_empty = for (self.lines[@min(start, end)..end]) |line| {
                if (line.len > 0) break false;
            } else true;
            const is_shown = start < viewport_end and end > self.viewport_top;
            const row: Rect = .{
                .x = inside.x,
                .y = inside.y +| @as(u16, @intCast(number)),
                .width = inside.width,
                .height = 1,
            };
            const char = if (is_empty) self.empty_char else self.highlight_char;
            buffer.fill(row, char, if (is_shown) self.viewport_style else self.style);
        }
    }
};

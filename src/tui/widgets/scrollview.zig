//! `ScrollView`: a part of a buffer that is larger than its place.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Block = @import("block.zig").Block;
const Scrollbar = @import("scrollbar.zig").Scrollbar;

pub const ScrollView = struct {
    /// Draw into it first, and as often as it changes.
    content: *const Buffer,
    /// The column and the row of `content` at the top left. Beyond its end, the last ones count.
    scroll_x: u16 = 0,
    scroll_y: u16 = 0,
    /// It takes the last column.
    show_scrollbar: bool = true,
    track_style: Style = .{ .fg = .bright_black },
    thumb_style: Style = .{ .bold = true },
    block: ?Block = null,

    pub fn render(self: ScrollView, buffer: *Buffer, area: Rect) void {
        var inside = Block.around(self.block, buffer, area);
        const top = @min(self.scroll_y, self.content.height -| inside.height);
        if (self.show_scrollbar and inside.width > 1) {
            inside.width -= 1;
            const bar: Scrollbar = .{
                .total = self.content.height,
                .viewport = inside.height,
                .position = top,
                .track_style = self.track_style,
                .thumb_style = self.thumb_style,
            };
            var column = inside;
            column.x +|= inside.width;
            bar.render(buffer, column);
        }
        const left = @min(self.scroll_x, self.content.width -| inside.width);
        for (0..@min(inside.height, self.content.height)) |row| {
            const y: u16 = @intCast(row);
            var x: u16 = 0;
            while (x < @min(inside.width, self.content.width)) {
                var cell = self.content.getConst(left + x, top + y).?;
                const width = @max(1, UnicodeWidth.charWidth(cell.char));
                // No half of a character of two cells.
                if (x + width > inside.width) cell.char = ' ';
                buffer.set(inside.x +| x, inside.y +| y, cell);
                x += width;
            }
        }
    }
};

//! What the widgets share that stand above others.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const style_mod = @import("../style.zig");
const Style = style_mod.Style;
const Line = style_mod.Line;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Block = @import("block.zig").Block;
const Paragraph = @import("paragraph.zig").Paragraph;

/// A text in a frame, with an empty cell on both of its sides. It hides what is behind it.
pub const Box = struct {
    text: []const u8,
    is_centered: bool = false,
    /// Of all of it. The styles of the block are added to it.
    style: Style,
    block: ?Block,
    /// Null is for as many cells as it needs. A text goes over at most four of five columns.
    width: ?u16 = null,
    height: ?u16 = null,
    /// The columns before the text that are for something else.
    before: u16 = 0,
    /// The rows below the text that are for something else, and how wide that is.
    below: u16 = 0,
    below_width: usize = 0,

    /// The place in `area` with so many percent of the free cells at its left and above it.
    pub fn placeIn(self: Box, area: Rect, x: u8, y: u8) Rect {
        var place = self.sizeIn(area);
        place.x +|= share(area.width - place.width, x);
        place.y +|= share(area.height - place.height, y);
        return place;
    }

    fn share(cells: u16, percent: u8) u16 {
        return @intCast(@as(u32, cells) * @min(percent, 100) / 100);
    }

    /// As large as it gets in `area`, at the top left of it.
    pub fn sizeIn(self: Box, area: Rect) Rect {
        const all: Rect = .fromSize(0xffff, 0xffff);
        const inside = if (self.block) |block| block.inner(all) else all;
        const frame_width = all.width - inside.width + 2;
        const title = if (self.block) |block| block.title orelse "" else "";
        const text_most = (@as(u32, area.width) * 4 / 5) -| frame_width;
        const wanted = frame_width + @max(
            @min(self.before + UnicodeWidth.textWidth(self.text), text_most),
            UnicodeWidth.stringWidth(title),
            self.below_width,
        );
        const width = @min(self.width orelse wanted, area.width);

        const lines: []const Line = &.{.{ .spans = &.{.{ .content = self.text }} }};
        const text: Paragraph = .{ .lines = lines };
        const rows = text.rowCount(width -| frame_width -| self.before) + self.below;
        const height = @min(self.height orelse rows + all.height - inside.height, area.height);
        return .{ .x = area.x, .y = area.y, .width = @intCast(width), .height = @intCast(height) };
    }

    /// Returns what is in the frame, between the two empty columns.
    pub fn render(self: Box, buffer: *Buffer, place: Rect) Rect {
        buffer.fill(place, ' ', self.style);
        var framed = self.block;
        if (framed) |*block| {
            block.border_style = self.style.merge(block.border_style);
            block.title_style = self.style.merge(block.title_style);
        }
        var inside = Block.around(framed, buffer, place);
        inside.x +|= 1;
        inside.width -|= 2;
        const lines: []const Line = &.{
            .{ .spans = &.{.{ .content = self.text, .style = self.style }} },
        };
        const text: Paragraph = .{
            .lines = lines,
            .alignment = if (self.is_centered) .center else .left,
        };
        text.render(buffer, .{
            .x = inside.x +| self.before,
            .y = inside.y,
            .width = inside.width -| self.before,
            .height = inside.height -| self.below,
        });
        return inside;
    }
};

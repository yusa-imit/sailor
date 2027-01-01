//! `Popup`: a text above the other widgets.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const Box = @import("overlay.zig").Box;

pub const Popup = struct {
    text: []const u8,
    /// Where it stands in its area, in percent: 0 is at the left and at the top, 100 at the right
    /// and at the bottom.
    x: u8 = 50,
    y: u8 = 50,
    /// Null is for as many cells as it needs. A text goes over at most four of five columns.
    width: ?u16 = null,
    height: ?u16 = null,
    /// Of all of it. The styles of the block are added to it.
    style: Style = .{},
    block: ?Block = .{},

    pub fn render(self: Popup, buffer: *Buffer, area: Rect) void {
        const box: Box = .{
            .text = self.text,
            .style = self.style,
            .block = self.block,
            .width = self.width,
            .height = self.height,
        };
        _ = box.render(buffer, box.placeIn(area, self.x, self.y));
    }
};

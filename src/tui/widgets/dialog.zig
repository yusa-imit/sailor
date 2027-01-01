//! `Dialog`: a question in the middle, with buttons for the answers.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Block = @import("block.zig").Block;
const Box = @import("overlay.zig").Box;
const Row = @import("rows.zig").Row;

pub const Dialog = struct {
    text: []const u8,
    /// They stand in the last row, also if there is no room for the whole text.
    buttons: []const []const u8,
    /// The button that the enter key presses.
    selected: usize = 0,
    /// Null is for as many cells as it needs. A text goes over at most four of five columns.
    width: ?u16 = null,
    height: ?u16 = null,
    /// Of all of it. The styles of the block and of the button are added to it.
    style: Style = .{},
    selected_style: Style = .{ .reverse = true },
    block: ?Block = .{},

    const gap = 2;

    pub fn render(self: Dialog, buffer: *Buffer, area: Rect) void {
        var buttons_width: usize = 0;
        for (self.buttons, 0..) |button, index| {
            if (index > 0) buttons_width += gap;
            buttons_width += UnicodeWidth.stringWidth(button) + 2;
        }
        const has_buttons = self.buttons.len > 0;
        const box: Box = .{
            .text = self.text,
            .is_centered = true,
            .style = self.style,
            .block = self.block,
            .width = self.width,
            .height = self.height,
            .below = if (has_buttons) 2 else 0,
            .below_width = buttons_width,
        };
        const inside = box.render(buffer, box.placeIn(area, 50, 50));
        if (!has_buttons or inside.height == 0) return;
        var row: Row = .of(buffer, inside, inside.height - 1);
        row.skip((inside.width -| buttons_width) / 2);
        for (self.buttons, 0..) |button, index| {
            const is_selected = index == self.selected;
            const style = if (is_selected) self.style.merge(self.selected_style) else self.style;
            if (index > 0) row.skip(gap);
            for ([_][]const u8{ "[", button, "]" }) |text| row.write(text, style);
        }
    }
};

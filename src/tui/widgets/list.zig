//! `List`: texts one below the other, one of which can be selected.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const List = struct {
    items: []const []const u8,
    selected: ?usize = null,
    /// The first item that is shown, as long as the selected one is among those that follow.
    offset: usize = 0,
    item_style: Style = .{},
    selected_style: Style = .{},
    /// It stands before the selected item. The others keep its place free.
    highlight_symbol: []const u8 = "> ",
    block: ?Block = null,

    pub fn render(self: List, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        const shown = rows.window(self.items.len, inside.height, self.offset, self.selected);
        for (self.items[shown.start..shown.end], shown.start..) |item, index| {
            var row: rows.Row = .of(buffer, inside, index - shown.start);
            if (index == self.selected) {
                row.write(self.highlight_symbol, self.selected_style);
                row.write(item, self.selected_style);
                row.fill(self.selected_style);
            } else {
                row.skipText(self.highlight_symbol);
                row.write(item, self.item_style);
            }
        }
    }
};

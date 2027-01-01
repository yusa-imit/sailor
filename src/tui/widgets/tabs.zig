//! `Tabs`: the names of several views in one row, one of which is selected.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const Row = @import("rows.zig").Row;

pub const Tabs = struct {
    titles: []const []const u8,
    selected: usize = 0,
    selected_style: Style = .{ .fg = .cyan, .bold = true },
    /// For the dividers too.
    normal_style: Style = .{},
    divider: []const u8 = " │ ",
    block: ?Block = null,

    pub fn render(self: Tabs, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        if (inside.height == 0) return;
        var row: Row = .of(buffer, inside, 0);
        for (self.titles, 0..) |title, index| {
            if (index > 0) row.write(self.divider, self.normal_style);
            const is_selected = index == self.selected;
            row.write(title, if (is_selected) self.selected_style else self.normal_style);
        }
    }
};

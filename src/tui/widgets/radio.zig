//! `RadioGroup`: a list of which one item can be chosen.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const RadioGroup = struct {
    items: []const []const u8,
    /// What is chosen.
    selected: ?usize = null,
    /// Where the next key goes, if this group gets it.
    focused: ?usize = 0,
    /// For the empty cells too.
    style: Style = .{},
    selected_style: Style = .{ .fg = .green },
    /// It counts before the others.
    focused_style: Style = .{ .bold = true, .reverse = true },
    block: ?Block = null,

    pub fn render(self: RadioGroup, buffer: *Buffer, area: Rect) void {
        buffer.fill(area, ' ', self.style);
        const inside = Block.around(self.block, buffer, area);
        const shown = rows.window(self.items.len, inside.height, 0, self.focused);
        for (self.items[shown.start..shown.end], shown.start..) |item, index| {
            const is_selected = index == self.selected;
            const unfocused = if (is_selected) self.selected_style else self.style;
            const style = if (index == self.focused) self.focused_style else unfocused;
            var row: rows.Row = .of(buffer, inside, index - shown.start);
            row.write(rows.radio_marks[@intFromBool(is_selected)], style);
            row.write(item, style);
        }
    }
};

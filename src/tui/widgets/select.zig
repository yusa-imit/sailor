//! `Select`: a list of which one or several items can be chosen, which says when there is more.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const Select = struct {
    items: []const []const u8,
    /// Whether each item is chosen. Those for which there is none are not.
    selected: []const bool = &.{},
    /// Whether several can be. It only changes the marks.
    multi: bool = false,
    /// Where the next key goes, if this list gets it.
    focused: ?usize = 0,
    /// The first item that is shown, as long as the focused one is among those that follow.
    offset: usize = 0,
    /// For the empty cells too.
    style: Style = .{},
    selected_style: Style = .{ .fg = .green },
    /// It counts before the others.
    focused_style: Style = .{ .bold = true, .underline = true },
    block: ?Block = null,

    pub fn render(self: Select, buffer: *Buffer, area: Rect) void {
        buffer.fill(area, ' ', self.style);
        const inside = Block.around(self.block, buffer, area);
        if (inside.width == 0 or inside.height == 0) return;
        const marks = if (self.multi) rows.check_marks else rows.radio_marks;
        const shown = rows.window(self.items.len, inside.height, self.offset, self.focused);
        for (self.items[shown.start..shown.end], shown.start..) |item, index| {
            const is_selected = index < self.selected.len and self.selected[index];
            const unfocused = if (is_selected) self.selected_style else self.style;
            const style = if (index == self.focused) self.focused_style else unfocused;
            var row: rows.Row = .of(buffer, inside, index - shown.start);
            row.write(marks[@intFromBool(is_selected)], style);
            row.write(item, style);
        }
        const last = inside.x +| (inside.width - 1);
        if (shown.start > 0) buffer.set(last, inside.y, .{ .char = '↑', .style = self.style });
        if (shown.end == self.items.len) return;
        const bottom = inside.y +| (inside.height - 1);
        buffer.set(last, bottom, .{ .char = '↓', .style = self.style });
    }
};

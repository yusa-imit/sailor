//! `Checkbox` and `CheckboxGroup`: what can be on or off.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const Checkbox = struct {
    label: []const u8,
    checked: bool = false,
    /// Whether the next key goes here.
    is_focused: bool = false,
    style: Style = .{},
    checked_style: Style = .{ .fg = .green },
    /// It counts before the others.
    focused_style: Style = .{ .bold = true },

    pub fn render(self: Checkbox, buffer: *Buffer, area: Rect) void {
        if (area.height == 0) return;
        const unfocused = if (self.checked) self.checked_style else self.style;
        const style = if (self.is_focused) self.focused_style else unfocused;
        var row: rows.Row = .of(buffer, area, 0);
        row.write(rows.check_marks[@intFromBool(self.checked)], style);
        row.write(self.label, style);
    }
};

/// Several of them, one below the other.
pub const CheckboxGroup = struct {
    items: []const Checkbox,
    /// Where the next key goes, if this group gets it.
    focused: ?usize = 0,
    /// Of the empty cells.
    style: Style = .{},
    block: ?Block = null,

    pub fn render(self: CheckboxGroup, buffer: *Buffer, area: Rect) void {
        buffer.fill(area, ' ', self.style);
        const inside = Block.around(self.block, buffer, area);
        const shown = rows.window(self.items.len, inside.height, 0, self.focused);
        for (self.items[shown.start..shown.end], shown.start..) |item, index| {
            var place = inside;
            place.y +|= @intCast(index - shown.start);
            place.height = 1;
            var one = item;
            one.is_focused = index == self.focused;
            one.render(buffer, place);
        }
    }
};

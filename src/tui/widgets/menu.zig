//! `Menu`: items that do something or open another menu beside them.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../style.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const Menu = struct {
    pub const MenuItem = struct {
        label: []const u8,
        /// The first letter of the label that is this one, or the other case of it, has the
        /// `hotkey_style`.
        hotkey: ?u8 = null,
        submenu: []const MenuItem = &.{},
    };

    items: []const MenuItem,
    /// The number of the selected item, then that of the one in its submenu, and so on. The
    /// submenus of all but the last one are open: `&.{ 2, 0 }` is the first item in that of the
    /// third one.
    selected: []const usize = &.{0},
    item_style: Style = .{},
    selected_style: Style = .{},
    /// It comes on top of that of the item.
    hotkey_style: Style = .{},
    /// After an item that has a submenu.
    submenu_indicator: []const u8 = " >",
    block: ?Block = null,

    pub fn render(self: Menu, buffer: *Buffer, area: Rect) void {
        var place = Block.around(self.block, buffer, area);
        var items = self.items;
        for (0..@max(self.selected.len, 1)) |level| {
            const selected = if (level < self.selected.len) self.selected[level] else null;
            const shown = rows.window(items.len, place.height, 0, selected);
            for (items[shown.start..shown.end], shown.start..) |item, index| {
                self.drawItem(.of(buffer, place, index - shown.start), item, index == selected);
            }
            const index = selected orelse return;
            if (index < shown.start or index >= shown.end) return;
            // A submenu begins beside its item, with an empty cell between them.
            const width = self.widthOf(items) + 1;
            if (width >= place.width) return;
            const above: u16 = @intCast(index - shown.start);
            place = .{
                .x = place.x +| @as(u16, @intCast(width)),
                .y = place.y +| above,
                .width = @intCast(place.width - width),
                .height = place.height - above,
            };
            items = items[index].submenu;
        }
    }

    fn widthOf(self: Menu, items: []const MenuItem) usize {
        var widest: usize = 0;
        for (items) |item| {
            var width = UnicodeWidth.stringWidth(item.label);
            if (item.submenu.len > 0) width += UnicodeWidth.stringWidth(self.submenu_indicator);
            widest = @max(widest, width);
        }
        return widest;
    }

    fn drawItem(self: Menu, all: rows.Row, item: MenuItem, is_selected: bool) void {
        var row = all;
        const style = if (is_selected) self.selected_style else self.item_style;
        const letter = for (item.label, 0..) |byte, index| {
            const hotkey = item.hotkey orelse continue;
            if (std.ascii.toLower(byte) == std.ascii.toLower(hotkey)) break index;
        } else item.label.len;
        const after = @min(letter + 1, item.label.len);
        row.write(item.label[0..letter], style);
        row.write(item.label[letter..after], style.merge(self.hotkey_style));
        row.write(item.label[after..], style);
        if (item.submenu.len > 0) row.write(self.submenu_indicator, style);
        if (is_selected) row.fill(style);
    }
};

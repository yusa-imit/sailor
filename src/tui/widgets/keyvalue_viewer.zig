//! `KeyValueViewer`: names and their values, in two columns.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const KeyValueViewer = struct {
    pub const Entry = struct { key: []const u8, value: []const u8 };

    entries: []const Entry,
    selected: ?usize = null,
    /// The first entry that is shown, as long as the selected one is among those that follow.
    offset: usize = 0,
    /// Without it, as wide as the longest key.
    key_width: ?u16 = null,
    separator: []const u8 = ": ",
    /// For the separator too.
    key_style: Style = .{},
    value_style: Style = .{},
    selected_key_style: Style = .{},
    selected_value_style: Style = .{},
    block: ?Block = null,

    pub fn render(self: KeyValueViewer, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        const key_width = self.key_width orelse self.longestKey();
        const shown = rows.window(self.entries.len, inside.height, self.offset, self.selected);
        for (self.entries[shown.start..shown.end], shown.start..) |entry, index| {
            const is_selected = index == self.selected;
            const key_style = if (is_selected) self.selected_key_style else self.key_style;
            const value_style = if (is_selected) self.selected_value_style else self.value_style;
            var row: rows.Row = .of(buffer, inside, index - shown.start);
            var key = row;
            key.left = @min(key_width, row.left);
            key.write(entry.key, key_style);
            key.fill(key_style);
            row.skip(key_width);
            row.write(self.separator, key_style);
            row.write(entry.value, value_style);
            if (is_selected) row.fill(value_style);
        }
    }

    fn longestKey(self: KeyValueViewer) u16 {
        var longest: usize = 0;
        for (self.entries) |entry| longest = @max(longest, UnicodeWidth.stringWidth(entry.key));
        return @intCast(@min(longest, 65535));
    }
};

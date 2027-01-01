//! `Table`: rows of texts in columns, below the names of the columns.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const Table = struct {
    pub const Alignment = enum { left, center, right };

    /// How many cells a column gets. Each takes them from what the ones before it have left.
    pub const Width = union(enum) {
        fixed: u16,
        /// Of all cells of the table.
        percentage: u8,
        /// At least that many. All of these share what is left in the end.
        min: u16,
    };

    pub const Column = struct {
        title: []const u8,
        width: Width = .{ .min = 1 },
        alignment: Alignment = .left,
    };

    /// One text for each column. Without one, the cell stays empty.
    pub const Row = []const []const u8;

    /// Those after the first 64 are not shown.
    columns: []const Column,
    rows: []const Row,
    selected: ?usize = null,
    /// The first row that is shown, as long as the selected one is among those that follow.
    offset: usize = 0,
    header_style: Style = .{},
    row_style: Style = .{},
    selected_style: Style = .{},
    /// How many cells are between two columns.
    column_spacing: u16 = 1,
    block: ?Block = null,

    const columns_max = 64;

    pub fn render(self: Table, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        if (inside.height == 0) return;
        var all_widths: [columns_max]u16 = undefined;
        const widths = all_widths[0..@min(self.columns.len, columns_max)];
        self.divide(inside.width, widths);

        var row: rows.Row = .of(buffer, inside, 0);
        var whole = row;
        whole.fill(self.header_style);
        for (self.columns[0..widths.len], widths) |column, width| {
            self.drawCell(&row, column.title, width, column.alignment, self.header_style);
        }
        const height = inside.height - 1;
        const shown = rows.window(self.rows.len, height, self.offset, self.selected);
        for (self.rows[shown.start..shown.end], shown.start..) |cells, index| {
            const style = if (index == self.selected) self.selected_style else self.row_style;
            row = .of(buffer, inside, index - shown.start + 1);
            whole = row;
            whole.fill(style);
            for (self.columns[0..widths.len], widths, 0..) |column, width, number| {
                const text = if (number < cells.len) cells[number] else "";
                self.drawCell(&row, text, width, column.alignment, style);
            }
        }
    }

    /// Goes on to the next column in `row`.
    fn drawCell(
        self: Table,
        row: *rows.Row,
        text: []const u8,
        width: u16,
        alignment: Alignment,
        style: Style,
    ) void {
        var cell = row.*;
        cell.left = @min(width, row.left);
        const free = cell.left -| UnicodeWidth.stringWidth(text);
        cell.skip(switch (alignment) {
            .left => 0,
            .center => free / 2,
            .right => free,
        });
        cell.write(text, style);
        row.skip(width +| self.column_spacing);
    }

    fn divide(self: Table, available: u16, widths: []u16) void {
        const spaces = (widths.len -| 1) * self.column_spacing;
        var left: u16 = @intCast(available -| spaces);
        var growing: u16 = 0;
        for (self.columns[0..widths.len], widths) |column, *width| {
            const wish = switch (column.width) {
                .fixed, .min => |count| count,
                .percentage => |part| @as(u32, available) * @min(part, 100) / 100,
            };
            width.* = @intCast(@min(wish, left));
            left -= width.*;
            growing += @intFromBool(column.width == .min);
        }
        for (self.columns[0..widths.len], widths) |column, *width| {
            if (column.width != .min) continue;
            const part = left / growing;
            width.* += part;
            left -= part;
            growing -= 1;
        }
    }
};

//! `LogViewer`: messages of a program, one in each row.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const style_mod = @import("../style.zig");
const Style = style_mod.Style;
const Color = style_mod.Color;
const Block = @import("block.zig").Block;
const rows = @import("rows.zig");

pub const LogViewer = struct {
    pub const Level = enum {
        trace,
        debug,
        info,
        warn,
        err,
        fatal,

        fn color(self: Level) Color {
            return switch (self) {
                .trace => .bright_black,
                .debug => .cyan,
                .info => .green,
                .warn => .yellow,
                .err => .red,
                .fatal => .magenta,
            };
        }

        fn tag(self: Level) []const u8 {
            return switch (self) {
                .trace => "[TRACE] ",
                .debug => "[DEBUG] ",
                .info => "[INFO]  ",
                .warn => "[WARN]  ",
                .err => "[ERR]   ",
                .fatal => "[FATAL] ",
            };
        }
    };

    pub const Entry = struct { level: Level, message: []const u8 };

    entries: []const Entry,
    /// The first entry that is shown.
    offset: usize = 0,
    /// Shows the last ones, wherever `offset` is.
    tail_mode: bool = false,
    /// What has the `search_style`, in any case of its letters from a to z.
    search_query: []const u8 = "",
    show_level_tags: bool = true,
    /// Of the tags. Without a color, each level has its own.
    level_style: Style = .{},
    search_style: Style = .{ .bg = .yellow, .fg = .black },
    default_style: Style = .{},
    block: ?Block = null,

    pub fn render(self: LogViewer, buffer: *Buffer, area: Rect) void {
        const inside = Block.around(self.block, buffer, area);
        const offset = if (self.tail_mode) self.entries.len else self.offset;
        const shown = rows.window(self.entries.len, inside.height, offset, null);
        for (self.entries[shown.start..shown.end], 0..) |entry, number| {
            var row: rows.Row = .of(buffer, inside, number);
            if (self.show_level_tags) {
                const style: Style = .{ .fg = entry.level.color() };
                row.write(entry.level.tag(), style.merge(self.level_style));
            }
            var rest = entry.message;
            while (self.nextMatch(rest)) |start| {
                const end = start + self.search_query.len;
                row.write(rest[0..start], self.default_style);
                row.write(rest[start..end], self.search_style);
                rest = rest[end..];
            }
            row.write(rest, self.default_style);
        }
    }

    fn nextMatch(self: LogViewer, text: []const u8) ?usize {
        if (self.search_query.len == 0) return null;
        return std.ascii.findIgnoreCase(text, self.search_query);
    }
};

//! `Block`: a frame with a title around another widget.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const UnicodeWidth = @import("../../unicode.zig").UnicodeWidth;

pub const Block = struct {
    /// The sides of a frame.
    pub const Borders = packed struct {
        top: bool = false,
        right: bool = false,
        bottom: bool = false,
        left: bool = false,

        pub const all: Borders = .{ .top = true, .right = true, .bottom = true, .left = true };
        pub const none: Borders = .{};
        pub const horizontal: Borders = .{ .top = true, .bottom = true };
        pub const vertical: Borders = .{ .left = true, .right = true };
    };

    /// The characters of a frame.
    pub const BorderSet = struct {
        horizontal: u21,
        vertical: u21,
        top_left: u21,
        top_right: u21,
        bottom_left: u21,
        bottom_right: u21,

        pub const single: BorderSet = .of("─│┌┐└┘");
        pub const double: BorderSet = .of("═║╔╗╚╝");
        pub const thick: BorderSet = .of("━┃┏┓┗┛");
        pub const rounded: BorderSet = .of("─│╭╮╰╯");
        pub const dashed: BorderSet = .of("╌╎┌┐└┘");
        pub const dotted: BorderSet = .of("······");
        pub const ascii: BorderSet = .of("-|++++");

        /// From the six characters in the order of the fields.
        pub fn of(comptime characters: []const u8) BorderSet {
            return comptime set: {
                const view: std.unicode.Utf8View = .initComptime(characters);
                var each = view.iterator();
                var set: BorderSet = undefined;
                for (@typeInfo(BorderSet).@"struct".field_names) |name| {
                    @field(set, name) = each.nextCodepoint().?;
                }
                std.debug.assert(each.nextCodepoint() == null);
                break :set set;
            };
        }
    };

    pub const TitlePosition = enum {
        top_left,
        top_center,
        top_right,
        bottom_left,
        bottom_center,
        bottom_right,
    };

    borders: Borders = .all,
    border_style: Style = .{},
    border_set: BorderSet = .single,
    /// It stands in the border, so that it needs one there.
    title: ?[]const u8 = null,
    title_position: TitlePosition = .top_left,
    title_style: Style = .{},
    /// Empty cells between the border and what is in it.
    padding_top: u16 = 0,
    padding_right: u16 = 0,
    padding_bottom: u16 = 0,
    padding_left: u16 = 0,

    /// The place within the border and the padding.
    pub fn inner(self: Block, area: Rect) Rect {
        const left = self.padding_left +| @intFromBool(self.borders.left);
        const right = self.padding_right +| @intFromBool(self.borders.right);
        const top = self.padding_top +| @intFromBool(self.borders.top);
        const bottom = self.padding_bottom +| @intFromBool(self.borders.bottom);
        const width = area.width -| left -| right;
        const height = area.height -| top -| bottom;
        const has_room = width > 0 and height > 0;
        return .{
            .x = area.x +| left,
            .y = area.y +| top,
            .width = if (has_room) width else 0,
            .height = if (has_room) height else 0,
        };
    }

    /// Draws `block` in `area` if there is one, and returns the place that is left for a widget.
    pub fn around(block: ?Block, buffer: *Buffer, area: Rect) Rect {
        const self = block orelse return area;
        self.render(buffer, area);
        return self.inner(area);
    }

    pub fn render(self: Block, buffer: *Buffer, area: Rect) void {
        if (area.width == 0 or area.height == 0) return;
        const set = self.border_set;
        const borders = self.borders;
        const last_x = area.x +| (area.width - 1);
        const last_y = area.y +| (area.height - 1);
        if (borders.left) self.drawLine(buffer, area.x, area.y, 1, area.height, set.vertical);
        if (borders.right) self.drawLine(buffer, last_x, area.y, 1, area.height, set.vertical);
        const edges = [_]struct { bool, u16, u21, u21 }{
            .{ borders.top, area.y, set.top_left, set.top_right },
            .{ borders.bottom, last_y, set.bottom_left, set.bottom_right },
        };
        for (edges) |edge| {
            const is_there, const y, const left, const right = edge;
            if (!is_there) continue;
            self.drawLine(buffer, area.x, y, area.width, 1, set.horizontal);
            if (borders.left) self.drawLine(buffer, area.x, y, 1, 1, left);
            if (borders.right) self.drawLine(buffer, last_x, y, 1, 1, right);
        }
        if (self.title) |title| self.drawTitle(buffer, area, title);
    }

    fn drawLine(
        self: Block,
        buffer: *Buffer,
        x: u16,
        y: u16,
        width: u16,
        height: u16,
        char: u21,
    ) void {
        const area: Rect = .{ .x = x, .y = y, .width = width, .height = height };
        buffer.fill(area, char, self.border_style);
    }

    /// At least one cell of the border stays on both sides of it.
    fn drawTitle(self: Block, buffer: *Buffer, area: Rect, whole: []const u8) void {
        const is_top = switch (self.title_position) {
            .top_left, .top_center, .top_right => true,
            .bottom_left, .bottom_center, .bottom_right => false,
        };
        if (!(if (is_top) self.borders.top else self.borders.bottom)) return;
        const left: u16 = @intFromBool(self.borders.left);
        const room = area.width -| left -| @intFromBool(self.borders.right);
        const title = whole[0..UnicodeWidth.truncate(whole, room -| 2)];
        const width: u16 = @intCast(UnicodeWidth.stringWidth(title));
        if (width == 0) return;
        const before = switch (self.title_position) {
            .top_left, .bottom_left => 1,
            .top_center, .bottom_center => (room - width) / 2,
            .top_right, .bottom_right => room - width - 1,
        };
        const y = if (is_top) area.y else area.y +| (area.height - 1);
        buffer.setString(area.x +| left +| before, y, title, self.title_style);
    }
};

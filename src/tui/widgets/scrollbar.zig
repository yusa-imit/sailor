//! `Scrollbar`: which part of something long is shown.

const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;

pub const Scrollbar = struct {
    pub const Orientation = enum { vertical, horizontal };

    /// How many rows or columns there are.
    total: usize,
    /// How many of them are shown.
    viewport: usize,
    /// The first one that is shown.
    position: usize = 0,
    orientation: Orientation = .vertical,
    track_style: Style = .{ .fg = .bright_black },
    thumb_style: Style = .{ .bold = true },

    /// Draws into the first column of `area`, or into its first row.
    pub fn render(self: Scrollbar, buffer: *Buffer, area: Rect) void {
        if (area.width == 0 or area.height == 0) return;
        var bar = area;
        const is_vertical = self.orientation == .vertical;
        if (is_vertical) bar.width = 1 else bar.height = 1;
        buffer.fill(bar, if (is_vertical) '│' else '─', self.track_style);

        const length = if (is_vertical) bar.height else bar.width;
        const size = @max(1, share(length, self.viewport, self.total));
        const before = share(length - size, self.position, self.total -| self.viewport);
        if (self.total == 0) return;
        if (is_vertical) {
            bar.y +|= before;
            bar.height = size;
        } else {
            bar.x +|= before;
            bar.width = size;
        }
        buffer.fill(bar, '█', self.thumb_style);
    }

    fn share(cells: u16, part: usize, whole: usize) u16 {
        if (part >= whole) return if (whole == 0) 0 else cells;
        return @intCast(@as(u128, cells) * part / whole);
    }
};

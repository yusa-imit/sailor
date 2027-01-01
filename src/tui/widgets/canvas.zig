//! `Canvas`: a picture of Braille dots, two across and four down in each cell.

const std = @import("std");
const Buffer = @import("../buffer.zig").Buffer;
const Rect = @import("../layout.zig").Rect;
const Style = @import("../../color.zig").Style;
const LineIter = @import("../line_iter.zig").LineIter;
const Braille = @import("../symbols.zig").Braille;

pub const Canvas = struct {
    dots: []bool,
    /// The size in dots. What lies beyond it is not drawn.
    dot_width: u16,
    dot_height: u16,
    style: Style = .{},
    allocator: std.mem.Allocator,

    /// A canvas that fills `area`.
    pub fn init(allocator: std.mem.Allocator, area: Rect) !Canvas {
        const width = area.width *| 2;
        const height = area.height *| 4;
        const dots = try allocator.alloc(bool, @as(usize, width) * height);
        @memset(dots, false);
        return .{ .dots = dots, .dot_width = width, .dot_height = height, .allocator = allocator };
    }

    pub fn deinit(self: *Canvas) void {
        self.allocator.free(self.dots);
    }

    pub fn setDot(self: *Canvas, x: u16, y: u16) void {
        if (self.indexOf(x, y)) |index| self.dots[index] = true;
    }

    pub fn clearDot(self: *Canvas, x: u16, y: u16) void {
        if (self.indexOf(x, y)) |index| self.dots[index] = false;
    }

    pub fn getDot(self: Canvas, x: u16, y: u16) bool {
        return self.dots[self.indexOf(x, y) orelse return false];
    }

    pub fn clear(self: *Canvas) void {
        @memset(self.dots, false);
    }

    fn indexOf(self: Canvas, x: i32, y: i32) ?usize {
        if (x < 0 or y < 0 or x >= self.dot_width or y >= self.dot_height) return null;
        return @as(usize, @intCast(y)) * self.dot_width + @as(usize, @intCast(x));
    }

    /// Both ends belong to the line.
    pub fn drawLine(self: *Canvas, x0: u16, y0: u16, x1: u16, y1: u16) void {
        var line: LineIter = .init(x0, y0, x1, y1);
        while (line.next()) |point| self.setDot(point.x, point.y);
    }

    pub fn drawRect(self: *Canvas, x: u16, y: u16, width: u16, height: u16) void {
        if (width == 0 or height == 0) return;
        self.fillRect(x, y, width, 1);
        self.fillRect(x, y, 1, height);
        if (y <= std.math.maxInt(u16) - (height - 1)) self.fillRect(x, y + (height - 1), width, 1);
        if (x <= std.math.maxInt(u16) - (width - 1)) self.fillRect(x + (width - 1), y, 1, height);
    }

    pub fn fillRect(self: *Canvas, x: u16, y: u16, width: u16, height: u16) void {
        const from = @min(x, self.dot_width);
        const to = @min(x +| width, self.dot_width);
        for (@min(y, self.dot_height)..@min(y +| height, self.dot_height)) |row| {
            @memset(self.dots[row * self.dot_width ..][from..to], true);
        }
    }

    /// The outline of a circle around a dot.
    pub fn drawCircle(self: *Canvas, center_x: u16, center_y: u16, radius: u16) void {
        // An eighth of it, from the top to the right; the other seven are its mirrors.
        var x: i32 = 0;
        var y: i32 = radius;
        var error_term: i32 = 3 - 2 * @as(i32, radius);
        while (x <= y) : (x += 1) {
            for ([_][2]i32{ .{ x, y }, .{ y, x } }) |offset| {
                for ([_]i32{ -1, 1 }) |right| for ([_]i32{ -1, 1 }) |down| {
                    const dot_x = center_x + offset[0] * right;
                    const dot_y = center_y + offset[1] * down;
                    if (self.indexOf(dot_x, dot_y)) |index| self.dots[index] = true;
                };
            }
            if (error_term > 0) {
                y -= 1;
                error_term += 4 * (x - y) + 14;
            } else error_term += 4 * x + 10;
        }
    }

    pub fn render(self: Canvas, buffer: *Buffer, area: Rect) void {
        for (0..area.height) |row| for (0..area.width) |column| {
            var dots: u8 = 0;
            for (0..8) |bit| {
                // The first six go down the left and then the right side, and the last two are
                // the row below.
                const right, const down = if (bit < 6) .{ bit / 3, bit % 3 } else .{ bit - 6, 3 };
                const x = std.math.cast(u16, column * 2 + right) orelse continue;
                const y = std.math.cast(u16, row * 4 + down) orelse continue;
                if (self.getDot(x, y)) dots |= @as(u8, 1) << @intCast(bit);
            }
            buffer.set(
                area.x +| @as(u16, @intCast(column)),
                area.y +| @as(u16, @intCast(row)),
                .{ .char = Braille.pattern(dots), .style = self.style },
            );
        };
    }
};

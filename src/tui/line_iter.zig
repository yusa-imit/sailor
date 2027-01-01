//! The points of a straight line, by Bresenham.

const std = @import("std");

pub const Point = struct { x: u16, y: u16 };

pub const LineIter = struct {
    x: i32,
    y: i32,
    end: Point,
    width: i32,
    height: i32,
    /// How far the points are off the line, in parts of both sizes.
    off: i32,
    is_done: bool = false,

    /// Both ends belong to the line.
    pub fn init(x0: u16, y0: u16, x1: u16, y1: u16) LineIter {
        const width: i32 = @intCast(@abs(@as(i32, x1) - x0));
        const height: i32 = @intCast(@abs(@as(i32, y1) - y0));
        return .{
            .x = x0,
            .y = y0,
            .end = .{ .x = x1, .y = y1 },
            .width = width,
            .height = height,
            .off = width - height,
        };
    }

    pub fn next(self: *LineIter) ?Point {
        if (self.is_done) return null;
        const point: Point = .{ .x = @intCast(self.x), .y = @intCast(self.y) };
        self.is_done = std.meta.eql(point, self.end);
        const off = self.off * 2;
        if (off > -self.height) {
            self.off -= self.height;
            self.x += if (self.end.x > point.x) 1 else -1;
        }
        if (off < self.width) {
            self.off += self.width;
            self.y += if (self.end.y > point.y) 1 else -1;
        }
        return point;
    }
};

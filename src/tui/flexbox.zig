//! `FlexBox` places items as CSS does. They grow into the room that is left, shrink if there is too
//! little, and can go on in a second line. For parts that fill an area, `layout.split` is simpler.

const std = @import("std");
const Allocator = std.mem.Allocator;
const layout = @import("layout.zig");
const Rect = layout.Rect;

pub const FlexBox = struct {
    direction: layout.Direction = .horizontal,
    /// Where the cells of a line go that no item takes.
    justify_content: Justify = .start,
    /// Where an item lies in its line when it is lower than that.
    align_items: enum { start, center, end } = .start,
    /// Empty cells between two items, and between two lines.
    gap: u16 = 0,
    /// An item without room begins a new line. Otherwise all are in one.
    wrap: bool = false,

    pub const Justify = enum { start, center, end, space_between, space_around, space_evenly };

    pub const Item = struct {
        /// How many cells it wants.
        basis: u16 = 0,
        /// Its part of the cells that are left, compared with that of the others.
        grow: u16 = 0,
        /// Its part of the cells that are missing. That also counts more for a longer item.
        shrink: u16 = 1,
        min: u16 = 0,
        max: u16 = std.math.maxInt(u16),
        /// The cells on the other side: the height in a row. Without it, all that the line has.
        across: ?u16 = null,

        fn clamp(self: Item, cells: i64) u16 {
            return @intCast(@max(self.min, @min(self.max, cells)));
        }
    };

    /// One place for each of `items`, all within `area`. What has no room there is cut off. The
    /// caller frees them.
    pub fn place(
        self: FlexBox,
        gpa: Allocator,
        area: Rect,
        items: []const Item,
    ) Allocator.Error![]Rect {
        const places = try gpa.alloc(Rect, items.len);
        errdefer gpa.free(places);
        const sizes = try gpa.alloc(Size, items.len);
        defer gpa.free(sizes);

        // A column is a row that lies on its side.
        const room = self.turn(area);
        var line_count: u64 = 0;
        var needed: u64 = 0;
        var rest = items;
        while (rest.len > 0) : (line_count += 1) {
            const line = self.firstLine(room.width, rest);
            needed += highest(line);
            rest = rest[line.len..];
        }
        const free = room.height -| needed -| self.gap * (line_count -| 1);

        var index: usize = 0;
        var y: u64 = 0;
        for (0..line_count) |number| {
            const line = self.firstLine(room.width, items[index..]);
            // The lines share the cells that none of them needs.
            const given = free * number / line_count;
            const height = highest(line) + free * (number + 1) / line_count - given;
            const line_sizes = sizes[index..][0..line.len];
            fit(line, line_sizes, room.width -| self.gap * (line.len - 1));
            self.placeLine(room, y, height, line, line_sizes, places[index..][0..line.len]);
            index += line.len;
            y += height + self.gap;
        }
        return places;
    }

    fn turn(self: FlexBox, rect: Rect) Rect {
        return switch (self.direction) {
            .horizontal => rect,
            .vertical => .{ .x = rect.y, .y = rect.x, .width = rect.height, .height = rect.width },
        };
    }

    fn placeLine(
        self: FlexBox,
        room: Rect,
        y: u64,
        height: u64,
        line: []const Item,
        sizes: []const Size,
        places: []Rect,
    ) void {
        var used: u64 = self.gap * (line.len - 1);
        for (sizes) |size| used += size.cells;
        const free = room.width -| used;
        var before: u64 = 0;
        for (line, sizes, places, 0..) |item, size, *rect, index| {
            const own_height = @min(item.across orelse height, height);
            const above = switch (self.align_items) {
                .start => 0,
                .center => (height - own_height) / 2,
                .end => height - own_height,
            };
            const x = before + self.emptyBefore(free, index, line.len);
            const column, const width = cut(x, size.cells, room.width);
            const row, const rows = cut(y + above, own_height, room.height);
            rect.* = self.turn(.{
                .x = room.x +| column,
                .y = room.y +| row,
                .width = width,
                .height = rows,
            });
            before += @as(u64, size.cells) + self.gap;
        }
    }

    /// The items that are in one line, at least one.
    fn firstLine(self: FlexBox, width: u16, items: []const Item) []const Item {
        if (!self.wrap) return items;
        var cells: u64 = items[0].clamp(items[0].basis);
        for (items[1..], 1..) |item, count| {
            cells += @as(u64, self.gap) + item.clamp(item.basis);
            if (cells > width) return items[0..count];
        }
        return items;
    }

    fn highest(line: []const Item) u64 {
        var cells: u16 = 0;
        for (line) |item| cells = @max(cells, item.across orelse 0);
        return cells;
    }

    fn cut(offset: u64, cells: u64, available: u16) struct { u16, u16 } {
        const first = @min(offset, available);
        return .{ @intCast(first), @intCast(@min(offset + cells, available) - first) };
    }

    /// How many of the cells that no item takes are before the item at `index`.
    fn emptyBefore(self: FlexBox, free: u64, index: u64, count: u64) u64 {
        return switch (self.justify_content) {
            .start => 0,
            .center => free / 2,
            .end => free,
            .space_between => if (count == 1) 0 else free * index / (count - 1),
            .space_around => free * (2 * index + 1) / (2 * count),
            .space_evenly => free * (index + 1) / (count + 1),
        };
    }

    const Size = struct {
        cells: u16,
        /// It takes no part in growing and shrinking any more.
        is_fixed: bool = false,
        /// Before the item's `min` and `max`.
        wish: i64 = 0,
    };

    /// Lets the items of a line grow or shrink until they fill `room`, as far as they can. What one
    /// of them can't take because of its `min` or `max`, the others share.
    fn fit(items: []const Item, sizes: []Size, room: u64) void {
        var wanted: u64 = 0;
        for (items, sizes) |item, *size| {
            size.* = .{ .cells = item.clamp(item.basis) };
            wanted += size.cells;
        }
        const is_growing = wanted < room;
        for (items, sizes) |item, *size| {
            size.is_fixed = weight(item, is_growing) == 0 or
                if (is_growing) item.basis > size.cells else item.basis < size.cells;
        }
        // Each time at least one of them is fixed.
        for (items) |_| {
            var left: i64 = @intCast(room);
            var weights: u64 = 0;
            for (items, sizes) |item, size| {
                left -= if (size.is_fixed) size.cells else item.basis;
                if (!size.is_fixed) weights += weight(item, is_growing);
            }
            if (weights == 0) return;
            const shared: u64 = @intCast(@max(0, if (is_growing) left else -left));
            var before: u64 = 0;
            var too_many: i64 = 0;
            for (items, sizes) |item, *size| if (!size.is_fixed) {
                const first = share(shared, before, weights);
                before += weight(item, is_growing);
                const part = share(shared, before, weights) - first;
                size.wish = if (is_growing) item.basis + part else item.basis - part;
                size.cells = item.clamp(size.wish);
                too_many += size.cells - size.wish;
            };
            for (sizes) |*size| {
                if (too_many == 0 or
                    (too_many > 0 and size.cells > size.wish) or
                    (too_many < 0 and size.cells < size.wish)) size.is_fixed = true;
            }
        }
    }

    fn weight(item: Item, is_growing: bool) u64 {
        return if (is_growing) item.grow else @as(u64, item.shrink) * item.basis;
    }

    fn share(cells: u64, part: u64, whole: u64) i64 {
        return @intCast(@as(u128, cells) * part / whole);
    }
};

const testing = std.testing;

/// Draws the items as `a`, `b` and so on, and compares that with the lines of a picture. The same
/// has to come out when rows are columns.
fn expectPlaces(picture: []const []const u8, box: FlexBox, items: []const FlexBox.Item) !void {
    const width = picture[0].len;
    for ([_]layout.Direction{ .horizontal, .vertical }) |direction| {
        var turned = box;
        turned.direction = direction;
        const size: [2]usize = switch (direction) {
            .horizontal => .{ width, picture.len },
            .vertical => .{ picture.len, width },
        };
        const area: Rect = .{
            .x = 2,
            .y = 3,
            .width = @intCast(size[0]),
            .height = @intCast(size[1]),
        };
        const places = try turned.place(testing.allocator, area, items);
        defer testing.allocator.free(places);
        for (picture, 0..) |expected, y| {
            var line: [32]u8 = @splat('.');
            for (0..width) |x| for (places, 'a'..) |rect, letter| {
                const is_in = switch (direction) {
                    .horizontal => rect.contains(@intCast(x + 2), @intCast(y + 3)),
                    .vertical => rect.contains(@intCast(y + 2), @intCast(x + 3)),
                };
                if (is_in) line[x] = @intCast(letter);
            };
            try testing.expectEqualStrings(expected, line[0..width]);
        }
    }
}

test "FlexBox: growing and shrinking" {
    const cases = [_]struct { []const u8, u16, []const FlexBox.Item }{
        .{ "...", 0, &.{} },
        .{ "aabbb...", 0, &.{ .{ .basis = 2 }, .{ .basis = 3 } } },
        .{ "aa.bbb..", 1, &.{ .{ .basis = 2 }, .{ .basis = 3 } } },
        // What is left goes to those that grow. No cell is lost.
        .{ "aaabbbbb", 0, &.{ .{ .basis = 1, .grow = 1 }, .{ .basis = 1, .grow = 2 } } },
        .{ "aaabbbcccc", 0, &.{ .{ .grow = 1 }, .{ .grow = 1 }, .{ .grow = 1 } } },
        .{ "a.bbbb.c", 1, &.{ .{ .basis = 1 }, .{ .grow = 1 }, .{ .basis = 1 } } },
        // What is missing is taken from those that shrink, more from the longer one.
        .{ "aaaabb", 0, &.{ .{ .basis = 6 }, .{ .basis = 3 } } },
        .{ "aaabbb", 0, &.{ .{ .basis = 6, .shrink = 2 }, .{ .basis = 4, .shrink = 1 } } },
        .{ "aaaaab", 0, &.{ .{ .basis = 5, .shrink = 0 }, .{ .basis = 5 } } },
        .{ "aaaaaa", 0, &.{ .{ .basis = 9, .shrink = 0 }, .{ .basis = 5, .shrink = 0 } } },
        // What one can't take or give, the others do.
        .{ "aabbbbbb", 0, &.{ .{ .grow = 1, .max = 2 }, .{ .grow = 1 } } },
        .{ "aabb....", 0, &.{ .{ .grow = 1, .max = 2 }, .{ .grow = 1, .max = 2 } } },
        .{ "aaaaabbb", 0, &.{ .{ .grow = 1, .min = 5 }, .{ .grow = 1 } } },
        .{ "aaaabbbb", 0, &.{ .{ .grow = 1, .min = 3 }, .{ .grow = 1 } } },
        .{ "aaaabb", 0, &.{ .{ .basis = 5, .min = 4 }, .{ .basis = 5 } } },
        .{ "aabbbb", 0, &.{ .{ .basis = 9, .max = 2, .grow = 1 }, .{ .grow = 1 } } },
        .{ "aaabcc", 0, &.{ .{ .min = 3 }, .{ .basis = 2 }, .{ .basis = 4 } } },
        // Some want more than their part and others less: first those of whom there is more.
        .{ "aaaaac", 0, &.{ .{ .grow = 1, .min = 5 }, .{ .grow = 1, .max = 1 }, .{ .grow = 1 } } },
        .{ "aaaaabc", 0, &.{ .{ .grow = 1, .min = 5 }, .{ .grow = 1, .max = 1 }, .{ .grow = 1 } } },
        .{ "aaaaaaabccccccc", 0, &.{
            .{ .grow = 1, .min = 6 }, .{ .grow = 1, .max = 1 }, .{ .grow = 1 },
        } },
        // `min` counts more than `max`, as in CSS.
        .{ "aaaa..", 0, &.{.{ .min = 4, .max = 2 }} },
        .{ "aaaaaa", 0, &.{.{ .min = 9 }} },
        .{ "aa", 5, &.{ .{ .min = 2 }, .{ .min = 2 } } },
    };
    for (cases) |case| try expectPlaces(&.{case[0]}, .{ .gap = case[1] }, case[2]);
}

test "FlexBox: where the empty cells go" {
    const two: FlexBox.Item = .{ .basis = 2 };
    const cases = [_]struct { FlexBox.Justify, []const u8, []const u8 }{
        .{ .start, "aa.bb.cc...", "aa......" },
        .{ .center, ".aa.bb.cc..", "...aa..." },
        .{ .end, "...aa.bb.cc", "......aa" },
        .{ .space_between, "aa..bb...cc", "aa......" },
        .{ .space_around, "aa..bb..cc.", "...aa..." },
        .{ .space_evenly, "aa..bb..cc.", "...aa..." },
    };
    for (cases) |case| {
        const box: FlexBox = .{ .gap = 1, .justify_content = case[0] };
        try expectPlaces(&.{case[1]}, box, &.{ two, two, two });
        try expectPlaces(&.{case[2]}, box, &.{two});
        // With too little room there are none.
        try expectPlaces(&.{"aa.b"}, box, &.{ .{ .min = 2 }, .{ .min = 2 } });
    }
    const around: FlexBox = .{ .justify_content = .space_around };
    try expectPlaces(&.{"..aa....bb.."}, around, &.{ two, two });
    const evenly: FlexBox = .{ .justify_content = .space_evenly };
    try expectPlaces(&.{"..aa..bb.."}, evenly, &.{ two, two });
}

test "FlexBox: the other side, and lines" {
    const items = [_]FlexBox.Item{
        .{ .basis = 2 }, .{ .basis = 2, .across = 1 }, .{ .basis = 1, .across = 2 },
    };
    try expectPlaces(&.{ "aabbc.", "aa..c.", "aa...." }, .{}, &items);
    try expectPlaces(&.{ "aa..c.", "aabbc.", "aa...." }, .{ .align_items = .center }, &items);
    try expectPlaces(&.{ "aa....", "aa..c.", "aabbc." }, .{ .align_items = .end }, &items);

    // Each line is as high as its highest item, and gets its part of the other cells.
    const wrap: FlexBox = .{ .wrap = true };
    try expectPlaces(&.{ "aa.", "bbc", "..c", "..." }, wrap, &items);
    try expectPlaces(&.{ "aabb", "cccc", "cccc" }, wrap, &.{
        items[0], items[0], .{ .grow = 1, .min = 3 },
    });
    try expectPlaces(&.{ "aa.b", "aa.b", "....", "cccc" }, .{ .wrap = true, .gap = 1 }, &.{
        .{ .basis = 2, .across = 2 }, .{ .basis = 1 }, .{ .basis = 9, .across = 1 },
    });
    try expectPlaces(&.{ "aa", "bb", "cc", "cc" }, wrap, &.{ items[0], items[0], items[0] });
    // Lines below the area are not seen.
    const low: FlexBox.Item = .{ .basis = 2, .across = 1 };
    try expectPlaces(&.{"aa"}, wrap, &.{ low, low });
}

test "FlexBox: no item is outside or lies on another" {
    var prng: std.Random.DefaultPrng = .init(testing.random_seed);
    const random = prng.random();
    const max = std.math.maxInt(u16);
    for (0..3000) |_| {
        const limit: u16 = if (random.boolean()) 12 else max;
        var buffer: [6]FlexBox.Item = undefined;
        const items = buffer[0..random.uintAtMost(usize, buffer.len)];
        for (items) |*item| item.* = .{
            .basis = random.uintAtMost(u16, limit),
            .grow = random.uintAtMost(u16, if (random.boolean()) 0 else limit),
            .shrink = random.uintAtMost(u16, if (random.boolean()) 1 else limit),
            .min = if (random.boolean()) 0 else random.uintAtMost(u16, limit),
            .max = if (random.boolean()) max else random.uintAtMost(u16, limit),
            .across = if (random.boolean()) null else random.uintAtMost(u16, limit),
        };
        const box: FlexBox = .{
            .direction = random.enumValue(layout.Direction),
            .justify_content = random.enumValue(FlexBox.Justify),
            .align_items = random.enumValue(@FieldType(FlexBox, "align_items")),
            .gap = random.uintAtMost(u16, if (random.boolean()) 2 else limit),
            .wrap = random.boolean(),
        };
        const x = random.int(u16);
        const y = random.int(u16);
        const area: Rect = .{
            .x = x,
            .y = y,
            .width = random.uintAtMost(u16, max - x),
            .height = random.uintAtMost(u16, max - y),
        };
        const places = try box.place(testing.allocator, area, items);
        defer testing.allocator.free(places);
        try testing.expectEqual(items.len, places.len);
        for (places, 0..) |rect, index| {
            try testing.expect(rect.x >= area.x and rect.y >= area.y);
            try testing.expect(rect.x - area.x + rect.width <= area.width);
            try testing.expect(rect.y - area.y + rect.height <= area.height);
            for (places[0..index]) |other| try testing.expect(!rect.intersects(other));
        }
    }
}

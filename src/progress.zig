//! How far something is, for a program that prints lines: a `Bar`, a `Spinner` for work without a
//! known end, and `Lines`, which writes them again in the same place.

const std = @import("std");
const Style = @import("color.zig").Style;
const printStyled = @import("color.zig").printStyled;
const Writer = std.Io.Writer;

pub const Bar = struct {
    done: u64,
    total: u64,
    width: usize = 40,
    filled: []const u8 = "█",
    empty: []const u8 = "░",
    /// Of the part that is done.
    style: Style = .{},
    show_percent: bool = true,
    show_count: bool = true,
    /// Since the start. With it, the bar says how long the rest takes if it goes on like that.
    elapsed: ?std.Io.Duration = null,

    pub fn write(self: Bar, writer: *Writer) Writer.Error!void {
        const filled: usize = @intCast(self.partOf(self.width));
        try writer.writeByte('[');
        if (filled > 0) try self.style.write(writer);
        try writer.splatBytesAll(self.filled, filled);
        if (filled > 0) try self.style.end(writer);
        try writer.splatBytesAll(self.empty, self.width - filled);
        try writer.writeByte(']');
        if (self.show_percent) {
            const tenths: u64 = @intCast(self.partOf(1000));
            try writer.print(" {d: >3}.{d}%", .{ tenths / 10, tenths % 10 });
        }
        if (self.show_count) try writer.print(" ({d}/{d})", .{ self.done, self.total });
        if (self.elapsed) |elapsed| try self.writeRest(writer, elapsed);
    }

    /// How many of `whole` are done, rounded down, so that it is `whole` only at the end.
    fn partOf(self: Bar, whole: u64) u128 {
        if (self.done >= self.total) return whole;
        return @as(u128, whole) * self.done / self.total;
    }

    fn writeRest(self: Bar, writer: *Writer, elapsed: std.Io.Duration) Writer.Error!void {
        if (self.done == 0 or self.done >= self.total) return;
        const so_far: u128 = @intCast(@max(0, elapsed.toMilliseconds()));
        const seconds = so_far * (self.total - self.done) / self.done / 1000;
        const minutes = seconds / 60;
        if (minutes == 0) return writer.print(" ETA {d}s", .{seconds});
        if (minutes < 60) return writer.print(" ETA {d}m{d}s", .{ minutes, seconds % 60 });
        return writer.print(" ETA {d}h{d}m", .{ minutes / 60, minutes % 60 });
    }
};

pub const Spinner = struct {
    frames: []const []const u8 = spinners.dots,
    /// Count it up each time. After the last frame, the first one follows.
    frame: usize,
    label: []const u8 = "",
    /// Of the frame.
    style: Style = .{},

    pub fn write(self: Spinner, writer: *Writer) Writer.Error!void {
        const frame = self.frames[self.frame % self.frames.len];
        try printStyled(writer, self.style, "{s}", .{frame});
        if (self.label.len > 0) try writer.print(" {s}", .{self.label});
    }
};

/// Frames for a `Spinner`, this one and that of `tui.widgets`. Each takes one cell.
pub const spinners = struct {
    const Frames = []const []const u8;
    pub const dots: Frames = &.{ "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" };
    pub const braille: Frames = &.{ "⣾", "⣽", "⣻", "⢿", "⡿", "⣟", "⣯", "⣷" };
    pub const line: Frames = &.{ "-", "\\", "|", "/" };
    pub const arc: Frames = &.{ "◜", "◠", "◝", "◞", "◡", "◟" };
    pub const arrow: Frames = &.{ "←", "↖", "↑", "↗", "→", "↘", "↓", "↙" };
    pub const box: Frames = &.{ "◰", "◳", "◲", "◱" };
    pub const circle: Frames = &.{ "◐", "◓", "◑", "◒" };
};

/// Lines that are written again in the same place. Nothing else may write to the terminal between
/// two times, and each must fit into its width.
pub const Lines = struct {
    count: usize = 0,

    /// Writes each of `items` in a line of its own, over the lines of the time before. They are a
    /// tuple or a slice of something with a `write(writer)`, as a `Bar` is.
    pub fn write(self: *Lines, writer: *Writer, items: anytype) Writer.Error!void {
        if (self.count > 0) try writer.print("\x1b[{d}A\r", .{self.count});
        const is_tuple = switch (@typeInfo(@TypeOf(items))) {
            .@"struct" => |info| info.is_tuple,
            else => false,
        };
        if (is_tuple) {
            inline for (items) |item| try writeLine(writer, item);
        } else {
            for (items) |item| try writeLine(writer, item);
        }
        // There may have been more.
        if (self.count > items.len) try writer.writeAll("\x1b[J");
        self.count = items.len;
    }

    fn writeLine(writer: *Writer, item: anytype) Writer.Error!void {
        try item.write(writer);
        try writer.writeAll("\x1b[K\n");
    }
};

test "Bar" {
    const cases = [_]struct { Bar, []const u8 }{
        .{ .{ .done = 0, .total = 4, .width = 4 }, "[░░░░]   0.0% (0/4)" },
        .{ .{ .done = 1, .total = 4, .width = 4 }, "[█░░░]  25.0% (1/4)" },
        .{ .{ .done = 2, .total = 3, .width = 4 }, "[██░░]  66.6% (2/3)" },
        .{ .{ .done = 4, .total = 4, .width = 4 }, "[████] 100.0% (4/4)" },
        // It is full only at the end, and with more than all. Nothing to do is done.
        .{ .{ .done = 9999, .total = 10000, .width = 4 }, "[███░]  99.9% (9999/10000)" },
        .{ .{ .done = 5, .total = 4, .width = 4 }, "[████] 100.0% (5/4)" },
        .{ .{ .done = 0, .total = 0, .width = 4 }, "[████] 100.0% (0/0)" },
        .{ .{ .done = 1, .total = 2, .width = 0, .show_count = false }, "[]  50.0%" },
        .{ .{ .done = 1, .total = 2, .width = 3, .show_percent = false }, "[█░░] (1/2)" },
        .{
            .{
                .done = 1 << 62,
                .total = 1 << 63,
                .width = 4,
                .filled = "=>",
                .empty = "-",
                .style = .{ .fg = .green },
                .show_percent = false,
                .show_count = false,
            },
            "[\x1b[32m=>=>\x1b[0m--]",
        },
    };
    for (cases) |case| try expectWritten(case[0], case[1]);
    const nothing: Bar = .{ .done = 0, .total = 1, .width = 1, .style = .{ .bold = true } };
    try expectWritten(nothing, "[░]   0.0% (0/1)");
}

test "Bar: how long the rest takes" {
    const cases = [_]struct { u64, i64, []const u8 }{
        .{ 0, 5, "[]" },
        .{ 1, 0, "[] ETA 0s" },
        .{ 1, 19, "[] ETA 57s" },
        .{ 3, 177, "[] ETA 59s" },
        .{ 1, 20, "[] ETA 1m0s" },
        .{ 1, 1199, "[] ETA 59m57s" },
        .{ 1, 1200, "[] ETA 1h0m" },
        .{ 2, 3660, "[] ETA 1h1m" },
        .{ 4, 5, "[]" },
    };
    for (cases) |case| {
        const done, const seconds, const expected = case;
        try expectWritten(Bar{
            .done = done,
            .total = 4,
            .width = 0,
            .show_percent = false,
            .show_count = false,
            .elapsed = .fromSeconds(seconds),
        }, expected);
    }
}

test "Spinner" {
    try expectWritten(Spinner{ .frame = 0 }, "⠋");
    try expectWritten(Spinner{ .frame = 11, .label = "It goes on" }, "⠙ It goes on");
    try expectWritten(
        Spinner{ .frames = spinners.line, .frame = 2, .label = "on", .style = .{ .bold = true } },
        "\x1b[1m|\x1b[0m on",
    );
}

test "Lines" {
    var writer: Writer.Allocating = .init(std.testing.allocator);
    defer writer.deinit();
    var lines: Lines = .{};
    const spinner: Spinner = .{ .frames = &.{"o"}, .frame = 0 };
    const bar: Bar = .{ .done = 1, .total = 1, .width = 1, .show_percent = false };
    try lines.write(&writer.writer, .{ bar, spinner });
    try lines.write(&writer.writer, &[_]Spinner{ spinner, spinner, spinner });
    try lines.write(&writer.writer, .{spinner});
    try lines.write(&writer.writer, .{spinner});
    try std.testing.expectEqualStrings("[█] (1/1)\x1b[K\no\x1b[K\n" ++
        "\x1b[2A\ro\x1b[K\no\x1b[K\no\x1b[K\n" ++
        "\x1b[3A\ro\x1b[K\n\x1b[J" ++
        "\x1b[1A\ro\x1b[K\n", writer.written());
}

fn expectWritten(item: anytype, expected: []const u8) !void {
    var buffer: [128]u8 = undefined;
    var writer: Writer = .fixed(&buffer);
    try item.write(&writer);
    try std.testing.expectEqualStrings(expected, writer.buffered());
}

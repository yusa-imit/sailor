//! Colors and styles for text, as escape codes.
//!
//! Nothing here asks whether the terminal shows colors. A program does, once, with
//! `ColorLevel.detect`, and writes plain text when the answer is `.none`.

const std = @import("std");
const builtin = @import("builtin");
const Writer = std.Io.Writer;

/// How many colors the terminal shows.
pub const ColorLevel = enum {
    none,
    /// The 16 colors that have a name.
    basic,
    /// And the 256 of `.indexed`.
    extended,
    /// And all of `.rgb`.
    truecolor,

    /// What the environment says of stdout: `NO_COLOR`, `COLORTERM` and `TERM`. It is `.none` when
    /// stdout is no terminal. A console of Windows understands the colors from then on.
    pub fn detect(
        environ_map: *const std.process.Environ.Map,
        io: std.Io,
    ) std.Io.Cancelable!ColorLevel {
        std.Io.File.stdout().enableAnsiEscapeCodes(io) catch |err| switch (err) {
            error.Canceled => |e| return e,
            error.NotTerminalDevice, error.Unexpected => return .none,
        };
        return ofTerminal(environ_map);
    }

    const unnamed: ColorLevel = if (builtin.os.tag == .windows) .truecolor else .none;

    fn ofTerminal(environ_map: *const std.process.Environ.Map) ColorLevel {
        // https://no-color.org
        if (environ_map.get("NO_COLOR")) |value| if (value.len > 0) return .none;
        const colorterm: []const u8 = environ_map.get("COLORTERM") orelse "";
        for ([_][]const u8{ "truecolor", "24bit" }) |name| {
            if (std.mem.eql(u8, colorterm, name)) return .truecolor;
        }
        // Windows does not name its console, which shows all colors.
        const kind = environ_map.get("TERM") orelse return unnamed;
        for ([_][]const u8{ "dumb", "unknown" }) |name| {
            if (std.mem.eql(u8, kind, name)) return .none;
        }
        return if (std.mem.find(u8, kind, "256color") == null) .basic else .extended;
    }
};

pub const Color = union(enum) {
    /// What the terminal has when nothing is said.
    reset,
    black,
    red,
    green,
    yellow,
    blue,
    magenta,
    cyan,
    white,
    bright_black,
    bright_red,
    bright_green,
    bright_yellow,
    bright_blue,
    bright_magenta,
    bright_cyan,
    bright_white,
    /// One of 256. The first 16 are those above.
    indexed: u8,
    rgb: Rgb,

    pub const Rgb = struct { r: u8, g: u8, b: u8 };

    /// What the color is for. The number is the code of its `.black`.
    pub const Layer = enum(u8) { text = 30, background = 40 };

    /// The color that is `#ff8800` on the web is `.hex(0xff8800)`.
    pub fn hex(value: u24) Color {
        return .{ .rgb = .{
            .r = @intCast(value >> 16),
            .g = @truncate(value >> 8),
            .b = @truncate(value),
        } };
    }

    pub fn write(self: Color, writer: *Writer, comptime layer: Layer) Writer.Error!void {
        const black_code = @backingInt(layer);
        const print = std.fmt.comptimePrint;
        switch (self) {
            .reset => try writer.writeAll(print("\x1b[{d}m", .{black_code + 9})),
            .indexed => |index| {
                try writer.print(print("\x1b[{d};5;", .{black_code + 8}) ++ "{d}m", .{index});
            },
            .rgb => |rgb| {
                const start = print("\x1b[{d};2;", .{black_code + 8});
                try writer.print(start ++ "{d};{d};{d}m", .{ rgb.r, rgb.g, rgb.b });
            },
            inline else => |_, tag| {
                const number: u8 = @backingInt(tag) - @backingInt(Tag.black);
                // The bright ones are a row of their own.
                const code = black_code + if (number < 8) number else number - 8 + 60;
                try writer.writeAll(print("\x1b[{d}m", .{code}));
            },
        }
    }

    const Tag = @typeInfo(Color).@"union".tag_type.?;
};

/// How a text looks. What is null or false stays as it is.
pub const Style = struct {
    fg: ?Color = null,
    bg: ?Color = null,
    bold: bool = false,
    dim: bool = false,
    italic: bool = false,
    underline: bool = false,
    reverse: bool = false,
    blink: bool = false,
    strikethrough: bool = false,

    /// Writes what begins the style. Text has it until `reset`.
    pub fn write(self: Style, writer: *Writer) Writer.Error!void {
        if (self.fg) |color| try color.write(writer, .text);
        if (self.bg) |color| try color.write(writer, .background);
        if (self.bold) try writer.writeAll("\x1b[1m");
        if (self.dim) try writer.writeAll("\x1b[2m");
        if (self.italic) try writer.writeAll("\x1b[3m");
        if (self.underline) try writer.writeAll("\x1b[4m");
        if (self.reverse) try writer.writeAll("\x1b[7m");
        if (self.blink) try writer.writeAll("\x1b[5m");
        if (self.strikethrough) try writer.writeAll("\x1b[9m");
    }

    /// Ends what `write` began, which is nothing for a style without anything.
    pub fn end(self: Style, writer: *Writer) Writer.Error!void {
        if (!std.meta.eql(self, .{})) try reset(writer);
    }

    /// Ends all styles.
    pub fn reset(writer: *Writer) Writer.Error!void {
        try writer.writeAll("\x1b[0m");
    }

    /// This style with all that `other` says.
    pub fn merge(self: Style, other: Style) Style {
        var merged = self;
        inline for (@typeInfo(Style).@"struct".field_names) |name| {
            const value = @field(other, name);
            const is_said = if (@TypeOf(value) == bool) value else value != null;
            if (is_said) @field(merged, name) = value;
        }
        return merged;
    }
};

/// Styles by what the text says.
pub const semantic = struct {
    pub const err: Style = .{ .fg = .bright_red, .bold = true };
    pub const warn: Style = .{ .fg = .yellow };
    pub const ok: Style = .{ .fg = .green };
    pub const info: Style = .{ .fg = .blue };
    pub const highlight: Style = .{ .fg = .cyan, .bold = true };
    pub const muted: Style = .{ .fg = .bright_black };
};

/// Prints a text in a style, and ends the style. With `.{}` it is plain text.
pub fn printStyled(
    writer: *Writer,
    style: Style,
    comptime format: []const u8,
    args: anytype,
) Writer.Error!void {
    try style.write(writer);
    try writer.print(format, args);
    try style.end(writer);
}

test "ColorLevel" {
    const Case = struct { level: ColorLevel, no: []const u8 = "", color: []const u8 = "", term: []const u8 = "" };
    const cases = [_]Case{
        .{ .level = .basic, .term = "xterm" },
        .{ .level = .extended, .term = "screen-256color" },
        .{ .level = .none, .term = "dumb" },
        .{ .level = .none, .term = "unknown" },
        .{ .level = .truecolor, .term = "xterm", .color = "truecolor" },
        .{ .level = .truecolor, .term = "xterm", .color = "24bit" },
        .{ .level = .basic, .term = "xterm", .color = "yes" },
        .{ .level = .none, .term = "xterm-256color", .color = "truecolor", .no = "1" },
    };
    for (cases) |case| {
        var map: std.process.Environ.Map = .init(std.testing.allocator);
        defer map.deinit();
        try map.put("NO_COLOR", case.no);
        try map.put("COLORTERM", case.color);
        try map.put("TERM", case.term);
        try std.testing.expectEqual(case.level, ColorLevel.ofTerminal(&map));
    }

    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    const expected: ColorLevel = if (builtin.os.tag == .windows) .truecolor else .none;
    try std.testing.expectEqual(expected, ColorLevel.ofTerminal(&map));
    try std.testing.expectEqual(.none, try ColorLevel.detect(&map, std.testing.io));
}

test "Color.write" {
    const cases = [_]struct { Color, []const u8, []const u8 }{
        .{ .reset, "39", "49" },
        .{ .black, "30", "40" },
        .{ .red, "31", "41" },
        .{ .white, "37", "47" },
        .{ .bright_black, "90", "100" },
        .{ .bright_white, "97", "107" },
        .{ .{ .indexed = 208 }, "38;5;208", "48;5;208" },
        .{ .{ .rgb = .{ .r = 255, .g = 128, .b = 0 } }, "38;2;255;128;0", "48;2;255;128;0" },
        .{ .hex(0x0102ff), "38;2;1;2;255", "48;2;1;2;255" },
    };
    for (cases) |case| {
        const color, const text, const background = case;
        try expectWritten(.{ .fg = color }, text);
        try expectWritten(.{ .bg = color }, background);
    }
}

test "Style.write" {
    try expectWritten(.{}, null);
    try expectWritten(.{ .bold = true }, "1");
    try expectWritten(.{ .dim = true }, "2");
    try expectWritten(.{ .italic = true }, "3");
    try expectWritten(.{ .underline = true }, "4");
    try expectWritten(.{ .blink = true }, "5");
    try expectWritten(.{ .reverse = true }, "7");
    try expectWritten(.{ .strikethrough = true }, "9");
}

/// Expects one code, or none for null.
fn expectWritten(style: Style, code: ?[]const u8) !void {
    var actual: [64]u8 = undefined;
    var writer: Writer = .fixed(&actual);
    try style.write(&writer);
    var expected: [64]u8 = undefined;
    const text = if (code) |some| try std.fmt.bufPrint(&expected, "\x1b[{s}m", .{some}) else "";
    try std.testing.expectEqualStrings(text, writer.buffered());
}

test "Style.merge" {
    const under: Style = .{ .fg = .red, .bold = true };
    const cases = [_]struct { Style, Style }{
        .{ .{}, under },
        .{ .{ .fg = .blue }, .{ .fg = .blue, .bold = true } },
        .{ .{ .bg = .blue, .dim = true }, .{ .fg = .red, .bg = .blue, .bold = true, .dim = true } },
        .{ .{ .fg = .reset, .bold = true }, .{ .fg = .reset, .bold = true } },
    };
    for (cases) |case| try std.testing.expectEqual(case[1], under.merge(case[0]));
}

test "printStyled" {
    var buffer: [64]u8 = undefined;
    var writer: Writer = .fixed(&buffer);
    try printStyled(&writer, semantic.err, "error: {s}", .{"no file"});
    try std.testing.expectEqualStrings("\x1b[91m\x1b[1merror: no file\x1b[0m", writer.buffered());

    writer = .fixed(&buffer);
    try printStyled(&writer, .{}, "{d} files", .{2});
    try std.testing.expectEqualStrings("2 files", writer.buffered());
}

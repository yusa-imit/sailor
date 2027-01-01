//! examples/gallery.zig draws all widgets, at any size.

const std = @import("std");
const tui = @import("sailor").tui;
const App = @import("gallery").App;

const gpa = std.testing.allocator;

test "each page is drawn at any size" {
    var app: App = .init(gpa);
    defer app.deinit();
    for ([_][2]u16{ .{ 80, 24 }, .{ 200, 60 }, .{ 20, 6 }, .{ 1, 1 } }) |size| {
        var buffer: tui.Buffer = try .init(gpa, size[0], size[1]);
        defer buffer.deinit();
        for (0..App.pages.len) |page| {
            app.page = page;
            buffer.clear();
            var frame: tui.Frame = .{ .buffer = &buffer, .area = .fromSize(size[0], size[1]) };
            try app.draw(&frame);
            const is_empty = for (buffer.cells) |cell| {
                if (cell.char != ' ') break false;
            } else true;
            try std.testing.expect(!is_empty or size[0] == 1);
        }
    }
}

test "every widget is there" {
    const source = @embedFile("gallery_source");
    inline for (@typeInfo(tui.widgets).@"struct".decl_names) |name| {
        const Widget = @field(tui.widgets, name);
        if (@typeInfo(Widget) != .@"struct" or !@hasDecl(Widget, "render")) continue;
        errdefer std.debug.print("{s} is not in the gallery\n", .{name});
        try std.testing.expect(std.mem.find(u8, source, "w." ++ name) != null);
    }
}

test "keys" {
    var app: App = .init(gpa);
    defer app.deinit();
    const keys = [_]tui.KeyCode{
        .right,           .down,      .{ .char = 'a' },
        .{ .char = '한' },
        .{ .char = 'b' }, .backspace, .backspace,
    };
    for (keys) |code| try app.handle(.{ .key = .{ .code = code } });
    try std.testing.expectEqual(1, app.page);
    try std.testing.expectEqual(2, app.selected);
    try std.testing.expectEqualStrings("a", app.typed.items);
    for ([_]tui.KeyCode{ .left, .left, .up, .up, .up }) |code| {
        try app.handle(.{ .key = .{ .code = code } });
    }
    try std.testing.expectEqual(App.pages.len - 1, app.page);
    try std.testing.expectEqual(0, app.selected);
    try std.testing.expect(!app.is_done);
    try app.handle(.{ .key = .{ .code = .{ .char = 'c' }, .modifiers = .{ .ctrl = true } } });
    try std.testing.expect(app.is_done);
    try std.testing.expectEqualStrings("a", app.typed.items);
}

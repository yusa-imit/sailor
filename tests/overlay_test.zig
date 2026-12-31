//! The widgets that stand above others: nothing of what is behind them shows through.

const std = @import("std");
const tui = @import("sailor").tui;
const Buffer = tui.Buffer;
const Rect = tui.Rect;

const gpa = std.testing.allocator;
const screen: Rect = .{ .x = 0, .y = 0, .width = 30, .height = 9 };
const style: tui.Style = .{ .fg = .white, .bg = .blue };

test "popup" {
    var popup: tui.widgets.Popup = .init("one\n둘\n\nthe third is longer");
    popup.style = style;
    popup.title = "Title";
    try expectOpaque(popup);
    popup.borders = .none;
    try expectOpaque(popup);
    // Larger than its text, and in a corner.
    popup.setSize(90, 90);
    popup.setPosition(100, 100);
    try expectOpaque(popup);
}

test "dialog" {
    var dialog: tui.widgets.Dialog = .init("Delete", "Are you sure?\nThere is no way back", &.{
        "Yes",
        "아니요",
    });
    dialog.style = style;
    dialog.selected_style = style;
    try expectOpaque(dialog);
}

test "notification" {
    var notification: tui.widgets.Notification = .init("Saved", .success);
    notification.custom_style = style;
    notification.title = "Title";
    try expectOpaque(notification);
    notification.show_border = false;
    try expectOpaque(notification);
}

test "tooltip" {
    var tooltip: tui.widgets.Tooltip = .init("설명 of it");
    tooltip.visible = true;
    tooltip.show_arrow = false;
    tooltip.target_area = .{ .x = 3, .y = 3, .width = 4, .height = 1 };
    tooltip.style = style;
    try expectOpaque(tooltip);
    tooltip.border_style = style;
    tooltip.block = .{ .title = "?", .title_style = style };
    try expectOpaque(tooltip);
}

test "a popup over half of a wide character" {
    var popup: tui.widgets.Popup = .init("one\n\ntwo");
    popup.borders = .none;
    popup.style = style;
    for ([_][]const u8{ "가가가가가가가가가가가가가가가", ".가가가가가가가가가가가가가가" }) |text| {
        var buffer: Buffer = try .init(gpa, screen.width, screen.height);
        defer buffer.deinit();
        for (0..screen.height) |y| buffer.setString(0, @intCast(y), text, .{});
        popup.render(&buffer, screen);
        for (buffer.cells[0 .. buffer.cells.len - 1], buffer.cells[1..]) |cell, next| {
            // The second half of it belongs to it.
            if (cell.char == '가') try std.testing.expectEqual(null, next.style.bg);
        }
    }
}

/// Draws over two different screens. Where they are the same afterwards, the widget has drawn:
/// that has to be a whole rectangle, and all of it in the background color of the widget.
fn expectOpaque(widget: anytype) !void {
    var buffers: [2]Buffer = undefined;
    for (&buffers, "xo") |*buffer, char| {
        buffer.* = try .init(gpa, screen.width, screen.height);
        buffer.fill(screen, char, .{ .fg = .red, .underline = true });
        widget.render(buffer, screen);
    }
    defer for (&buffers) |*buffer| buffer.deinit();

    var left: usize = screen.width;
    var top: usize = screen.height;
    var right: usize = 0;
    var bottom: usize = 0;
    for (buffers[0].cells, buffers[1].cells, 0..) |a, b, index| {
        if (!a.eql(b)) continue;
        left = @min(left, index % screen.width);
        right = @max(right, index % screen.width);
        top = @min(top, index / screen.width);
        bottom = @max(bottom, index / screen.width);
    }
    try std.testing.expect(left < right and top <= bottom);
    try std.testing.expect(right - left + 1 < screen.width);
    for (top..bottom + 1) |y| {
        for (left..right + 1) |x| {
            const cell = buffers[0].cells[y * screen.width + x];
            errdefer std.debug.print("Behind it at {d},{d}: {u}\n", .{ x, y, cell.char });
            try std.testing.expect(cell.eql(buffers[1].cells[y * screen.width + x]));
            try std.testing.expectEqualDeep(style.bg, cell.style.bg);
        }
    }
}

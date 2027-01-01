//! A counter: the smallest program that fills the screen and takes keys. docs/guide.md goes
//! through it.
//!
//! Run with: zig build example-counter && zig-out/bin/counter

const std = @import("std");
const sailor = @import("sailor");
const tui = sailor.tui;

const App = struct {
    count: i32 = 0,
    is_done: bool = false,

    /// Changes the state, and draws nothing.
    fn handle(self: *App, event: tui.Event) void {
        if (event != .key) return;
        const key = event.key;
        switch (key.code) {
            .up => self.count += 1,
            .down => self.count -= 1,
            .esc => self.is_done = true,
            // In raw mode Ctrl+C is a key like the others.
            .char => |char| if (char == 'q' or (char == 'c' and key.modifiers.ctrl)) {
                self.is_done = true;
            },
            else => {},
        }
    }

    /// Draws the whole frame, and changes nothing.
    fn draw(self: *const App, frame: *tui.Frame) anyerror!void {
        const block: tui.widgets.Block = .{ .title = " Counter " };
        block.render(frame.buffer, frame.area);

        var text: [16]u8 = undefined;
        const number = try std.fmt.bufPrint(&text, "{d}", .{self.count});
        const color: tui.Color = if (self.count < 0) .red else .green;
        const lines = [_]tui.Line{
            .{ .spans = &.{.{ .content = number, .style = .{ .fg = color, .bold = true } }} },
            .{ .spans = &.{.{ .content = "Up and Down count, q leaves" }} },
        };
        const paragraph: tui.widgets.Paragraph = .{ .lines = &lines, .alignment = .center };
        paragraph.render(frame.buffer, block.inner(frame.area));
    }
};

pub fn main(init: std.process.Init) !void {
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    const out = &stdout.interface;

    var raw = try sailor.term.RawMode.enter(init.io, std.Io.File.stdin().handle);
    defer raw.deinit();
    // A second screen, without a cursor. The first one comes back at the end as it was.
    try out.writeAll("\x1b[?1049h\x1b[?25l");
    defer {
        out.writeAll("\x1b[?25h\x1b[?1049l") catch {};
        out.flush() catch {};
    }

    var terminal = try tui.Terminal.init(init.gpa);
    defer terminal.deinit();
    var loop: tui.AsyncEventLoop = .init(init.gpa, init.io);
    defer loop.deinit();

    var app: App = .{};
    while (!app.is_done) {
        try terminal.fit(out);
        try terminal.draw(out, &app, App.draw);
        if (try loop.pollEvent(.timeout, 250)) |event| app.handle(event);
    }
}

test "counting" {
    var app: App = .{};
    for ([_]tui.KeyCode{ .up, .up, .down, .{ .char = 'q' } }) |code| {
        app.handle(.{ .key = .{ .code = code } });
    }
    try std.testing.expectEqual(1, app.count);
    try std.testing.expect(app.is_done);
}

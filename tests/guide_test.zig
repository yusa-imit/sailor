//! The code of docs/guide.md. The guide shows parts of this file and of the counter example, and
//! the last test here compares them, so what it shows compiles and does what it says.

const std = @import("std");
const sailor = @import("sailor");
const tui = sailor.tui;

const gpa = std.testing.allocator;
const io = std.testing.io;
const Text = []const u8;

/// Compares what a part of the guide writes.
const Output = struct {
    writer: std.Io.Writer.Allocating,

    fn init() Output {
        return .{ .writer = .init(gpa) };
    }

    fn expect(self: *Output, text: Text) !void {
        defer self.writer.deinit();
        try std.testing.expectEqualStrings(text, self.writer.written());
    }
};

test "color" {
    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();
    try environ_map.put("NO_COLOR", "1");
    var output: Output = .init();
    const out = &output.writer.writer;

    const level = try sailor.color.ColorLevel.detect(&environ_map, io);
    const style: sailor.color.Style = if (level == .none) .{} else sailor.color.semantic.err;
    try sailor.color.printStyled(out, style, "error: ", .{});
    try out.print("{s}\n", .{"no such file"});
    try output.expect("error: no such file\n");
}

test "arguments" {
    const args = [_]Text{ "--jobs=4", "-v", "build.zig" };
    var output: Output = .init();
    const out = &output.writer.writer;

    const Parser = sailor.arg.Parser(&.{
        .{ .name = "jobs", .short = 'j', .type = .int, .default = "1", .help = "How many run at once" },
        .{ .name = "out", .short = 'o', .type = .string, .help = "Where the results go" },
        .{ .name = "verbose", .short = 'v', .type = .bool, .help = "Say more" },
    });
    var parser: Parser = .init(gpa);
    defer parser.deinit();
    parser.parse(&args) catch |err| switch (err) {
        error.InvalidArgument => return out.print("{f}\n", .{parser.problem}),
        error.OutOfMemory => |e| return e,
    };
    const jobs: i64 = parser.get("jobs");
    const path: ?[]const u8 = parser.get("out");
    const is_verbose: bool = parser.get("verbose");
    const files = parser.positional.items;

    try std.testing.expectEqual(4, jobs);
    try std.testing.expectEqual(null, path);
    try std.testing.expect(is_verbose);
    try std.testing.expectEqualStrings("build.zig", files[0]);
    try output.expect("");
}

fn runCommand(out: *std.Io.Writer, args: []const Text) !void {
    const Parser = sailor.arg.Parser(&.{.{ .name = "verbose", .short = 'v', .type = .bool }});
    var parser: Parser = .init(gpa);
    defer parser.deinit();

    const words = try parser.parseFlags(args);
    if (words.len == 0) return Parser.writeHelp(out);
    const Command = enum { add, remove };
    const command = std.meta.stringToEnum(Command, words[0]) orelse {
        const similar = sailor.arg.closest(words[0], std.meta.fieldNames(Command)) orelse "--help";
        return out.print("there is no command {s}. Try {s}\n", .{ words[0], similar });
    };
    try out.print("{t} {d}", .{ command, words.len - 1 });
}

test "commands" {
    const cases = [_]struct { []const Text, Text }{
        .{ &.{"-v"}, "Options:\n  -v, --verbose\n\n" },
        .{ &.{ "-v", "add", "-x" }, "add 1" },
        .{ &.{"rmeove"}, "there is no command rmeove. Try remove\n" },
    };
    for (cases) |case| {
        var output: Output = .init();
        try runCommand(&output.writer.writer, case[0]);
        try output.expect(case[1]);
    }
}

test "progress" {
    var output: Output = .init();
    const out = &output.writer.writer;

    var lines: sailor.progress.Lines = .{};
    for (0..3) |done| {
        const bar: sailor.progress.Bar = .{ .done = done, .total = 2, .width = 6 };
        try lines.write(out, .{bar});
        try out.flush();
    }
    try output.expect("[░░░░░░]   0.0% (0/2)\x1b[K\n" ++
        "\x1b[1A\r[███░░░]  50.0% (1/2)\x1b[K\n" ++
        "\x1b[1A\r[██████] 100.0% (2/2)\x1b[K\n");
}

test "results" {
    var output: Output = .init();
    const out = &output.writer.writer;

    const table: sailor.fmt.Table = .{
        .columns = &.{ .{ .title = "name" }, .{ .title = "size", .alignment = .right } },
        .rows = &.{ &.{ "서울", "605" }, &.{ "Busan", "770" } },
    };
    try table.write(gpa, out);

    var csv: sailor.fmt.Csv = .{ .writer = out };
    try csv.writeField("Seoul, Korea");
    try csv.writeField("605");
    try csv.endRow();

    try output.expect(
        \\┌───────┬──────┐
        \\│ name  │ size │
        \\├───────┼──────┤
        \\│ 서울  │  605 │
        \\│ Busan │  770 │
        \\└───────┴──────┘
        \\"Seoul, Korea",605
        \\
    );
}

test "a screen without a terminal" {
    var buffer: tui.Buffer = try .init(gpa, 12, 3);
    defer buffer.deinit();
    const list: tui.widgets.List = .{ .items = &.{ "one", "둘" }, .selected = 1 };
    list.render(&buffer, .{ .x = 0, .y = 0, .width = 12, .height = 3 });

    const line = buffer.getLine(1, 0, 12);
    defer gpa.free(line);
    try std.testing.expectEqualStrings("> 둘", std.mem.trimEnd(u8, line, " "));
}

test "layout and widgets" {
    var buffer: tui.Buffer = try .init(gpa, 24, 6);
    defer buffer.deinit();
    const area: tui.Rect = .{ .x = 0, .y = 0, .width = 24, .height = 6 };

    const parts = try tui.layout.split(gpa, .vertical, area, &.{
        .{ .length = 1 }, // the title
        .{ .min = 1 }, // what is left
        .{ .length = 1 }, // the line at the bottom
    });
    defer gpa.free(parts);

    const buttons: tui.FlexBox = .{ .justify_content = .end, .gap = 1 };
    const places = try buttons.place(gpa, parts[2], &.{ .{ .basis = 4 }, .{ .basis = 8 } });
    defer gpa.free(places);
    try std.testing.expectEqual(tui.Rect{ .x = 11, .y = 5, .width = 4, .height = 1 }, places[0]);

    const theme: tui.Theme = .nord;
    const tabs: tui.widgets.Tabs = .{ .titles = &.{ "Files", "Log" } };
    tabs.render(&buffer, parts[0]);

    const table: tui.widgets.Table = .{
        .columns = &.{
            .{ .title = "name", .width = .{ .min = 4 } },
            .{ .title = "size", .width = .{ .fixed = 6 }, .alignment = .right },
        },
        .rows = &.{ &.{ "a.zig", "120" }, &.{ "b.zig", "80" } },
        .selected = 0,
        .selected_style = theme.selection,
    };
    table.render(&buffer, parts[1]);

    const status: tui.widgets.StatusBar = .{
        .left = &.{.{ .content = "2 files" }},
        .right = &.{.{ .content = "saved", .style = theme.success }},
    };
    status.render(&buffer, parts[2]);

    const expected = [_]Text{ "Files │ Log", "name", "a.zig", "b.zig", "", "2 files" };
    for (expected, 0..) |text, y| {
        const line = buffer.getLine(@intCast(y), 0, 24);
        defer gpa.free(line);
        errdefer std.debug.print("{d}: {s}\n", .{ y, line });
        try std.testing.expect(std.mem.startsWith(u8, std.mem.trimStart(u8, line, " "), text));
    }
}

fn complete(text: Text, allocator: std.mem.Allocator) anyerror![]const Text {
    var found: std.ArrayList(Text) = .empty;
    for ([_]Text{ "select", "show", "update" }) |word| {
        if (std.mem.startsWith(u8, word, text)) {
            try found.append(allocator, try allocator.dupe(u8, word));
        }
    }
    return found.toOwnedSlice(allocator);
}

/// Not called, because it waits for a person.
fn readLines(environ_map: *std.process.Environ.Map, out: *std.Io.Writer) !void {
    var repl: sailor.repl.Repl = try .init(gpa, environ_map, io, .{
        .prompt = "sql> ",
        .history_file = ".sql_history",
        .completer = complete,
    });
    defer repl.deinit();
    while (try repl.readLine(out)) |line| {
        defer gpa.free(line);
        try out.print("{s}\n", .{line});
        try out.flush();
    }
}

fn click(out: *std.Io.Writer, events: *tui.Events, list_area: tui.Rect) !?usize {
    try tui.mouse.enableTracking(out, .click);
    defer tui.mouse.disableTracking(out) catch {};
    try out.flush();
    const event = try events.next(250) orelse return null;
    if (event != .mouse or event.mouse.event_type != .press) return null;
    if (!list_area.contains(event.mouse.x, event.mouse.y)) return null;
    return event.mouse.y - list_area.y;
}

test "the parts that need a person compile" {
    _ = &readLines;
    _ = &click;
    const found = try complete("s", gpa);
    defer gpa.free(found);
    defer for (found) |word| gpa.free(word);
    try std.testing.expectEqual(2, found.len);
}

test "the guide shows this code" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const code = try std.mem.concat(arena.allocator(), Text, &.{
        try trimmedLines(arena.allocator(), @embedFile("guide_test.zig")),
        try trimmedLines(arena.allocator(), @embedFile("counter")),
    });
    var rest = try trimmedLines(arena.allocator(), @embedFile("guide"));
    var count: usize = 0;
    while (find(rest, "```zig")) |start| : (count += 1) {
        rest = rest[start + 1 ..];
        const block = rest[0..find(rest, "```").?];
        rest = rest[block.len + 1 ..];
        errdefer std.debug.print("Not in the code: {s}\n", .{block[0]});
        const is_there = for (0..code.len) |at| {
            if (startsWith(code[at..], block)) break true;
        } else false;
        try std.testing.expect(is_there);
    }
    try std.testing.expect(count >= 10);
}

/// Without the spaces around them, and what Windows has at the end of a line.
fn trimmedLines(arena: std.mem.Allocator, text: Text) ![]const Text {
    var lines: std.ArrayList(Text) = .empty;
    var each = std.mem.splitScalar(u8, text, '\n');
    while (each.next()) |line| try lines.append(arena, std.mem.trim(u8, line, " \r"));
    return lines.items;
}

fn find(lines: []const Text, wanted: Text) ?usize {
    for (lines, 0..) |line, index| if (std.mem.eql(u8, line, wanted)) return index;
    return null;
}

fn startsWith(lines: []const Text, block: []const Text) bool {
    if (block.len > lines.len) return false;
    for (lines[0..block.len], block) |a, b| if (!std.mem.eql(u8, a, b)) return false;
    return true;
}

# Guide

sailor has two parts that work without each other: helpers for a program that prints lines, and widgets for
one that fills the screen. [The README](../README.md) says how to add it to a project.

All code here is a part of [`tests/guide_test.zig`](../tests/guide_test.zig) or of
[`examples/counter.zig`](../examples/counter.zig), so it compiles.

- [What every call needs](#what-every-call-needs)
- Lines: [colors](#colors), [arguments](#arguments), [a line editor](#a-line-editor),
  [progress](#progress), [tables and CSV](#tables-and-csv)
- The screen: [a whole program](#a-program-that-fills-the-screen), [layout](#layout), [text](#text),
  [widgets](#widgets), [themes](#themes), [the mouse](#the-mouse), [tests](#tests-without-a-terminal)
- [When something looks wrong](#when-something-looks-wrong)

## What every call needs

sailor keeps nothing of its own and looks nothing up. You give it what it needs:

| | From `std.process.Init` | For |
|---|---|---|
| `allocator` | `init.gpa` | what has to be kept. Who allocates also has a `deinit` |
| `io` | `init.io` | the clock, files and the terminal |
| `environ_map` | `init.environ_map` | `NO_COLOR`, `TERM` and `COLORTERM` |
| `out` | your `*std.Io.Writer` | everything that is written. sailor does not flush it, except in `Terminal.draw` |

## Colors

`ColorLevel.detect` looks at `NO_COLOR`, at the kind of terminal, and whether stdout is a terminal at all.
The functions that write do not ask again, so give them `.{}` when the answer is `.none`. That is plain text:

```zig
const level = try sailor.color.ColorLevel.detect(&environ_map, io);
const style: sailor.color.Style = if (level == .none) .{} else sailor.color.semantic.err;
try sailor.color.printStyled(out, style, "error: ", .{});
try out.print("{s}\n", .{"no such file"});
```

`semantic` has `err`, `warn`, `ok`, `info`, `highlight` and `muted`. A style of your own is
`.{ .fg = .cyan, .bold = true }`, or `.{ .fg = .hex(0xff8800) }` if the level is `.truecolor`. The widgets
take the same styles.

## Arguments

The flags are known at compile time, so a name that you did not define does not compile:

```zig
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
```

- `--jobs=4`, `--jobs 4`, `-j 4` and `-j4` are the same, and `-vj4` is two flags. Behind `--` are only words.
- `problem` is a sentence such as `there is no option --jbos=4. Did you mean --jobs?`.
- `get` gives the last value, and `all` each one of a flag that is given several times.
- `Parser.writeHelp(out)` lists the flags, each below the name of its `group`.

A program with commands reads the flags before the command first, and then those of the command with another
parser:

```zig
const words = try parser.parseFlags(args);
if (words.len == 0) return Parser.writeHelp(out);
const Command = enum { add, remove };
const command = std.meta.stringToEnum(Command, words[0]) orelse {
    const similar = sailor.arg.closest(words[0], std.meta.fieldNames(Command)) orelse "--help";
    return out.print("there is no command {s}. Try {s}\n", .{ words[0], similar });
};
```

`sailor.env` reads numbers and yes or no from the environment, with a default.

## A line editor

`Repl` reads lines with a history, completion and the usual keys. Without a terminal it reads the lines of
stdin and shows nothing:

```zig
var repl: sailor.repl.Repl = try .init(gpa, io, .{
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
```

`completer` gets the text up to the cursor and returns the words that the end of it can become. If there are
several, Tab writes what they have in common, and then lists them:

```zig
fn complete(text: Text, allocator: std.mem.Allocator) anyerror![]const Text {
    var found: std.ArrayList(Text) = .empty;
    for ([_]Text{ "select", "show", "update" }) |word| {
        if (std.mem.startsWith(u8, word, text)) {
            try found.append(allocator, try allocator.dupe(u8, word));
        }
    }
    return found.toOwnedSlice(allocator);
}
```

The prompt has the colors of `prompt_style`, and a `highlighter` writes the line in colors. A `validator` says
whether the line is complete or goes on in the next one. Lines for which `is_secret` returns true, such as those with a password, do not come into the history. Ctrl+C
empties the line, and Ctrl+D on an empty line ends the loop.

## Progress

```zig
var lines: sailor.progress.Lines = .{};
for (0..3) |done| {
    const bar: sailor.progress.Bar = .{ .done = done, .total = 2, .width = 6 };
    try lines.write(out, .{bar});
    try out.flush();
}
```

`Lines` writes over the lines of the time before, and takes as many bars as you like, and a `Spinner` for work
without a known end. Give a bar the time since the start as `.elapsed`, and it says how long the rest takes.
When stdout is no terminal, write the last state once with `bar.write(out)`.

## Tables and CSV

```zig
const table: sailor.fmt.Table = .{
    .columns = &.{ .{ .title = "name" }, .{ .title = "size", .alignment = .right } },
    .rows = &.{ &.{ "서울", "605" }, &.{ "Busan", "770" } },
};
try table.write(gpa, out);
```

A table needs all its rows to find the widths. With a `.max_width`, a longer text of a column goes on in the next
line, and `.borders = false` leaves only the spaces between the columns. `Csv` writes at once, so it is for any
number of rows:

```zig
var csv: sailor.fmt.Csv = .{ .writer = out };
try csv.writeField("Seoul, Korea");
try csv.writeField("605");
try csv.endRow();
```

For JSON, take `std.json.Stringify`.

## A program that fills the screen

Such a program has a state, one function that changes it and one that draws all of it. This is the state of
[the counter](../examples/counter.zig) and what a key does to it:

```zig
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
```

This draws it. Every frame begins empty, so there is nothing to take away from the one before:

```zig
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
```

`main` takes the terminal, and gives it back however it ends:

```zig
var raw = try sailor.term.RawMode.enter(init.io, std.Io.File.stdin().handle);
defer raw.deinit();
// A second screen, without a cursor. The first one comes back at the end as it was.
try out.writeAll("\x1b[?1049h\x1b[?25l");
defer {
    out.writeAll("\x1b[?25h\x1b[?1049l") catch {};
    out.flush() catch {};
}
```

Then it goes round:

```zig
var terminal = try tui.Terminal.init(init.gpa);
defer terminal.deinit();
var events: tui.Events = .{ .io = init.io };

var app: App = .{};
while (!app.is_done) {
    try terminal.fit(out);
    try terminal.draw(out, &app, App.draw);
    if (try events.next(null)) |event| app.handle(event);
}
```

- `draw` compares the frame with the one before and writes only the cells that differ.
- `fit` takes the size that the terminal has now.
- `next` waits for a key, the mouse, or a new size of the terminal. With a time in milliseconds it returns null
  when that is over, so that a spinner can go on. After `error.EndOfStream` there is no terminal any more.

## Layout

`split` divides an area, here a screen of 24 by 6 cells, and `Block.inner` is what a frame leaves:

```zig
const parts = try tui.layout.split(gpa, .vertical, area, &.{
    .{ .length = 1 }, // the title
    .{ .min = 1 }, // what is left
    .{ .length = 1 }, // the line at the bottom
});
defer gpa.free(parts);
```

The others are `.max`, `.percentage` and `.ratio`. If there is no room for all, each `.min` gets its cells first,
then each `.length`, and then the others. Cells that nobody has asked for go to the last part that is not
`.length` or `.max`. Split a part again for columns in rows.

`FlexBox` places items as CSS does: with a gap, in the middle or at the end, and in several lines. Here are two
buttons at the right of the last row:

```zig
const buttons: tui.FlexBox = .{ .justify_content = .end, .gap = 1 };
const places = try buttons.place(gpa, parts[2], &.{ .{ .basis = 4 }, .{ .basis = 8 } });
defer gpa.free(places);
```

An item with `.grow = 1` takes what is left, and one with `.shrink = 0` keeps its cells when there are too few.

## Text

A `Span` is a text with one style, a `Line` has several of them, and a `Paragraph` has lines and wraps them. Its
`wrap` is `.word`, `.char` or `.none`, `scroll` counts the rows after wrapping, and `rowCount(width)` says how
many there are.

A letter of Korean, Chinese or Japanese takes two cells, a combining mark none. All widgets count cells and
not bytes. Do the same with `sailor.unicode.UnicodeWidth.stringWidth` when you place something yourself.
A tab is one space wide; put spaces in its place if yours are to be wider.

## Widgets

All widgets work in the same way: a struct with fields, and `render(buffer, area)`. They keep no state, so what
is selected and how far a list is scrolled are in yours.

```zig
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
```

| For | Widget |
|---|---|
| A frame with a title | `Block`. Most others take one as `block` |
| Text | `Paragraph`, `LogViewer`, `KeyValueViewer` |
| Things to choose from | `List`, `Table`, `Tree`, `Tabs`, `Menu`, `Select`, `RadioGroup`, `Checkbox`, `CheckboxGroup` |
| What someone types | `Input` for one line, `TextArea` for several. Both show a text and a cursor that you keep |
| Above the others | `Popup`, `Dialog`, `Notification`, `Tooltip` |
| How far it is | `Gauge`, `Spinner`, `Scrollbar`, `StatusBar`, `MiniMap` |
| Numbers | `Sparkline`, `BarChart`, `LineChart`, `Histogram`, `ScatterPlot`, `TimeSeriesChart` |
| Anything else | `Canvas` for points and lines, `ScrollView` for a part of a larger buffer |

The cursor of an `Input` and of a `TextArea` is a byte of the text, so insert at it as it is. Null is for one
that does not get the keys. The text is scrolled as far as it takes to see the cursor.

Later ones are drawn over earlier ones, so draw a `Popup` last. The four of that line clear their place first;
for another widget above something, call `buffer.clearArea(area)` before it. [ADR
0002](adr/0002-sailor-keeps-what-is-used.md) says why there are no more of them, and how to get one back.

## Themes

A `Theme` has styles by what they are for. Take one, change it if you like, and give its styles to the widgets:

```zig
const theme: tui.Theme = .nord;
```

```zig
const status: tui.widgets.StatusBar = .{
    .left = &.{.{ .content = "2 files" }},
    .right = &.{.{ .content = "saved", .style = theme.success }},
};
status.render(&buffer, parts[2]);
```

There are `dark`, `light`, `nord`, `dracula`, `gruvbox`, `solarized_dark` and four with a high contrast:
`high_contrast_dark`, `_light`, `_amber` and `_green`. `Theme.named` finds one by its name, for a setting.

## The mouse

The terminal says nothing of the mouse until you ask for it. While it does, it does not let people select text,
so take only the mode that you need: `.click`, `.drag` or `.move`.

```zig
try tui.mouse.enableTracking(out, .click);
defer tui.mouse.disableTracking(out) catch {};
```

After that `next` gives `.mouse` too, with `x` and `y` from the corner of the screen:

```zig
if (event != .mouse or event.mouse.event_type != .press) return null;
if (!list_area.contains(event.mouse.x, event.mouse.y)) return null;
return event.mouse.y - list_area.y;
```

## Tests without a terminal

A widget draws into a `Buffer`, and `{f}` prints that as text:

```zig
var buffer: tui.Buffer = try .init(gpa, 12, 3);
defer buffer.deinit();
const list: tui.widgets.List = .{ .items = &.{ "one", "둘" }, .selected = 1 };
list.render(&buffer, .{ .x = 0, .y = 0, .width = 12, .height = 3 });

try std.testing.expectFmt("  one\n> 둘\n\n", "{f}", .{buffer});
```

`buffer.get(x, y)` has the style of a cell too.

For the state, call `handle` with events. For a whole program, `Terminal.initSize` is a screen of any size that
needs no terminal.

## When something looks wrong

| What you see | Why |
|---|---|
| `error.NotATty` from `RawMode.enter` | stdin is a pipe or a file. Look with `std.Io.File.stdin().isTty(io)` first |
| The shell shows nothing that you type after a crash | Raw mode is still on. `reset` or `stty sane` ends it |
| Lines go down like stairs | In raw mode `\n` only goes down. Write `\r\n`, or draw with widgets |
| Ctrl+C does nothing | In raw mode it is a key: `.char = 'c'` with `modifiers.ctrl` |
| No colors in CI, or in `program \| less` | stdout is no terminal there, so `detect` says `.none` |
| Parts of the last frame stay | Something else wrote to the screen. Nothing but `draw` may, not even a log on stderr |
| `Esc` takes a moment | It also begins the sequence of other keys, so sailor waits 20 ms for the rest |

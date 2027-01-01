//! Reads lines from a person, who can edit them, and get back older ones. From a pipe it reads them
//! as they are.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const term = @import("term.zig");
const History = @import("repl/history.zig").History;
const KeyEvent = @import("tui/tui.zig").KeyEvent;
const Style = @import("color.zig").Style;
const input = @import("tui/input.zig");
const unicode = @import("unicode.zig");
const UnicodeWidth = unicode.UnicodeWidth;

const paste_start = "\x1b[200~";
const paste_end = "\x1b[201~";

/// Upper bound on a line from a pipe.
const line_bytes_max = 16 * 1024 * 1024;

pub const Config = struct {
    prompt: []const u8 = "> ",
    prompt_style: Style = .{},
    /// Before each line of a text but the first.
    continuation_prompt: []const u8 = "  ",
    /// Keeps the lines for the next time.
    history_file: ?[]const u8 = null,
    history_size: usize = 1000,
    /// Says which lines are not to be remembered, such as those with a password.
    is_secret: ?*const fn (line: []const u8) bool = null,
    /// What Tab asks. Without it, Tab does nothing.
    completer: ?Completer = null,
    highlighter: ?Highlighter = null,
    /// What Enter asks. Without it, each line is complete.
    validator: ?*const fn (text: []const u8) Validation = null,
};

/// Says which words could stand at the end of `text`. Each begins with what is there of it, in upper
/// or lower case, and takes its place. The words and their list are freed with `gpa`.
pub const Completer = *const fn (text: []const u8, gpa: Allocator) anyerror![]const []const u8;

/// Writes `text` with colors, and changes nothing else in it.
pub const Highlighter = *const fn (text: []const u8, writer: *Writer) anyerror!void;

pub const Validation = enum {
    complete,
    /// The text goes on in another line.
    incomplete,
    /// The text goes away, and the next one begins.
    invalid,
};

/// A cell of the terminal, counted from where the prompt begins.
const Place = struct {
    row: usize = 0,
    column: usize = 0,

    /// Goes on behind `text`, as a terminal does that it is written to.
    fn advance(place: *Place, text: []const u8, columns: usize, continuation: []const u8) void {
        var rest = text;
        while (rest.len > 0) {
            if (std.mem.startsWith(u8, rest, "\x1b[")) {
                // Colors: numbers, and one letter behind them.
                const end = std.mem.findNone(u8, rest[2..], "0123456789;:") orelse return;
                rest = rest[2 + end + 1 ..];
                continue;
            }
            const next = unicode.decode(rest);
            rest = rest[next.length..];
            if (next.char == '\n') {
                place.* = .{ .row = place.row + 1 };
                place.advance(continuation, columns, "");
                continue;
            }
            const cells = UnicodeWidth.charWidth(next.char);
            if (cells > columns -| place.column) place.* = .{ .row = place.row + 1 };
            place.column += cells;
        }
    }
};

pub const Repl = struct {
    gpa: Allocator,
    io: std.Io,
    /// It can change between two lines.
    config: Config,
    history: History,
    /// Which of the older lines is shown.
    history_index: ?usize = null,

    text: std.ArrayList(u8) = .empty,
    /// The byte in `text` that the cursor is on.
    cursor: usize = 0,

    /// What has come from the terminal and is not used yet.
    pending: std.ArrayList(u8) = .empty,
    is_pasting: bool = false,
    pasted: std.ArrayList(u8) = .empty,

    /// The width of the terminal.
    columns: usize = std.math.maxInt(usize),
    /// Where its cursor is.
    place: Place = .{},

    pub fn init(gpa: Allocator, io: std.Io, config: Config) !Repl {
        const history: History = try .init(gpa, io, config.history_file, config.history_size);
        return .{ .gpa = gpa, .io = io, .config = config, .history = history };
    }

    pub fn deinit(self: *Repl) void {
        self.history.deinit();
        self.text.deinit(self.gpa);
        self.pending.deinit(self.gpa);
        self.pasted.deinit(self.gpa);
    }

    /// Returns what was typed, without the line end, or null at the end of the input. The caller
    /// frees it. `writer` is the terminal.
    pub fn readLine(self: *Repl, writer: *Writer) anyerror!?[]const u8 {
        self.text.clearRetainingCapacity();
        const stdin = std.Io.File.stdin();
        const is_terminal = try stdin.isTty(self.io);
        const is_there = if (is_terminal) try self.edit(writer) else try self.readPipe(stdin);
        return if (is_there) try self.gpa.dupe(u8, self.text.items) else null;
    }

    /// The terminal is in raw mode only as long as this runs, so that the program can print and be
    /// interrupted while it works on the line.
    fn edit(self: *Repl, writer: *Writer) anyerror!bool {
        var raw = try term.RawMode.enter(self.io, std.Io.File.stdin().handle);
        raw.keep_input = true;
        defer raw.deinit();
        const paste: term.BracketedPaste = try .enable(writer);
        defer paste.deinit();

        self.cursor = 0;
        self.history_index = null;
        try self.printPrompt(writer);
        self.columns = if (term.getSize()) |size| size.cols else |_| std.math.maxInt(usize);
        var bytes: [256]u8 = undefined;
        // What was typed ahead comes first.
        while (!(self.handlePending(writer) catch |err| switch (err) {
            error.EndOfStream => return false, // Ctrl+D
            else => return err,
        })) {
            try writer.flush();
            const count = std.Io.File.stdin().readStreaming(self.io, &.{&bytes}) catch |err|
                switch (err) {
                    // A terminal that closes fails for a short time, until a read finds the end.
                    error.EndOfStream, error.InputOutput => return false,
                    else => return err,
                };
            if (count == 0) return false;
            try self.pending.appendSlice(self.gpa, bytes[0..count]);
            // It can have changed since the last key.
            if (term.getSize()) |size| self.columns = size.cols else |_| {}
        }
        const is_secret = if (self.config.is_secret) |ask| ask(self.text.items) else false;
        if (!is_secret) try self.history.add(self.text.items);
        return true;
    }

    /// Reads byte by byte, so that what follows the line is there for other programs.
    fn readPipe(self: *Repl, file: std.Io.File) !bool {
        var byte: [1]u8 = undefined;
        for (0..line_bytes_max) |_| {
            const count = file.readStreaming(self.io, &.{&byte}) catch |err| switch (err) {
                error.EndOfStream => 0,
                else => return err,
            };
            if (count == 0) return self.text.items.len > 0;
            if (byte[0] == '\n') return true;
            try self.text.append(self.gpa, byte[0]);
        }
        return error.LineTooLong;
    }

    /// Handles the keys in `pending`. Returns true at the end of a line; the keys behind that stay
    /// there, and so does the start of a key.
    fn handlePending(self: *Repl, writer: *Writer) anyerror!bool {
        while (self.pending.items.len > 0) {
            if (self.is_pasting) {
                if (!try self.takePaste(writer)) return false;
                continue;
            }
            const bytes = self.pending.items;
            const decoded = input.decode(bytes) orelse return false;
            self.is_pasting = std.mem.eql(u8, bytes[0..decoded.length], paste_start);
            self.pending.replaceRangeAssumeCapacity(0, decoded.length, "");
            const event = decoded.event orelse continue;
            if (event == .key and try self.handleKey(event.key, writer)) return true;
        }
        return false;
    }

    /// Takes the text of a paste as it is. Returns false when its end is still to come.
    fn takePaste(self: *Repl, writer: *Writer) !bool {
        const bytes = self.pending.items;
        const end = std.mem.find(u8, bytes, paste_end) orelse {
            // The mark of the end can come in two parts.
            const whole = bytes.len -| (paste_end.len - 1);
            try self.pasted.appendSlice(self.gpa, bytes[0..whole]);
            self.pending.replaceRangeAssumeCapacity(0, whole, "");
            return false;
        };
        try self.pasted.appendSlice(self.gpa, bytes[0..end]);
        self.pending.replaceRangeAssumeCapacity(0, end + paste_end.len, "");
        self.is_pasting = false;
        defer self.pasted.clearRetainingCapacity();
        // Terminals send the end of a line as the key for it.
        std.mem.replaceScalar(u8, self.pasted.items, '\r', '\n');
        try self.insert(self.pasted.items, writer);
        return true;
    }

    /// Returns true at the end of a line.
    fn handleKey(self: *Repl, key: KeyEvent, writer: *Writer) anyerror!bool {
        const text = self.text.items;
        switch (key.code) {
            .enter => return self.endLine(writer),
            .tab => try self.complete(writer),
            .backspace => try self.remove(before(text, self.cursor), self.cursor, writer),
            .delete => try self.remove(self.cursor, behind(text, self.cursor), writer),
            .up => try self.showOlder(writer),
            .down => try self.showNewer(writer),
            .left => try self.moveTo(if (key.modifiers.ctrl or key.modifiers.alt)
                wordStartBefore(text, self.cursor)
            else
                before(text, self.cursor), writer),
            .right => try self.moveTo(if (key.modifiers.ctrl or key.modifiers.alt)
                wordEndAfter(text, self.cursor)
            else
                behind(text, self.cursor), writer),
            .home => try self.moveTo(0, writer),
            .end => try self.moveTo(text.len, writer),
            .char => |char| if (key.modifiers.ctrl) {
                try self.handleControl(char, writer);
            } else if (key.modifiers.alt) {
                switch (char) {
                    'b' => try self.moveTo(wordStartBefore(text, self.cursor), writer),
                    'f' => try self.moveTo(wordEndAfter(text, self.cursor), writer),
                    else => {},
                }
            } else {
                var bytes: [4]u8 = undefined;
                const length = std.unicode.utf8Encode(char, &bytes) catch return false;
                try self.insert(bytes[0..length], writer);
            },
            .esc, .page_up, .page_down, .insert, .f => {},
        }
        return false;
    }

    fn handleControl(self: *Repl, char: u21, writer: *Writer) !void {
        const text = self.text.items;
        switch (char) {
            'a' => try self.moveTo(0, writer),
            'b' => try self.moveTo(before(text, self.cursor), writer),
            'c' => {
                try self.moveTo(text.len, writer);
                self.text.clearRetainingCapacity();
                self.cursor = 0;
                try writer.writeAll("^C\r\n");
                try self.printPrompt(writer);
            },
            'd' => {
                if (text.len == 0) return error.EndOfStream;
                try self.remove(self.cursor, behind(text, self.cursor), writer);
            },
            'e' => try self.moveTo(text.len, writer),
            'f' => try self.moveTo(behind(text, self.cursor), writer),
            'k' => try self.remove(self.cursor, text.len, writer),
            'n' => try self.showNewer(writer),
            'p' => try self.showOlder(writer),
            'u' => try self.remove(0, self.cursor, writer),
            'w' => try self.remove(wordStartBefore(text, self.cursor), self.cursor, writer),
            else => {},
        }
    }

    /// Enter: the line is complete unless the validator wants more of it.
    fn endLine(self: *Repl, writer: *Writer) !bool {
        const validation: Validation = if (self.config.validator) |validator|
            validator(self.text.items)
        else
            .complete;
        switch (validation) {
            .complete => {
                try self.moveTo(self.text.items.len, writer);
                try writer.writeAll("\r\n");
                return true;
            },
            .incomplete => try self.insert("\n", writer),
            .invalid => {
                try self.moveTo(self.text.items.len, writer);
                try writer.writeAll("\r\n");
                self.text.clearRetainingCapacity();
                self.cursor = 0;
                try self.printPrompt(writer);
            },
        }
        return false;
    }

    /// Tab: writes what all completions begin with, or lists them if that is there already.
    fn complete(self: *Repl, writer: *Writer) !void {
        const completer = self.config.completer orelse return;
        const completions = try completer(self.text.items[0..self.cursor], self.gpa);
        defer {
            for (completions) |c| {
                self.gpa.free(c);
            }
            self.gpa.free(completions);
        }
        const common = commonStart(completions);
        const text = self.text.items[0..self.cursor];
        const begun = for (0..text.len) |start| {
            if (std.ascii.startsWithIgnoreCase(common, text[start..])) break text.len - start;
        } else 0;
        if (begun < common.len) {
            try self.text.replaceRange(self.gpa, text.len - begun, begun, common);
            self.cursor += common.len - begun;
            try self.redraw(writer);
        } else if (completions.len > 1) {
            try self.list(completions, writer);
        }
    }

    /// Shows the words under the text, and the text again under them.
    fn list(self: *Repl, words: []const []const u8, writer: *Writer) !void {
        var width: usize = 0;
        for (words) |word| width = @max(width, UnicodeWidth.textWidth(word) + 2);
        const row_len = @max(1, (self.columns +| 2) / width);
        const cursor = self.cursor;
        try self.moveTo(self.text.items.len, writer);
        for (words, 0..) |word, index| {
            const is_first = index % row_len == 0;
            const is_last = index % row_len == row_len - 1 or index == words.len - 1;
            if (is_first) try writer.writeAll("\r\n");
            try writer.writeAll(word);
            if (!is_last) try writer.splatByteAll(' ', width - UnicodeWidth.textWidth(word));
        }
        try writer.writeAll("\r\n");
        self.place = .{};
        self.cursor = cursor;
        try self.redraw(writer);
    }

    fn insert(self: *Repl, text: []const u8, writer: *Writer) !void {
        try self.text.insertSlice(self.gpa, self.cursor, text);
        self.cursor += text.len;
        try self.redraw(writer);
    }

    fn remove(self: *Repl, start: usize, end: usize, writer: *Writer) !void {
        if (start == end) return;
        self.text.replaceRangeAssumeCapacity(start, end - start, "");
        self.cursor = start;
        try self.redraw(writer);
    }

    fn moveTo(self: *Repl, index: usize, writer: *Writer) !void {
        self.cursor = index;
        const from = self.place;
        const to = self.placeOf(index);
        self.place = to;
        if (to.row < from.row) try writer.print("\x1b[{d}A", .{from.row - to.row});
        if (to.row > from.row) try writer.print("\x1b[{d}B", .{to.row - from.row});
        if (to.column < from.column) try writer.print("\x1b[{d}D", .{from.column - to.column});
        if (to.column > from.column) try writer.print("\x1b[{d}C", .{to.column - from.column});
    }

    /// Where the character at `index` is shown, or the one that comes next at the end of the text.
    fn placeOf(self: *const Repl, index: usize) Place {
        var place: Place = .{};
        place.advance(self.config.prompt, self.columns, "");
        const text = self.text.items;
        place.advance(text[0..index], self.columns, self.config.continuation_prompt);
        const char = if (index < text.len) unicode.decode(text[index..]).char else ' ';
        if (UnicodeWidth.charWidth(char) <= self.columns -| place.column) return place;
        // A line end has no cell behind a full row.
        if (char == '\n') return .{ .row = place.row, .column = self.columns - 1 };
        return .{ .row = place.row + 1 };
    }

    fn showOlder(self: *Repl, writer: *Writer) !void {
        const index = self.history_index orelse self.history.lines.items.len;
        if (index == 0) return;
        self.history_index = index - 1;
        try self.show(self.history.lines.items[index - 1], writer);
    }

    fn showNewer(self: *Repl, writer: *Writer) !void {
        const index = self.history_index orelse return;
        const is_last = index + 1 == self.history.lines.items.len;
        self.history_index = if (is_last) null else index + 1;
        try self.show(if (is_last) "" else self.history.lines.items[index + 1], writer);
    }

    fn show(self: *Repl, line: []const u8, writer: *Writer) !void {
        self.text.clearRetainingCapacity();
        try self.text.appendSlice(self.gpa, line);
        self.cursor = line.len;
        try self.redraw(writer);
    }

    /// Where the character before `from` begins, with the marks that belong to it.
    fn before(text: []const u8, from: usize) usize {
        var at = from;
        while (at > 0) {
            at -= 1;
            while (at > 0 and text[at] & 0xc0 == 0x80) at -= 1;
            if (UnicodeWidth.charWidth(unicode.decode(text[at..]).char) > 0) break;
        }
        return at;
    }

    /// Where the character at `from` ends, with the marks that belong to it.
    fn behind(text: []const u8, from: usize) usize {
        if (from == text.len) return from;
        var at = from + unicode.decode(text[from..]).length;
        while (at < text.len) {
            const next = unicode.decode(text[at..]);
            if (UnicodeWidth.charWidth(next.char) > 0) break;
            at += next.length;
        }
        return at;
    }

    fn printPrompt(self: *Repl, writer: *Writer) !void {
        self.place = .{};
        self.place.advance(self.config.prompt, self.columns, "");
        try self.config.prompt_style.write(writer);
        try writer.writeAll(self.config.prompt);
        try self.config.prompt_style.end(writer);
    }

    /// Draws the prompt and the text over what is there of them.
    fn redraw(self: *Repl, writer: *Writer) !void {
        if (self.place.row > 0) try writer.print("\x1b[{d}A", .{self.place.row});
        try writer.writeAll("\r\x1b[J");
        try self.printPrompt(writer);
        const text = self.text.items;
        if (self.config.highlighter) |highlight| {
            var highlighted: Writer.Allocating = .init(self.gpa);
            defer highlighted.deinit();
            try highlight(text, &highlighted.writer);
            try self.writeText(highlighted.written(), writer);
        } else {
            try self.writeText(text, writer);
        }

        self.place.advance(text, self.columns, self.config.continuation_prompt);
        if (self.place.column == self.columns) {
            // The terminal goes to the next row only with the next character.
            try writer.writeAll("\r\n");
            self.place = .{ .row = self.place.row + 1 };
        }
        try self.moveTo(self.cursor, writer);
    }

    /// A line behind the first one begins with its own prompt, and a tab takes one cell.
    fn writeText(self: *const Repl, text: []const u8, writer: *Writer) !void {
        var rest = text;
        while (std.mem.findAny(u8, rest, "\t\n")) |index| {
            try writer.writeAll(rest[0..index]);
            if (rest[index] == '\t') {
                try writer.writeByte(' ');
            } else {
                try writer.print("\r\n{s}", .{self.config.continuation_prompt});
            }
            rest = rest[index + 1 ..];
        }
        try writer.writeAll(rest);
    }

    fn wordStartBefore(text: []const u8, from: usize) usize {
        var at = from;
        while (at > 0 and std.ascii.isWhitespace(text[at - 1])) at -= 1;
        while (at > 0 and !std.ascii.isWhitespace(text[at - 1])) at -= 1;
        return at;
    }

    fn wordEndAfter(text: []const u8, from: usize) usize {
        var at = from;
        while (at < text.len and std.ascii.isWhitespace(text[at])) at += 1;
        while (at < text.len and !std.ascii.isWhitespace(text[at])) at += 1;
        return at;
    }

    /// What all words begin with.
    fn commonStart(words: []const []const u8) []const u8 {
        if (words.len == 0) return "";
        var common = words[0];
        for (words[1..]) |word| {
            common = common[0 .. std.mem.findDiff(u8, common, word) orelse common.len];
        }
        // Two letters can begin with the same bytes.
        var end = common.len;
        while (end < words[0].len and words[0][end] & 0xc0 == 0x80) end -= 1;
        return common[0..end];
    }
};

const testing = std.testing;

/// Lets the editor handle what a terminal sends.
fn typeInto(repl: *Repl, bytes: []const u8, writer: *Writer) !bool {
    try repl.pending.appendSlice(repl.gpa, bytes);
    return repl.handlePending(writer);
}

test "keys" {
    const left = "\x1b[D";
    const right = "\x1b[C";
    // What is typed, and the text with `|` where the cursor is.
    const cases = [_][2][]const u8{
        .{ "", "|" },
        .{ "a한 b", "a한 b|" },
        // To and fro, over whole characters and the marks that belong to them.
        .{ "ab" ++ left, "a|b" },
        .{ "a한" ++ left ++ left ++ left, "|a한" },
        .{ "한b" ++ left ++ left ++ right, "한|b" },
        .{ "ab" ++ right, "ab|" },
        .{ "ab\x02\x02\x06", "a|b" },
        .{ "xé" ++ left, "x|é" },
        .{ "xe\u{301}y" ++ left ++ left, "x|e\u{301}y" },
        .{ "xe\u{301}y\x01" ++ right ++ right, "xe\u{301}|y" },
        .{ "ab\x1b[H", "|ab" },
        .{ "ab\x01" ++ "c\x1b[F", "cab|" },
        .{ "ab\x01\x05", "ab|" },
        // By words.
        .{ "one two \x1bb", "one |two " },
        .{ "one two\x1b[1;5D\x1b[1;5D", "|one two" },
        .{ "one two\x1bb\x1bb\x1bb", "|one two" },
        .{ "one two\x01\x1bf", "one| two" },
        .{ "one two\x01\x1bf\x1b[1;3C", "one two|" },
        .{ "one two\x1bf", "one two|" },
        .{ "a b c\x01\x1bf\x1bf", "a b| c" },
        // Away with it.
        .{ "ab한\x7f", "ab|" },
        .{ "xe\u{301}\x08", "x|" },
        .{ "ab\x01\x7f", "|ab" },
        .{ "a한b\x01\x1b[3~\x1b[3~", "|b" },
        .{ "ab\x01\x04", "|b" },
        .{ "ab\x1b[3~", "ab|" },
        .{ "one two" ++ left ++ "\x17", "one |o" },
        .{ "one  \x17", "|" },
        .{ "\x17\x0b\x15\x7f\x1bb\x1bf", "|" },
        .{ "one two\x1bb\x0b", "one |" },
        .{ "one two\x1bb\x15", "|two" },
        // What means nothing here.
        .{ "a\x1b[5~\x1bOP\x07\x1bxb", "ab|" },
        // Older lines and newer ones. The one that was not finished is not kept.
        .{ "x\x1b[A", "second|" },
        .{ "\x10\x10\x10", "first|" },
        .{ "\x1b[A\x1b[A\x1b[B", "second|" },
        .{ "\x10\x0e", "|" },
        .{ "x\x0e", "x|" },
        // A paste is a text, also where it looks like keys.
        .{ "\x1b[200~a\rb\n\x15\x1b[D\x1b[201~c", "a\nb\n\x15\x1b[Dc|" },
        .{ "ab" ++ left ++ "\x1b[200~한\x1b[201~", "a한|b" },
        .{ "a\x1b[200~\x1b[201~\x1b[200~b\x1b[201~", "ab|" },
        .{ "a\x1b[200~b", "a|" },
        // Ctrl+C.
        .{ "ab\x03c", "c|" },
    };
    for (cases) |case| for ([_]bool{ false, true }) |is_slow| {
        const typed, const expected = case;
        var repl: Repl = try .init(testing.allocator, testing.io, .{});
        defer repl.deinit();
        for ([_][]const u8{ "first", "second" }) |line| try repl.history.add(line);
        var discarding: Writer.Discarding = .init(&.{});
        // The keys come at once, or one byte after the other.
        var rest = typed;
        while (rest.len > 0) {
            const count = if (is_slow) 1 else rest.len;
            try testing.expect(!try typeInto(&repl, rest[0..count], &discarding.writer));
            rest = rest[count..];
        }
        const text = repl.text.items;
        const parts = [_][]const u8{ text[0..repl.cursor], "|", text[repl.cursor..] };
        const found = try std.mem.concat(testing.allocator, u8, &parts);
        defer testing.allocator.free(found);
        try testing.expectEqualStrings(expected, found);
    };
}

test "the end of a line" {
    const cases = [_]struct { []const u8, ?bool, []const u8, []const u8 }{
        .{ "ab;\r", true, "ab;", "" },
        .{ "\r;\n", true, "\n;", "" },
        // In the middle of the text, and what is typed ahead waits.
        .{ "ab;\x02\rcd\x1b", true, "ab;", "cd\x1b" },
        .{ "ab\r", false, "ab\n", "" },
        .{ "ab\x02\r", false, "a\nb", "" },
        .{ "ab!\rc", false, "c", "" },
        // The end of the input.
        .{ "\x04", null, "", "" },
        .{ "a\x7f\x04b", null, "", "b" },
    };
    for (cases) |case| {
        const typed, const is_end, const text, const rest = case;
        var repl: Repl = try .init(testing.allocator, testing.io, .{ .validator = validate });
        defer repl.deinit();
        var discarding: Writer.Discarding = .init(&.{});
        const result = typeInto(&repl, typed, &discarding.writer);
        if (is_end) |expected| {
            try testing.expectEqual(expected, try result);
        } else try testing.expectError(error.EndOfStream, result);
        try testing.expectEqualStrings(text, repl.text.items);
        try testing.expectEqualStrings(rest, repl.pending.items);
    }
}

test "a pipe" {
    var folder = testing.tmpDir(.{});
    defer folder.cleanup();
    try folder.dir.writeFile(testing.io, .{ .sub_path = "in", .data = "one\n\n\x1b[A\t\nlast" });
    const file = try folder.dir.openFile(testing.io, "in", .{});
    defer file.close(testing.io);
    var repl: Repl = try .init(testing.allocator, testing.io, .{});
    defer repl.deinit();
    for ([_][]const u8{ "one", "", "\x1b[A\t", "last" }) |line| {
        repl.text.clearRetainingCapacity();
        try testing.expect(try repl.readPipe(file));
        try testing.expectEqualStrings(line, repl.text.items);
    }
    repl.text.clearRetainingCapacity();
    try testing.expect(!try repl.readPipe(file));
}

test "what words begin with" {
    const cases = [_]struct { []const []const u8, []const u8 }{
        .{ &.{}, "" },
        .{ &.{"one"}, "one" },
        .{ &.{ "one", "one" }, "one" },
        .{ &.{ "select", "set", "seal" }, "se" },
        .{ &.{ "set", "select", "s" }, "s" },
        .{ &.{ "a", "b" }, "" },
        // The last two bytes differ, the last one, and only the one in the middle.
        .{ &.{ "k가", "k나" }, "k" },
        .{ &.{ "k가", "k각" }, "k" },
        .{ &.{ "한가", "한각" }, "한" },
        .{ &.{ "é", "è" }, "" },
    };
    for (cases) |case| try testing.expectEqualStrings(case[1], Repl.commonStart(case[0]));
}

fn validate(text: []const u8) Validation {
    if (std.mem.endsWith(u8, text, "!")) return .invalid;
    return if (std.mem.endsWith(u8, text, ";")) .complete else .incomplete;
}

/// What a terminal shows of what it gets.
const Screen = struct {
    columns: usize,
    cells: [12][16]u21 = @splat(@splat(' ')),
    row: usize = 0,
    /// The same as `columns` behind the last cell, where the next character goes to a new row.
    column: usize = 0,

    fn show(screen: *Screen, bytes: []const u8) !void {
        var rest = bytes;
        while (rest.len > 0) {
            if (std.mem.startsWith(u8, rest, "\x1b[")) {
                const end = std.mem.findNone(u8, rest[2..], "0123456789").? + 2;
                const count = std.fmt.parseInt(usize, rest[2..end], 10) catch 1;
                screen.control(rest[end], count);
                rest = rest[end + 1 ..];
                continue;
            }
            const next = unicode.decode(rest);
            rest = rest[next.length..];
            const cells = UnicodeWidth.charWidth(next.char);
            switch (next.char) {
                '\r' => screen.column = 0,
                '\n' => screen.row += 1,
                else => {
                    if (screen.column + cells > screen.columns) {
                        screen.row += 1;
                        screen.column = 0;
                    }
                    screen.cells[screen.row][screen.column] = next.char;
                    screen.column += cells;
                },
            }
        }
    }

    fn control(screen: *Screen, name: u8, count: usize) void {
        const column = @min(screen.column, screen.columns - 1);
        switch (name) {
            'A' => screen.row -= count,
            'B' => screen.row += count,
            'C' => screen.column = @min(column + count, screen.columns - 1),
            'D' => screen.column = column - count,
            'J' => {
                @memset(screen.cells[screen.row][screen.column..], ' ');
                for (screen.cells[screen.row + 1 ..]) |*row| row.* = @splat(' ');
            },
            'K' => @memset(screen.cells[screen.row][screen.column..], ' '),
            else => {},
        }
    }

    /// `text` has a line for each row and `|` before the character that the cursor is on.
    fn expect(screen: *const Screen, text: []const u8) !void {
        var shown: Writer.Allocating = .init(testing.allocator);
        defer shown.deinit();
        for (screen.cells, 0..) |row, y| {
            var end = row.len;
            while (end > 0 and row[end - 1] == ' ') end -= 1;
            if (y == screen.row) end = @max(end, screen.column);
            var x: usize = 0;
            while (x < end) : (x += UnicodeWidth.charWidth(row[x])) {
                if (y == screen.row and x == screen.column) try shown.writer.writeByte('|');
                try shown.writer.print("{u}", .{row[x]});
            }
            if (y == screen.row and x == screen.column) try shown.writer.writeByte('|');
            try shown.writer.writeByte('\n');
        }
        const rows = std.mem.trimEnd(u8, shown.written(), "\n");
        try testing.expectEqualStrings(text, rows);
    }
};

fn completeWord(text: []const u8, gpa: Allocator) anyerror![]const []const u8 {
    const begun = text[Repl.wordStartBefore(text, text.len)..];
    var found: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ "show", "select", "seal", "k가", "k각" }) |word| {
        if (!std.ascii.startsWithIgnoreCase(word, begun)) continue;
        try found.append(gpa, try gpa.dupe(u8, word));
    }
    return found.toOwnedSlice(gpa);
}

/// Types each text, and expects what stands behind it on a terminal of 10 columns.
fn expectShown(steps: []const [2][]const u8) !void {
    var repl: Repl = try .init(testing.allocator, testing.io, .{
        .continuation_prompt = ". ",
        .validator = validate,
        .completer = completeWord,
    });
    defer repl.deinit();
    repl.columns = 10;
    try repl.history.add("short");
    try repl.history.add("a long one\nof two lines;");
    var screen: Screen = .{ .columns = 10 };
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try repl.printPrompt(&out.writer);
    for (steps) |step| {
        const bytes, const expected = step;
        _ = try typeInto(&repl, bytes, &out.writer);
        try screen.show(out.written());
        out.clearRetainingCapacity();
        try screen.expect(expected);
    }
}

test "a text of several lines is shown once" {
    try expectShown(&.{
        .{ "ab\r", "> ab\n. |" },
        .{ "cd", "> ab\n. cd|" },
        // To the end of the first line, and a character there.
        .{ "\x1b[D\x1b[D\x1b[D", "> ab|\n. cd" },
        .{ "x", "> abx|\n. cd" },
        .{ "\x1b[H", "> |abx\n. cd" },
        .{ "\x1b[F", "> abx\n. cd|" },
        // Two lines become one.
        .{ "\x1b[D\x1b[D\x7f", "> abx|cd" },
        .{ "\r", "> abx\n. |cd" },
        // The end of the input is behind the text, wherever the cursor is.
        .{ "\x1b[F;\x1b[H\r", "> abx\n. cd;\n|" },
    });
}

test "the cursor goes to the other lines" {
    try expectShown(&.{
        .{ "a\rb\rc", "> a\n. b\n. c|" },
        .{ "\x1b[D\x1b[D", "> a\n. b|\n. c" },
        .{ "\x1b[C", "> a\n. b\n. |c" },
        .{ "\x1b[H", "> |a\n. b\n. c" },
    });
    // At the end of a full row, it stays on the last letter.
    try expectShown(&.{
        .{ "12345678\rx", "> 12345678\n. x|" },
        .{ "\x1b[D\x1b[D", "> 1234567|8\n. x" },
        .{ "\x7f", "> 1234567|\n. x" },
    });
}

test "a line that is longer than the terminal is shown once" {
    try expectShown(&.{
        .{ "1234567", "> 1234567|" },
        // The row is full, and the cursor is in the next one.
        .{ "8", "> 12345678\n|" },
        .{ "9", "> 12345678\n9|" },
        .{ "\x1b[D\x1b[D", "> 1234567|8\n9" },
        .{ "\x7f", "> 123456|89" },
        .{ "\x1b[F0a", "> 12345689\n0a|" },
        .{ "\x03", "> 12345689\n0a^C\n> |" },
    });
}

test "a letter of two cells does not stand in two rows" {
    try expectShown(&.{
        .{ "a가나다", "> a가나다|" },
        .{ "라", "> a가나다\n라|" },
        .{ "\x1b[D", "> a가나다\n|라" },
        .{ "\x1b[D", "> a가나|다\n라" },
        .{ "\x1b[Hb", "> b|a가나다\n라" },
    });
}

test "an older text takes the place of all rows of the newer one" {
    try expectShown(&.{
        .{ "\x1b[A", "> a long o\nne\n. of two l\nines;|" },
        .{ "\x1b[A", "> short|" },
        .{ "\x1b[B", "> a long o\nne\n. of two l\nines;|" },
        .{ "\x1b[B", "> |" },
    });
}

test "a completion takes the place of the word that was begun" {
    try expectShown(&.{
        .{ "sh\t", "> show|" },
        .{ "\t", "> show|" },
        .{ "\x15x SH\t", "> x show|" },
        // What stands behind the cursor stays there.
        .{ "\x15 y\x01sho\t", "> show| y" },
        .{ "\x15zz\t", "> zz| y" },
        .{ "\x15se\t", "> se y\nselect\nseal\n> se| y" },
    });
}

test "completions are listed when there are several" {
    try expectShown(&.{
        .{ "x se\t", "> x se\nselect\nseal\n> x se|" },
        .{ "a\t", "> x se\nselect\nseal\n> x seal|" },
    });
    // They have no more than this letter in common, though their bytes do.
    try expectShown(&.{.{ "k\t", "> k\nk가  k각\n> k|" }});
}

test "colors take no cells" {
    var repl: Repl = try .init(testing.allocator, testing.io, .{
        .prompt_style = .{ .bold = true },
        .highlighter = struct {
            fn highlight(text: []const u8, writer: *Writer) anyerror!void {
                try writer.print("\x1b[32m{s}\x1b[0m", .{text});
            }
        }.highlight,
    });
    defer repl.deinit();
    repl.columns = 10;
    var out: Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try repl.printPrompt(&out.writer);
    try testing.expectEqualStrings("\x1b[1m> \x1b[0m", out.written());
    _ = try typeInto(&repl, "1234567", &out.writer);
    out.clearRetainingCapacity();
    _ = try typeInto(&repl, "89\x01", &out.writer);
    const again = "\r\x1b[J\x1b[1m> \x1b[0m\x1b[32m";
    try testing.expectEqualStrings(
        again ++ "12345678\x1b[0m\r\n" ++ "\x1b[1A" ++ again ++ "123456789\x1b[0m" ++
            "\x1b[1A\x1b[1C",
        out.written(),
    );
    // A prompt can have its own.
    repl.config.prompt = "\x1b[1;32m>\x1b[0m ";
    try testing.expectEqual(Place{ .row = 0, .column = 2 }, repl.placeOf(0));
    try testing.expectEqual(Place{ .row = 1, .column = 1 }, repl.placeOf(9));
}

//! Interactive REPL (Read-Eval-Print Loop)
//!
//! Provides line editing, history, completion, and syntax highlighting.
//! Gracefully degrades when not running in a TTY (pipe mode).
//!
//! Features:
//! - Line editing: cursor movement, word jump, kill line
//! - History: up/down navigation, persistent file support
//! - Tab completion: user callback, and a list if there are several
//! - Syntax highlighting: real-time via user callback
//! - Multi-line input: validator callback support
//! - Signal handling: Ctrl+C clears, Ctrl+D exits
//! - Pipe mode: automatic fallback for non-TTY

const std = @import("std");
const builtin = @import("builtin");
const term = @import("term.zig");
const color = @import("color.zig");
const input = @import("tui/input.zig");
const KeyEvent = @import("tui/tui.zig").KeyEvent;
const unicode = @import("unicode.zig");
const UnicodeWidth = unicode.UnicodeWidth;
const Allocator = std.mem.Allocator;

const paste_start = "\x1b[200~";
const paste_end = "\x1b[201~";

/// Upper bound on one pipe-mode input line.
const line_bytes_max: usize = 16 * 1024 * 1024;

/// Stands in the history file for a line end within a text.
const history_line_end = 0x01;

/// Only the end of a history file is read when it is longer.
const history_file_bytes_max: usize = 10 * 1024 * 1024;

/// Others on the machine have no business with what was typed.
const history_permissions: std.Io.File.Permissions = if (builtin.os.tag == .windows)
    .default_file
else
    .fromMode(0o600);

pub const Error = error{
    EndOfStream,
    LineTooLong,
    HistoryLoadFailed,
    HistorySaveFailed,
} || Allocator.Error || term.Error || std.Io.Cancelable || std.Io.Writer.Error ||
    std.Io.File.Reader.Error;

/// Validation result for multi-line input
pub const Validation = enum {
    complete, // Line is complete, submit it
    incomplete, // Need more input, show continuation prompt
    invalid, // Syntax error, reject input
};

/// Says which words could stand at the end of `buf`. Each begins with what is there of it, in upper or
/// lower case, and takes its place. The words and their list are freed with `allocator`.
pub const Completer = *const fn (buf: []const u8, allocator: Allocator) anyerror![]const []const u8;

/// Syntax highlighting callback signature
/// Writer must be *std.Io.Writer (generic over all writers)
pub const Highlighter = *const fn (buf: []const u8, writer: *std.Io.Writer) anyerror!void;

/// Validation callback signature
pub const Validator = *const fn (buf: []const u8) Validation;

/// REPL configuration
pub const Config = struct {
    /// Prompt string (default: "> ")
    prompt: []const u8 = "> ",

    /// Continuation prompt for multi-line (default: "  ")
    continuation_prompt: []const u8 = "  ",

    /// History file path (null = no persistence)
    history_file: ?[]const u8 = null,

    /// Maximum history size (default: 1000)
    history_size: usize = 1000,

    /// Says which lines are not to be remembered, such as those with a password (null = none)
    is_secret: ?*const fn (line: []const u8) bool = null,

    /// Tab completion callback (null = no completion)
    completer: ?Completer = null,

    /// Syntax highlighting callback (null = plain text)
    highlighter: ?Highlighter = null,

    /// Input validator for multi-line (null = always complete)
    validator: ?Validator = null,

    /// Enable color output (default: auto-detect)
    color: ?bool = null,

    /// Enable bracketed paste mode (default: true)
    enable_bracketed_paste: bool = true,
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

/// REPL state
pub const Repl = struct {
    allocator: Allocator,
    /// Runtime used for TTY probing, raw-mode entry, stdin reads and history files.
    io: std.Io,
    config: Config,

    // Terminal state
    is_tty: bool,

    /// What has come from the terminal and is not used yet.
    pending: std.array_list.Managed(u8),

    /// The width of the terminal.
    columns: usize = std.math.maxInt(usize),
    /// Where its cursor is.
    place: Place = .{},

    // Line buffer
    buffer: std.array_list.Managed(u8),
    cursor: usize,

    // History
    history: std.array_list.Managed([]u8),
    history_index: ?usize,

    // Color support
    use_color: bool,
    /// Whether the environment (NO_COLOR/COLORTERM/TERM + stdout TTY) allows color;
    /// captured once at init so the environ map is never retained.
    env_color: bool,

    // Bracketed paste mode
    in_paste: bool = false,
    paste_buffer: std.array_list.Managed(u8),

    const Self = @This();

    /// Initialize REPL.
    /// `environ_map` is only read during init (color detection); it is not retained.
    /// `io` is cached for the lifetime of the REPL.
    pub fn init(
        allocator: Allocator,
        environ_map: *const std.process.Environ.Map,
        io: std.Io,
        config: Config,
    ) Error!Self {
        // Precondition: a positive history limit, otherwise every add would evict itself.
        std.debug.assert(config.history_size > 0);
        const env_color = (try color.ColorLevel.detect(environ_map, io)) != .none;

        var self = Self{
            .allocator = allocator,
            .io = io,
            .config = config,
            .is_tty = false, // Will be set on first readLine
            .pending = std.array_list.Managed(u8).init(allocator),
            .buffer = std.array_list.Managed(u8).init(allocator),
            .cursor = 0,
            .history = std.array_list.Managed([]u8).init(allocator),
            .history_index = null,
            .use_color = false, // Will be set on first readLine
            .env_color = env_color,
            .in_paste = false,
            .paste_buffer = std.array_list.Managed(u8).init(allocator),
        };

        // Load history if file specified
        if (config.history_file) |path| {
            // Non-fatal: silently continue on error (cancelation still propagates)
            self.loadHistory(path) catch |err| switch (err) {
                error.Canceled => {
                    self.deinit();
                    return error.Canceled;
                },
                else => {},
            };
        }

        return self;
    }

    /// Initialize terminal settings (called lazily on first readLine)
    fn initTerminal(self: *Self) std.Io.Cancelable!void {
        if (self.is_tty or self.use_color) return; // Already initialized

        self.is_tty = try term.isatty(self.io, std.Io.File.stdin());
        self.use_color = if (self.config.color) |explicit|
            explicit
        else
            (self.is_tty and self.env_color);
    }

    /// Cleanup resources
    pub fn deinit(self: *Self) void {
        for (self.history.items) |line| {
            self.allocator.free(line);
        }
        self.history.deinit();

        self.pending.deinit();
        self.buffer.deinit();
        self.paste_buffer.deinit();
    }

    /// Read a line of input
    /// Returns null on EOF (Ctrl+D on empty line)
    /// The error set is `anyerror` because completer/highlighter callbacks may fail with any error.
    /// Writer is used for prompts and interactive feedback (pass a std.Io.Writer.Discarding writer for no output)
    pub fn readLine(self: *Self, writer: *std.Io.Writer) anyerror!?[]const u8 {
        try self.initTerminal();

        if (self.is_tty) {
            return self.readLineInteractive(writer);
        } else {
            return self.readLinePipe(writer);
        }
    }

    /// Read line in interactive mode (TTY)
    ///
    /// The terminal is in raw mode only as long as this runs, so that the program can print and be
    /// interrupted while it works on the line.
    fn readLineInteractive(self: *Self, writer: *std.Io.Writer) anyerror!?[]const u8 {
        var raw = try term.RawMode.enter(self.io, std.Io.File.stdin().handle);
        raw.keep_input = true;
        defer raw.deinit();
        const paste: ?term.BracketedPaste = if (self.config.enable_bracketed_paste)
            term.BracketedPaste.enable(writer) catch null
        else
            null;
        defer if (paste) |mode| mode.deinit();

        // Reset state
        self.buffer.clearRetainingCapacity();
        self.cursor = 0;
        self.history_index = null;

        try self.printPrompt(writer);
        self.columns = if (term.getSize()) |size| size.cols else |_| std.math.maxInt(usize);
        var bytes: [256]u8 = undefined;
        // What was typed ahead comes first.
        while (!(self.handlePending(writer) catch |err| switch (err) {
            error.EndOfStream => return null, // Ctrl+D
            else => return err,
        })) {
            try writer.flush();
            const n = std.Io.File.stdin().readStreaming(self.io, &.{&bytes}) catch |err| switch (err) {
                // A terminal that closes fails for a short time, until a read finds the end.
                error.EndOfStream, error.InputOutput => return null,
                else => return err,
            };
            if (n == 0) return null; // EOF
            try self.pending.appendSlice(bytes[0..n]);
            // It can have changed since the last key.
            if (term.getSize()) |size| self.columns = size.cols else |_| {}
        }

        try self.remember(self.buffer.items);

        // Return owned copy
        return try self.allocator.dupe(u8, self.buffer.items);
    }

    /// Read line in pipe mode (non-TTY).
    /// Reads stdin unbuffered, one byte at a time, so no bytes past the newline are consumed.
    fn readLinePipe(self: *Self, _: anytype) Error!?[]const u8 {
        const stdin = std.Io.File.stdin();
        var byte: [1]u8 = undefined;
        var line_complete = false;

        self.buffer.clearRetainingCapacity();

        for (0..line_bytes_max) |_| {
            const n = stdin.readStreaming(self.io, &.{&byte}) catch |err| switch (err) {
                error.EndOfStream => 0,
                else => return err,
            };
            if (n == 0) {
                if (self.buffer.items.len == 0) return null;
                line_complete = true;
                break;
            }
            if (byte[0] == '\n') {
                line_complete = true;
                break;
            }
            try self.buffer.append(byte[0]);
        }
        if (!line_complete) return error.LineTooLong;

        std.debug.assert(self.buffer.items.len <= line_bytes_max);
        return try self.allocator.dupe(u8, self.buffer.items);
    }

    /// Handles the keys in `pending`. Returns true at the end of a line; the keys behind that stay
    /// there, and so does the start of a key.
    fn handlePending(self: *Self, writer: *std.Io.Writer) anyerror!bool {
        while (self.pending.items.len > 0) {
            if (self.in_paste) {
                if (!try self.takePaste(writer)) return false;
                continue;
            }
            const bytes = self.pending.items;
            const decoded = input.decode(bytes) orelse return false;
            self.in_paste = std.mem.eql(u8, bytes[0..decoded.length], paste_start);
            self.pending.replaceRangeAssumeCapacity(0, decoded.length, "");
            const event = decoded.event orelse continue;
            if (event == .key and try self.handleKey(event.key, writer)) return true;
        }
        return false;
    }

    /// Takes the text of a paste as it is. Returns false when its end is still to come.
    fn takePaste(self: *Self, writer: *std.Io.Writer) !bool {
        const bytes = self.pending.items;
        const end = std.mem.find(u8, bytes, paste_end) orelse {
            // The mark of the end can come in two parts.
            const whole = bytes.len -| (paste_end.len - 1);
            try self.paste_buffer.appendSlice(bytes[0..whole]);
            self.pending.replaceRangeAssumeCapacity(0, whole, "");
            return false;
        };
        try self.paste_buffer.appendSlice(bytes[0..end]);
        self.pending.replaceRangeAssumeCapacity(0, end + paste_end.len, "");
        self.in_paste = false;
        defer self.paste_buffer.clearRetainingCapacity();
        // Terminals send the end of a line as the key for it.
        std.mem.replaceScalar(u8, self.paste_buffer.items, '\r', '\n');
        try self.insert(self.paste_buffer.items, writer);
        return true;
    }

    /// Handle a key press
    /// Returns true if line is complete
    fn handleKey(self: *Self, key: KeyEvent, writer: *std.Io.Writer) anyerror!bool {
        const text = self.buffer.items;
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

    fn handleControl(self: *Self, char: u21, writer: *std.Io.Writer) !void {
        const text = self.buffer.items;
        switch (char) {
            'a' => try self.moveTo(0, writer),
            'b' => try self.moveTo(before(text, self.cursor), writer),
            'c' => {
                try self.moveTo(text.len, writer);
                self.buffer.clearRetainingCapacity();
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
    fn endLine(self: *Self, writer: *std.Io.Writer) !bool {
        const validation: Validation = if (self.config.validator) |validator|
            validator(self.buffer.items)
        else
            .complete;
        switch (validation) {
            .complete => {
                try self.moveTo(self.buffer.items.len, writer);
                try writer.writeAll("\r\n");
                return true;
            },
            .incomplete => try self.insert("\n", writer),
            .invalid => {
                try self.moveTo(self.buffer.items.len, writer);
                try writer.writeAll("\r\n");
                self.buffer.clearRetainingCapacity();
                self.cursor = 0;
                try self.printPrompt(writer);
            },
        }
        return false;
    }

    /// Tab: writes what all completions begin with, or lists them if that is there already.
    fn complete(self: *Self, writer: *std.Io.Writer) !void {
        const completer = self.config.completer orelse return;
        const completions = try completer(self.buffer.items[0..self.cursor], self.allocator);
        defer {
            for (completions) |c| {
                self.allocator.free(c);
            }
            self.allocator.free(completions);
        }
        const common = findCommonPrefix(completions);
        const text = self.buffer.items[0..self.cursor];
        const begun = for (0..text.len) |start| {
            if (std.ascii.startsWithIgnoreCase(common, text[start..])) break text.len - start;
        } else 0;
        if (begun < common.len) {
            try self.buffer.replaceRange(text.len - begun, begun, common);
            self.cursor += common.len - begun;
            try self.redraw(writer);
        } else if (completions.len > 1) {
            try self.list(completions, writer);
        }
    }

    /// Shows the words under the text, and the text again under them.
    fn list(self: *Self, words: []const []const u8, writer: *std.Io.Writer) !void {
        var width: usize = 0;
        for (words) |word| width = @max(width, UnicodeWidth.textWidth(word) + 2);
        const row_len = @max(1, (self.columns +| 2) / width);
        const cursor = self.cursor;
        try self.moveTo(self.buffer.items.len, writer);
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

    fn insert(self: *Self, text: []const u8, writer: *std.Io.Writer) !void {
        try self.buffer.insertSlice(self.cursor, text);
        self.cursor += text.len;
        try self.redraw(writer);
    }

    fn remove(self: *Self, start: usize, end: usize, writer: *std.Io.Writer) !void {
        if (start == end) return;
        self.buffer.replaceRangeAssumeCapacity(start, end - start, "");
        self.cursor = start;
        try self.redraw(writer);
    }

    fn moveTo(self: *Self, index: usize, writer: *std.Io.Writer) !void {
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
    fn placeOf(self: *const Self, index: usize) Place {
        var place: Place = .{};
        place.advance(self.config.prompt, self.columns, "");
        const text = self.buffer.items;
        place.advance(text[0..index], self.columns, self.config.continuation_prompt);
        const char = if (index < text.len) unicode.decode(text[index..]).char else ' ';
        if (UnicodeWidth.charWidth(char) <= self.columns -| place.column) return place;
        // A line end has no cell behind a full row.
        if (char == '\n') return .{ .row = place.row, .column = self.columns - 1 };
        return .{ .row = place.row + 1 };
    }

    fn showOlder(self: *Self, writer: *std.Io.Writer) !void {
        const index = self.history_index orelse self.history.items.len;
        if (index == 0) return;
        self.history_index = index - 1;
        try self.show(self.history.items[index - 1], writer);
    }

    fn showNewer(self: *Self, writer: *std.Io.Writer) !void {
        const index = self.history_index orelse return;
        const is_last = index + 1 == self.history.items.len;
        self.history_index = if (is_last) null else index + 1;
        try self.show(if (is_last) "" else self.history.items[index + 1], writer);
    }

    fn show(self: *Self, line: []const u8, writer: *std.Io.Writer) !void {
        self.buffer.clearRetainingCapacity();
        try self.buffer.appendSlice(line);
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

    /// Print prompt
    fn printPrompt(self: *Self, writer: *std.Io.Writer) !void {
        self.place = .{};
        self.place.advance(self.config.prompt, self.columns, "");
        if (self.use_color) {
            const style = color.Style{ .fg = .{ .basic = .cyan }, .attrs = .{ .bold = true } };
            try style.write(writer);
            try writer.writeAll(self.config.prompt);
            try color.Style.reset(writer);
        } else {
            try writer.writeAll(self.config.prompt);
        }
    }

    /// Draws the prompt and the text over what is there of them.
    fn redraw(self: *Self, writer: *std.Io.Writer) !void {
        if (self.place.row > 0) try writer.print("\x1b[{d}A", .{self.place.row});
        try writer.writeAll("\r\x1b[J");
        try self.printPrompt(writer);
        const text = self.buffer.items;
        if (self.config.highlighter) |highlight| {
            var highlighted: std.Io.Writer.Allocating = .init(self.allocator);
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
    fn writeText(self: *const Self, text: []const u8, writer: *std.Io.Writer) !void {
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

    /// Find the start of the word before the given cursor position
    /// Skip trailing whitespace backward, then skip non-whitespace backward
    fn wordStartBefore(buf: []const u8, from: usize) usize {
        var pos = from;
        while (pos > 0 and std.ascii.isWhitespace(buf[pos - 1])) pos -= 1;
        while (pos > 0 and !std.ascii.isWhitespace(buf[pos - 1])) pos -= 1;
        return pos;
    }

    /// Find the end of the word after the given cursor position
    /// Skip leading whitespace forward, then skip non-whitespace forward
    fn wordEndAfter(buf: []const u8, from: usize) usize {
        var pos = from;
        while (pos < buf.len and std.ascii.isWhitespace(buf[pos])) pos += 1;
        while (pos < buf.len and !std.ascii.isWhitespace(buf[pos])) pos += 1;
        return pos;
    }

    /// Find common prefix among completion strings
    fn findCommonPrefix(completions: []const []const u8) []const u8 {
        if (completions.len == 0) return "";
        if (completions.len == 1) return completions[0];

        var prefix_len: usize = 0;
        const first = completions[0];

        outer: while (prefix_len < first.len) {
            const char = first[prefix_len];
            for (completions[1..]) |completion| {
                if (prefix_len >= completion.len or completion[prefix_len] != char) {
                    break :outer;
                }
            }
            prefix_len += 1;
        }
        // Two letters can begin with the same bytes.
        while (prefix_len < first.len and first[prefix_len] & 0xc0 == 0x80) prefix_len -= 1;
        return first[0..prefix_len];
    }

    /// Keeps a line for this program and the ones after it.
    fn remember(self: *Self, line: []const u8) !void {
        if (line.len == 0) return;
        if (self.config.is_secret) |is_secret| if (is_secret(line)) return;
        if (self.history.getLastOrNull()) |last| if (std.mem.eql(u8, last, line)) return;
        try self.addHistory(line);
        const path = self.config.history_file orelse return;
        self.appendHistory(path, line) catch |err| switch (err) {
            error.Canceled, error.OutOfMemory => return err,
            else => {}, // The line is there as long as this program runs
        };
    }

    fn addHistory(self: *Self, line: []const u8) !void {

        // Trim history if too large
        if (self.history.items.len >= self.config.history_size) {
            const old = self.history.orderedRemove(0);
            self.allocator.free(old);
        }

        // Add new entry
        const owned = try self.allocator.dupe(u8, line);
        errdefer self.allocator.free(owned);
        try self.history.append(owned);
    }

    /// Reads what this program and others have kept.
    fn loadHistory(self: *Self, path: []const u8) !void {
        std.debug.assert(path.len > 0);
        const file = std.Io.Dir.cwd().openFile(self.io, path, .{}) catch |err| switch (err) {
            error.FileNotFound => return, // OK, no history yet
            else => return err,
        };
        defer file.close(self.io);
        const text = try self.readEnd(file);
        defer self.allocator.free(text);
        const kept = lastLines(text, self.config.history_size);
        var lines = std.mem.tokenizeScalar(u8, kept, '\n');
        while (lines.next()) |line| {
            try self.addHistory(line);
            std.mem.replaceScalar(u8, self.history.getLast(), history_line_end, '\n');
        }
        if (kept.len < text.len / 2) try self.shortenHistory(path);
    }

    fn readEnd(self: *Self, file: std.Io.File) ![]u8 {
        const length = try file.length(self.io);
        const text = try self.allocator.alloc(u8, @min(length, history_file_bytes_max));
        errdefer self.allocator.free(text);
        const read = try file.readPositionalAll(self.io, text, length - text.len);
        // It is shorter now if another program has just shortened it.
        return if (read == text.len) text else self.allocator.realloc(text, read);
    }

    fn lastLines(text: []const u8, count: usize) []const u8 {
        var start = text.len;
        for (0..count + 1) |_| {
            start = std.mem.findScalarLast(u8, text[0..start], '\n') orelse return text;
        }
        return text[start + 1 ..];
    }

    /// Opens the file for one program at a time.
    fn lockHistory(self: *Self, path: []const u8) !std.Io.File {
        return std.Io.Dir.cwd().createFile(self.io, path, .{
            .read = true,
            .truncate = false,
            .lock = .exclusive,
            .permissions = history_permissions,
        });
    }

    fn appendHistory(self: *Self, path: []const u8, text: []const u8) !void {
        const line = try std.mem.concat(self.allocator, u8, &.{ text, "\n" });
        defer self.allocator.free(line);
        std.mem.replaceScalar(u8, line[0..text.len], '\n', history_line_end);
        const file = try self.lockHistory(path);
        defer file.close(self.io);
        try file.writePositionalAll(self.io, line, try file.length(self.io));
    }

    /// Leaves only the lines in the file that the next program would read.
    fn shortenHistory(self: *Self, path: []const u8) !void {
        const file = try self.lockHistory(path);
        defer file.close(self.io);
        const text = try self.readEnd(file);
        defer self.allocator.free(text);
        const kept = lastLines(text, self.config.history_size);
        // They are less than half of the file, so they are still there if this stops in between.
        if (kept.len >= text.len / 2) return;
        try file.writePositionalAll(self.io, kept, 0);
        try file.setLength(self.io, kept.len);
    }
};

/// Test helper: build a Repl over an empty environment and `std.testing.io`.
fn testRepl(allocator: Allocator, config: Config) Error!Repl {
    var environ_map = std.process.Environ.Map.init(allocator);
    defer environ_map.deinit();

    return Repl.init(allocator, &environ_map, std.testing.io, config);
}

/// Test helper: handles what a terminal sends.
fn typeInto(repl: *Repl, bytes: []const u8, writer: *std.Io.Writer) !bool {
    try repl.pending.appendSlice(bytes);
    return repl.handlePending(writer);
}

// Tests

test "Repl.init and deinit" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    try std.testing.expect(repl.buffer.items.len == 0);
    try std.testing.expect(repl.cursor == 0);
    try std.testing.expect(repl.history.items.len == 0);
}

test "Repl.addHistory" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{ .history_size = 3 });
    defer repl.deinit();

    try repl.addHistory("first");
    try repl.addHistory("second");
    try repl.addHistory("third");

    try std.testing.expectEqual(3, repl.history.items.len);
    try std.testing.expectEqualStrings("first", repl.history.items[0]);

    // Should trim when over limit
    try repl.addHistory("fourth");
    try std.testing.expectEqual(3, repl.history.items.len);
    try std.testing.expectEqualStrings("second", repl.history.items[0]);
}

test "Repl.findCommonPrefix empty" {
    const completions = [_][]const u8{};
    const prefix = Repl.findCommonPrefix(&completions);
    try std.testing.expectEqualStrings("", prefix);
}

test "Repl.findCommonPrefix single" {
    const completions = [_][]const u8{"hello"};
    const prefix = Repl.findCommonPrefix(&completions);
    try std.testing.expectEqualStrings("hello", prefix);
}

test "Repl.findCommonPrefix multiple with common" {
    const completions = [_][]const u8{ "hello", "help", "helicopter" };
    const prefix = Repl.findCommonPrefix(&completions);
    try std.testing.expectEqualStrings("hel", prefix);
}

test "Repl.findCommonPrefix multiple no common" {
    const completions = [_][]const u8{ "foo", "bar", "baz" };
    const prefix = Repl.findCommonPrefix(&completions);
    try std.testing.expectEqualStrings("", prefix);
}

test "Repl.findCommonPrefix identical" {
    const completions = [_][]const u8{ "test", "test", "test" };
    const prefix = Repl.findCommonPrefix(&completions);
    try std.testing.expectEqualStrings("test", prefix);
}

test "Repl pipe mode" {
    const allocator = std.testing.allocator;

    // Create a fake stdin
    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    // Force pipe mode
    repl.is_tty = false;

    try std.testing.expect(!repl.is_tty);
}

test "Validation enum" {
    const v1: Validation = .complete;
    const v2: Validation = .incomplete;
    const v3: Validation = .invalid;

    try std.testing.expect(v1 == .complete);
    try std.testing.expect(v2 == .incomplete);
    try std.testing.expect(v3 == .invalid);
}

test "init with missing history file does not error" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{ .history_file = "/nonexistent/history.txt" });
    defer repl.deinit();

    // Repl should still be valid even if history file doesn't exist
    try std.testing.expectEqual(0, repl.history.items.len);
}

test "addHistory enforces max size limit" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{ .history_size = 2 });
    defer repl.deinit();

    // Add beyond limit
    try repl.addHistory("first");
    try repl.addHistory("second");
    try repl.addHistory("third");

    // Should trim oldest (first)
    try std.testing.expectEqual(2, repl.history.items.len);
    try std.testing.expectEqualStrings("second", repl.history.items[0]);
    try std.testing.expectEqualStrings("third", repl.history.items[1]);

    try repl.addHistory("fourth");
    try std.testing.expectEqual(2, repl.history.items.len);
    try std.testing.expectEqualStrings("third", repl.history.items[0]);
    try std.testing.expectEqualStrings("fourth", repl.history.items[1]);
}

test "a line that comes twice in a row is kept once" {
    var repl = try testRepl(std.testing.allocator, .{});
    defer repl.deinit();
    for ([_][]const u8{ "one", "one", "two", "one" }) |line| try repl.remember(line);
    try std.testing.expectEqual(3, repl.history.items.len);
    try std.testing.expectEqualStrings("one", repl.history.items[2]);
}

test "findCommonPrefix with different first char has no prefix" {
    const completions = [_][]const u8{ "apple", "banana", "cherry" };
    const prefix = Repl.findCommonPrefix(&completions);
    try std.testing.expectEqualStrings("", prefix);
}

test "addHistory with empty line is rejected" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    try repl.addHistory("");
    // Empty lines should still be added (readLineInteractive filters at line 189 with `if (self.buffer.items.len > 0)`)
    try std.testing.expectEqual(1, repl.history.items.len);
}

test "addHistory respects history_size boundary" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{ .history_size = 3 });
    defer repl.deinit();

    try repl.addHistory("a");
    try repl.addHistory("b");
    try repl.addHistory("c");
    try std.testing.expectEqual(3, repl.history.items.len);

    // Adding 4th should trigger trim at line 426 (orderedRemove(0))
    try repl.addHistory("d");
    try std.testing.expectEqual(3, repl.history.items.len);
    try std.testing.expectEqualStrings("b", repl.history.items[0]); // "a" was removed
    try std.testing.expectEqualStrings("d", repl.history.items[2]); // "d" was added
}

test "Repl.buffer starts empty" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    try std.testing.expectEqual(0, repl.buffer.items.len);
    try std.testing.expectEqual(0, repl.cursor);
}

// ============================================================================
// Bracketed Paste Tests
// ============================================================================

test "Config default: enable_bracketed_paste is true" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    // New Config field: enable_bracketed_paste should default to true
    try std.testing.expect(repl.config.enable_bracketed_paste);
}

test "single-chunk paste with embedded newline" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    // Use a null writer since we don't care about output
    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Call handleKey with a complete single-chunk paste containing a newline
    const complete = try typeInto(&repl, "\x1b[200~line1\nline2\x1b[201~", writer);

    // Should return false (line not complete)
    try std.testing.expect(!complete);

    // Buffer should contain the pasted content with newline preserved as literal byte
    try std.testing.expectEqualStrings("line1\nline2", repl.buffer.items);

    // Cursor should be at end of inserted content
    try std.testing.expectEqual(@as(usize, 11), repl.cursor);

    // Should no longer be in paste mode
    try std.testing.expect(!repl.in_paste);
}

test "multi-chunk paste simulating large paste split across read() calls" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // First chunk: start marker + partial content, no end marker
    const complete1 = try typeInto(&repl, "\x1b[200~hello ", writer);
    try std.testing.expect(!complete1);
    try std.testing.expect(repl.in_paste); // Should be in paste mode
    try std.testing.expectEqual(@as(usize, 0), repl.buffer.items.len); // Nothing inserted yet
    try std.testing.expect(repl.paste_buffer.items.len > 0); // Content accumulated

    // Second chunk: more content, no end marker
    const complete2 = try typeInto(&repl, "world", writer);
    try std.testing.expect(!complete2);
    try std.testing.expect(repl.in_paste); // Still in paste mode
    try std.testing.expectEqual(@as(usize, 0), repl.buffer.items.len); // Still nothing inserted

    // Third chunk: final content + end marker
    const complete3 = try typeInto(&repl, " done\x1b[201~", writer);
    try std.testing.expect(!complete3); // Still not "line complete" via Enter
    try std.testing.expect(!repl.in_paste); // Should exit paste mode
    try std.testing.expectEqualStrings("hello world done", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 16), repl.cursor);
    try std.testing.expectEqual(@as(usize, 0), repl.paste_buffer.items.len); // Cleared after flush
}

test "paste with trailing bytes after end marker in same chunk" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Paste content followed by explicit Enter keypress in the same chunk
    const complete = try typeInto(&repl, "\x1b[200~abc\x1b[201~\r", writer);

    // Should return true because the trailing \r is processed as Enter (line complete)
    try std.testing.expect(complete);

    // Buffer should contain just the pasted content
    try std.testing.expectEqualStrings("abc", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 3), repl.cursor);
}

test "cursor position after paste followed by normal character insert" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // First: paste some content
    _ = try typeInto(&repl, "\x1b[200~hello\x1b[201~", writer);
    try std.testing.expectEqualStrings("hello", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);

    // Then: insert a normal character
    _ = try typeInto(&repl, "x", writer);

    // Should be inserted at cursor position (end), buffer becomes "hellox"
    try std.testing.expectEqualStrings("hellox", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 6), repl.cursor);
}

test "empty paste is handled safely" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Empty paste: start marker immediately followed by end marker
    const complete = try typeInto(&repl, "\x1b[200~\x1b[201~", writer);

    // Should not crash, return false (not line complete)
    try std.testing.expect(!complete);

    // Buffer should be empty
    try std.testing.expectEqual(@as(usize, 0), repl.buffer.items.len);
    try std.testing.expect(!repl.in_paste);
}

test "paste inserted at mid-buffer cursor position" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    // Setup: buffer = "ab", cursor = 1 (between 'a' and 'b')
    try repl.buffer.appendSlice("ab");
    repl.cursor = 1;

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Paste "XY" at cursor position 1
    _ = try typeInto(&repl, "\x1b[200~XY\x1b[201~", writer);

    // Result should be "aXYb" (pasted at cursor, not appended)
    try std.testing.expectEqualStrings("aXYb", repl.buffer.items);

    // Cursor should be at position 3 (after "XY")
    try std.testing.expectEqual(@as(usize, 3), repl.cursor);
}

test "Repl.deinit() safely handles unflushed paste content" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Simulate interrupted paste: only start marker + content, no end marker
    _ = try typeInto(&repl, "\x1b[200~partial paste data", writer);

    // Should be in paste mode with leftover data in paste_buffer
    try std.testing.expect(repl.in_paste);
    try std.testing.expect(repl.paste_buffer.items.len > 0);

    // Now deinit() is called (via defer in the outer test block)
    // This should not crash or leak - paste_buffer.deinit() is called
    // Test passes if no leak is detected by std.testing.allocator
}

test "paste mode flag is initialized to false" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    // in_paste should be false initially
    try std.testing.expect(!repl.in_paste);
}

test "paste_buffer accumulates content across multiple chunks" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // First chunk: start + "chunk1"
    _ = try typeInto(&repl, "\x1b[200~chunk1", writer);
    try std.testing.expect(repl.in_paste);
    const size_after_first = repl.paste_buffer.items.len;
    try std.testing.expect(size_after_first > 0);

    // Second chunk: "chunk2" (no markers)
    _ = try typeInto(&repl, "chunk2", writer);
    try std.testing.expect(repl.in_paste);
    const size_after_second = repl.paste_buffer.items.len;

    // Buffer should have grown
    try std.testing.expect(size_after_second > size_after_first);

    // Third chunk: "chunk3" + end marker
    _ = try typeInto(&repl, "chunk3\x1b[201~", writer);
    try std.testing.expect(!repl.in_paste);

    // Final buffer should contain all chunks
    try std.testing.expectEqualStrings("chunk1chunk2chunk3", repl.buffer.items);
}

test "paste_buffer is cleared after flushing to buffer" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Multi-chunk paste
    _ = try typeInto(&repl, "\x1b[200~some more data", writer);
    try std.testing.expect(repl.paste_buffer.items.len > 0);

    // Flush by sending end marker
    _ = try typeInto(&repl, " more\x1b[201~", writer);

    // After flush, paste_buffer should be cleared
    try std.testing.expectEqual(@as(usize, 0), repl.paste_buffer.items.len);
}

test "non-paste input is handled normally when not in paste mode" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Normal character input (not a paste)
    _ = try typeInto(&repl, "a", writer);

    // Should be inserted normally
    try std.testing.expectEqualStrings("a", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 1), repl.cursor);
    try std.testing.expect(!repl.in_paste);
}

test "paste with special escape sequences in content" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Paste containing arrow key escape sequences as literal text
    const paste_content = "\x1b[A\x1b[B\x1b[C";
    const key_input = "\x1b[200~" ++ paste_content ++ "\x1b[201~";
    _ = try typeInto(&repl, key_input, writer);

    // Escape sequences should be preserved as literal bytes, not interpreted as keys
    try std.testing.expectEqualStrings(paste_content, repl.buffer.items);
}

test "paste can be enabled or disabled via config" {
    const allocator = std.testing.allocator;

    // Init with enable_bracketed_paste = false
    var repl = try testRepl(allocator, .{ .enable_bracketed_paste = false });
    defer repl.deinit();

    // Config should reflect the setting
    try std.testing.expect(!repl.config.enable_bracketed_paste);
}

test "multiple consecutive pastes in sequence" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // First paste
    _ = try typeInto(&repl, "\x1b[200~first\x1b[201~", writer);
    try std.testing.expectEqualStrings("first", repl.buffer.items);

    // Clear for second paste
    repl.buffer.clearRetainingCapacity();
    repl.cursor = 0;

    // Second paste
    _ = try typeInto(&repl, "\x1b[200~second\x1b[201~", writer);
    try std.testing.expectEqualStrings("second", repl.buffer.items);
}

// ============================================================================
// Ctrl+U, Ctrl+K, Ctrl+W Kill-Line Operations Tests
// ============================================================================

test "the cursor goes over whole characters, and as many cells as they take" {
    const allocator = std.testing.allocator;
    var repl = try testRepl(allocator, .{ .prompt = "" });
    defer repl.deinit();
    var out: std.Io.Writer.Allocating = .init(allocator);
    defer out.deinit();
    const writer = &out.writer;

    // The last letter has its accent as a character of its own.
    _ = try typeInto(&repl, "a한e\u{301}", writer);
    try std.testing.expectEqual(repl.buffer.items.len, repl.cursor);
    out.clearRetainingCapacity();
    // Left twice, to the start, right twice, and to the end of the word.
    _ = try typeInto(&repl, "\x1b[D\x1b[D\x1b[H\x1b[C\x1b[C\x1bf", writer);
    try std.testing.expectEqualStrings("\x1b[1D\x1b[2D\x1b[1D\x1b[1C\x1b[2C\x1b[1C", out.written());
    out.clearRetainingCapacity();
    _ = try typeInto(&repl, "\x7f", writer);
    try std.testing.expectEqualStrings("a한", repl.buffer.items);
    // Behind the cursor stands a letter of two cells.
    _ = try typeInto(&repl, "\x1b[D", writer);
    out.clearRetainingCapacity();
    _ = try typeInto(&repl, "x", writer);
    try std.testing.expectEqualStrings("\r\x1b[Jax한\x1b[2D", out.written());
}

test "keys behind the end of a line wait for the next one" {
    const allocator = std.testing.allocator;
    var repl = try testRepl(allocator, .{});
    defer repl.deinit();
    var discarding: std.Io.Writer.Discarding = .init(&.{});
    try std.testing.expect(try typeInto(&repl, "one\rtwo\x1b", &discarding.writer));
    try std.testing.expectEqualStrings("one", repl.buffer.items);
    try std.testing.expectEqualStrings("two\x1b", repl.pending.items);
}

test "a paste comes in pieces, and with the line ends of a terminal" {
    const allocator = std.testing.allocator;
    var repl = try testRepl(allocator, .{});
    defer repl.deinit();
    var discarding: std.Io.Writer.Discarding = .init(&.{});
    for ("\x1b[200~a\r한\x1b[201~b") |*byte| {
        _ = try typeInto(&repl, byte[0..1], &discarding.writer);
    }
    try std.testing.expectEqualStrings("a\n한b", repl.buffer.items);
}

test "Ctrl+U kills from line start to cursor" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello world", cursor = 8 (after "hello wo")
    try repl.buffer.appendSlice("hello world");
    repl.cursor = 8;

    // Send Ctrl+U (byte 21 = 0x15)
    _ = try typeInto(&repl, "\x15", writer);

    // Expected: buffer = "rld" (chars from cursor to end), cursor = 0
    try std.testing.expectEqualStrings("rld", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Ctrl+U at cursor position 0 is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello", cursor = 0
    try repl.buffer.appendSlice("hello");
    repl.cursor = 0;

    // Send Ctrl+U
    _ = try typeInto(&repl, "\x15", writer);

    // Expected: buffer unchanged, cursor unchanged (nothing to delete)
    try std.testing.expectEqualStrings("hello", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Ctrl+U at end of buffer kills entire line" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello world", cursor = 11 (at end)
    try repl.buffer.appendSlice("hello world");
    repl.cursor = 11;

    // Send Ctrl+U
    _ = try typeInto(&repl, "\x15", writer);

    // Expected: buffer = "" (all deleted), cursor = 0
    try std.testing.expectEqualStrings("", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Ctrl+K kills from cursor to end of line" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello world", cursor = 6 (after "hello ")
    try repl.buffer.appendSlice("hello world");
    repl.cursor = 6;

    // Send Ctrl+K (byte 11 = 0x0B)
    _ = try typeInto(&repl, "\x0b", writer);

    // Expected: buffer = "hello " (everything from cursor onward deleted), cursor unchanged
    try std.testing.expectEqualStrings("hello ", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 6), repl.cursor);
}

test "Ctrl+K at cursor position 0 kills entire buffer" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello world", cursor = 0
    try repl.buffer.appendSlice("hello world");
    repl.cursor = 0;

    // Send Ctrl+K
    _ = try typeInto(&repl, "\x0b", writer);

    // Expected: buffer = "" (all deleted), cursor = 0
    try std.testing.expectEqualStrings("", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Ctrl+K at end of buffer is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello", cursor = 5 (at end)
    try repl.buffer.appendSlice("hello");
    repl.cursor = 5;

    // Send Ctrl+K
    _ = try typeInto(&repl, "\x0b", writer);

    // Expected: buffer unchanged (nothing to delete), cursor unchanged
    try std.testing.expectEqualStrings("hello", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);
}

test "Ctrl+W kills word backward, skipping trailing whitespace" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar  " (two spaces at end), cursor = 9 (at end)
    try repl.buffer.appendSlice("foo bar  ");
    repl.cursor = 9;

    // Send Ctrl+W (byte 23 = 0x17)
    _ = try typeInto(&repl, "\x17", writer);

    // Expected: buffer = "foo " (word "bar" and trailing spaces deleted), cursor = 4
    try std.testing.expectEqualStrings("foo ", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 4), repl.cursor);
}

test "Ctrl+W at start of buffer is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello", cursor = 0
    try repl.buffer.appendSlice("hello");
    repl.cursor = 0;

    // Send Ctrl+W
    _ = try typeInto(&repl, "\x17", writer);

    // Expected: buffer unchanged, cursor unchanged
    try std.testing.expectEqualStrings("hello", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Ctrl+W with single word deletes entire word from cursor" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello", cursor = 5 (at end)
    try repl.buffer.appendSlice("hello");
    repl.cursor = 5;

    // Send Ctrl+W
    _ = try typeInto(&repl, "\x17", writer);

    // Expected: buffer = "" (entire word deleted), cursor = 0
    try std.testing.expectEqualStrings("", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Ctrl+W with cursor in middle of word deletes to word start" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar baz", cursor = 9 (in middle of "baz", at 'a')
    // Canonical algorithm: skip whitespace backward, then skip non-whitespace backward
    // From cursor=9: no whitespace at position 8, skip 'b' backward to position 8
    try repl.buffer.appendSlice("foo bar baz");
    repl.cursor = 9;

    // Send Ctrl+W
    _ = try typeInto(&repl, "\x17", writer);

    // Expected: buffer = "foo bar az" (delete 'b'), cursor = 8
    try std.testing.expectEqualStrings("foo bar az", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 8), repl.cursor);
}

test "Ctrl+W on empty buffer is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: empty buffer, cursor = 0
    // (no need to appendSlice)

    // Send Ctrl+W
    _ = try typeInto(&repl, "\x17", writer);

    // Expected: no crash, buffer and cursor unchanged
    try std.testing.expectEqualStrings("", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

// ============================================================================
// Alt+B and Alt+F Word-Jump Operations Tests
// ============================================================================

test "Alt+B from a word boundary moves to start of previous word" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar baz", cursor = 8 (at word boundary, start of "baz")
    // From cursor=8: skip whitespace backward at position 7, then skip non-whitespace positions 6,5,4
    try repl.buffer.appendSlice("foo bar baz");
    repl.cursor = 8;

    // Send Alt+B (2-byte sequence: ESC + 'b' = 0x1b followed by 'b')
    _ = try typeInto(&repl, "\x1bb", writer);

    // Expected: cursor moves back to start of "bar" at position 4
    try std.testing.expectEqual(@as(usize, 4), repl.cursor);
}

test "Alt+B at start of buffer is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar", cursor = 0
    try repl.buffer.appendSlice("foo bar");
    repl.cursor = 0;

    // Send Alt+B
    _ = try typeInto(&repl, "\x1bb", writer);

    // Expected: cursor unchanged (nowhere to go)
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Alt+B from middle of word moves to start of that word" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar baz", cursor = 9 (in middle of "baz", at 'a')
    // Canonical algorithm: skip whitespace backward, then skip non-whitespace backward
    // From cursor=9: no whitespace at position 8, skip 'b' backward to position 8
    try repl.buffer.appendSlice("foo bar baz");
    repl.cursor = 9;

    // Send Alt+B
    _ = try typeInto(&repl, "\x1bb", writer);

    // Expected: cursor moves to start of current word "baz" at position 8
    try std.testing.expectEqual(@as(usize, 8), repl.cursor);
}

test "Alt+B on empty buffer is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: empty buffer, cursor = 0

    // Send Alt+B
    _ = try typeInto(&repl, "\x1bb", writer);

    // Expected: no crash, cursor unchanged
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "Alt+F moves cursor forward to end of next word" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar baz", cursor = 0 (before 'f')
    try repl.buffer.appendSlice("foo bar baz");
    repl.cursor = 0;

    // Send Alt+F (2-byte sequence: ESC + 'f' = 0x1b followed by 'f')
    _ = try typeInto(&repl, "\x1bf", writer);

    // Expected: cursor moves to end of "foo" at position 3
    try std.testing.expectEqual(@as(usize, 3), repl.cursor);
}

test "Alt+F at end of buffer is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "hello", cursor = 5 (at end)
    try repl.buffer.appendSlice("hello");
    repl.cursor = 5;

    // Send Alt+F
    _ = try typeInto(&repl, "\x1bf", writer);

    // Expected: cursor unchanged (nowhere to go)
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);
}

test "Alt+F from middle of word moves to end of current word" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar baz", cursor = 1 (in "foo", at 'o')
    try repl.buffer.appendSlice("foo bar baz");
    repl.cursor = 1;

    // Send Alt+F
    _ = try typeInto(&repl, "\x1bf", writer);

    // Expected: cursor moves to end of "foo" at position 3
    try std.testing.expectEqual(@as(usize, 3), repl.cursor);
}

test "Alt+F from whitespace skips to end of next word" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: buffer = "foo bar baz", cursor = 4 (after "foo ", at 'b' in "bar")
    try repl.buffer.appendSlice("foo bar baz");
    repl.cursor = 4;

    // From position 4, skip whitespace forward: buffer[3]=' ', skip; buffer[4]='b', stop
    // Then skip non-whitespace: buffer[4]='b', buffer[5]='a', buffer[6]='r', buffer[7]=' ', stop
    // cursor = 7

    // Send Alt+F
    _ = try typeInto(&repl, "\x1bf", writer);

    // Expected: cursor moves to end of "bar" at position 7
    try std.testing.expectEqual(@as(usize, 7), repl.cursor);
}

test "Alt+F on empty buffer is a no-op" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{});
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Setup: empty buffer, cursor = 0

    // Send Alt+F
    _ = try typeInto(&repl, "\x1bf", writer);

    // Expected: no crash, cursor unchanged
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

// ============================================================================
// Multi-line Validator Tests
// ============================================================================

/// Test validator: always returns .complete
fn validatorAlwaysComplete(buf: []const u8) Validation {
    _ = buf;
    return .complete;
}

/// Test validator: returns .incomplete until buffer ends with semicolon
fn validatorIncompleteUntilSemicolon(buf: []const u8) Validation {
    if (std.mem.endsWith(u8, buf, ";")) {
        return .complete;
    }
    return .incomplete;
}

/// Test validator: returns .invalid if buffer is empty
fn validatorInvalidIfEmpty(buf: []const u8) Validation {
    if (buf.len == 0) {
        return .invalid;
    }
    return .complete;
}

test "validator callback: null validator (default) — Enter returns true immediately" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = null, // Explicitly null
    });
    defer repl.deinit();

    var buf: [256]u8 = undefined;
    var stream: std.Io.Writer = .fixed(&buf);

    // Setup: buffer = "hello", cursor = 5
    try repl.buffer.appendSlice("hello");
    repl.cursor = 5;

    // Send Enter
    const complete = try typeInto(&repl, "\r", &stream);

    // Expected: returns true (line complete), buffer unchanged
    try std.testing.expect(complete);
    try std.testing.expectEqualStrings("hello", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);
}

test "validator callback: .complete — Enter returns true, buffer unchanged" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = &validatorAlwaysComplete,
    });
    defer repl.deinit();

    var buf: [256]u8 = undefined;
    var stream: std.Io.Writer = .fixed(&buf);

    // Setup: buffer = "hello", cursor = 5
    try repl.buffer.appendSlice("hello");
    repl.cursor = 5;

    // Send Enter
    const complete = try typeInto(&repl, "\r", &stream);

    // Expected: returns true (submission), buffer unchanged
    try std.testing.expect(complete);
    try std.testing.expectEqualStrings("hello", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);
}

test "validator callback: .incomplete — Enter returns false, newline inserted, cursor advanced, continuation prompt printed" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = &validatorIncompleteUntilSemicolon,
        .continuation_prompt = "  ",
    });
    defer repl.deinit();

    var buf: [256]u8 = undefined;
    var stream: std.Io.Writer = .fixed(&buf);

    // Setup: buffer = "if x", cursor = 4 (incomplete, no semicolon)
    try repl.buffer.appendSlice("if x");
    repl.cursor = 4;

    // Send Enter
    const complete = try typeInto(&repl, "\r", &stream);

    // Expected: returns false (not complete), newline inserted at cursor, cursor advanced
    try std.testing.expect(!complete);
    try std.testing.expectEqualStrings("if x\n", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);

    // Expected: continuation prompt appears in output
    const output = stream.buffered();
    try std.testing.expect(std.mem.find(u8, output, "  ") != null);
}

test "validator callback: .incomplete at mid-buffer cursor position inserts newline correctly" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = &validatorIncompleteUntilSemicolon,
        .continuation_prompt = ".. ",
    });
    defer repl.deinit();

    var buf: [256]u8 = undefined;
    var stream: std.Io.Writer = .fixed(&buf);

    // Setup: buffer = "foo bar baz", cursor = 4 (after "foo ")
    try repl.buffer.appendSlice("foo bar baz");
    repl.cursor = 4;

    // Send Enter
    const complete = try typeInto(&repl, "\r", &stream);

    // Expected: newline inserted at cursor position 4, content after cursor preserved
    try std.testing.expect(!complete);
    try std.testing.expectEqualStrings("foo \nbar baz", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);

    // Check continuation prompt in output
    const output = stream.buffered();
    try std.testing.expect(std.mem.find(u8, output, ".. ") != null);
}

test "validator callback: .invalid — Enter returns false, buffer cleared, cursor reset, primary prompt printed" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = &validatorInvalidIfEmpty,
        .prompt = ">>> ",
    });
    defer repl.deinit();

    var buf: [256]u8 = undefined;
    var stream: std.Io.Writer = .fixed(&buf);

    // Setup: buffer is empty (validator will return .invalid)
    // cursor = 0

    // Send Enter
    const complete = try typeInto(&repl, "\r", &stream);

    // Expected: returns false, buffer remains empty (already was), cursor unchanged (already 0)
    try std.testing.expect(!complete);
    try std.testing.expectEqualStrings("", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);

    // Expected: primary prompt appears in output
    const output = stream.buffered();
    try std.testing.expect(std.mem.find(u8, output, ">>> ") != null);
}

test "validator callback: .invalid with non-empty buffer clears it" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = &validatorInvalidIfEmpty,
        .prompt = "> ",
    });
    defer repl.deinit();

    var buf: [256]u8 = undefined;
    var stream: std.Io.Writer = .fixed(&buf);

    // First, add valid content
    try repl.buffer.appendSlice("hello world");
    repl.cursor = 11;

    // Verify it's there
    try std.testing.expectEqualStrings("hello world", repl.buffer.items);

    // Send Enter (content exists, so validator returns .complete)
    const complete1 = try typeInto(&repl, "\r", &stream);
    try std.testing.expect(complete1);

    // Reset for second test: clear buffer and cursor for invalid case
    repl.buffer.clearRetainingCapacity();
    repl.cursor = 0;

    // Now send Enter with empty buffer (validator returns .invalid)
    const complete2 = try typeInto(&repl, "\r", &stream);

    // Expected: returns false, buffer cleared, cursor reset
    try std.testing.expect(!complete2);
    try std.testing.expectEqualStrings("", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 0), repl.cursor);
}

test "validator callback: multi-line accumulation over two Enter presses" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = &validatorIncompleteUntilSemicolon,
    });
    defer repl.deinit();

    var buf: [256]u8 = undefined;
    var stream: std.Io.Writer = .fixed(&buf);

    // First line: "if x" (incomplete, no semicolon)
    try repl.buffer.appendSlice("if x");
    repl.cursor = 4;

    // Send Enter (should return false, newline inserted)
    const complete1 = try typeInto(&repl, "\r", &stream);
    try std.testing.expect(!complete1);
    try std.testing.expectEqualStrings("if x\n", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 5), repl.cursor);

    // Second line: type "then y;" (appends to existing buffer + newline, ends with semicolon)
    try repl.buffer.appendSlice("then y;");
    repl.cursor = 12; // After "then y;"

    // Send Enter (should return true, validation checks full buffer "if x\nthen y;" which ends with semicolon)
    const complete2 = try typeInto(&repl, "\r", &stream);
    try std.testing.expect(complete2);
    try std.testing.expectEqualStrings("if x\nthen y;", repl.buffer.items);
}

test "validator callback: multi-line incomplete lines accumulate with preserved content" {
    const allocator = std.testing.allocator;

    var repl = try testRepl(allocator, .{
        .validator = &validatorIncompleteUntilSemicolon,
    });
    defer repl.deinit();

    var discarding: std.Io.Writer.Discarding = .init(&.{});
    const writer = &discarding.writer;

    // Simulate three lines:
    // 1. "line1" — Enter (incomplete)
    // 2. "line2" — Enter (incomplete)
    // 3. "line3;" — Enter (complete)

    // Line 1
    try repl.buffer.appendSlice("line1");
    repl.cursor = 5;
    _ = try typeInto(&repl, "\r", writer); // Returns false
    try std.testing.expectEqualStrings("line1\n", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 6), repl.cursor);

    // Line 2
    try repl.buffer.appendSlice("line2");
    repl.cursor = 11;
    _ = try typeInto(&repl, "\r", writer); // Returns false
    try std.testing.expectEqualStrings("line1\nline2\n", repl.buffer.items);
    try std.testing.expectEqual(@as(usize, 12), repl.cursor);

    // Line 3 (now ends with semicolon)
    try repl.buffer.appendSlice("line3;");
    repl.cursor = 18;
    const complete = try typeInto(&repl, "\r", writer); // Returns true
    try std.testing.expect(complete);
    try std.testing.expectEqualStrings("line1\nline2\nline3;", repl.buffer.items);
}

test "Repl declarations all compile (forces analysis of I/O paths)" {
    std.testing.refAllDecls(Repl);
    _ = &Repl.readLine;
    _ = &Repl.handleKey;
    _ = &Repl.readLineInteractive;
    _ = &Repl.readLinePipe;
}

fn expectHistory(path: []const u8, size: usize, lines: []const []const u8) !void {
    var repl = try testRepl(std.testing.allocator, .{ .history_file = path, .history_size = size });
    defer repl.deinit();
    try std.testing.expectEqual(lines.len, repl.history.items.len);
    for (lines, repl.history.items) |line, found| try std.testing.expectEqualStrings(line, found);
}

test "what one program keeps is there for the next one, also when two run at once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, ".zig-cache/tmp/{s}/history", .{tmp.sub_path});

    var one = try testRepl(std.testing.allocator, .{ .history_file = path });
    var other = try testRepl(std.testing.allocator, .{ .history_file = path });
    try one.remember("alpha");
    try other.remember("be\nta");
    try one.remember("gamma");
    try one.remember("gamma");
    // It is there before they end, because they may be stopped.
    try expectHistory(path, 1000, &.{ "alpha", "be\nta", "gamma" });
    other.deinit();
    one.deinit();
    try expectHistory(path, 1000, &.{ "alpha", "be\nta", "gamma" });
    if (builtin.os.tag != .windows) {
        // Others cannot read it.
        const stat = try tmp.dir.statFile(std.testing.io, "history", .{});
        try std.testing.expectEqual(0, stat.permissions.toMode() & 0o077);
    }
}

test "a line with a password is not kept" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, ".zig-cache/tmp/{s}/history", .{tmp.sub_path});

    var repl = try testRepl(std.testing.allocator, .{
        .history_file = path,
        .is_secret = struct {
            fn isSecret(line: []const u8) bool {
                return std.mem.startsWith(u8, line, "login ");
            }
        }.isSecret,
    });
    defer repl.deinit();
    try repl.remember("list");
    try repl.remember("login secret");
    try std.testing.expectEqual(1, repl.history.items.len);
    try expectHistory(path, 1000, &.{"list"});
}

test "a history file keeps its last lines when it is too long" {
    const gpa = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, ".zig-cache/tmp/{s}/history", .{tmp.sub_path});

    const old: [history_file_bytes_max]u8 = @splat('o');
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "history", .data = old ++ "\na\nb\nc\n" });
    try expectHistory(path, 2, &.{ "b", "c" });
    const kept = try tmp.dir.readFileAlloc(std.testing.io, "history", gpa, .unlimited);
    defer gpa.free(kept);
    try std.testing.expectEqualStrings("b\nc\n", kept);
}

/// Test helper: what a terminal shows of what it gets.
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
        var shown: std.Io.Writer.Allocating = .init(std.testing.allocator);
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
        try std.testing.expectEqualStrings(text, rows);
    }
};

fn completeWord(text: []const u8, allocator: Allocator) anyerror![]const []const u8 {
    const begun = text[Repl.wordStartBefore(text, text.len)..];
    var found: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ "show", "select", "seal", "k가", "k각" }) |word| {
        if (!std.ascii.startsWithIgnoreCase(word, begun)) continue;
        try found.append(allocator, try allocator.dupe(u8, word));
    }
    return found.toOwnedSlice(allocator);
}

/// Types each text, and expects what stands behind it on a terminal of 10 columns.
fn expectShown(steps: []const [2][]const u8) !void {
    const allocator = std.testing.allocator;
    var repl = try testRepl(allocator, .{
        .continuation_prompt = ". ",
        .validator = validatorIncompleteUntilSemicolon,
        .completer = completeWord,
    });
    defer repl.deinit();
    repl.columns = 10;
    try repl.addHistory("short");
    try repl.addHistory("a long one\nof two lines;");
    var screen: Screen = .{ .columns = 10 };
    var out: std.Io.Writer.Allocating = .init(allocator);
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

test "the colors of a prompt take no cells" {
    var repl = try testRepl(std.testing.allocator, .{ .prompt = "\x1b[1;32m>\x1b[0m " });
    defer repl.deinit();
    repl.columns = 10;
    try repl.buffer.appendSlice("123456789");
    try std.testing.expectEqual(Place{ .row = 0, .column = 2 }, repl.placeOf(0));
    try std.testing.expectEqual(Place{ .row = 1, .column = 1 }, repl.placeOf(9));
}

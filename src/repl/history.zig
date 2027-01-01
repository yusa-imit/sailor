//! The lines that were typed before, in this program and, with a file, in the ones before it.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;

/// Stands in the file for a line end within a text.
const line_end = 0x01;

/// Only the end of a longer file is read.
const file_bytes_max = 10 * 1024 * 1024;

/// Others on the machine have no business with what was typed.
const permissions: std.Io.File.Permissions = if (builtin.os.tag == .windows)
    .default_file
else
    .fromMode(0o600);

pub const History = struct {
    gpa: Allocator,
    io: std.Io,
    /// Null if nothing stays after the program.
    path: ?[]const u8,
    size_max: usize,
    /// The last one is the newest.
    lines: std.ArrayList([]u8) = .empty,

    /// Without the file, or if nobody can read it, the history begins empty.
    pub fn init(gpa: Allocator, io: std.Io, path: ?[]const u8, size_max: usize) !History {
        var self: History = .{ .gpa = gpa, .io = io, .path = path, .size_max = size_max };
        errdefer self.deinit();
        if (path) |file_path| self.load(file_path) catch |err| switch (err) {
            error.Canceled, error.OutOfMemory => |e| return e,
            else => {},
        };
        return self;
    }

    pub fn deinit(self: *History) void {
        for (self.lines.items) |line| self.gpa.free(line);
        self.lines.deinit(self.gpa);
    }

    /// Keeps a line, unless it is empty or the same as the last one.
    pub fn add(self: *History, line: []const u8) !void {
        if (line.len == 0) return;
        if (self.lines.getLastOrNull()) |last| if (std.mem.eql(u8, last, line)) return;
        try self.keep(line);
        const path = self.path orelse return;
        self.append(path, line) catch |err| switch (err) {
            error.Canceled, error.OutOfMemory => |e| return e,
            else => {}, // It is there as long as this program runs.
        };
    }

    fn keep(self: *History, line: []const u8) Allocator.Error!void {
        if (self.size_max == 0) return;
        const own = try self.gpa.dupe(u8, line);
        errdefer self.gpa.free(own);
        try self.lines.append(self.gpa, own);
        if (self.lines.items.len > self.size_max) self.gpa.free(self.lines.orderedRemove(0));
    }

    fn load(self: *History, path: []const u8) !void {
        const file = try std.Io.Dir.cwd().openFile(self.io, path, .{});
        defer file.close(self.io);
        const text = try self.readEnd(file);
        defer self.gpa.free(text);
        const kept = lastLines(text, self.size_max);
        var lines = std.mem.tokenizeScalar(u8, kept, '\n');
        while (lines.next()) |line| {
            try self.keep(line);
            std.mem.replaceScalar(u8, self.lines.getLast(), line_end, '\n');
        }
        if (kept.len < text.len / 2) try self.shorten(path);
    }

    fn readEnd(self: *History, file: std.Io.File) ![]u8 {
        const length = try file.length(self.io);
        const text = try self.gpa.alloc(u8, @min(length, file_bytes_max));
        errdefer self.gpa.free(text);
        const read = try file.readPositionalAll(self.io, text, length - text.len);
        // It is shorter now if another program has just shortened it.
        return if (read == text.len) text else self.gpa.realloc(text, read);
    }

    fn lastLines(text: []const u8, count: usize) []const u8 {
        var start = text.len;
        for (0..count + 1) |_| {
            start = std.mem.findScalarLast(u8, text[0..start], '\n') orelse return text;
        }
        return text[start + 1 ..];
    }

    /// Opens the file for one program at a time.
    fn lock(self: *History, path: []const u8) !std.Io.File {
        return std.Io.Dir.cwd().createFile(self.io, path, .{
            .read = true,
            .truncate = false,
            .lock = .exclusive,
            .permissions = permissions,
        });
    }

    fn append(self: *History, path: []const u8, text: []const u8) !void {
        const line = try std.mem.concat(self.gpa, u8, &.{ "\n", text, "\n" });
        defer self.gpa.free(line);
        std.mem.replaceScalar(u8, line[1..][0..text.len], '\n', line_end);
        const file = try self.lock(path);
        defer file.close(self.io);
        const length = try file.length(self.io);
        // The line before has no end if somebody has edited the file, or a write has stopped
        var last: [1]u8 = "\n".*;
        if (length > 0) _ = try file.readPositionalAll(self.io, &last, length - 1);
        try file.writePositionalAll(self.io, if (last[0] == '\n') line[1..] else line, length);
    }

    /// Leaves only the lines in the file that the next program would read.
    fn shorten(self: *History, path: []const u8) !void {
        const file = try self.lock(path);
        defer file.close(self.io);
        const text = try self.readEnd(file);
        defer self.gpa.free(text);
        const kept = lastLines(text, self.size_max);
        // They are less than half of the file, so they are still there if this stops in between.
        if (kept.len >= text.len / 2) return;
        try file.writePositionalAll(self.io, kept, 0);
        try file.setLength(self.io, kept.len);
    }
};

const testing = std.testing;

fn expectLines(path: ?[]const u8, size_max: usize, lines: []const []const u8) !void {
    var history: History = try .init(testing.allocator, testing.io, path, size_max);
    defer history.deinit();
    try testing.expectEqual(lines.len, history.lines.items.len);
    for (lines, history.lines.items) |line, found| try testing.expectEqualStrings(line, found);
}

test "History: only the last lines, and each once in a row" {
    const typed = [_][]const u8{ "a", "", "b", "b", "a", "c" };
    const cases = [_]struct { usize, []const u8 }{
        .{ 9, "abac" }, .{ 4, "abac" }, .{ 3, "bac" }, .{ 1, "c" }, .{ 0, "" },
    };
    for (cases) |case| {
        var history: History = try .init(testing.allocator, testing.io, null, case[0]);
        defer history.deinit();
        for (typed) |line| try history.add(line);
        const all = try std.mem.concat(testing.allocator, u8, history.lines.items);
        defer testing.allocator.free(all);
        try testing.expectEqualStrings(case[1], all);
    }
}

/// A folder for a history file, and its path from here.
const Folder = struct {
    dir: testing.TmpDir,
    path_buffer: [64]u8 = undefined,

    fn init() Folder {
        return .{ .dir = testing.tmpDir(.{}) };
    }

    fn path(self: *Folder) ![]const u8 {
        return std.mem.print(&self.path_buffer, ".zig-cache/tmp/{s}/history", .{self.dir.sub_path});
    }
};

test "History: what one program keeps is there for the next one, also when two run at once" {
    var folder: Folder = .init();
    defer folder.dir.cleanup();
    const path = try folder.path();
    try expectLines(path, 1000, &.{});

    var one: History = try .init(testing.allocator, testing.io, path, 1000);
    var other: History = try .init(testing.allocator, testing.io, path, 1000);
    try one.add("alpha");
    try other.add("be\nta");
    try one.add("gamma");
    try one.add("gamma");
    // It is there before they end, because they may be stopped.
    try expectLines(path, 1000, &.{ "alpha", "be\nta", "gamma" });
    other.deinit();
    one.deinit();
    try expectLines(path, 1000, &.{ "alpha", "be\nta", "gamma" });
    if (builtin.os.tag != .windows) {
        // Others cannot read it.
        const stat = try folder.dir.dir.statFile(testing.io, "history", .{});
        try testing.expectEqual(0, stat.permissions.toMode() & 0o077);
    }
}

test "History: a file that is too long keeps its last lines" {
    var folder: Folder = .init();
    defer folder.dir.cleanup();
    const old: [file_bytes_max]u8 = @splat('o');
    const data = old ++ "\na\nb\nc\n";
    try folder.dir.dir.writeFile(testing.io, .{ .sub_path = "history", .data = data });
    try expectLines(try folder.path(), 2, &.{ "b", "c" });
    var kept: [8]u8 = undefined;
    const found = try folder.dir.dir.readFile(testing.io, "history", &kept);
    try testing.expectEqualStrings("b\nc\n", found);
}

test "History: a line whose end is missing in the file stays a line of its own" {
    var folder: Folder = .init();
    defer folder.dir.cleanup();
    const path = try folder.path();
    // An editor has left it so, or the machine has stopped in the middle of a write
    try folder.dir.dir.writeFile(testing.io, .{ .sub_path = "history", .data = "a\nb" });
    var history: History = try .init(testing.allocator, testing.io, path, 9);
    defer history.deinit();
    try history.add("c");
    try history.add("d");
    try expectLines(path, 9, &.{ "a", "b", "c", "d" });
}

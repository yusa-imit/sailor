//! What reads from a terminal reads from a real one here: a child process gets a new terminal as its
//! stdin and stdout, and the test types into it. Only for Linux, where a new terminal takes no library.

const std = @import("std");
const builtin = @import("builtin");
const linux = std.os.linux;
const sailor = @import("sailor");

const is_linux = builtin.os.tag == .linux;

fn check(result: usize) !usize {
    if (linux.errno(result) != .SUCCESS) {
        std.log.err("{t}", .{linux.errno(result)});
        return error.SystemCall;
    }
    return result;
}

/// A terminal, a process that has it, and what that process writes beside it.
const Typist = struct {
    keyboard: linux.fd_t,
    output: linux.fd_t,
    child: linux.pid_t,
    seen: std.ArrayList(u8) = .empty,

    fn start(comptime program: fn (*std.Io.Writer) anyerror!void) !Typist {
        const master: linux.fd_t = @intCast(try check(linux.open(
            "/dev/ptmx",
            .{ .ACCMODE = .RDWR, .NOCTTY = true },
            0,
        )));
        var unlocked: c_int = 0;
        _ = try check(linux.ioctl(master, linux.T.IOCSPTLCK, @intFromPtr(&unlocked)));
        var number: c_uint = 0;
        _ = try check(linux.ioctl(master, linux.T.IOCGPTN, @intFromPtr(&number)));
        var path_buffer: [32]u8 = undefined;
        const path = try std.fmt.bufPrintSentinel(&path_buffer, "/dev/pts/{d}", .{number}, 0);
        const terminal: linux.fd_t = @intCast(try check(linux.open(
            path,
            .{ .ACCMODE = .RDWR, .NOCTTY = true },
            0,
        )));
        var pipe: [2]linux.fd_t = undefined;
        _ = try check(linux.pipe(&pipe));

        const child: linux.pid_t = @intCast(try check(linux.fork()));
        if (child == 0) {
            _ = linux.dup2(terminal, 0);
            _ = linux.dup2(terminal, 1);
            for ([_]linux.fd_t{ master, terminal, pipe[0] }) |fd| _ = linux.close(fd);
            const file: std.Io.File = .{ .handle = pipe[1], .flags = .{ .nonblocking = false } };
            // Without a buffer, so that the test sees each part at once.
            var writer = file.writerStreaming(std.testing.io, &.{});
            const out = &writer.interface;
            program(out) catch |err| out.print("{t}", .{err}) catch {};
            linux.exit_group(0);
        }
        _ = linux.close(terminal);
        _ = linux.close(pipe[1]);
        return .{ .keyboard = master, .output = pipe[0], .child = child };
    }

    fn typeKeys(self: Typist, keys: []const u8) !void {
        const count = try check(linux.write(self.keyboard, keys.ptr, keys.len));
        try std.testing.expectEqual(keys.len, count);
    }

    fn resize(self: Typist, cols: u16, rows: u16) !void {
        const size: std.posix.winsize = .{ .col = cols, .row = rows, .xpixel = 0, .ypixel = 0 };
        _ = try check(linux.ioctl(self.keyboard, linux.T.IOCSWINSZ, @intFromPtr(&size)));
    }

    /// Reads what the process writes until that ends with `text`.
    fn waitFor(self: *Typist, text: []const u8) !void {
        while (!std.mem.endsWith(u8, self.seen.items, text)) {
            if (!try self.readMore()) {
                std.log.err("no \"{s}\" in \"{s}\"", .{ text, self.seen.items });
                return error.NotWritten;
            }
        }
    }

    fn readMore(self: *Typist) !bool {
        var fds = [_]linux.pollfd{.{ .fd = self.output, .events = linux.POLL.IN, .revents = 0 }};
        if (try check(linux.poll(&fds, 1, 10_000)) == 0) return error.Timeout;
        var buffer: [256]u8 = undefined;
        const got = try check(linux.read(self.output, &buffer, buffer.len));
        try self.seen.appendSlice(std.testing.allocator, buffer[0..got]);
        return got > 0;
    }

    fn hangUp(self: *Typist) void {
        if (self.keyboard >= 0) _ = linux.close(self.keyboard);
        self.keyboard = -1;
    }

    /// Waits for the end of the process, and compares all that it has written.
    fn expectOutput(self: *Typist, expected: []const u8) !void {
        while (try self.readMore()) {}
        try std.testing.expectEqualStrings(expected, self.seen.items);
    }

    fn deinit(self: *Typist) void {
        self.hangUp();
        _ = linux.close(self.output);
        var status: i32 = 0;
        _ = linux.kill(self.child, .KILL);
        _ = linux.wait4(self.child, &status, 0, null);
        self.seen.deinit(std.testing.allocator);
    }
};

fn printKeys(writer: *std.Io.Writer) anyerror!void {
    const io = std.testing.io;
    var raw = try sailor.term.RawMode.enter(io, 0);
    defer raw.deinit();
    try writer.writeAll("ready ");
    var events: sailor.tui.Events = .{ .io = io };
    while (try events.next(5_000)) |event| switch (event) {
        .key => |key| switch (key.code) {
            .char => |char| try writer.print("{u} ", .{char}),
            else => |code| try writer.print("{t} ", .{code}),
        },
        .mouse => |mouse| try writer.print("{t}({d},{d}) ", .{ mouse.event_type, mouse.x, mouse.y }),
        .resize => |size| try writer.print("{d}x{d} ", .{ size.width, size.height }),
    };
}

fn printSizes(writer: *std.Io.Writer) anyerror!void {
    const io = std.testing.io;
    for (0..3) |_| {
        if (sailor.term.getSize()) |size| {
            try writer.print("{d}x{d} ", .{ size.cols, size.rows });
        } else |err| try writer.print("{t} ", .{err});
        var raw = try sailor.term.RawMode.enter(io, 0);
        defer raw.deinit();
        try writer.writeAll("> ");
        _ = try sailor.term.readByte(io, 5_000);
    }
}

test "terminal: its size" {
    if (!is_linux) return error.SkipZigTest;
    var typist = try Typist.start(printSizes);
    defer typist.deinit();
    // A new terminal has none.
    try typist.waitFor("TerminalSizeUnavailable > ");
    try typist.resize(80, 24);
    try typist.typeKeys(" ");
    try typist.waitFor("80x24 > ");
    try typist.resize(65535, 1);
    try typist.typeKeys(" ");
    try typist.waitFor("65535x1 > ");
    try typist.typeKeys(" ");
    try typist.expectOutput("TerminalSizeUnavailable > 80x24 > 65535x1 > ");
}

test "terminal: keys, the mouse and the size, until it is closed" {
    if (!is_linux) return error.SkipZigTest;
    var typist = try Typist.start(printKeys);
    defer typist.deinit();
    try typist.waitFor("ready ");
    try typist.typeKeys("a한\x1b[<0;5;3M\x1b[B\x1b");
    // An escape is a key when nothing follows for some time.
    try typist.waitFor("esc ");
    try typist.resize(80, 24);
    try typist.typeKeys("1");
    try typist.waitFor("1 ");
    // Before it read this key it has looked at the size.
    try typist.typeKeys("2");
    try typist.waitFor("2 ");
    try typist.resize(100, 30);
    try typist.waitFor("100x30 ");
    try typist.typeKeys("[");
    try typist.waitFor("[ ");
    typist.hangUp();
    try typist.expectOutput("ready a 한 press(4,2) down esc 1 2 100x30 [ EndOfStream");
}

test "terminal: closed while a program waits for a key" {
    if (!is_linux) return error.SkipZigTest;
    // For a short time, a read from a closed terminal fails. After that it finds the end.
    for (0..40) |_| {
        var typist = try Typist.start(printKeys);
        defer typist.deinit();
        try typist.waitFor("ready ");
        typist.hangUp();
        try typist.expectOutput("ready EndOfStream");
    }
    for (0..40) |_| {
        var typist = try Typist.start(echoLines);
        defer typist.deinit();
        try typist.waitFor("> ");
        typist.hangUp();
        while (try typist.readMore()) {}
        if (!std.mem.endsWith(u8, typist.seen.items, "[end]")) {
            try std.testing.expectEqualStrings("[end]", typist.seen.items);
        }
    }
}

fn echoLines(writer: *std.Io.Writer) anyerror!void {
    var environ_map = std.process.Environ.Map.init(std.heap.page_allocator);
    defer environ_map.deinit();
    const io = std.testing.io;
    var repl = try sailor.repl.Repl.init(std.heap.page_allocator, &environ_map, io, .{});
    defer repl.deinit();
    while (try repl.readLine(writer)) |line| {
        // The program that runs a line has the terminal as it was, so that its output is in order
        // and Ctrl+C reaches it.
        const mode = try std.posix.tcgetattr(0);
        const state = if (mode.lflag.ICANON and mode.oflag.OPOST) "ok" else "raw";
        try writer.print("[{s}:{s}]", .{ line, state });
    }
    try writer.writeAll("[end]");
}

test "terminal: the line editor waits for keys, and takes letters of any script" {
    if (!is_linux) return error.SkipZigTest;
    var typist = try Typist.start(echoLines);
    defer typist.deinit();
    try typist.waitFor("> ");
    try typist.typeKeys("a한b\r");
    try typist.waitFor("[a한b:ok]\x1b[?2004h> ");
    // To the left over the last letter, and the wide one before it goes.
    try typist.typeKeys("a한b\x1b[D\x7f\r");
    try typist.waitFor("[ab:ok]\x1b[?2004h> ");
    // Several lines at once, as from a paste, stay several lines.
    try typist.typeKeys("one\rtwo and more than sixteen bytes\r");
    try typist.waitFor("[two and more than sixteen bytes:ok]\x1b[?2004h> ");
    try std.testing.expect(std.mem.find(u8, typist.seen.items, "[one:ok]") != null);
    try typist.typeKeys("\x04");
    try typist.waitFor("[end]");
}

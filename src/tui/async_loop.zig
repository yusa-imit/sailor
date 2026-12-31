//! Cooperative async event loop: background task scheduling and terminal event decoding
//! without threads.
const std = @import("std");
const Allocator = std.mem.Allocator;
const term_mod = @import("../term.zig");
const Event = @import("tui.zig").Event;
const KeyCode = @import("tui.zig").KeyCode;
const Decoder = @import("input.zig").Decoder;

/// How long the rest of a sequence can take before an escape is a key of its own.
const sequence_wait_ms = 20;
/// How long a wait goes on without a look at the queue and `requestQuit`.
const poll_max_ms = 250;

/// Task handle for background operations
pub const TaskHandle = struct {
    id: u32,
    cancelled: *bool,
};

/// Task completion callback signature
pub const TaskCallback = *const fn (result: anyerror!void, user_data: ?*anyopaque) void;

/// Background task state
pub const TaskState = enum {
    pending,
    running,
    completed,
    cancelled,
    failed,
};

/// Task descriptor
const Task = struct {
    id: u32,
    state: TaskState,
    callback: TaskCallback,
    user_data: ?*anyopaque,
    thread: ?std.Thread,
    cancelled: *bool, // Heap-allocated for stable addressing across array reallocations
    result: anyerror!void,
};

/// Poll mode for event loop
pub const PollMode = enum {
    blocking, // Wait indefinitely for next event
    timeout, // Wait up to timeout_ms for next event
    nonblocking, // Return immediately if no event available
};

/// Async event loop for non-blocking I/O operations
pub const AsyncEventLoop = struct {
    allocator: Allocator,
    tasks: std.ArrayListUnmanaged(Task),
    next_task_id: u32,
    event_queue: std.ArrayListUnmanaged(Event),
    quit_requested: bool,
    mutex: std.Io.Mutex,
    /// Runtime handle used for locking and terminal polling
    io: std.Io,
    decoder: Decoder = .{},
    /// Where the bytes come from. A test can put its own here.
    readByte: *const fn (io: std.Io, timeout_ms: u32) anyerror!?u8 = term_mod.readByte,

    /// Initialize async event loop (caches `io` for locking and terminal reads)
    pub fn init(allocator: Allocator, io: std.Io) AsyncEventLoop {
        return .{
            .allocator = allocator,
            .tasks = .empty,
            .next_task_id = 1,
            .event_queue = .empty,
            .quit_requested = false,
            .mutex = .init,
            .io = io,
        };
    }

    /// Clean up event loop and cancel all pending tasks
    pub fn deinit(self: *AsyncEventLoop) void {
        // Lock to safely cancel all tasks and prevent concurrent modifications
        self.mutex.lockUncancelable(self.io);

        // Cancel all tasks
        for (self.tasks.items) |*task| {
            if (task.state == .running or task.state == .pending) {
                task.cancelled.* = true;
                task.state = .cancelled;
            }
        }

        // Unlock before joining threads to prevent deadlock
        // (threads may need to acquire lock during shutdown)
        self.mutex.unlock(self.io);

        // Join all threads
        for (self.tasks.items) |*task| {
            if (task.thread) |thread| {
                thread.join();
            }
        }

        // Free all cancelled flags
        for (self.tasks.items) |*task| {
            self.allocator.destroy(task.cancelled);
        }

        self.tasks.deinit(self.allocator);
        self.event_queue.deinit(self.allocator);
    }

    /// Spawn a background task
    pub fn spawnTask(
        self: *AsyncEventLoop,
        context: anytype,
        comptime task_fn: fn (@TypeOf(context), *bool) anyerror!void,
        callback: TaskCallback,
        user_data: ?*anyopaque,
    ) !TaskHandle {
        // Allocate cancelled flag on heap for stable addressing
        const cancelled_ptr = try self.allocator.create(bool);
        errdefer self.allocator.destroy(cancelled_ptr);
        cancelled_ptr.* = false;

        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        const task_id = self.next_task_id;
        self.next_task_id += 1;

        var task = Task{
            .id = task_id,
            .state = .pending,
            .callback = callback,
            .user_data = user_data,
            .thread = null,
            .cancelled = cancelled_ptr,
            .result = {},
        };

        // Spawn thread for task execution
        const ThreadContext = struct {
            loop: *AsyncEventLoop,
            task_id: u32,
            task_context: @TypeOf(context),
            task_fn_ptr: *const fn (@TypeOf(context), *bool) anyerror!void,
            cancelled_ptr: *bool, // Stable pointer to cancelled flag

            fn run(ctx: @This()) void {
                // Find task and mark as running
                ctx.loop.mutex.lockUncancelable(ctx.loop.io);
                var callback_fn: ?TaskCallback = null;
                var callback_data: ?*anyopaque = null;

                for (ctx.loop.tasks.items) |*t| {
                    if (t.id == ctx.task_id) {
                        t.state = .running;
                        // Store callback info while we have the lock
                        callback_fn = t.callback;
                        callback_data = t.user_data;
                        break;
                    }
                }
                ctx.loop.mutex.unlock(ctx.loop.io);

                // Execute task function outside of lock with stable cancelled pointer
                const result = ctx.task_fn_ptr(ctx.task_context, ctx.cancelled_ptr);

                // Update task state - re-find task after re-acquiring lock
                {
                    ctx.loop.mutex.lockUncancelable(ctx.loop.io);
                    defer ctx.loop.mutex.unlock(ctx.loop.io);

                    for (ctx.loop.tasks.items) |*t| {
                        if (t.id == ctx.task_id) {
                            t.result = result;
                            // cancelled flag is already updated via pointer
                            if (ctx.cancelled_ptr.*) {
                                t.state = .cancelled;
                            } else if (result) |_| {
                                t.state = .completed;
                            } else |_| {
                                t.state = .failed;
                            }
                            break;
                        }
                    }
                }

                // Invoke callback outside of lock to prevent deadlock
                if (callback_fn) |cb| {
                    cb(result, callback_data);
                }
            }
        };

        const thread_ctx = ThreadContext{
            .loop = self,
            .task_id = task_id,
            .task_context = context,
            .task_fn_ptr = &task_fn,
            .cancelled_ptr = cancelled_ptr, // Pass stable heap pointer
        };

        const thread = try std.Thread.spawn(.{}, ThreadContext.run, .{thread_ctx});

        task.thread = thread;
        try self.tasks.append(self.allocator, task);

        // Return stable pointer that won't be invalidated by array reallocation
        return TaskHandle{
            .id = task_id,
            .cancelled = cancelled_ptr,
        };
    }

    /// Cancel a background task
    pub fn cancelTask(self: *AsyncEventLoop, handle: TaskHandle) void {
        // Directly set the cancelled flag via stable pointer
        // No need for mutex since this is an atomic bool write
        handle.cancelled.* = true;

        // Update task state under lock
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        for (self.tasks.items) |*task| {
            if (task.id == handle.id) {
                // cancelled pointer already updated above
                if (task.state == .pending or task.state == .running) {
                    task.state = .cancelled;
                }
                break;
            }
        }
    }

    /// Get task state
    pub fn getTaskState(self: *AsyncEventLoop, handle: TaskHandle) ?TaskState {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        for (self.tasks.items) |*task| {
            if (task.id == handle.id) {
                return task.state;
            }
        }
        return null;
    }

    /// Push an event to the queue (thread-safe)
    pub fn pushEvent(self: *AsyncEventLoop, event: Event) !void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        try self.event_queue.append(self.allocator, event);
    }

    /// Poll for next event with configurable blocking mode
    ///
    /// Events from `pushEvent` come first, then what the terminal sends.
    pub fn pollEvent(
        self: *AsyncEventLoop,
        mode: PollMode,
        timeout_ms: u64,
    ) !?Event {
        const Clock = std.Io.Clock;
        const start = Clock.awake.now(self.io);
        // top-level loop: ends on an event, the end of the time, or an error of the terminal.
        while (true) {
            if (self.queuedEvent()) |event| return event;
            if (self.quit_requested) return null;
            if (self.decoder.next()) |event| return event;

            const elapsed = start.untilNow(self.io, .awake).toMilliseconds();
            const rest: u64 = switch (mode) {
                .blocking => std.math.maxInt(u32),
                .timeout => timeout_ms -| @as(u64, @intCast(@max(0, elapsed))),
                .nonblocking => 0,
            };
            // The rest of a sequence is there at once, or it is no sequence.
            const in_sequence = !self.decoder.isEmpty();
            const wait = if (in_sequence) sequence_wait_ms else @min(rest, poll_max_ms);
            if (try self.readByte(self.io, @intCast(wait))) |byte| {
                self.decoder.add(byte);
            } else if (in_sequence) {
                if (self.decoder.finish()) |event| return event;
            } else if (rest <= wait) {
                return null;
            }
        }
    }

    fn queuedEvent(self: *AsyncEventLoop) ?Event {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return if (self.event_queue.items.len > 0) self.event_queue.orderedRemove(0) else null;
    }

    /// Request event loop to quit
    pub fn requestQuit(self: *AsyncEventLoop) void {
        self.quit_requested = true;
    }

    /// Check if quit was requested
    pub fn shouldQuit(self: AsyncEventLoop) bool {
        return self.quit_requested;
    }

    /// Clean up completed/cancelled tasks
    pub fn cleanupTasks(self: *AsyncEventLoop) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        var i: usize = 0;
        while (i < self.tasks.items.len) {
            const task = &self.tasks.items[i];
            if (task.state == .completed or task.state == .cancelled or task.state == .failed) {
                if (task.thread) |thread| {
                    thread.join();
                }
                // Free the heap-allocated cancelled flag
                self.allocator.destroy(task.cancelled);
                _ = self.tasks.orderedRemove(i);
            } else {
                i += 1;
            }
        }
    }

    /// Get count of active tasks
    pub fn activeTaskCount(self: *AsyncEventLoop) usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        var count: usize = 0;
        for (self.tasks.items) |*task| {
            if (task.state == .running or task.state == .pending) {
                count += 1;
            }
        }
        return count;
    }

    /// Get count of completed tasks
    pub fn completedTaskCount(self: *AsyncEventLoop) usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        var count: usize = 0;
        for (self.tasks.items) |*task| {
            if (task.state == .completed) {
                count += 1;
            }
        }
        return count;
    }
};

// ============================================================================
// Tests
// ============================================================================

test "AsyncEventLoop init and deinit" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    try std.testing.expect(!loop.shouldQuit());
    try std.testing.expectEqual(@as(usize, 0), loop.activeTaskCount());
}

test "AsyncEventLoop spawn task" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const TestContext = struct {
        value: *u32,
    };

    var test_value: u32 = 0;
    const ctx = TestContext{ .value = &test_value };

    var completed = false;
    const callback = struct {
        fn call(result: anyerror!void, user_data: ?*anyopaque) void {
            const flag = @as(*bool, @ptrCast(@alignCast(user_data.?)));
            // A failed task leaves the flag false, which the test body then rejects.
            flag.* = if (result) |_| true else |_| false;
        }
    }.call;

    const task_fn = struct {
        fn run(context: TestContext, cancelled: *bool) anyerror!void {
            _ = cancelled;
            context.value.* = 42;
            // Short sleep to ensure task completes before deinit
            try std.testing.io.sleep(.fromMilliseconds(10), .awake);
        }
    }.run;

    const handle = try loop.spawnTask(ctx, task_fn, callback, &completed);
    try std.testing.expect(handle.id > 0);

    // Wait for task to complete with timeout
    var retries: usize = 0;
    while (retries < 100 and !completed) : (retries += 1) {
        try std.testing.io.sleep(.fromMilliseconds(10), .awake);
    }

    try std.testing.expect(completed);
    try std.testing.expectEqual(@as(u32, 42), test_value);

    // Clean up completed tasks before deinit
    loop.cleanupTasks();
}

test "AsyncEventLoop cancel task" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const TestContext = struct {
        value: *u32,
    };

    var test_value: u32 = 0;
    const ctx = TestContext{ .value = &test_value };

    var completed = false;
    const callback = struct {
        fn call(result: anyerror!void, user_data: ?*anyopaque) void {
            result catch {};
            const flag = @as(*bool, @ptrCast(@alignCast(user_data.?)));
            flag.* = true;
        }
    }.call;

    const task_fn = struct {
        fn run(context: TestContext, cancelled: *bool) anyerror!void {
            var i: u32 = 0;
            while (i < 100 and !cancelled.*) : (i += 1) {
                context.value.* = i;
                try std.testing.io.sleep(.fromMilliseconds(1), .awake);
            }
        }
    }.run;

    const handle = try loop.spawnTask(ctx, task_fn, callback, &completed);

    // Give task time to start
    try std.testing.io.sleep(.fromMilliseconds(5), .awake);

    // Cancel the task
    loop.cancelTask(handle);

    // Wait for callback
    var retries: usize = 0;
    while (retries < 200 and !completed) : (retries += 1) {
        try std.testing.io.sleep(.fromMilliseconds(1), .awake);
    }

    try std.testing.expect(completed);
    try std.testing.expect(test_value < 100); // Task should have been cancelled before completion

    // Clean up
    loop.cleanupTasks();
}

test "AsyncEventLoop push and poll event" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const event = Event{ .key = .{ .code = .{ .char = 'a' } } };
    try loop.pushEvent(event);

    const polled = try loop.pollEvent(.nonblocking, 0);
    try std.testing.expect(polled != null);
    if (polled) |e| {
        try std.testing.expectEqual(@as(u8, 'a'), e.key.code.char);
    }

    // Queue should be empty now
    const empty = try loop.pollEvent(.nonblocking, 0);
    try std.testing.expect(empty == null);
}

test "AsyncEventLoop quit request" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    try std.testing.expect(!loop.shouldQuit());
    loop.requestQuit();
    try std.testing.expect(loop.shouldQuit());
}

test "AsyncEventLoop cleanup tasks" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const ctx = struct {
        value: u32 = 0,
    }{};

    var completed1 = false;
    var completed2 = false;

    const callback = struct {
        fn call(result: anyerror!void, user_data: ?*anyopaque) void {
            const flag = @as(*bool, @ptrCast(@alignCast(user_data.?)));
            // A failed task leaves the flag false, which the test body then rejects.
            flag.* = if (result) |_| true else |_| false;
        }
    }.call;

    const quick_task = struct {
        fn run(context: @TypeOf(ctx), cancelled: *bool) anyerror!void {
            _ = context;
            _ = cancelled;
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
    }.run;

    _ = try loop.spawnTask(ctx, quick_task, callback, &completed1);
    _ = try loop.spawnTask(ctx, quick_task, callback, &completed2);

    try std.testing.expectEqual(@as(usize, 2), loop.activeTaskCount());

    // Wait for tasks to complete
    var retries: usize = 0;
    while (retries < 100 and (!completed1 or !completed2)) : (retries += 1) {
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }

    try std.testing.expect(completed1);
    try std.testing.expect(completed2);

    // Tasks should still be in list before cleanup
    try std.testing.expectEqual(@as(usize, 2), loop.completedTaskCount());

    // Cleanup should remove completed tasks
    loop.cleanupTasks();
    try std.testing.expectEqual(@as(usize, 0), loop.activeTaskCount());
    try std.testing.expectEqual(@as(usize, 0), loop.completedTaskCount());
}

test "AsyncEventLoop task state transitions" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const ctx = struct {
        value: u32 = 0,
    }{};

    var completed = false;
    const callback = struct {
        fn call(result: anyerror!void, user_data: ?*anyopaque) void {
            const flag = @as(*bool, @ptrCast(@alignCast(user_data.?)));
            // A failed task leaves the flag false, which the test body then rejects.
            flag.* = if (result) |_| true else |_| false;
        }
    }.call;

    const task_fn = struct {
        fn run(context: @TypeOf(ctx), cancelled: *bool) anyerror!void {
            _ = context;
            _ = cancelled;
            try std.testing.io.sleep(.fromMilliseconds(20), .awake);
        }
    }.run;

    const handle = try loop.spawnTask(ctx, task_fn, callback, &completed);

    // Task should start in pending state (may transition to running quickly)
    const initial_state = loop.getTaskState(handle);
    try std.testing.expect(initial_state == .pending or initial_state == .running);

    // Wait for task to start running (or complete if very fast). Poll with
    // retries instead of a single fixed sleep — a loaded scheduler (observed
    // on Windows CI) can take longer than 5ms to dispatch the spawned thread.
    var running_state: ?TaskState = null;
    var start_retries: usize = 0;
    while (start_retries < 100) : (start_retries += 1) {
        running_state = loop.getTaskState(handle);
        if (running_state == .running or running_state == .completed) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expect(running_state == .running or running_state == .completed);

    // Wait for completion
    var retries: usize = 0;
    while (retries < 100 and !completed) : (retries += 1) {
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }

    const final_state = loop.getTaskState(handle);
    try std.testing.expectEqual(TaskState.completed, final_state.?);

    loop.cleanupTasks();
}

test "AsyncEventLoop multiple concurrent tasks" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const TestContext = struct {
        counter: *std.atomic.Value(u32),
    };

    var counter = std.atomic.Value(u32).init(0);
    const ctx = TestContext{ .counter = &counter };

    var completed_flags: [5]bool = @splat(false);

    const callback = struct {
        fn call(result: anyerror!void, user_data: ?*anyopaque) void {
            const flag = @as(*bool, @ptrCast(@alignCast(user_data.?)));
            // A failed task leaves the flag false, which the test body then rejects.
            flag.* = if (result) |_| true else |_| false;
        }
    }.call;

    const task_fn = struct {
        fn run(context: TestContext, cancelled: *bool) anyerror!void {
            _ = cancelled;
            _ = context.counter.fetchAdd(1, .seq_cst);
            try std.testing.io.sleep(.fromMilliseconds(10), .awake);
        }
    }.run;

    // Spawn 5 concurrent tasks
    for (&completed_flags) |*flag| {
        _ = try loop.spawnTask(ctx, task_fn, callback, flag);
    }

    try std.testing.expectEqual(@as(usize, 5), loop.activeTaskCount());

    // Wait for all tasks to complete
    var all_done = false;
    var retries: usize = 0;
    while (!all_done and retries < 200) : (retries += 1) {
        all_done = true;
        for (completed_flags) |flag| {
            if (!flag) all_done = false;
        }
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }

    try std.testing.expect(all_done);
    try std.testing.expectEqual(@as(u32, 5), counter.load(.seq_cst));

    loop.cleanupTasks();
}

test "AsyncEventLoop error handling in tasks" {
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const ctx = struct {
        value: u32 = 0,
    }{};

    var completed = false;
    const callback = struct {
        fn call(result: anyerror!void, user_data: ?*anyopaque) void {
            _ = result catch {}; // Error is expected
            const flag = @as(*bool, @ptrCast(@alignCast(user_data.?)));
            flag.* = true;
        }
    }.call;

    const failing_task = struct {
        fn run(context: @TypeOf(ctx), cancelled: *bool) anyerror!void {
            _ = context;
            _ = cancelled;
            try std.testing.io.sleep(.fromMilliseconds(10), .awake);
            return error.TaskFailed;
        }
    }.run;

    const handle = try loop.spawnTask(ctx, failing_task, callback, &completed);

    // Wait for task to fail
    var retries: usize = 0;
    while (retries < 100 and !completed) : (retries += 1) {
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }

    try std.testing.expect(completed);

    const state = loop.getTaskState(handle);
    try std.testing.expectEqual(TaskState.failed, state.?);

    loop.cleanupTasks();
}

test "AsyncEventLoop dangling pointer safety after array reallocation" {
    // This test ensures TaskHandle.cancelled pointer remains valid
    // even after tasks array reallocates
    var loop = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
    defer loop.deinit();

    const ctx = struct {
        value: u32 = 0,
    }{};

    var completed_flags: [20]bool = undefined;
    @memset(&completed_flags, false);

    const callback = struct {
        fn call(result: anyerror!void, user_data: ?*anyopaque) void {
            const flag = @as(*bool, @ptrCast(@alignCast(user_data.?)));
            // A failed task leaves the flag false, which the test body then rejects.
            flag.* = if (result) |_| true else |_| false;
        }
    }.call;

    const long_task = struct {
        fn run(context: @TypeOf(ctx), cancelled: *bool) anyerror!void {
            _ = context;
            // Check cancelled flag multiple times during execution
            var i: usize = 0;
            while (i < 50 and !cancelled.*) : (i += 1) {
                try std.testing.io.sleep(.fromMilliseconds(1), .awake);
            }
        }
    }.run;

    // Spawn many tasks to force array reallocation
    // This should expose dangling pointer bug if present
    var handles: [20]TaskHandle = undefined;
    for (&handles, 0..) |*handle, i| {
        handle.* = try loop.spawnTask(ctx, long_task, callback, &completed_flags[i]);
    }

    // Cancel first task - if its cancelled pointer is dangling, this could crash
    loop.cancelTask(handles[0]);

    // Wait for tasks
    var retries: usize = 0;
    while (retries < 200) : (retries += 1) {
        var all_done = true;
        for (completed_flags) |flag| {
            if (!flag) all_done = false;
        }
        if (all_done) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }

    // First task should have been cancelled
    try std.testing.expectEqual(TaskState.cancelled, loop.getTaskState(handles[0]).?);

    loop.cleanupTasks();
}

/// What a terminal sends in a test. A pause stands for time in which nothing comes.
const Script = struct {
    const pause = 0xff;
    var bytes: []const u8 = "";
    var asked_ms: u32 = 0;

    fn readByte(_: std.Io, timeout_ms: u32) anyerror!?u8 {
        asked_ms = timeout_ms;
        if (bytes.len == 0) return error.EndOfStream;
        defer bytes = bytes[1..];
        return if (bytes[0] == pause) null else bytes[0];
    }

    fn loop() AsyncEventLoop {
        var result = AsyncEventLoop.init(std.testing.allocator, std.testing.io);
        result.readByte = readByte;
        return result;
    }
};

test "AsyncEventLoop reads letters, sequences and the mouse from the terminal" {
    var loop = Script.loop();
    defer loop.deinit();
    Script.bytes = "한\x1b[A\x1b[<0;5;3M\x1b" ++ .{Script.pause} ++ "x";
    const first = (try loop.pollEvent(.blocking, 0)).?;
    try std.testing.expectEqual('한', first.key.code.char);
    try std.testing.expectEqual(KeyCode.up, (try loop.pollEvent(.timeout, 1_000)).?.key.code);
    const press = (try loop.pollEvent(.blocking, 0)).?.mouse;
    try std.testing.expectEqual(.press, press.event_type);
    try std.testing.expectEqual(4, press.x);
    try std.testing.expectEqual(2, press.y);
    try std.testing.expectEqual(KeyCode.esc, (try loop.pollEvent(.blocking, 0)).?.key.code);
    // It does not wait long for what follows an escape.
    try std.testing.expect(Script.asked_ms <= 50);
    try std.testing.expectEqual('x', (try loop.pollEvent(.blocking, 0)).?.key.code.char);
    // The terminal is gone. Without an error a program would ask again and again.
    try std.testing.expectError(error.EndOfStream, loop.pollEvent(.blocking, 0));
}

test "AsyncEventLoop looks at the terminal without waiting" {
    var loop = Script.loop();
    defer loop.deinit();
    Script.bytes = .{Script.pause} ++ "a";
    try std.testing.expectEqual(null, try loop.pollEvent(.nonblocking, 0));
    try std.testing.expectEqual(0, Script.asked_ms);
    try std.testing.expectEqual('a', (try loop.pollEvent(.nonblocking, 0)).?.key.code.char);
}

//! Progress indicators for long-running operations
//!
//! Provides progress bars, spinners, and multi-progress displays.
//! All output is written to user-provided Writer.
//!
//! Features:
//! - Progress bar: percentage, current/total, ETA, customizable width
//! - Spinner: Braille, dots, line, arc animations
//! - Multi-progress: multiple indicators with thread-safe updates
//! - Writer-based: no stdout/stderr direct usage

const std = @import("std");
const builtin = @import("builtin");
const term = @import("term.zig");
const color = @import("color.zig");
const Allocator = std.mem.Allocator;

pub const Error = error{} || Allocator.Error;

/// Spinner style
pub const SpinnerStyle = enum {
    braille, // ⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏
    dots, // ⠋⠙⠚⠞⠖⠦⠴⠲⠳⠓
    line, // -\|/
    arc, // ◜◠◝◞◡◟

    /// Returns the animation frames for this spinner style.
    pub fn frames(self: SpinnerStyle) []const []const u8 {
        return switch (self) {
            .braille => &.{ "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" },
            .dots => &.{ "⠋", "⠙", "⠚", "⠞", "⠖", "⠦", "⠴", "⠲", "⠳", "⠓" },
            .line => &.{ "-", "\\", "|", "/" },
            .arc => &.{ "◜", "◠", "◝", "◞", "◡", "◟" },
        };
    }
};

/// Progress bar configuration
pub const BarConfig = struct {
    /// Width of progress bar (default: 40)
    width: usize = 40,

    /// Show percentage (default: true)
    show_percent: bool = true,

    /// Show count (current/total) (default: true)
    show_count: bool = true,

    /// Show ETA (default: false)
    show_eta: bool = false,

    /// Use color (default: auto-detect)
    use_color: ?bool = null,

    /// Filled character (default: "█")
    filled: []const u8 = "█",

    /// Empty character (default: "░")
    empty: []const u8 = "░",
};

/// Progress indicator template with preset styles
pub const Template = struct {
    config: BarConfig,
    spinner: SpinnerStyle,
    label: []const u8,

    /// Download progress template
    pub const download = Template{
        .config = .{
            .width = 40,
            .show_percent = true,
            .show_count = true,
            .use_color = null,
            .filled = "▓",
            .empty = "░",
        },
        .spinner = .braille,
        .label = "Downloading",
    };

    /// Build progress template
    pub const build = Template{
        .config = .{
            .width = 40,
            .show_percent = true,
            .show_count = true,
            .use_color = null,
            .filled = "▒",
            .empty = "░",
        },
        .spinner = .arc,
        .label = "Building",
    };

    /// Test run progress template
    pub const test_run = Template{
        .config = .{
            .width = 40,
            .show_percent = true,
            .show_count = true,
            .use_color = null,
            .filled = "█",
            .empty = "░",
        },
        .spinner = .dots,
        .label = "Testing",
    };

    /// Install progress template
    pub const install = Template{
        .config = .{
            .width = 40,
            .show_percent = true,
            .show_count = true,
            .use_color = null,
            .filled = "▓",
            .empty = "▒",
        },
        .spinner = .line,
        .label = "Installing",
    };

    /// Processing progress template
    pub const processing = Template{
        .config = .{
            .width = 40,
            .show_percent = true,
            .show_count = true,
            .use_color = null,
            .filled = "▒",
            .empty = "▓",
        },
        .spinner = .braille,
        .label = "Processing",
    };
};

/// Progress bar state
pub const Bar = struct {
    io: std.Io,
    config: BarConfig,
    total: u64,
    current: u64,
    start_time: i64,
    use_color: bool,

    const Self = @This();

    /// Create a new progress bar. `environ_map` is only consulted when
    /// `config.use_color` is null (color auto-detection).
    pub fn init(
        environ_map: *const std.process.Environ.Map,
        io: std.Io,
        total: u64,
        config: BarConfig,
    ) std.Io.Cancelable!Self {
        return Self{
            .io = io,
            .config = config,
            .total = total,
            .current = 0,
            .start_time = std.Io.Clock.real.now(io).toMilliseconds(),
            .use_color = config.use_color orelse
                (try color.ColorLevel.detect(environ_map, io) != .none),
        };
    }

    /// Update progress
    pub fn update(self: *Self, current: u64) void {
        self.current = @min(current, self.total);
    }

    /// Increment progress by 1
    pub fn inc(self: *Self) void {
        self.update(self.current + 1);
    }

    /// Render to writer
    /// Writer can be std.io.AnyWriter or any writer type
    pub fn render(self: Self, writer: *std.Io.Writer) !void {
        // Calculate percentage
        const percent = if (self.total > 0)
            @as(f64, @floatFromInt(self.current)) / @as(f64, @floatFromInt(self.total)) * 100.0
        else
            0.0;

        // Calculate filled width
        const filled_width = if (self.total > 0)
            @as(usize, @intFromFloat(@as(f64, @floatFromInt(self.config.width)) *
                @as(f64, @floatFromInt(self.current)) /
                @as(f64, @floatFromInt(self.total))))
        else
            0;

        // Bar
        try writer.writeAll("[");

        if (self.use_color) {
            const s = color.Style{ .fg = .{ .basic = .green }, .attrs = .{ .bold = true } };
            try s.write(writer);
        }

        var i: usize = 0;
        while (i < filled_width) : (i += 1) {
            try writer.writeAll(self.config.filled);
        }

        if (self.use_color) {
            try color.Style.reset(writer);
        }

        while (i < self.config.width) : (i += 1) {
            try writer.writeAll(self.config.empty);
        }

        try writer.writeAll("]");

        // Percentage
        if (self.config.show_percent) {
            try writer.print(" {d:>5.1}%", .{percent});
        }

        // Count
        if (self.config.show_count) {
            try writer.print(" ({d}/{d})", .{ self.current, self.total });
        }

        // ETA
        if (self.config.show_eta and self.current > 0 and self.current < self.total) {
            const elapsed = std.Io.Clock.real.now(self.io).toMilliseconds() - self.start_time;
            const rate = @as(f64, @floatFromInt(elapsed)) / @as(f64, @floatFromInt(self.current));
            const remaining = @as(i64, @intFromFloat(rate * @as(f64, @floatFromInt(self.total - self.current))));
            const eta_sec = @divFloor(remaining, 1000);

            if (eta_sec < 60) {
                try writer.print(" ETA {d}s", .{eta_sec});
            } else if (eta_sec < 3600) {
                try writer.print(" ETA {d}m{d}s", .{ @divFloor(eta_sec, 60), @mod(eta_sec, 60) });
            } else {
                try writer.print(" ETA {d}h{d}m", .{ @divFloor(eta_sec, 3600), @divFloor(@mod(eta_sec, 3600), 60) });
            }
        }
    }

    /// Render with ANSI clear line (for terminal updates)
    pub fn renderLine(self: Self, writer: *std.Io.Writer) !void {
        try writer.writeAll("\r\x1b[K");
        try self.render(writer);
    }
};

/// Spinner state
pub const Spinner = struct {
    style: SpinnerStyle,
    frame_index: usize,
    message: []const u8,
    use_color: bool,

    const Self = @This();

    /// Create a new spinner. `environ_map` is only consulted when `use_color` is null.
    pub fn init(
        environ_map: *const std.process.Environ.Map,
        io: std.Io,
        message: []const u8,
        style: SpinnerStyle,
        use_color: ?bool,
    ) std.Io.Cancelable!Self {
        return Self{
            .style = style,
            .frame_index = 0,
            .message = message,
            .use_color = use_color orelse
                (try color.ColorLevel.detect(environ_map, io) != .none),
        };
    }

    /// Advance to next frame
    pub fn tick(self: *Self) void {
        const frames_list = self.style.frames();
        self.frame_index = (self.frame_index + 1) % frames_list.len;
    }

    /// Render to writer
    pub fn render(self: Self, writer: *std.Io.Writer) !void {
        const frames_list = self.style.frames();
        const frame = frames_list[self.frame_index];

        if (self.use_color) {
            const s = color.Style{ .fg = .{ .basic = .cyan }, .attrs = .{ .bold = true } };
            try s.write(writer);
        }

        try writer.print("{s} ", .{frame});

        if (self.use_color) {
            try color.Style.reset(writer);
        }

        try writer.writeAll(self.message);
    }

    /// Render with ANSI clear line (for terminal updates)
    pub fn renderLine(self: Self, writer: *std.Io.Writer) !void {
        try writer.writeAll("\r\x1b[K");
        try self.render(writer);
    }
};

/// Multi-progress manager (thread-safe)
pub const Multi = struct {
    allocator: Allocator,
    io: std.Io,
    mutex: std.Io.Mutex,
    bars: std.ArrayListUnmanaged(Bar),
    spinners: std.ArrayListUnmanaged(Spinner),

    const Self = @This();

    /// Initialize multi-progress manager
    pub fn init(allocator: Allocator, io: std.Io) Self {
        return Self{
            .allocator = allocator,
            .io = io,
            .mutex = .init,
            .bars = .empty,
            .spinners = .empty,
        };
    }

    /// Cleanup resources
    pub fn deinit(self: *Self) void {
        self.bars.deinit(self.allocator);
        self.spinners.deinit(self.allocator);
    }

    /// Add a progress bar
    pub fn addBar(
        self: *Self,
        environ_map: *const std.process.Environ.Map,
        total: u64,
        config: BarConfig,
    ) !usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        const bar = try Bar.init(environ_map, self.io, total, config);
        try self.bars.append(self.allocator, bar);
        return self.bars.items.len - 1;
    }

    /// Add a spinner
    pub fn addSpinner(
        self: *Self,
        environ_map: *const std.process.Environ.Map,
        message: []const u8,
        style: SpinnerStyle,
        use_color: ?bool,
    ) !usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        const spinner = try Spinner.init(environ_map, self.io, message, style, use_color);
        try self.spinners.append(self.allocator, spinner);
        return self.spinners.items.len - 1;
    }

    /// Update bar progress (thread-safe)
    pub fn updateBar(self: *Self, index: usize, current: u64) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        if (index < self.bars.items.len) {
            self.bars.items[index].update(current);
        }
    }

    /// Tick spinner (thread-safe)
    pub fn tickSpinner(self: *Self, index: usize) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        if (index < self.spinners.items.len) {
            self.spinners.items[index].tick();
        }
    }

    /// Render all indicators to writer (thread-safe)
    pub fn render(self: *Self, writer: *std.Io.Writer) !void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);

        // Move cursor up to start of progress display
        const total_lines = self.bars.items.len + self.spinners.items.len;
        if (total_lines > 0) {
            try writer.print("\x1b[{d}A", .{total_lines});
        }

        // Render all bars
        for (self.bars.items) |bar| {
            try writer.writeAll("\r\x1b[K");
            try bar.render(writer);
            try writer.writeAll("\n");
        }

        // Render all spinners
        for (self.spinners.items) |spinner| {
            try writer.writeAll("\r\x1b[K");
            try spinner.render(writer);
            try writer.writeAll("\n");
        }
    }
};

// Tests

fn testEnv() std.process.Environ.Map {
    return std.process.Environ.Map.init(std.testing.allocator);
}

test "Bar basic" {
    var env = testEnv();
    defer env.deinit();

    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 100, .{ .use_color = false });
    bar.update(50);

    try bar.render(&buf.writer);

    const output = buf.written();
    try std.testing.expect(std.mem.find(u8, output, "50.0%") != null);
    try std.testing.expect(std.mem.find(u8, output, "(50/100)") != null);
}

test "Bar inc" {
    var env = testEnv();
    defer env.deinit();

    var bar = try Bar.init(&env, std.testing.io, 10, .{});
    try std.testing.expectEqual(@as(u64, 0), bar.current);

    bar.inc();
    try std.testing.expectEqual(@as(u64, 1), bar.current);

    bar.inc();
    try std.testing.expectEqual(@as(u64, 2), bar.current);
}

test "Bar clamps at total" {
    var env = testEnv();
    defer env.deinit();

    var bar = try Bar.init(&env, std.testing.io, 10, .{});
    bar.update(20);
    try std.testing.expectEqual(@as(u64, 10), bar.current);
}

test "Bar filled_width glyph count at 50% progress" {
    var env = testEnv();
    defer env.deinit();

    // Default width is 40, so at 50% we should see exactly 20 filled glyphs
    // filled_width = @intFromFloat(40.0 * 50.0 / 100.0) = @intFromFloat(20.0) = 20
    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 100, .{ .use_color = false });
    bar.update(50);
    try bar.render(&buf.writer);

    const output = buf.written();
    const filled_glyph = "█";
    const filled_count = std.mem.count(u8, output, filled_glyph);

    // At 50% of 40-width bar: exactly 20 filled glyphs expected
    try std.testing.expectEqual(@as(usize, 20), filled_count);
}

test "Bar filled_width glyph count at 25% progress" {
    var env = testEnv();
    defer env.deinit();

    // At 25%, filled_width = @intFromFloat(40.0 * 25.0 / 100.0) = 10
    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 100, .{ .use_color = false });
    bar.update(25);
    try bar.render(&buf.writer);

    const output = buf.written();
    const filled_glyph = "█";
    const filled_count = std.mem.count(u8, output, filled_glyph);

    try std.testing.expectEqual(@as(usize, 10), filled_count);
}

test "Bar ETA not shown when current equals zero" {
    var env = testEnv();
    defer env.deinit();

    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 100, .{
        .show_eta = true,
        .use_color = false,
    });
    // current is 0 by default after init, so guard condition (current > 0) fails
    try bar.render(&buf.writer);

    const output = buf.written();
    // Should NOT contain ETA since current == 0
    try std.testing.expect(std.mem.find(u8, output, " ETA ") == null);
}

test "Bar ETA not shown when current equals total" {
    var env = testEnv();
    defer env.deinit();

    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 100, .{
        .show_eta = true,
        .use_color = false,
    });
    bar.update(100);
    // current equals total, so guard condition (current < total) fails
    try bar.render(&buf.writer);

    const output = buf.written();
    // Should NOT contain ETA since current == total
    try std.testing.expect(std.mem.find(u8, output, " ETA ") == null);
}

test "Bar ETA formatted with seconds when elapsed produces eta_sec < 60" {
    var env = testEnv();
    defer env.deinit();

    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 100, .{
        .show_eta = true,
        .use_color = false,
    });
    bar.update(50);

    // Manually set start_time to force specific elapsed time
    // Want eta_sec = 45 seconds
    // With current=50, total=100: remaining_items = 50
    // remaining_ms = eta_sec * 1000 = 45000
    // rate = remaining_ms / remaining_items = 45000 / 50 = 900 ms/item
    // elapsed = rate * current = 900 * 50 = 45000 ms
    // So start_time must be 45000ms in the past
    bar.start_time -= 45000;

    try bar.render(&buf.writer);

    const output = buf.written();
    // Should contain the exact ETA string for 45 seconds
    try std.testing.expect(std.mem.find(u8, output, " ETA 45s") != null);
}

test "Bar ETA formatted with minutes when elapsed produces 60 <= eta_sec < 3600" {
    var env = testEnv();
    defer env.deinit();

    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 200, .{
        .show_eta = true,
        .use_color = false,
    });
    bar.update(100);

    // Want eta_sec = 150 seconds = 2m 30s
    // With current=100, total=200: remaining_items = 100
    // remaining_ms = 150 * 1000 = 150000
    // rate = 150000 / 100 = 1500 ms/item
    // elapsed = 1500 * 100 = 150000 ms
    bar.start_time -= 150000;

    try bar.render(&buf.writer);

    const output = buf.written();
    // Should contain the exact ETA string for 2m30s (150 seconds = 2*60 + 30)
    try std.testing.expect(std.mem.find(u8, output, " ETA 2m30s") != null);
}

test "Bar ETA formatted with hours when eta_sec >= 3600" {
    var env = testEnv();
    defer env.deinit();

    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    var bar = try Bar.init(&env, std.testing.io, 3600, .{
        .show_eta = true,
        .use_color = false,
    });
    bar.update(1800);

    // Want eta_sec = 3600 seconds = 1h 0m
    // With current=1800, total=3600: remaining_items = 1800
    // remaining_ms = 3600 * 1000 = 3600000
    // rate = 3600000 / 1800 = 2000 ms/item
    // elapsed = 2000 * 1800 = 3600000 ms
    bar.start_time -= 3600000;

    try bar.render(&buf.writer);

    const output = buf.written();
    // Should contain the exact ETA string for 1h0m (3600 seconds = 1*3600 + 0)
    try std.testing.expect(std.mem.find(u8, output, " ETA 1h0m") != null);
}

test "Spinner frames" {
    const frames_braille = SpinnerStyle.braille.frames();
    try std.testing.expectEqual(@as(usize, 10), frames_braille.len);

    const frames_line = SpinnerStyle.line.frames();
    try std.testing.expectEqual(@as(usize, 4), frames_line.len);
}

test "Spinner tick" {
    var env = testEnv();
    defer env.deinit();

    var spinner = try Spinner.init(&env, std.testing.io, "Loading", .line, false);
    try std.testing.expectEqual(@as(usize, 0), spinner.frame_index);

    spinner.tick();
    try std.testing.expectEqual(@as(usize, 1), spinner.frame_index);

    spinner.tick();
    spinner.tick();
    spinner.tick();
    try std.testing.expectEqual(@as(usize, 0), spinner.frame_index); // Wraps around
}

test "Spinner render" {
    var env = testEnv();
    defer env.deinit();

    var buf: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer buf.deinit();

    const spinner = try Spinner.init(&env, std.testing.io, "Loading", .line, false);
    try spinner.render(&buf.writer);

    const output = buf.written();
    try std.testing.expect(std.mem.find(u8, output, "Loading") != null);
}

test "Multi basic" {
    var env = testEnv();
    defer env.deinit();

    const allocator = std.testing.allocator;

    var multi = Multi.init(allocator, std.testing.io);
    defer multi.deinit();

    const bar_idx = try multi.addBar(&env, 100, .{ .use_color = false });
    try std.testing.expectEqual(@as(usize, 0), bar_idx);

    multi.updateBar(bar_idx, 50);

    const spinner_idx = try multi.addSpinner(&env, "Loading", .line, false);
    try std.testing.expectEqual(@as(usize, 0), spinner_idx);

    multi.tickSpinner(spinner_idx);
}

// Template preset tests

test "Template download preset has braille spinner" {
    const template = Template.download;
    try std.testing.expectEqual(SpinnerStyle.braille, template.spinner);
}

test "Template download preset has non-empty label" {
    const template = Template.download;
    try std.testing.expect(template.label.len > 0);
}

test "Template download preset has valid bar config" {
    const template = Template.download;
    try std.testing.expect(template.config.width > 0);
    try std.testing.expect(template.config.filled.len > 0);
    try std.testing.expect(template.config.empty.len > 0);
}

test "Template build preset has arc spinner" {
    const template = Template.build;
    try std.testing.expectEqual(SpinnerStyle.arc, template.spinner);
}

test "Template build preset has non-empty label" {
    const template = Template.build;
    try std.testing.expect(template.label.len > 0);
}

test "Template build preset has valid bar config" {
    const template = Template.build;
    try std.testing.expect(template.config.width > 0);
    try std.testing.expect(template.config.filled.len > 0);
    try std.testing.expect(template.config.empty.len > 0);
}

test "Template test_run preset has dots spinner" {
    const template = Template.test_run;
    try std.testing.expectEqual(SpinnerStyle.dots, template.spinner);
}

test "Template test_run preset has non-empty label" {
    const template = Template.test_run;
    try std.testing.expect(template.label.len > 0);
}

test "Template test_run preset has valid bar config" {
    const template = Template.test_run;
    try std.testing.expect(template.config.width > 0);
    try std.testing.expect(template.config.filled.len > 0);
    try std.testing.expect(template.config.empty.len > 0);
}

test "Template install preset has line spinner" {
    const template = Template.install;
    try std.testing.expectEqual(SpinnerStyle.line, template.spinner);
}

test "Template install preset has non-empty label" {
    const template = Template.install;
    try std.testing.expect(template.label.len > 0);
}

test "Template install preset has valid bar config" {
    const template = Template.install;
    try std.testing.expect(template.config.width > 0);
    try std.testing.expect(template.config.filled.len > 0);
    try std.testing.expect(template.config.empty.len > 0);
}

test "Template processing preset has braille spinner" {
    const template = Template.processing;
    try std.testing.expectEqual(SpinnerStyle.braille, template.spinner);
}

test "Template processing preset has non-empty label" {
    const template = Template.processing;
    try std.testing.expect(template.label.len > 0);
}

test "Template processing preset has valid bar config" {
    const template = Template.processing;
    try std.testing.expect(template.config.width > 0);
    try std.testing.expect(template.config.filled.len > 0);
    try std.testing.expect(template.config.empty.len > 0);
}

test "create Bar from download template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.download;
    var bar = try Bar.init(&env, std.testing.io, 1000, template.config);
    bar.update(500);
    try std.testing.expectEqual(@as(u64, 500), bar.current);
    try std.testing.expectEqual(@as(u64, 1000), bar.total);
}

test "create Bar from build template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.build;
    var bar = try Bar.init(&env, std.testing.io, 100, template.config);
    bar.update(75);
    try std.testing.expectEqual(@as(u64, 75), bar.current);
    try std.testing.expectEqual(@as(u64, 100), bar.total);
}

test "create Bar from test_run template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.test_run;
    var bar = try Bar.init(&env, std.testing.io, 50, template.config);
    bar.inc();
    try std.testing.expectEqual(@as(u64, 1), bar.current);
}

test "create Spinner from download template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.download;
    const spinner = try Spinner.init(
        &env,
        std.testing.io,
        template.label,
        template.spinner,
        false,
    );
    try std.testing.expectEqual(template.spinner, spinner.style);
    try std.testing.expectEqualStrings(template.label, spinner.message);
}

test "create Spinner from build template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.build;
    const spinner = try Spinner.init(
        &env,
        std.testing.io,
        template.label,
        template.spinner,
        false,
    );
    try std.testing.expectEqual(template.spinner, spinner.style);
    try std.testing.expectEqualStrings(template.label, spinner.message);
}

test "create Spinner from test_run template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.test_run;
    const spinner = try Spinner.init(
        &env,
        std.testing.io,
        template.label,
        template.spinner,
        false,
    );
    try std.testing.expectEqual(template.spinner, spinner.style);
    try std.testing.expectEqualStrings(template.label, spinner.message);
}

test "create Spinner from install template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.install;
    const spinner = try Spinner.init(
        &env,
        std.testing.io,
        template.label,
        template.spinner,
        false,
    );
    try std.testing.expectEqual(template.spinner, spinner.style);
    try std.testing.expectEqualStrings(template.label, spinner.message);
}

test "create Spinner from processing template" {
    var env = testEnv();
    defer env.deinit();

    const template = Template.processing;
    const spinner = try Spinner.init(
        &env,
        std.testing.io,
        template.label,
        template.spinner,
        false,
    );
    try std.testing.expectEqual(template.spinner, spinner.style);
    try std.testing.expectEqualStrings(template.label, spinner.message);
}

test "all templates have same width" {
    const dl = Template.download;
    const bl = Template.build;
    const tr = Template.test_run;
    const in = Template.install;
    const pr = Template.processing;

    try std.testing.expectEqual(dl.config.width, bl.config.width);
    try std.testing.expectEqual(bl.config.width, tr.config.width);
    try std.testing.expectEqual(tr.config.width, in.config.width);
    try std.testing.expectEqual(in.config.width, pr.config.width);
}

test "all templates have reasonable width" {
    const templates = .{
        Template.download,
        Template.build,
        Template.test_run,
        Template.install,
        Template.processing,
    };

    inline for (templates) |template| {
        try std.testing.expect(template.config.width >= 20);
        try std.testing.expect(template.config.width <= 100);
    }
}

//! Debug Logging System — Conditional debug output (env-based)
//!
//! Provides structured debug logging controlled by environment variables:
//! - SAILOR_DEBUG=1 - Enable all debug output
//! - SAILOR_DEBUG=module - Enable debug for specific module (e.g., "tui", "arg", "repl")
//! - SAILOR_DEBUG=module:level - Enable with specific level (trace, debug, info, warn, error)
//!
//! Call `init(environ_map)` once at startup (no global env in Zig 0.16); logging is off until then.
//!
//! Example usage:
//! ```zig
//! sailor.debug_log.init(init.environ_map);
//! const log = @import("debug_log.zig");
//! const debug = log.scoped(.tui);
//!
//! debug.trace("Rendering frame {d}", .{frame_count});
//! debug.info("Terminal size: {d}x{d}", .{cols, rows});
//! debug.warn("Widget exceeded bounds: {s}", .{widget_name});
//! debug.err("Failed to render widget: {s}", .{@errorName(e)});
//! ```

const std = @import("std");
const assert = std.debug.assert;

/// Log levels (ordered by severity)
pub const Level = enum(u8) {
    trace = 0,
    debug = 1,
    info = 2,
    warn = 3,
    err = 4,

    /// Parse level from string
    pub fn parse(str: []const u8) ?Level {
        if (std.mem.eql(u8, str, "trace")) return .trace;
        if (std.mem.eql(u8, str, "debug")) return .debug;
        if (std.mem.eql(u8, str, "info")) return .info;
        if (std.mem.eql(u8, str, "warn")) return .warn;
        if (std.mem.eql(u8, str, "error") or std.mem.eql(u8, str, "err")) return .err;
        return null;
    }

    /// Get ANSI color for level
    pub fn color(self: Level) []const u8 {
        return switch (self) {
            .trace => "\x1b[90m", // dark gray
            .debug => "\x1b[36m", // cyan
            .info => "\x1b[32m", // green
            .warn => "\x1b[33m", // yellow
            .err => "\x1b[31m", // red
        };
    }

    /// Get short name for level
    pub fn shortName(self: Level) []const u8 {
        return switch (self) {
            .trace => "TRACE",
            .debug => "DEBUG",
            .info => "INFO ",
            .warn => "WARN ",
            .err => "ERROR",
        };
    }
};

/// Module scope for debug logging
pub const Scope = enum {
    sailor, // general
    term,
    color,
    arg,
    repl,
    progress,
    fmt,
    tui,
    widgets,
    layout,
    buffer,
    events,
    sixel,
    kitty,
    env,
};

/// Global debug configuration (set by `init` from the SAILOR_DEBUG variable)
var global_enabled: bool = false;
var global_scope: ?Scope = null;
var global_level: Level = .debug;

/// Configure debug logging from the injected environment (reads SAILOR_DEBUG).
///
/// Zig 0.16 has no global environment access, so the application calls this once at
/// startup (e.g. with `process.Init.environ_map`). Until `init` runs, logging is disabled.
/// Calling `init` again reconfigures from scratch (a missing variable disables logging).
pub fn init(environ_map: *const std.process.Environ.Map) void {
    // Precondition: the map is a live, addressable value.
    assert(@intFromPtr(environ_map) != 0);

    configure(environ_map.get("SAILOR_DEBUG") orelse "");

    // Postcondition: a scope filter can only exist while logging is enabled.
    assert(global_scope == null or global_enabled);
}

/// Apply a SAILOR_DEBUG value: "", "1", "module" or "module:level".
fn configure(env_debug: []const u8) void {
    global_enabled = false;
    global_scope = null;
    global_level = .debug;

    if (env_debug.len == 0) return;

    // SAILOR_DEBUG=1 - enable all
    if (std.mem.eql(u8, env_debug, "1")) {
        global_enabled = true;
        return;
    }

    // SAILOR_DEBUG=module:level
    if (std.mem.find(u8, env_debug, ":")) |colon_idx| {
        const scope_str = env_debug[0..colon_idx];
        const level_str = env_debug[colon_idx + 1 ..];

        global_scope = parseScopeName(scope_str);
        global_level = Level.parse(level_str) orelse .debug;
        global_enabled = global_scope != null;
    } else {
        // SAILOR_DEBUG=module
        global_scope = parseScopeName(env_debug);
        global_enabled = global_scope != null;
    }
}

/// Parse scope from string
fn parseScopeName(name: []const u8) ?Scope {
    inline for (@typeInfo(Scope).@"enum".field_names) |field_name| {
        if (std.mem.eql(u8, name, field_name)) {
            return @field(Scope, field_name);
        }
    }
    return null;
}

/// Check if logging is enabled for scope and level
fn isEnabled(scope: Scope, level: Level) bool {
    if (!global_enabled) return false;

    // If global scope is set, only log for that scope
    if (global_scope) |s| {
        if (s != scope) return false;
    }

    // Check level threshold
    return @backingInt(level) >= @backingInt(global_level);
}

/// Scoped logger
pub fn scoped(comptime scope: Scope) type {
    return struct {
        /// Log at TRACE level
        pub fn trace(comptime fmt: []const u8, args: anytype) void {
            logImpl(scope, .trace, fmt, args);
        }

        /// Log at DEBUG level
        pub fn debug(comptime fmt: []const u8, args: anytype) void {
            logImpl(scope, .debug, fmt, args);
        }

        /// Log at INFO level
        pub fn info(comptime fmt: []const u8, args: anytype) void {
            logImpl(scope, .info, fmt, args);
        }

        /// Log at WARN level
        pub fn warn(comptime fmt: []const u8, args: anytype) void {
            logImpl(scope, .warn, fmt, args);
        }

        /// Log at ERROR level
        pub fn err(comptime fmt: []const u8, args: anytype) void {
            logImpl(scope, .err, fmt, args);
        }
    };
}

/// Internal logging implementation
fn logImpl(scope: Scope, level: Level, comptime fmt: []const u8, args: anytype) void {
    if (!isEnabled(scope, level)) return;

    const scope_name = @tagName(scope);

    // Format: [LEVEL] scope: message
    // Use std.debug.print which writes to stderr
    std.debug.print("{s}[{s}]\x1b[0m {s}: ", .{
        level.color(),
        level.shortName(),
        scope_name,
    });

    std.debug.print(fmt, args);
    std.debug.print("\n", .{});
}

// ============================================================================
// Tests
// ============================================================================

test "Level.parse" {
    try std.testing.expectEqual(Level.trace, Level.parse("trace").?);
    try std.testing.expectEqual(Level.debug, Level.parse("debug").?);
    try std.testing.expectEqual(Level.info, Level.parse("info").?);
    try std.testing.expectEqual(Level.warn, Level.parse("warn").?);
    try std.testing.expectEqual(Level.err, Level.parse("error").?);
    try std.testing.expectEqual(Level.err, Level.parse("err").?);
    try std.testing.expectEqual(@as(?Level, null), Level.parse("invalid"));
}

test "Level.shortName" {
    try std.testing.expectEqualStrings("TRACE", Level.trace.shortName());
    try std.testing.expectEqualStrings("DEBUG", Level.debug.shortName());
    try std.testing.expectEqualStrings("INFO ", Level.info.shortName());
    try std.testing.expectEqualStrings("WARN ", Level.warn.shortName());
    try std.testing.expectEqualStrings("ERROR", Level.err.shortName());
}

test "parseScopeName" {
    try std.testing.expectEqual(Scope.sailor, parseScopeName("sailor").?);
    try std.testing.expectEqual(Scope.tui, parseScopeName("tui").?);
    try std.testing.expectEqual(Scope.arg, parseScopeName("arg").?);
    try std.testing.expectEqual(@as(?Scope, null), parseScopeName("invalid"));
}

test "scoped logger - basic" {
    const log = scoped(.tui);

    // These should not crash (output depends on env var)
    log.trace("trace message", .{});
    log.debug("debug message", .{});
    log.info("info message", .{});
    log.warn("warn message", .{});
    log.err("error message", .{});
}

test "scoped logger - with args" {
    const log = scoped(.arg);

    log.info("Processing arg {d}: {s}", .{ 1, "test" });
    log.warn("Invalid flag: {s}", .{"--unknown"});
    log.err("Failed with error: {s}", .{"SomeError"});
}

test "multiple scopes" {
    const tui_log = scoped(.tui);
    const arg_log = scoped(.arg);

    tui_log.info("TUI initialized", .{});
    arg_log.debug("Parsing args", .{});
}

test "init reads SAILOR_DEBUG from injected map" {
    var map = std.process.Environ.Map.init(std.testing.allocator);
    defer map.deinit();
    defer configure("");

    init(&map);
    try std.testing.expect(!isEnabled(.tui, .err));

    try map.put("SAILOR_DEBUG", "1");
    init(&map);
    try std.testing.expect(isEnabled(.tui, .debug));
    try std.testing.expect(!isEnabled(.tui, .trace));

    try map.put("SAILOR_DEBUG", "tui:warn");
    init(&map);
    try std.testing.expect(isEnabled(.tui, .warn));
    try std.testing.expect(!isEnabled(.tui, .info));
    try std.testing.expect(!isEnabled(.arg, .err));

    try map.put("SAILOR_DEBUG", "bogus");
    init(&map);
    try std.testing.expect(!isEnabled(.tui, .err));
}

//! Every widget is made in one of three ways:
//!
//! 1. Stateless: no init and deinit, only `Widget{ .field = value }`
//! 2. Allocating: `init(allocator) Widget` and `deinit(self: *Widget) void`
//! 3. Data-driven: `init(items: []const T) Widget`, and no deinit, since it allocates nothing

const std = @import("std");
const testing = std.testing;
const sailor = @import("sailor");

// Import all widgets for reflection
const Block = sailor.tui.widgets.Block;
const List = sailor.tui.widgets.List;
const Table = sailor.tui.widgets.Table;
const Tree = sailor.tui.widgets.Tree;
const TextArea = sailor.tui.widgets.TextArea;
const Paragraph = sailor.tui.widgets.Paragraph;
const Gauge = sailor.tui.widgets.Gauge;
const Input = sailor.tui.widgets.Input;

// Widget lifecycle categories
const LifecyclePattern = enum {
    stateless, // No allocator, no deinit
    allocating, // Takes allocator in init, has deinit
    data_driven, // Takes data in init, no allocations
    invalid, // Inconsistent pattern (should not exist)
};

/// Comptime reflection to audit widget lifecycle patterns
fn detectLifecyclePattern(comptime Widget: type) LifecyclePattern {
    const has_init = @hasDecl(Widget, "init");
    const has_deinit = @hasDecl(Widget, "deinit");

    if (!has_init and !has_deinit) {
        return .stateless;
    }

    if (has_init) {
        const init_fn = @field(Widget, "init");
        const init_info = @typeInfo(@TypeOf(init_fn));

        if (init_info != .@"fn") return .invalid;

        const param_types = init_info.@"fn".param_types;
        if (param_types.len == 0) return .invalid;

        // Check if first parameter is Allocator
        const first_param_type = param_types[0] orelse return .invalid;
        const is_allocator = first_param_type == std.mem.Allocator;

        if (is_allocator and has_deinit) {
            return .allocating;
        } else if (!is_allocator and !has_deinit) {
            return .data_driven;
        } else {
            return .invalid;
        }
    }

    // has_deinit but no init - invalid
    return .invalid;
}

test "no widget mixes the ways" {
    inline for (.{ Block, List, Table, Tree, TextArea, Paragraph, Gauge, Input }) |Widget| {
        testing.expect(detectLifecyclePattern(Widget) != .invalid) catch |err| {
            std.debug.print("{s} mixes them\n", .{@typeName(Widget)});
            return err;
        };
    }
}

test "stateless widgets have no init or deinit" {
    // Block should be stateless - direct construction
    const block = Block{
        .borders = sailor.tui.widgets.Borders.all,
        .title = "Test Block",
    };

    // Should compile and be usable immediately
    _ = block;

    // Should NOT have init() or deinit()
    const has_init = @hasDecl(Block, "init");
    const has_deinit = @hasDecl(Block, "deinit");

    try testing.expect(!has_init);
    try testing.expect(!has_deinit);
}

test "data-driven widgets init without allocator" {
    // List should take data in init, no allocator
    const items = [_][]const u8{ "Item 1", "Item 2", "Item 3" };
    const list = List.init(&items);

    _ = list;

    // Should have init() but NO deinit()
    const has_init = @hasDecl(List, "init");
    const has_deinit = @hasDecl(List, "deinit");

    try testing.expect(has_init);
    try testing.expect(!has_deinit);

    // Init should NOT take Allocator as first parameter
    const init_info = @typeInfo(@TypeOf(List.init)).@"fn";
    const first_param = init_info.param_types[0].?;
    try testing.expect(first_param != std.mem.Allocator);
}

test "data-driven widgets handle empty data" {
    // List with no items should work
    const empty: []const []const u8 = &.{};
    const list = List.init(empty);

    try testing.expectEqual(@as(usize, 0), list.items.len);
    try testing.expectEqual(@as(?usize, null), list.selected);
}

test "stateless widgets are copyable" {
    // Stateless widgets should be trivially copyable
    const block1 = Block{
        .borders = sailor.tui.widgets.Borders.all,
        .title = "Original",
    };

    const block2 = block1; // Should be a simple copy

    try testing.expectEqualStrings(block1.title.?, block2.title.?);
}

test "widget builder pattern preserves lifecycle safety" {
    // Data-driven widgets often use builder pattern
    // Ensure it doesn't violate lifecycle rules

    const items = [_][]const u8{ "A", "B", "C" };
    const list = List.init(&items)
        .withSelected(1)
        .withHighlightSymbol("→ ");

    try testing.expectEqual(@as(?usize, 1), list.selected);

    // Builder methods should return copies (stateless/data-driven)
    // or updated references (allocating)
}

test "data-driven widgets handle null/optional data" {
    // Table with empty columns/rows
    const empty_cols: []const sailor.tui.widgets.Column = &.{};
    const empty_rows: []const sailor.tui.widgets.Row = &.{};
    const table = Table.init(empty_cols, empty_rows);

    try testing.expectEqual(@as(usize, 0), table.columns.len);
    try testing.expectEqual(@as(usize, 0), table.rows.len);
}

test "lifecycle patterns are documented in widget source" {
    // Each widget should document its lifecycle pattern in comments
    // This is a manual check, but critical for maintainability

    // Example expected documentation:
    // /// Lifecycle: Stateless - no init/deinit needed
    // /// Lifecycle: Allocating - requires init(allocator) and deinit()
    // /// Lifecycle: Data-driven - init with data, no deinit
}

//! All tests in this folder that `zig build test` runs, as one program: to link one for each file
//! took a minute. The tests inside `src/` are another program. A new file has to be named here.
//!
//! windows_console_test.zig stands here too and has never been built.

comptime {
    _ = @import("activity_feed_test.zig");
    _ = @import("advanced_profiler_test.zig");
    _ = @import("advanced_widgets_test.zig");
    _ = @import("arg_groups_test.zig");
    _ = @import("box_plot_test.zig");
    _ = @import("bracket_viewer_test.zig");
    _ = @import("bubble_chart_test.zig");
    _ = @import("build_verification_test.zig");
    _ = @import("chord_diagram_test.zig");
    _ = @import("color_theme_test.zig");
    _ = @import("core_coverage_audit.zig");
    _ = @import("cross_platform_test.zig");
    _ = @import("dot_plot_test.zig");
    _ = @import("edge_cases_test.zig");
    _ = @import("env_config_test.zig");
    _ = @import("example_test_patterns.zig");
    _ = @import("flowchart_test.zig");
    _ = @import("funnel_chart_test.zig");
    _ = @import("gantt_test.zig");
    _ = @import("gauge_test.zig");
    _ = @import("grapheme_test.zig");
    _ = @import("hex_editor_test.zig");
    _ = @import("input_test.zig");
    _ = @import("kanban_test.zig");
    _ = @import("keyvalue_viewer_test.zig");
    _ = @import("list_test.zig");
    _ = @import("log_viewer_test.zig");
    _ = @import("matrix_view_test.zig");
    _ = @import("memory_safety_test.zig");
    _ = @import("menu_test.zig");
    _ = @import("mindmap_test.zig");
    _ = @import("minimap_test.zig");
    _ = @import("paragraph_test.zig");
    _ = @import("platform_edge_cases_test.zig");
    _ = @import("radar_chart_test.zig");
    _ = @import("radial_bar_test.zig");
    _ = @import("ring_menu_test.zig");
    _ = @import("sankey_test.zig");
    _ = @import("scrollbar_test.zig");
    _ = @import("select_test.zig");
    _ = @import("smoke_test.zig");
    _ = @import("snapshot_assertions_test.zig");
    _ = @import("span_builder_test.zig");
    _ = @import("spinner_test.zig");
    _ = @import("stopwatch_test.zig");
    _ = @import("stream_graph_test.zig");
    _ = @import("sunburst_chart_test.zig");
    _ = @import("symbols_test.zig");
    _ = @import("tabs_test.zig");
    _ = @import("textarea_test.zig");
    _ = @import("tree_test.zig");
    _ = @import("treemap_test.zig");
    _ = @import("violin_plot_test.zig");
    _ = @import("waterfall_chart_test.zig");
    _ = @import("widget_integration_test.zig");
    _ = @import("widget_lifecycle_test.zig");
    _ = @import("widget_snapshots_test.zig");
    _ = @import("windows_unicode_test.zig");
}

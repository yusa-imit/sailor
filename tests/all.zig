//! All tests in this folder that `zig build test` runs, as one program: to link one for each file
//! took a minute. The tests inside `src/` are another program. A new file has to be named here.

comptime {
    _ = @import("lists_test.zig");
    _ = @import("charts_test.zig");
    _ = @import("bars_test.zig");
    _ = @import("advanced_profiler_test.zig");
    _ = @import("arg_groups_test.zig");
    _ = @import("build_verification_test.zig");
    _ = @import("color_theme_test.zig");
    _ = @import("cross_platform_test.zig");
    _ = @import("edge_cases_test.zig");
    _ = @import("env_config_test.zig");
    _ = @import("gallery_test.zig");
    _ = @import("grapheme_test.zig");
    _ = @import("guide_test.zig");
    _ = @import("overlays_test.zig");
    _ = @import("platform_edge_cases_test.zig");
    _ = @import("public_api_test.zig");
    _ = @import("smoke_test.zig");
    _ = @import("snapshot_assertions_test.zig");
    _ = @import("span_builder_test.zig");
    _ = @import("symbols_test.zig");
    _ = @import("texts_test.zig");
    _ = @import("wide_text_test.zig");
    _ = @import("wrap_test.zig");
    _ = @import("keys_test.zig");
    _ = @import("terminal_test.zig");
    _ = @import("windows_unicode_test.zig");
}

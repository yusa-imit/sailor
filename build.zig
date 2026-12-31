const std = @import("std");

// Build steps:
//   zig build                                        # Build library
//   zig build test                                   # Run all tests and the tidy checks
//   zig build tidy                                   # Run the tidy checks alone
//   zig build benchmark                              # Run performance benchmarks
//   zig build example-hello                          # Build the hello example
//   zig build build-all                              # Compile every example and benchmark
//   zig build -Dtarget=x86_64-linux                  # Cross-compile check
//   zig build -Ddeprecation-mode=error               # Treat deprecations as errors
//   zig build -Ddeprecation-mode=ignore              # Suppress deprecation warnings

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Deprecation mode option: warn (default), error, or ignore
    const deprecation_mode = b.option(
        []const u8,
        "deprecation-mode",
        "How to handle deprecation warnings: 'warn' (default), 'error', or 'ignore'",
    ) orelse "warn";

    // Build options for comptime configuration
    const options = b.addOptions();
    options.addOption([]const u8, "deprecation_mode", deprecation_mode);

    // Library module — consumed by other projects via build.zig.zon
    const sailor_module = b.addModule("sailor", .{
        .root_source_file = b.path("src/sailor.zig"),
        .target = target,
        .optimize = optimize,
    });
    sailor_module.addImport("build_options", options.createModule());

    add_tests(b, sailor_module, options, target, optimize);

    // Compile-only aggregate that CI runs, so an example or benchmark that stops building fails
    // the build instead of rotting unnoticed (plan 002 item 2).
    const build_all_step = b.step("build-all", "Compile every example and benchmark");
    add_benchmarks(b, sailor_module, target, optimize, build_all_step);
    add_examples(b, sailor_module, target, optimize, build_all_step);
}

/// The `test` and `tidy` steps: the tests inside `src/`, the files that `tests/all.zig` names as
/// one program, and the tidy checker with its own tests.
fn add_tests(
    b: *std.Build,
    sailor_module: *std.Build.Module,
    options: *std.Build.Step.Options,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const lib_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/sailor.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true, // Required for env.zig tests (setenv/unsetenv)
        }),
    });
    lib_tests.root_module.addImport("build_options", options.createModule());

    const all_tests = b.addTest(.{
        .name = "all_tests",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/all.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    all_tests.root_module.addImport("sailor", sailor_module);

    const tidy_unit_tests = b.addTest(.{
        .name = "tidy_tests",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build_support/tidy.zig"),
            .target = b.graph.host,
            .optimize = .debug,
        }),
    });

    const test_step = b.step("test", "Run all tests and the tidy checks");
    test_step.dependOn(&b.addRunArtifact(lib_tests).step);
    test_step.dependOn(&b.addRunArtifact(all_tests).step);
    test_step.dependOn(&b.addRunArtifact(tidy_unit_tests).step);
    test_step.dependOn(add_tidy(b));
}

/// Tiger Style tidy checker: line/function length, banned patterns, baseline ratchet.
fn add_tidy(b: *std.Build) *std.Build.Step {
    const tidy_exe = b.addExecutable(.{
        .name = "tidy",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build_support/tidy_main.zig"),
            .target = b.graph.host,
            .optimize = .debug,
        }),
    });

    // Plain string args (not addDirectoryArg/addFileArg): tidy prints and records paths
    // relative to the repo root (e.g. "src/repl.zig") in `tidy_baseline.txt`, so it must see
    // literal relative paths, not LazyPath-resolved absolute ones. Relies on `zig build` being
    // invoked from the repo root, matching every other Run step's implicit inherited cwd here.
    const tidy_run = b.addRunArtifact(tidy_exe);
    tidy_run.addArg("check");
    tidy_run.addArg("src");
    tidy_run.addArg("tests");
    tidy_run.addArg("build.zig");
    tidy_run.addArg("tidy_baseline.txt");

    const tidy_step = b.step(
        "tidy",
        "Run Tiger Style tidy checks (line/function length, bans, baseline ratchet)",
    );
    tidy_step.dependOn(&tidy_run.step);
    return tidy_step;
}

/// Example applications: `example-NAME` builds and installs one, `build_all_step` compiles all.
fn add_examples(
    b: *std.Build,
    sailor_module: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    build_all_step: *std.Build.Step,
) void {
    const examples = [_]struct {
        name: []const u8,
        source: []const u8,
        description: []const u8,
    }{
        .{ .name = "hello", .source = "examples/hello.zig", .description = "Build and run hello example" },
        .{ .name = "counter", .source = "examples/counter.zig", .description = "Build and run counter example" },
        .{ .name = "dashboard", .source = "examples/dashboard.zig", .description = "Build and run dashboard example" },
        .{ .name = "dashboard-advanced", .source = "examples/dashboard_advanced.zig", .description = "Build and run advanced dashboard (v1.32.0 features: nested grids, aspect ratios, margins, debugging)" },
        .{ .name = "task_list", .source = "examples/task_list.zig", .description = "Build and run task list example" },
        .{ .name = "layout_showcase", .source = "examples/layout_showcase.zig", .description = "Build and run layout showcase (v1.2.0 features)" },
        .{ .name = "widget_gallery", .source = "examples/widget_gallery.zig", .description = "Interactive widget gallery with code examples (v1.18.0)" },
        .{ .name = "plugin_demo", .source = "examples/plugin_demo.zig", .description = "Plugin architecture demo — custom widgets & composition (v1.23.0)" },
        .{ .name = "animation_demo", .source = "examples/animation_demo.zig", .description = "Animation & transitions demo — easing functions, timers, color animation (v1.24.0)" },
        .{ .name = "form_demo", .source = "examples/form_demo.zig", .description = "Form & validation demo — registration/login with validators (v1.25.0)" },
        .{ .name = "error_handling", .source = "examples/error_handling_demo.zig", .description = "Error handling demo — structured errors, debug logging, recovery strategies (v1.30.0)" },
        .{ .name = "profile_demo", .source = "examples/profile_demo.zig", .description = "Profiling demo — render profiler, memory tracker, event loop profiler, widget metrics (v1.31.0)" },
        .{ .name = "accessibility_demo", .source = "examples/accessibility_demo.zig", .description = "Accessibility demo — tab navigation, focus management, disabled widgets, keyboard navigation (v1.35.0)" },
        .{ .name = "metrics_dashboard", .source = "examples/metrics_dashboard.zig", .description = "Performance metrics dashboard — render/memory/event monitoring, 3 layout modes (v1.36.0)" },
        .{ .name = "migration_demo", .source = "examples/migration_demo.zig", .description = "Migration demo — v1.x to v2.0.0 API side-by-side comparison (v1.37.0)" },
        .{ .name = "gallery", .source = "examples/gallery.zig", .description = "Static widget gallery" },
        .{
            .name = "clipboard_demo",
            .source = "examples/clipboard_demo.zig",
            .description = "Clipboard demo — OSC 52 copy, paste splitting, history",
        },
    };

    inline for (examples) |example| {
        const exe = b.addExecutable(.{
            .name = example.name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(example.source),
                .target = target,
                .optimize = optimize,
            }),
        });

        exe.root_module.addImport("sailor", sailor_module);

        const install = b.addInstallArtifact(exe, .{});
        const step_name = b.fmt("example-{s}", .{example.name});
        const step = b.step(step_name, example.description);
        step.dependOn(&install.step);
        build_all_step.dependOn(&install.step);
    }
}

/// Benchmark executables: `benchmark` and `bench-large-data` build and run on their own steps,
/// and both are compiled (not run) by `build_all_step`.
fn add_benchmarks(
    b: *std.Build,
    sailor_module: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    build_all_step: *std.Build.Step,
) void {
    // Benchmark executable
    const bench_exe = b.addExecutable(.{
        .name = "benchmark",
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/benchmark.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    // Add sailor module to benchmark executable
    bench_exe.root_module.addImport("sailor", sailor_module);

    const bench_install = b.addInstallArtifact(bench_exe, .{});
    const bench_step = b.step("benchmark", "Build and run performance benchmarks");
    bench_step.dependOn(&bench_install.step);

    const bench_run = b.addRunArtifact(bench_exe);
    bench_run.step.dependOn(&bench_install.step);
    bench_step.dependOn(&bench_run.step);

    // Large data benchmark (v1.21.0)
    const large_data_bench_exe = b.addExecutable(.{
        .name = "large_data_bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("benchmarks/large_data_bench.zig"),
            .target = target,
            .optimize = .fast, // Use optimized build for accurate benchmarks
        }),
    });
    large_data_bench_exe.root_module.addImport("sailor", sailor_module);

    const large_data_bench_install = b.addInstallArtifact(large_data_bench_exe, .{});
    const large_data_bench_step = b.step(
        "bench-large-data",
        "Run large data streaming benchmarks (1M items)",
    );
    large_data_bench_step.dependOn(&large_data_bench_install.step);

    const large_data_bench_run = b.addRunArtifact(large_data_bench_exe);
    large_data_bench_run.step.dependOn(&large_data_bench_install.step);
    large_data_bench_step.dependOn(&large_data_bench_run.step);

    build_all_step.dependOn(&bench_install.step);
    build_all_step.dependOn(&large_data_bench_install.step);
}

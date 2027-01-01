# sailor

> A Zig TUI framework and CLI toolkit with zero dependencies.

sailor is a library for building terminal applications in Zig 0.17: a CLI layer (argument parsing,
styled output, REPL, progress bars, result formatters) and an immediate-mode, ratatui-style TUI
core (cell buffer, constraint layout solver, themes, input handling) with the common widgets.

v4.0.0 has 207 more modules, which no program needed. They are gone, and v5.0.0 will be the first release
without them: see [ADR 0002](docs/adr/0002-sailor-keeps-what-is-used.md).

**What is there:**

- **CLI layer**: `term`, `color`, `arg` (flags, subcommands, did-you-mean), `repl` (line editor,
  history, completion), `progress` (bar, spinner), `fmt` (table, JSON, CSV, plain).
- **TUI core**: double-buffered diffing renderer, constraint layout, flexbox, theming, async event
  loop, mouse input.
- **Widgets**: Block, Paragraph, List, Table, Tree, Input, TextArea, Tabs, Menu, Select, Checkbox,
  Dialog, Popup, Notification, StatusBar, Scrollbar, Gauge, Spinner, and the plain charts: Sparkline,
  BarChart, LineChart, Histogram, ScatterPlot and TimeSeriesChart.
- **Library discipline**: no global state, you inject the allocator and `std.Io`, all output
  goes through a caller-supplied `std.Io.Writer`, never straight to stdout.
- **Zero dependencies**: Zig standard library only.

## Requirements

Zig **0.17.1** (`minimum_zig_version` in `build.zig.zon`). CI runs the tests on Linux x86_64,
macOS ARM64 and Windows x86_64, and cross-compiles six targets on every pull request.

## Installation

```bash
zig fetch --save https://github.com/yusa-imit/sailor/archive/refs/tags/v4.0.0.tar.gz
```

This writes the dependency with its hash into your `build.zig.zon`. Then in `build.zig`:

```zig
const sailor = b.dependency("sailor", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("sailor", sailor.module("sailor"));
```

## Quick start

Widgets are plain structs with `render(self, buffer: *Buffer, area: Rect)`. This draws one into a
buffer. The [guide](docs/guide.md) goes on to a program that fills the screen, and
`zig build example-gallery && zig-out/bin/gallery` shows all widgets:

```zig
const std = @import("std");
const sailor = @import("sailor");

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;

    var buffer = try sailor.tui.Buffer.init(gpa, 40, 5);
    defer buffer.deinit();

    const block: sailor.tui.widgets.Block = .{ .title = "Hello, sailor" };
    block.render(&buffer, .fromSize(40, 5));
}
```

`main` takes `std.process.Init` because Zig 0.16 and later hand the binary its `gpa`, `io` and
environment there. Anything in sailor that touches the clock, the filesystem or the terminal
takes an `io: std.Io` argument, first after the receiver; libraries never construct one.

## Modules

| Module | Description |
|--------|-------------|
| `term` | Raw mode, key reading, TTY detection, terminal size (POSIX and Windows backends) |
| `color` | ANSI 16/256/truecolor styling, `NO_COLOR` support |
| `arg` | Flag and subcommand parser, generated help, did-you-mean suggestions |
| `repl` | Line editor, history, completion, multi-line validation |
| `progress` | Progress bar, spinner, and several of them at once |
| `fmt` | Table, JSON, CSV and plain-text result formatters |
| `tui` | Buffer, layout solver, style, theming, widgets, event loop |

Modules are layered `term → color → arg → repl → progress → fmt → tui`; lower layers never
import higher ones, so `sailor.color` can be used without pulling in `sailor.tui`.

## Documentation

- [Guide](docs/guide.md): every module and widget, with code that the tests compile
- [ADR 0002](docs/adr/0002-sailor-keeps-what-is-used.md): what belongs into sailor, and what does not
- [Changelog](CHANGELOG.md)
- Runnable programs in [`examples/`](examples/)

## Development

```bash
zig build              # library and CLI
zig build test         # all tests plus the tidy check
zig fmt --check src build.zig
zig build example-gallery && zig-out/bin/gallery
```

The `tidy` step enforces the Tiger Style limits (line and function length, `//!` headers,
no unproven `catch unreachable`) against the ratchet in `tidy_baseline.txt`, which may only
shrink.

## Platform support

| Platform | x86_64 | ARM64 |
|----------|--------|-------|
| Linux | cross-compiled in CI; tests run on x86_64 | cross-compiled in CI |
| macOS | cross-compiled in CI | tests run in CI |
| Windows | tests run in CI | cross-compiled in CI |

## Design principles

- **Immediate mode**: no persistent widget tree; every frame builds, renders and diffs.
- **Writer-based output**: everything goes through a caller-supplied `std.Io.Writer`.
- **Typed errors for user data**: malformed input and failed I/O are returned, not asserted;
  caller contract violations are asserted (Tiger Style).
- **Explicit allocation**: callers pass the allocator; limits are visible in signatures.
- **Modular**: use only the layers you need.

## Inspiration

- [ratatui](https://github.com/ratatui-org/ratatui) (Rust): widget architecture and layout
- [bubbletea](https://github.com/charmbracelet/bubbletea) (Go): event-driven TUI model

## Contributing

Run `zig build test` and `zig fmt --check src build.zig` before opening a pull request, and
follow the existing code style.

## License

MIT, see [LICENSE](LICENSE).

# Changelog

All notable changes to sailor. Versions follow semantic versioning; a MAJOR bump means a
consumer has to change code. History before v3.0.0 is summarised in
[`docs/plans/000-inherited.md`](docs/plans/000-inherited.md) and in the git tags.

## [Unreleased]

sailor gets smaller: what no program uses goes, see
[ADR 0002](docs/adr/0002-sailor-keeps-what-is-used.md). `git show v4.0.0:src/PATH` has every file.

### Removed

- 18 charts: `AreaChart`, `BulletChart`, `BumpChart`, `CalendarHeatmap`, `CandlestickChart`,
  `DonutChart`, `ErrorBarChart`, `GanttChart` of `gantt_chart`, `Heatmap`, `IcicleChart`,
  `MosaicPlot`, `ParallelCoordinates`, `ParetoChart`, `PieChart`, `ProgressRing`, `RidgelinePlot`,
  `SlopeChart` and `WordCloud`.
- 38 widgets for decoration, input and commands: `Accordion`, `AnimatedBorder`, `AnimatedText`,
  `Autocomplete`, `Breadcrumb`, `Calendar`, `Carousel`, `ColorPicker`, `ColorSwatch`, `CommandBar`,
  `CommandPalette`, `CompletionPopup`, `ContextMenu`, `CountdownTimer`, `DagWidget`, `DiffStat`,
  `FilterBar`, `FlowText`, both `Form`s, `KeyMap`, `DashboardLayout`, `MasterDetail`, `Marquee`,
  `NumberInput`, `Pagination`, the widget `ParticleSystem`, `Pipeline`, `RangeSlider`, `Rating`,
  `SplitText`, `SplitPane`, `StatusGrid`, `Stepper`, `Timeline`, `ToastManager`, `ToggleSwitch` and
  `Wizard`; and `fuzzy`.
- 27 editors, lists, tables and network widgets: `ChunkedBuffer`, `ConfigEditor`, `DiffViewer`,
  `EditableTable`, `Editor`, `FileBrowser`, `FilterableList`, `HexViewer`, `HttpClient`,
  `JsonBrowser`, `Markdown`, `MultiSelectList`, `MultiCursorEditor`, `Pager`, `RecordEditor`,
  `ReorderableList`, `RichTextInput`, `StreamingTable`, the widget `TaskRunner`, `TerminalWidget`,
  `TreeTable`, `VirtualList`, `VirtualTable` and `WebSocket`; and `datasource`, `RichTextParser` and
  `syntax`. The benchmark `bench-large-data` measured only these.
- 23 widgets that only silica showed, which has no screen any more: `ActivityFeed`, `BoxPlot`,
  `BracketViewer`, `BubbleChart`, `ChordDiagram`, `DotPlot`, `FlowChart`, `FunnelChart`, `gantt`,
  `HexEditor`, `KanbanBoard`, `MatrixView`, `MindMap`, `RadarChart`, `RadialBar`, `RingMenu`,
  `SankeyDiagram`, `StopWatch`, `StreamGraph`, `SunburstChart`, `Treemap`, `ViolinPlot` and
  `WaterfallChart`.
- Modules for language models, `llm_client`, `layout_intelligence`, `natural_language_commands` and
  `smart_autocomplete`. The client never sent a request.
- Tools for developers of programs: `bench`, `debug_log`, `developer_console`, `docgen`,
  `error_context`, `event_metrics`, `memory_metrics`, `render_metrics`, `stack_trace`, and of `tui`
  `audit`, `error_recovery`, `hotreload`, `inspector`, `session` and the widgets `DebugOverlay`,
  `Inspector`, `MetricsDashboard`, `MetricsPanel`, `PerformanceProfiler`, `ThemeEditor` and
  `WidgetDebugger`. `profiler` stays.
- Pictures and effects, all of `tui`: `sixel`, `kitty`, `iterm2`, `ansi_art`, `image_renderer`,
  `adaptive_renderer`, `animation`, `transition`, `transitions`, `particles`, `effects`, `blur`,
  `gradient` and `shadow`.
- State, app frame and special input: `accessibility`, `aria`, `clipboard`, `command`,
  `deprecation` with its build option, `eventbus`, `focus`, `focus_trap`, `keybindings`,
  `middleware`, `paste`, `pool`, `signal`, `state_persist`, `store`, `taskrunner`, `termcap`,
  `terminal_caps`, `terminal_detect`, `testing`, `thunk`, `undo_middleware`, `validation`, and of
  `tui` `app`, `batch`, `budget`, `buffer_compression`, `composition`, `debounce`, `gamepad`, `grid`,
  `incremental_layout`, `input_map`, `keybinding`, `keyboard_nav`, `layout_cache`, `lazy`,
  `line_break`, `mouse_trait`, `overlay`, `platform_opts`, `quirks`, `responsive`, `router`,
  `screen`, `screen_reader`, `statusline`, `theme_loader`, `timer`, `touch`, `validators`, `virtual`,
  `widget_helpers`, `widget_state`, `widget_trait`, `workspace` and the `Reactive` widgets. `Event`
  has no `gamepad` and `touch` any more.
- Of `tui.layout`: `LayoutDebugger`, `Margin` and `Padding` with `withMargin`, `withPadding` and
  `withAspectRatio` of `Rect`, `.aspect_ratio`, which was the same as `.percentage = 100`, and the second
  names of the constraints, such as `Constraint.len(3)` for `.{ .length = 3 }`. `examples/dashboard_advanced.zig`
  showed them.
- The functions of the widgets that set one field, such as `withTitle` and `init`. Write the fields:
  `.{ .ratio = 0.5, .block = .{ .title = "CPU" } }`.
- What moved the selection or the scrolling of a list, a table, a menu or a group, such as `scrollDown`,
  `focusNext` and `saveState`. Both are fields, and a widget keeps no state. With them goes the line of
  `Select`, `CheckboxGroup` and `RadioGroup` that named keys, which these widgets never read.
- The functions that moved an `Input`, a `LogViewer`, a `ScrollView`, a `Scrollbar` or a `Spinner`, for the
  same reason, and of a `LogEntry` the time and the source, which no widget showed.
- What showed a `Tooltip` or a `Notification` for a time: `show`, `hide`, `dismiss`, `tick`, a delay, a timeout,
  and the colors that came up. A program draws them as long as they are to be seen, and has the clock for it.
- `ColumnWidth.max`, which was the same as `.fixed`, `MenuItem.action`, which nothing called, and
  `symbols.radio` and `symbols.checkbox`.
- What did not compile when a program called it: `term.windows` with its pseudo console,
  `GraphemeIterator.prev`, and `RenderHooks` of `tui`, which only `Terminal.draw` called.
- Of `term`: the questions about single capabilities (XTGETTCAP) with the `MockTerminal` for them,
  `SynchronizedOutput`, `FocusTracking`, `writeHyperlinkWithParams`, `isPasteStart` and the like, `win32`, and
  `isatty`, which is `file.isTty(io)`.
- Of `fmt`: `JsonArray` and `JsonObject`, which could do less than `std.json.Stringify`, `Plain`, which was
  `print("{s}: {s}\n", …)`, `Mode`, and the least width and the padding of a table.
- `color.ColorTheme`, beside which `tui.theme` has the themes, with the question to the terminal for its
  background that only it asked; `SpanBuilder` and `LineBuilder`; and the functions for what the fields say, such
  as `Style.withForeground(.red).withBold()` for `.{ .fg = .red, .bold = true }` and `Span.raw("text")` for
  `.{ .content = "text" }`.
- Of `Buffer`: `getConst`, `getChar`, `getStyle`, `getLine`, `clearArea`, `clone`, `resize` and `check_invariants`, and of
  `Cell` all functions. `get` gives a cell with its character and style. `Terminal.clear` too, which `draw` does, and
  `Frame.setString` and `Frame.fill`, which `frame.buffer` has.
- `grapheme`, which no program used. It counted a family of emoji as two cells, while everything that sailor draws
  counts each character. Use `unicode`, which the widgets and the line editor do as well.
- `env.get`, which copied a text for `environ_map.get(key) orelse default`.
- `arg.Commands`, which no program used. `parseFlags` reads the flags before a command, and another parser those
  behind it. `arg.closest` finds the name that was meant.
- Of the event loop: `spawnTask` with its threads, for which `std.Io` has `async`, and `pushEvent`, `requestQuit`
  and the queue, which only the tasks needed. And `DoubleClickDetector`, which only its tests asked.
- `Viewport`, which showed a part of a larger buffer, as `ScrollView` does, and `tui.test_utils`. To test what is
  drawn, draw it into a `Buffer` and read the cells.
- Six examples that drew one picture and ended, or only wrote the names of the widgets and code that did not
  compile. `examples/gallery.zig` takes their place.
- The documents for v1 to v3: 56 of the 130 names that they used are in no file of `src`. One guide
  takes their place. And the scripts and the example for the way from v1 to v2.

### Changed

- **Breaking**: `Terminal.draw` takes a context for its function, as `std.sort` does:
  `terminal.draw(writer, &app, render)` calls `render(&app, frame)`. It did not compile before.
- **Breaking**: functions that write take a `*std.Io.Writer`. They took `anytype`.
- **Breaking**: `KeyCode.char` is a `u21`, so that every letter has a place in it. It was a `u8`.
- **Breaking**: `term.readByte` returns `error.EndOfStream` when the terminal is closed. It returned
  null, as for a time without a byte, so that a loop around it never ended.
- `tui.input.Decoder` takes the place of `async_loop.decodeEventBytes`.
- **Breaking**: `Repl.init(gpa, io, config)` does not ask the environment for colors. The prompt has those of
  `prompt_style`, which is plain. It was cyan, or not at all with `.color = false`. `enable_bracketed_paste` is gone,
  since a paste without it runs each of its lines.
- **Breaking**: `after.writeChanges(before, writer)` takes the place of `buffer.diff` and `buffer.renderDiff`, and
  needs no memory. It does not end a style that it has not begun.
- `{f}` prints what is in a `Buffer` as text, for a test. `Buffer.get` returns the cell and not a pointer to it.
- **Breaking**: `env.getBool` is the default when the variable has neither yes nor no in it, as `getInt` is when there
  is no number. It was false, also with a default of true.
- **Breaking**: the parser of `arg` returns each value with the type of its flag: `parser.get("jobs")` is an `i64` if the
  flag has a default, and a `?i64` if not. It takes the place of `getInt("jobs", 1)` and the like, which returned the
  default when the flag was of another type. `all` gives each value of a flag that is given several times.
- **Breaking**: after `error.InvalidArgument`, `parser.problem` says what is wrong, also as a sentence with `{f}`. A
  program could not find out which argument it was. `.required` is gone: it also refused `--help` alone.
- The parser reads `-j4`. It took the word behind that as the value, and forgot the 4. `--` ends the flags, and a
  negative number is a word. Two letters that are swapped count as one mistake for "Did you mean".
- **Breaking**: `tui.FlexBox` does what it says. `.wrap` had no effect, an item that was not stretched was as high as
  it was wide, cells got lost when items grew, and one that was too wide went out of the area. `place` gives the
  places, and an item is `.{ .basis = 20, .grow = 1, .across = 3 }`, where `across` is its height in a row.
- **Breaking**: `tui.Events` takes the place of `AsyncEventLoop`, which also waited for its own tasks:
  `try events.next(250)` for `try loop.pollEvent(.timeout, 250)`, and `next(null)` waits for as long as it takes.
  It tells of a new size of the terminal with `.resize`, which no program ever got.
- `Paragraph` wraps. `wrap` was `.word` before, but had no effect. `.wrap = .none` cuts lines off as
  before. `scroll` counts the rows that are seen, and `rowCount` says how many there are.
- **Breaking**: `tui.text_measure` is gone. `unicode.UnicodeWidth.textWidth` is the width of a text,
  and `Line.width` that of a line. A tab takes one cell, as it is drawn; it was measured as four.
- **Breaking**: there is one `Color` and one `Style`, for lines and for widgets. `color.Style` had its own, with
  `.{ .fg = .{ .basic = .red }, .attrs = .{ .bold = true } }` for `.{ .fg = .red, .bold = true }`. It also wrote
  the codes for the colors that were not set. `Color.hex(0xff8800)` takes the place of `fromRgb` and `fromHex`,
  `.{ .indexed = 208 }` that of `fromIndexed`, and `.bright_black` that of `.gray`, which was the same.
- **Breaking**: a `fmt.Table` has `.columns` and `.rows`, as the widget has, and a `write`. Each column has its own
  `.max_width`, which also holds for the title. Without borders there is a line below each title, and nothing
  behind the last text. `fmt.Csv` is a struct with a writer, without a type as argument.
- Control characters in a text do not reach the terminal through a `fmt.Table`, so a result cannot clear the screen.
- A row of CSV with one empty field is `""` and not an empty line, which many programs skip.
- **Breaking**: a `progress.Bar` and a `Spinner` are what they show, as the widgets are, and keep no state:
  `.{ .done = 1, .total = 3 }`, with `write` for `render`. They ask neither the environment nor the clock: give them
  a `.style` and `.elapsed`. `progress.Lines` writes some of them over the time before, as `renderLine` and `Multi`
  did. Several threads that share one need a lock of their own. The five `Template`s are gone.
- A bar says 100.0% only when all is done. It said so from 99.95% on. With nothing to do it is full, not empty.
- **Breaking**: `symbols` is gone. The characters of a frame are `Block.BorderSet`, of which `.of("=|++++")` makes one
  of your own, and the frames of a spinner are in `progress.spinners`, for both. Of the frames, `wavy` and `outer_3d`
  went. So did `BoxSet.drawBox` and what else drew without a `Buffer`.
- `printStyled` with the style `.{}` writes plain text.
- **Breaking**: a `tui.Theme` has styles and not colors: `theme.success` for `theme.success_style()`. The themes are
  in it, `.nord` for `tui.theme.nord`, and `Theme.named("nord")` finds one. `muted` is no longer dim as well, which
  hid it on many terminals.
- **Breaking**: each thing has one name. The widgets are in `tui.widgets`, and what belongs to one alone is in it:
  `Table.Row` and `Table.Column`, `Tree.Node`, `LogViewer.Entry`, `Menu.Item`, `Block.Borders`. They had names such
  as `widgets.Row`, `widgets.TreeNode` and `tui.Spinner` beside. `tui` has short names only for what nearly every
  program needs, and `sailor` has the modules: `sailor.Style` is `sailor.tui.Style`, and `tui.MouseEvent` is
  `tui.mouse.MouseEvent`.
- **Breaking**: all widgets are drawn in the same way. `render` of `Popup`, `Notification` and
  `Canvas` returned an error that never came, and `Tooltip` took the buffer by value.
- `Popup`, `Dialog`, `Notification` and `Tooltip` draw the same box: a `.text` with an empty cell on both of its
  sides in a `.block`, as large as it needs to be. A text that is wider than four of five columns goes on in the
  next row; `Notification` and `Tooltip` cut it off. `width` and `height` count cells, or are null. In a `Popup`
  30 was 30 percent and 130 was 130 cells. The title is the one of the block: `.block = .{ .title = "Delete" }`.
- `Popup` stands at `.x` and `.y` percent of the free place: 0 is at the left and at the top, 100 at the right
  and at the bottom.
- The level of a `Notification` is `.err`, as in a `LogViewer`. It was `.error_`.
- A `Tooltip` needs its `.target`, and stands above the middle of it. Its arrow has a cell of its own.
- `layout.split` follows one rule if there is no room for all parts: first each `.min` gets its cells,
  then each `.length`, and then the others. Up to now it depended on what stood together: a `.min` of 5
  beside a `.length` of 5 got 3 of 8 cells, and one that was larger than the area got more cells than there are.
  With room for all, nothing changes.
- A `Table`, a `RadioGroup`, a `CheckboxGroup`, a `Select` and a `Menu` show the rows around the selected
  or focused one, as `List` and `Tree` did. None of them stays empty when it is scrolled too far.
- `Menu.selected` is a path, `&.{ 2, 0 }` for the first item in the submenu of the third one. An open
  submenu had no selected item.
- `Table` draws a row as a whole, with the cells between the columns. Columns share the width of the table
  if they have no `.width`; the first one took all of it. 64 of them can be shown, where there was nothing
  with more than 16.
- `Select` takes `.selected = &.{ true, false }` from you, `.focused` in place of `.current`, and its height
  from the area. `focused = null` is for a group that does not get the keys.
- `KeyValueViewer.key_width` is a number, or null for as wide as the longest key.
- `Input.cursor` is a byte of the text, as the one of `TextArea` was, and no longer a character. Null, which is
  what it is if you say nothing, shows none. An empty `Input` with a placeholder shows its cursor too.
- `TextArea.cursor` is `.{ .line = 1, .byte = 4 }` in place of `cursor_row` and `cursor_col`, and `selection` has
  two such places. `scroll_x` counts cells and moves all lines together. Up to now the line of the cursor moved
  alone, beside lines that stood still. The colors of a selection and of the cursor are added to the ones of the
  text. They took their place.
- `wrap` of a `TextArea` is the one of `Paragraph`. The last cell of its rows is for the cursor.
- A `ScrollView` shows a part of a `Buffer` that you have drawn. It called a function without a context, which
  could not know what to draw.
- `.justify` of a `Paragraph` leaves the last row of each line as it is, also if it is the only one.
- `Paragraph.rowCount` takes a width, and `LogViewer` has `.offset`, as `List` has it.
- `LineChart`, `ScatterPlot` and `TimeSeriesChart` draw the same axes. The legend stands above the plot,
  the numbers take the room that they need, and the name of the axis below has its own row. Names and
  numbers that share a place no longer run over each other. `marker` is a character, no text.
- A `TimeSeriesChart` takes `.samples = &.{ .{ .time = 1700000000, .value = 10 } }` in place of two lists,
  and needs no `init` and `deinit`. `.marker = null` is for a line without points.
- The line of a chart has a gap where a value is NaN or infinite. `LineChart` drew it in the middle.
- A `Histogram` leaves out a count that is wider than its bar. The next bar hid a part of it, so that it
  showed another number.
- `Sparkline.bars` is a list of characters, `&.{ ' ', '.', ':', '#' }`. It was a text that each bar read anew.
- A byte that is no UTF-8 shows as `U+FFFD`. It showed as a character of Latin-1, or as a space.

### Added

- [`docs/guide.md`](docs/guide.md), for every module and widget that stays. A test compares its code
  with code that runs.
- `examples/gallery.zig` shows all widgets on five pages, and takes keys.
- `Terminal.fit` and `resize` follow the size of the terminal. `examples/counter.zig` is a whole
  program that takes keys. It drew one frame before.
- `tui.input.Decoder` turns the bytes of a terminal into keys and mouse events, however they are cut
  into pieces: letters of any script, keys with control, alt and shift, and all sequences that
  `Event` has a place for.
- `Terminal.initSize` for a part of the terminal, or a test without one.
- `is_secret` of a `Repl` says which lines are not to be remembered, such as those with a password.
- `tui.wrap` breaks the text of a line into rows of a number of cells.
- `Buffer.drawText` draws the start of a text that fits into a number of cells, and returns how many
  it takes. `unicode.decode` takes the first character from a text.

### Fixed

- `term.getSize` says that there is no terminal, also in a small build without libc. Such a program took a size out
  of nowhere, such as 4801x8424, when its output went into a file.
- `color.ColorLevel.detect` finds the colors of a console of Windows, which has no `TERM`, and turns
  them on. It said that there are none.
- In raw mode on Windows, Ctrl+C is a key as on other systems. It ended the program.
- Several bars at once, `progress.Multi`, no longer write over the lines that stood above them.
- `high_contrast_light` had two colors with less than the contrast of 7 to 1 that it promised.
- `Terminal.draw` works. It begins each frame with an empty buffer, so what is not drawn again goes
  away.
- A character of two cells, as Korean, Chinese and Japanese ones are, no longer moves what stands
  behind it on its line. What such a character has hidden comes back when it goes.
- More characters have the right width, from the tables of Unicode: `ㅋ`, `㈜` and `✅` take two
  cells, and marks of Thai, Arabic and other scripts take none.
- All widgets draw and measure text in cells. `List`, `Table`, `StatusBar`, `Gauge`, `Notification`,
  `Popup` and `KeyValueViewer` drew each byte by itself, so that text with other letters than those
  of ASCII was not readable; the title of a `Block`, the buttons of a `Dialog`, `Input`, `LogViewer`,
  `LineChart`, `Spinner`, `Tooltip` and `Line.width` counted bytes or characters.
- `Paragraph`, and with it the message of a `Dialog`, draws characters and not bytes.
- `fmt.Table` counts cells, so that its columns stand under each other with Korean text or `é` too,
  and breaks a cell that is too wide between characters, where it cut them in the middle. A cell of
  several lines makes its column as wide as the longest of them, not as all together.
- `AsyncEventLoop` took a click for the keys `5` and `M` and left out letters other than those of
  ASCII, keys with control or shift such as `Ctrl+Right`, and `Shift+Tab`. `.nonblocking` never
  looked at the terminal.
- `mouse.parseSGR` knows a drag or a turn of the wheel with a key held, and a move without a button.
  `disableTracking` takes back all that `enableTracking` has asked for.
- `Repl.readLine` waits for keys. In a terminal it ended at once, as if the input was at its end. It
  takes letters of any script, several keys that come together, and a paste in pieces, and moves the
  cursor by characters and cells. The terminal is in raw mode only while a line is read.
- `Repl` shows a text of several lines, or one that is longer than the terminal is wide, once. It
  repeated its first rows with every key. Its history file keeps such a text as one, with `U+0001`
  for its line ends; it came back as several.
- `Repl` adds each line to its history file at once. It wrote the file anew at its end: of two programs
  only the last one's lines were left, those of a program that was stopped were lost, and so was all
  that a file of more than 10 MB had. Others on the machine cannot read a new file. The first line after one
  without an end, as an editor may leave it, became one with it.
- A completion in `Repl` takes the place of the word that was begun: `sel` and Tab gave `selselect`. If
  there are several, Tab lists them.
- `term.RawMode` keeps what was typed before it begins, and a `read` waits for a byte in it.
- `Popup`, `Dialog`, `Notification` and `Tooltip` clear their place, and give it their background
  color. What stood behind them showed between their words and in their empty rows.
- A tab and a line end within a row, as in an item of a `List`, are drawn as a space. They took no
  place, so that words ran together. In `fmt.Table` they moved what stands behind them.
- The arrow of a `Tooltip` stood on its target and hid a cell of it. At the right edge its text was cut off, and in
  an area that did not begin at the top left it stood in the wrong place.
- The cursor of a `TextArea` is always seen. In wrapped lines it could be below the last row, and there was none
  behind a row that was full.
- A `LogViewer` has a space behind each of its tags. `[TRACE]`, `[DEBUG]` and `[FATAL]` had none. It is not empty
  when it is scrolled too far.
- A `Tree` shows all its rows. It knew the first 256. In an area that was narrower than its indentation,
  it stopped the program.
- A `ScatterPlot` or a `TimeSeriesChart` in which all values are the same shows them. It was empty.
- A chart of numbers below 1 shows them with as many digits as it takes to tell them apart.
- `Histogram` measures its labels in cells and cuts them between characters.
- `Buffer.fill` puts a character of two cells into every second cell. It put one into each.
- A terminal that is closed ends `term.readByte`, the event loop and the line editor. At times they
  failed with `InputOutput`.
- `Buffer` keeps no control character, which would move the terminal or change its colors.
- Letters with their marks, and Korean syllables in parts, are drawn as one character. Names of files
  on macOS are written so: `한글` showed as `ㅎㄱ`, and `café` as `cafe`.
- What is drawn over half of a wide character, as the border of a popup, is seen.

## [4.0.0] - 2026-12-24

Zig 0.17.1 toolchain. A project on Zig 0.16 stays on v3.1.0. Besides the compiler requirement,
two signatures changed since v3.1.0; see Breaking under Changed.

### Fixed

- Autocomplete, barchart, completion popup, config editor, context menu and editable table
  widget tests now compile and run (#75). Fixes found on the way: `ContextMenu.moveUp/moveDown`
  never terminated when nothing was selectable and the cursor was out of range; submenu arrow
  overwrote the last label cell; `BarChart` called a nonexistent `Buffer.setCell` and
  overflowed `u64`/`u16` on large values or many bars; `Autocomplete` dropped doc text after a
  newline, ranked `"xe"` above `"e"` for input `e` and dropped candidates over ~110 bytes;
  `CompletionPopup` panicked on huge items; `ConfigEditor` mis-advanced by bytes, rendered
  nothing past 256 nodes and split UTF-8 in `deleteChar`; `EditableTable` overwrote the block
  border and edited when not in edit mode.
- Checkbox, radio, histogram, piechart, heatmap and input widget tests now compile and run
  (#75). Fixes found on the way: `CheckboxGroup`/`RadioGroup` drew labels per byte and could
  overflow the area clear; `RadioGroup` default focus style used a nonexistent field;
  `Histogram` overflowed on counts near `u64` max and lost the value of the longest horizontal
  bar; `PieChart` drew outside its area, clipped legends by bytes and overflowed on huge totals;
  `Heatmap` mis-ranged all-negative data, read past short rows and divided by zero on an empty
  first row; `Input` could panic on a far-out cursor or truncated UTF-8.
- `MultiCursorEditor.deleteCharAll` moves each cursor left by the deletions at or before it on
  its line, not by a flat 1.
- `Sunburst.withFocused(n)` for `n >= 1` styled nothing; it now selects the matching top-level
  branch.
- `BulletChart` with `show_values` drew no value text (the text column started past the right
  edge); it now reserves the right-hand cells for `VALUE/TARGET` and shortens the bar. When the
  area is too narrow to keep a bar cell, the text is dropped.
- `Tabs.render` advanced by UTF-8 byte length instead of display width, so every tab after the
  first sat two columns too far right with the default divider and multi-byte titles were cut
  mid-code-point.
- `ScrollView` drew its scrollbar outside the area (or over the block border), underflowed when
  the content was shorter than the viewport, and could overflow `u16` on scroll.
- `Sparkline` showed the wrong bar for the maximum value (`▇` instead of `█`) and a corrupt byte
  when the maximum was 0.
- `Canvas.render` and `Popup.render` called `Buffer` methods that no longer exist, so they did
  not compile when used.

### Changed

- **Breaking**: the minimum Zig version is now 0.17.1 (was 0.16.0).
- **Breaking**: `Menu.render` and `Markdown.render` return `void` instead of `!void`. Remove the
  `try` or `catch` at the call.
- Canvas, line chart, radar chart, parallel coordinates, slope chart and chord diagram draw
  lines through one bounded `LineIter`.
- `FocusManager.focusPrev`, `Workspace.focusNext`/`focusPrev`, `AsyncValidator.getResultWithTimeout`
  and the Windows pipe poll in `term` stop after a fixed number of steps. A clock that never
  advances can no longer hang them; `getResultWithTimeout` returns `error.ValidationTimeout`.
- `zig build tidy` rejects a `while (true)` without a `top-level loop:` proof comment.
- `zig build tidy` also walks `tests/` and ratchets `assertion_free_test`: test blocks with no
  `expect*`, `assert*` or invariant check may not grow past the per-file baseline.

## [3.1.0] - 2026-10-18

Post-v3 cleanup (plan 002, milestone #51): widgets whose doc comments promised behavior that
`render()` never delivered now deliver it, and every example and benchmark builds again.

### Changed

- `Editor.init`, `MultiCursorEditor.init` and `LocalSource.init` return `error{OutOfMemory}!T`
  instead of panicking on allocation failure. Callers need `try`. No kingdom consumer uses
  these widgets.

### Added

- `TerminalWidget.render` interprets ANSI CSI/SGR sequences (attributes, 8/16/256/truecolor)
  through the new `AnsiParseState`; style does not carry across scrollback lines.
- `Pager.withWrap()` soft-wraps long lines at the column count. Line numbers appear on the
  first row only and `scroll_y` counts logical lines.
- `richtext` preview renders `~~strikethrough~~` and `<u>underline</u>`.
- `zig build build-all` compiles every example and benchmark; CI runs it on all three
  operating systems, plus `zig fmt --check` over `src`, `tests`, `build.zig` and `examples`.

### Fixed

- `metrics_dashboard` render and memory sections always showed "No data"; they now aggregate
  over all event types.
- Metrics stats queries and type-stats rebuilds no longer allocate.
- `Treemap` no longer blanks when an item is NaN or +Inf; non-finite items are dropped.
- Eight widgets, `grapheme.wrapText`, `term/windows.parseAnsiSegments`, `clipboard_demo` and
  `large_data_bench` still used the removed `ArrayList.init` and did not build on Zig 0.16.
- `MultiCursorEditor.insertCharAll` shifted cursors incorrectly.

## [3.0.0] - 2026-10-05

Zig 0.16.0 migration and Tiger Style baseline (plan 001, milestone #19). The before/after table
for every changed public signature is in [`docs/API.md`](https://github.com/yusa-imit/sailor/blob/v4.0.0/docs/API.md#migrating-to-v300-zig-0160).

### Breaking

- Requires Zig 0.16.0 (`minimum_zig_version`); 0.15.x no longer builds.
- `io: std.Io` convention: functions that touch the clock, sleep, the filesystem, mutexes or the
  terminal take `io` first after the receiver; long-lived owning structs take it in `init` and
  cache it. Affects, among others, `Debouncer`, `Throttler`, `RenderBudget`, `EventBatcher`,
  `ThemeWatcher`, `ThemeLoader.fromFile`, the clipboard functions and the gamepad event
  constructors.
- No global environment access. Code that reads environment variables takes
  `environ_map: *const std.process.Environ.Map`; `debug_log.init(environ_map)` must be called
  at startup, and logging stays off until then.
- Cancelable operations include `error.Canceled` in their error sets; callers must propagate it.
- `sailor.layout.split`: a lone `.min` constraint larger than the span is honored in full and
  the other constraints are squeezed to zero; `split` asserts that area edges are at most 65536.
- `fmt` Table and JSON writers can return the new errors `InvalidConfig`, `CellTooLong` and
  `NonFiniteNumber` (NaN and infinity are not valid JSON); table width math is capped
  (2^20 for configuration, 2^30 for a cell).
- `term.getSize` on Windows returns `TerminalSizeUnavailable` for out-of-range console
  dimensions instead of passing them through, matching the Unix path.

### Added

- `zig build tidy`, run by `zig build test`: line and function length, `//!` module headers,
  proof comments for `catch unreachable` and `@panic`, no `std.debug.print`, `std.time.*` or
  `std.crypto.random` in library code. Existing offenders live in `tidy_baseline.txt`, which
  may only shrink.
- Assertion baseline (positive and negative space, `check_invariants()`, seeded model tests) for
  `term`, `arg`, `tui/buffer`, `tui/layout` and `fmt`, about 175 assertions in total.
- `src/stdx.zig` with the shared `maybe` helper.
- `src/term/win32.zig`, the console externs that Zig 0.16 std dropped.
- `//!` module headers on every file under `src/`.

### Fixed

- `Buffer.fill` and `Rect` edge math overflowed `u16`; `Buffer.renderDiff` emitted an
  uninitialised byte.
- `layout.split` overflowed `u32`, over-committed space and overflowed its offsets.
- `fmt.Table.render` crashed on allocation failure (it freed uninitialised lists); a
  `max_width` of 0 looped forever; short `alignments` slices read out of bounds; CSV fields
  containing `\r` were written unquoted.
- `ErrorInjector` delay tests failed on Windows because they compared wall-clock time; they now
  run against a virtual-clock `Io` double.
- `TimelineEvent.description` is now rendered under each event title.

### Known gaps

- Eight widgets that no test references still use the removed `ArrayList(T).init`
  (`websocket`, `theme_editor`, `metricspanel`, `debugger`, `richtext`, `multicursor`,
  `virtuallist`, `streaming_table`), so `bench-large-data` and `examples/clipboard_demo.zig`
  do not build yet.
- About 78 files, mostly under `tests/`, are not `zig fmt` clean; CI does not run
  `zig fmt --check` over them.

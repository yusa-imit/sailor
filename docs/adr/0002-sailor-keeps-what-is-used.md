# 0002: sailor keeps what is used

- **Status**: accepted
- **Date**: 2026-12-31

## Context

v4.0.0 has 160,000 lines in `src` and nearly as many in `tests`. Three programs use sailor: zr,
silica and Zoltraak. What they need is in 57 of 267 files. The rest came one widget per release, with
nothing that asked for it, and three problems came with it:

- Much of it is there more than once: two forms, nine lists and tables beside `List` and `Table`, five
  widgets that complete commands, several sets of key bindings.
- Some modules only look like what their name says. The client for language models sends nothing, and
  the screen, router and app shell draw no screen.
- Every new version of Zig has to be carried through all of it, and a fault in the core is hard to
  see behind it.

## Decision

sailor is the core that these programs use, not a framework for everything that a terminal can show.
The rest goes, one part in one change, so that each can be taken back alone:

| Part | Files | Lines with tests |
|---|---|---|
| charts that no program shows | 18 | 28,000 |
| decoration, input and command widgets | 38 | 48,800 |
| editors, further lists and tables, network widgets | 27 | 35,000 |
| modules for language models and developer tools | 26 | 27,100 |
| image protocols, effects, animation | 14 | 18,900 |
| state, app shell, performance, special input, test helpers | 61 | 43,000 |
| widgets that only silica shows, after silica has stopped | 23 | 37,500 |

What stays:

- `term`, `color`, `arg`, `repl`, `progress`, `fmt`, `unicode`, `env`, `profiler`
- of `tui`: buffer, layout, flexbox, style, theme, symbols, mouse, the event loop, viewport, and the
  helpers for lines and widths of text
- the widgets that the README lists, `ScrollView`, `RadioGroup`, `LogViewer`, `Tooltip`, `MiniMap`,
  `KeyValueViewer` and `Canvas`

## What follows

- The next release is v5.0.0. A program that stays on v4.0.0 notices nothing.
- To get a file back: `git show v4.0.0:src/PATH`. A widget needs only `buffer`, `layout`, `style` and
  `block`, which stay.
- `viewport` and `symbols` went later too: `ScrollView` shows a part of a buffer, and the characters are
  where they are used, in `Block` and `progress`.
- A widget comes back or in only together with the program that shows it.
- `Paragraph` for text from right to left ([ADR 0001](0001-paragraph-wrap-and-bidi.md)) and what
  becomes of `repl`, which no program uses yet, are decisions of their own. Both are left alone here.

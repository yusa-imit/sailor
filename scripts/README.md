# sailor Scripts

## check_benchmarks.zig

Compares the results of `examples/benchmark.zig` for a change with those for its base, and fails when
a benchmark is more than 30% slower. CI does this for every pull request, with both on one runner and
in turns.

```bash
zig build benchmark -Doptimize=ReleaseFast > head.txt
# The same in a worktree of the base, with the benchmark of the change: > base.txt
zig run scripts/check_benchmarks.zig -- head.txt base.txt
```

A file can hold several runs, and the best of each benchmark counts. A change that has to be slower
raises `slower_max` in the script and says why.

## unicode_tables.py

Writes the tables of characters that take two cells of a terminal, or none, and of those that can stand
as a letter and its mark, from the Unicode data that Python has. Run it with a newer Python when a new version of Unicode is out.

```bash
python3 scripts/unicode_tables.py > src/unicode_tables.zig
zig fmt src/unicode_tables.zig
```

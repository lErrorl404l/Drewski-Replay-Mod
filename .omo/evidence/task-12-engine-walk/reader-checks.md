# SQF checks on the portable reader

The repository's SQF gate, `node validation/check-runtime-sqf.cjs`, compiles only
`producer/runtime` and `producer/runtime/replay` (`SOURCES` at
`validation/check-runtime-sqf.cjs:20`). It does not read
`producer/portable/lib/move-reader.sqf`, so the reader is checked here instead.

## Linter

`a3ref lint_sqf`, the Arma 3 wiki reference linter, run with the exact file
contents:

```
a3ref lint_sqf producer/portable/lib/move-reader.sqf
Checked 32 lines: 0 errors, 0 warnings, 0 notes. No problems found.
```

The file is 32 lines (`wc -l producer/portable/lib/move-reader.sqf` prints 32),
so the linter count and the file agree.

The same lint on the recorder walk, `BAR_fnc_walkMoveTable` in
`recorder/payload/bellum/replay-capture.sqf`:

```
Checked 16 lines: 0 errors, 0 warnings, 0 notes. No problems found.
```

## Execution

`pwsh -File validation/Test-MoveReader.ps1` copies the committed reader into a
throwaway mission, starts the dedicated server, and calls it with four page
texts from `validation/tests/move-reader/`:

| Case | Page text | Branch that runs | Logged |
|---|---|---|---|
| `m367` | page from the exported replay in `runs/rhs` | tag list true, `_at=2` | `rows=2 id=0 moves=1` |
| `m366` | page written by the pre-change converter | tag list true, `_at=1` | `rows=2 id=0 moves=2` |
| `mt1` | the table marker with the schedule in legacy form | `MT1` branch | `rows=2 id=0 moves=1` |
| `unknown` | `[["NOPE",1],2]` | `exitWith {_data}` | `rows=2 id=NOPE moves=-1` |

Every branch of the tag split executes in the engine. The `mt1` move count
equals the `m367` move count, so the unpacked form loses no schedule.

Full output: `reader-probe.log`.

## What stays lint-only

Nothing in this reader. The `MT1` branch had no execution before this probe; it
does now. The probe does not cover the carrier path in
`producer/portable/lib/carrier-reader.sqf`, which is unchanged by this work.

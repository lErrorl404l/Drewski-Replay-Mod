# The mod state, from capture to reader

The bake no longer reads a snapshot of one install. Every clip's file, speed
and loop flag comes from the move-state table the recorder wrote during the
capture, through `replay/move-states.sqf` and the M367 page.

## The capture

One dedicated-server run of `recorder/tests/RecorderSmoke.VR` with the recorder
installed, on build 2.22.154089, launched with `-mod="@cba_a3;@rhsusf"`.
The raw log is not tracked (`.gitignore` excludes `*.rpt`), so the numbers below
come from the gate and from the page beside this file.

```
node recorder/tests/check-capture.cjs <RPT> <aar.gz> <exported PBO>
{"archiveRecords":6339,"soldierClass":"rhsusf_army_ocp_rifleman",
 "vehicleClass":"rhsusf_m1025_w","moveTableName":"CfgMovesMaleSdr",
 "moveStateRows":6023,"modMoveStates":410,
 "modMoveSample":["rhs_passenger_apc_generic01_settlein",
 "rhs_passenger_apc_generic01","rhs_passenger_apc_generic02_settlein"],
 "movePageTag":"M367","movePageRows":7,"movePageActors":2,"movePageCount":1}
```

## The state in the baked output

The exported replay's move page (`replay\moves\0.sqfc`, decoded through the
native carrier) is committed as `validation/tests/move-reader/modstate.sqf` and
copied here as `rhs-page.json`. The bake kept the states this capture played and
one of them is an RHS state:

```
["RHS_HMMWV_Driver","\\rhsusf\\addons\\rhsusf_hmmwv\\anims\\HMWVW_Driver",10000000000,true]
```

The page declares 6,023 states and lists 7 rows, which are the states the round
played.

`RHS_HMMWV_Driver` is not in `producer/portable/lib/animation-names.json`, so
the bake does not emit a pose class for it. The replay plays that state with
`@rhsusf` loaded and falls back to the engine's own playback without it. That is
the recorded limit of this change, not a defect of it.

## The viewer's reader executes on that page

`validation/Test-MoveReader.ps1` runs `producer/portable/lib/move-reader.sqf` on
the dedicated server against the committed pages, and the mod-state case logs
the table it read as well as the decoded schedule. One command reproduces the
proof:

```
pwsh -File validation/Test-MoveReader.ps1
```

The full output is committed as `reader-probe.log`. The lines that matter:

```
"PROBE|modstate|rows=2|id=0|moves=1"
"MODSTATE|table=CfgMovesMaleSdr|declared=6023|rows=7"
"MODSTATE|state=AidlPercMstpSrasWrflDnon_AI|...|looped=true"
"MODSTATE|state=AmovPknlMstpSlowWrflDnon|...|looped=true"
"MODSTATE|state=AidlPknlMstpSlowWrflDnon_AI|...|looped=true"
"MODSTATE|state=AidlPknlMstpSlowWrflDnon_G01|...|looped=false"
"MODSTATE|state=AmovPknlMrunSlowWrflDf|...|looped=true"
"MODSTATE|state=AmovPknlMtacSlowWrflDf|...|looped=true"
"MODSTATE|state=RHS_HMMWV_Driver|\\rhsusf\\addons\\rhsusf_hmmwv\\anims\\HMWVW_Driver|looped=true"
PASS: M367, M366, the unpacked MT1 page, an unknown tag and a page naming a mod state all execute in the engine.
```

The reader returns two actors from the page that carries the RHS row, so the
table travels past the tag branch and the schedule still decodes.

## A capture without a move table

`producer/rpt/MissionExporter.cs:399` always writes `replay/move-states.sqf`,
and it is empty when the recording holds no table rows. The bake now refuses
that input instead of writing a replay with no animation:

```
Error: This capture carries no move table, so its replay would have no animation. Record the round with the current recorder and convert that log.
Round 1 failed the check or the pack. Read the message above and correct the cause.
exit 4
```

Reproduced with the pre-table fixture pair:

```
producer/cli/bin/linux-x64/drewski-replay convert \
  --input /home/matt/.omo/evidence/task-fixture-engine-walk/server-fresh.rpt \
  --out <folder> --game "/ext/SteamLibrary/steamapps/common/Arma 3"
```

Exit 4 is the converter's failure code (`CliException.Failure`).

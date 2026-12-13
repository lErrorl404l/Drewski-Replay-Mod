# The mod state, from capture to reader

The bake no longer reads a snapshot of one install. Every clip's file, speed
and loop flag now comes from the move-state table the recorder wrote during the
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
native carrier) is stored here as `rhs-page.json`. The bake kept the states this
capture played and one of them is an RHS state:

```
["RHS_HMMWV_Driver","\\rhsusf\\addons\\rhsusf_hmmwv\\anims\\HMWVW_Driver",10000000000,true]
```

The page declares 6,023 states and lists 7 rows, which are the states the round
played. `RHS_HMMWV_Driver` is not in `producer/portable/lib/animation-names.json`,
so it is not baked as a pose. It keeps the engine's own playback, which is what
the viewer expects for a state its config does not carry.

## The viewer's reader executes on that page

`producer/portable/lib/move-reader.sqf` was run on the dedicated server against
`rhs-page.json` copied into the mission as `probe\captured.sqf`. The harness is a
temporary copy of `validation/Test-MoveReader.ps1` that feeds one page and logs
the table as well as the schedule. Verbatim log lines:

```
"PROBE|tag=M367|tables=1"
"PROBE_TABLE|CfgMovesMaleSdr|declared=6023|rows=7"
"PROBE_STATE|AidlPercMstpSrasWrflDnon_AI|a3\\anims_f\\data\\anim\\sdr\\mov\\erc\\stp\\low\\rfl\\amovpercmstpslowwrfldnon.rtm|1e+10|true"
"PROBE_STATE|AmovPknlMstpSlowWrflDnon|a3\\anims_f\\data\\anim\\sdr\\mov\\knl\\stp\\low\\rfl\\amovpknlmstpslowwrfldnon.rtm|1e+10|true"
"PROBE_STATE|AidlPknlMstpSlowWrflDnon_AI|a3\\anims_f\\data\\anim\\sdr\\mov\\knl\\stp\\low\\rfl\\amovpknlmstpslowwrfldnon.rtm|1e+10|true"
"PROBE_STATE|AidlPknlMstpSlowWrflDnon_G01|a3\\anims_f\\data\\anim\\sdr\\idl\\knl\\stp\\low\\rfl\\aidlpknlmstpslowwrfldnon_g01.rtm|-30|false"
"PROBE_STATE|AmovPknlMrunSlowWrflDf|a3\\anims_f\\data\\anim\\sdr\\mov\\knl\\run\\low\\rfl\\amovpknlmrunslowwrfldf.rtm|0.7|true"
"PROBE_STATE|AmovPknlMtacSlowWrflDf|a3\\anims_f\\data\\anim\\sdr\\mov\\knl\\tac\\low\\rfl\\amovpknlmtacslowwrfldf.rtm|1.45|true"
"PROBE_STATE|RHS_HMMWV_Driver|\\rhsusf\\addons\\rhsusf_hmmwv\\anims\\HMWVW_Driver|1e+10|true"
"PROBE|reader|rows=2|moves=1"
"PROBE_DONE"
```

The reader returns two actors from the page that carries the RHS row, so the
table travels past the tag branch and the schedule still decodes.

## What changed for a vanilla capture

The retail fixture pair (`server-m367.rpt`, `smoke-m367.aar.gz`) was converted
twice: once at `9e91e49` with the snapshot, once on this branch.

| | snapshot | recorded table |
| --- | --- | --- |
| replay bytes | 228,534 | 228,330 |
| definitions | 7 | 7 |
| correction states | 7 | 7 |
| actors and schedules | identical | identical |
| move-state table page | 9 rows | 9 rows |

The only difference is the loop flag on four definitions that the snapshot left
unset, for example:

```
["DRNative1144",3631.61,false,"amovpercmwlkslowwrfldf_ver2"]   snapshot
["DRNative1144",3631.61,true,"amovpercmwlkslowwrfldf_ver2"]    recorded table
```

The game reports `looped true` for those walk states, so the recorded answer
replaces the missing default.

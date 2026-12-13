# Move-state counts and the mod state

Every number below comes from a dedicated-server run of
`recorder/tests/RecorderSmoke.VR` with the recorder installed, on
`/ext/SteamLibrary/steamapps/common/Arma 3 Server`, game build 2.22.154089.
Each run wrote one `moveTable` row and one `moveState` row per state.

The run logs are not tracked: the repository excludes `*.rpt.gz`
(`.gitignore:9`) and the plan asks for the verdict, not the raw log. The raw `moveTable` line for each run is quoted below, and the
decoded page and the gate output sit beside it, so every number is checkable
from a tracked file.

| Run | `-mod` | Declared states | Archive `moveState` rows | Page tag | Page state rows |
|---|---|---|---|---|---|
| `runs/vanilla` | none | 5575 | 5575 | `M367` | 9 |
| `runs/cba` | `@cba_a3` | 5575 | 5575 | `M367` | 8 |
| `runs/rhs` | `@cba_a3 @rhsusf` | 6023 | 6023 | `M367` | 8 |

The declared count, the archive row count, the page tag and the page state rows
all come from `check-capture.txt` in each folder, which is the gate run with the
run's exported replay PBO. The same page is stored as `page.json`, so the row
count is checkable either way:

```
node -e "const p=require('./runs/rhs/page.json');console.log(p[0],p[1][0][1],p[1][0][2].length)"
```

## Raw `moveTable` line per run

The code array is `CfgMovesMaleSdr`.

```
runs/vanilla   [1,[""moveTable"",0,[67,102,103,77,111,118,101,115,77,97,108,101,83,100,114],5575]]
runs/cba       [1,[""moveTable"",0,[67,102,103,77,111,118,101,115,77,97,108,101,83,100,114],5575]]
runs/rhs       [1,[""moveTable"",0,[67,102,103,77,111,118,101,115,77,97,108,101,83,100,114],6023]]
```

## What the numbers mean

- Vanilla `CfgMovesMaleSdr` holds **5575** states in this build. The plan's
  earlier expectation of about 4299 is not this build.
- `@cba_a3` adds **none**: 5575 with and without it.
- `@rhsusf` adds **448** states: 6023 - 5575. 410 of them carry an
  `rhs`/`ace`/`cba`/`cup`/`tfar` name prefix; `check-capture.cjs` reports the
  410 in `modMoveStates`.
- The plan's CBA expectation does not hold for `CfgMovesMaleSdr`, so the mod
  state is named from RHS, which is what the todo allows.

## The mod state in the page

`runs/rhs/page.json` is the decoded `replay\moves\0.sqfc` from the exported
replay. Its table holds the states that replay played, and one of them came from
RHS:

```
RHS_HMMWV_Driver
file   \rhsusf\addons\rhsusf_hmmwv\anims\HMWVW_Driver
speed  10000000000
looped true
```

Every page keeps only the states that group played, so the page state-row count
is far smaller than the state count. The declared count travels with the table
and `check-capture.cjs` asserts it against the archive row count.

The speed value is why the field is a float. The first implementation scaled it
by 1e6 into an integer and the converter failed with `Expected integer`.

## Reproduce

```
pwsh -File validation/Test-LinuxRoundTrip.ps1 ...        # one capture, no mods
pwsh -File validation/Test-MoveReader.ps1                # reader branches in the engine
node recorder/tests/check-capture.cjs "<RPT>" "<decoded.aar.gz>" "<replay.pbo>"
```

The gate output for all three runs is in `gates.txt` and in
`runs/<config>/check-capture.txt`.

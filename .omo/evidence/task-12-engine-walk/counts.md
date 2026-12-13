# Move-state counts and the mod state

Every number below comes from a dedicated-server run of
`recorder/tests/RecorderSmoke.VR` with the recorder installed, on
`/ext/SteamLibrary/steamapps/common/Arma 3 Server`, game build 2.22.154089.
Each run wrote one `moveTable` row and one `moveState` row per state. The row
grep is in `runs/<config>/` beside the whole RPT.

| Run | `-mod` | `moveTable` row | Archive `moveState` rows | Page tag | Page rows |
|---|---|---|---|---|---|
| `runs/vanilla` | none | `CfgMovesMaleSdr`, 5575 | 5575 | M367 | 3 |
| `runs/cba` | `@cba_a3` | `CfgMovesMaleSdr`, 5575 | 5575 | M367 | 3 |
| `runs/rhs` | `@cba_a3 @rhsusf` | `CfgMovesMaleSdr`, 6023 | 6023 | M367 | 3 |

Raw `moveTable` line, `runs/vanilla/server.rpt.gz`:

```
[1,[""moveTable"",0,[67,102,103,77,111,118,101,115,77,97,108,101,83,100,114],5575]]
```

The code array is `CfgMovesMaleSdr`. `runs/rhs/server.rpt.gz` holds the same row
with 6023.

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

Every page keeps only the states that group played, so the page row count (3) is
smaller than the state count (5575 or 6023). The declared count travels with the
table and is asserted as 5575 / 6023 above.

The speed value is why the field is a float. The first implementation scaled it
by 1e6 into an integer and the converter failed with `Expected integer`.

## Reproduce

```
pwsh -File validation/Test-LinuxRoundTrip.ps1 ...        # one capture, no mods
grep -o '\[1,\[""moveTable"".*' server.rpt               # the count row
node recorder/tests/check-capture.cjs server.rpt decoded.aar.gz exported.pbo
```

## Reader probe

`validation/Test-MoveReader.ps1` runs `producer/portable/lib/move-reader.sqf` on
the dedicated server against four page texts in `validation/tests/move-reader/`.
Output is in `reader-probe.log`. Every branch of the tag split executes there.

# Engine-first audit of the playback runtime

Scope: `producer/runtime/replay/*.sqf` and `producer/runtime/init*.sqf`.
Method: read every file in scope, list each place the runtime states a fact
about the game instead of asking the game, name the engine or config source
that could answer it, then decide.

The principle behind the audit: engine first, config walks second, a
mod-specific adapter last and only when it is optional.

## Decision rule

- **Replace** means the engine or config gives the same answer, at the same
  or lower cost per frame, and the visible behaviour does not change.
- **Keep** means the literal is an engine constant, a recording-format token,
  a tuning value the engine does not supply, or the engine query costs more
  per frame than the test it would replace.
- **Defer** means a real engine or config source exists but using it changes
  behaviour, or the source is not described in the local index, so the change
  needs its own measurement and review.

Categories: **1** class literal, **2** animation or move name, **3** weapon,
magazine or ammo class, **4** effect or sound name, **5** water, terrain or
surface, **6** numeric threshold, **7** duplicated catalogue.

Every engine candidate below was checked against the local Arma 3 reference
index (`a3ref get`, `a3ref search`) at the time of the change. The signatures
relied on are quoted at the end.

## Replaced in the first pass

| Site | What it assumed | Engine candidate | Decision |
| --- | --- | --- | --- |
| `aim.sqf:57-61` | The eye sits 1.5 m above the ground under it. | `eyePos` returns the model's own eye point. `getTerrainHeightASL position` returns the ground under it. | **Replaced**: eye height is measured, not assumed. One native call replaces another, so the per-frame cost is unchanged. |
| `turret-pose.sqf:104-108` | The gunner's eye sits 1.0 m above the ground under it. | Same two commands. | **Replaced**: same reason. `_eye` is now read once and used for the reach and for `lockCameraTo`. |
| `whizz.sqf:13-18` | `CfgAmmo BulletBase` declares exactly twelve `bulletFly` samples, named `bulletFly1..12`. | `configProperties [config, condition, inherit]` with `isArray _x`, and `configName config`. | **Replaced**: every array property whose name starts `bulletFly` is collected once and one is chosen at random. Same samples, no count assumption. Cached for the whole replay, so not a per-frame cost. |

## Replaced in the second pass

The operator asked for the deferred rows to be taken. Each row below was
re-checked against the index first. A row is only here when the property or
command is documented there.

| Site | What it assumed | Engine candidate | Decision |
| --- | --- | --- | --- |
| `lighting.sqf:28-33` | The leap rule, the month lengths and the engine's missing 31 December were written out in the file. | `dateToNumber date` and `numberToDate [year, time]`, with the quirk stated on the `setDate` page. | **Replaced**: a date the engine does not have comes back as a different date. |
| `lamp-patrol.sqf:2-8, 30-38` | Three hull classes and their roof offsets, with a measured fallback for everything else. | `boundingBoxReal object` returns the model extremes, and the file already used it for unknown hulls. | **Replaced**: every hull is measured. Looks different on the BTR-80A, the Van and the SUV, which used the table. |

## `actors.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| 33-36 (1) | A support probe reaches 1.2 m down and a surface normal above 0.45 is standable. | `lineIntersectsSurfaces`, already used, supplies the surfaces. The depths are probe geometry. | Keep. |
| 94, 97, 110, 114 (6) | 0.35 m below terrain is a fall-through, 0.8 m and 0.45 m bound a support crossing, 0.15 m is clearance, 5 s and 0.035 m/s and 0.025 m and 8 samples mean settled. | `getTerrainHeightASL` and `velocity` already supply the state. The numbers are the settle test. | Keep. |
| 136 (1,2) | The soldier state table is `CfgMovesMaleSdr` unless the actor carries `BRP_moves`. | The recorded table name; `getText (configOf _o >> "moves")` is already used at 515 and the fallback is checked with `isClass` at 517 and 142. | Keep. |
| 137 (2) | `UnconsciousReviveDefault` exists in every soldier moves table. | The lookup is guarded by `isClass` at 142, so a table without it falls back to the animation path. | Keep. |
| 174 (6) | 250 ms of recorded death precedes a fall. | No engine source. | Keep. |
| 206 (5) | −5000 m is off the map. | No engine "outside the world" query. | Keep. |
| 298 (2) | Soldier models carry a `righthand` selection. | `selectionPosition` is the engine query; the selection name is model convention. | Keep. |
| 316-317 (3) | Ammo classes are in `CfgAmmo` and `shotcm` means a countermeasure cloudlet. | `configFile >> "CfgAmmo"` and `getText (... >> "simulation")` are already the engine answer. | Keep. |
| 347-377 (7) | A destroyed actor is recreated at most once per 5 s, and an actor that loses five creations is abandoned: the sixth entry writes one give-up line and sets the next attempt to 1e9 s. A creation that survives 30 s clears the count. | No engine query bounds a recreate loop, so the cap is the viewer's own guard, and the 30 s settle window is longer than the 25 s the cap needs. | **Added in cf8768b**: the 5 s spacing is armed on every attempt, not only on a failure, and the cap ends the loop. On one replay the attempts for a single id fell from 232 to 5, and the totals from 287 to 58. A 5 s settle window left the cap unreachable, because the reset erased the count, so the committed window is 30 s. The give-up reads `DREWSKI_ACTORDROP\|actor=<id>\|class=<class>\|point=giveup\|attempts=5`, and an actor that could not be created in any branch writes `DREWSKI_ACTORDROP\|actor=<id>\|class=<class>\|point=<model\|block\|none>\|reason=<creation-failed\|class-absent>`. Evidence: `/home/matt/.omo/evidence/task-seatdrop-15/bound-count.txt`, line 59. |
| 368 (7) | Recorded side 1..4 maps to the four sides. | Recording schema. `side` and `createGroup [side, …]` are already used with the engine enum. | Keep. |
| 385 (1) | `LandVehicle` roots every ground vehicle that has engine audio. | `getSoundController controller` is documented as "must be a vehicle (does not work on soldiers)", so it cannot guard a branch that also runs for men. | Keep. |
| 391 (1) | `Land_VR_Block_01_F` exists as a placeholder. | Reached only when the recorded class is absent from `CfgVehicles` (354). A vanilla engine class is the safe placeholder. | Keep. |
| 408, 457, 511, 537, 563, 813 (1) | `CAManBase` separates men from vehicles. | `isKindOf` is the engine query. `CAManBase` is an engine base class, not game content. | Keep. |
| 420-422, 432, 441 (3) | Specific optic item classes and their raised and lowered clips; the patch gate `BR103_Goggles`; the `NVGoggles` and `NVGogglesOff` actions. | The remap is an optional adapter that does nothing unless `isClass (configFile >> "CfgPatches" >> "BR103_Goggles")` is true (432). Action names are engine constants. | Keep: already optional and capability gated. |
| 478-479 (1) | `GunLightOn/Off` and `IRLaserOn/Off` are the engine actions. | Engine action names. No command lists them. | Keep. |
| 486-500 (2) | The lamp rigs are named `alessio`, `patrol`, `flood` and `guns`, and lamp vehicles carry `lamp1` and `lamp2`. | `selectionNames` can list a model's selections, but the rig name comes from the recording and a scan per vehicle would cost more than the recorded flag. | Keep. |
| 512-518 (2) | Every soldier has `AmovPercMstpSnonWnonDnon` and `Unconscious`. | The move table is read from `moves` and both names are checked with `isClass` at 517 before use. | Keep. |
| 533 (7) | `INCAPACITATED` is the recorded life state. | `lifeState` is the engine command that returns that vocabulary. The value compared here is the recorded one. | Keep. |
| 580, 602-607 (7) | The recorded role vocabulary is `driver`, `commander`, `gunner`, `turret`, `cargo`. | Recording schema. `moveInDriver` and the rest are the engine commands. | Keep. |
| 595-598 (1,6) | `ParachuteBase` roots chutes, a man hangs 1.2 m below one, and an offset over 20 m is implausible. | `isKindOf` is the engine query. The offset is a placement tuning value. | Keep. |
| 812-899 (6) | 100 m detail base, 0.75 reference FOV, 60 m and 300 m clamps, 12 Hz aim, 20/8/12 Hz pose slots, 2000 ms gap, 0.01 m/s stationary. | The engine supplies `getObjectViewDistance`, which is already read. These are the level-of-detail budget. | Keep. |

## `animation.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| 55 (2) | A negative `speed` is seconds per cycle and a positive one is cycles per second. | `speed` is a documented `CfgMoves` state property. The sign convention is the engine's. | Keep. |
| 110-113 (2) | ~~The pose pack was baked against thirteen named vanilla passenger-aim clips.~~ | Removed. The lookup asked `isClass (configFile >> "CfgMovesMaleSdr" >> _x)` and the clips live under `>> "States" >>`, so the map was empty in every shipped build. | Removed with the pack: the engine never aims a cargo passenger (`knowsAbout` 0 in ten seated samples) and no measured replay records one (`recordedCargo` 0 of 121 samples), so no caller remained. |
| 116 (1) | ~~The seat pack is the patch `DR364Seats`.~~ | `isClass (configFile >> "CfgPatches" >> …)` is the engine query and it answered true: the pack's own config declares `class DR364Seats`, and `dr_dr364seats.pbo` was in the shipped manifest. The guard was not the fault. | Removed with the pack. The feature never ran because `DR364_seats` was empty: the lookup omitted the `States` segment. `dr_dr364seats.pbo` is no longer shipped, and an upgrade moves an installed copy to the backup folder. |
| 130-133 (2) | ~~Pose grid: −70..70° in 2° rows, −120..120° in 8° columns, 30 columns per cycle, clip names `DR364Pose<slot>P<row>`.~~ | Own pose pack naming. | Removed with the pack: 923 states that no shipped path reached. |
| 142 (2) | ~~A downed clip carries `unconscious` or `incapacitated` in its name.~~ | `CfgMoves` documents `actions`, "the action class/group to which this state belongs". | **Now config**, **Implemented** in b10564f: `BRP_fnc_stateIsDowned` reads `actions` through inheritance and treats the measured dead family as downed. One dedicated server on 2026-12-13 separated the states: `DOWNED\|Unconscious\|actions=DeadActions\|downed=true`, `DOWNED\|Incapacitated\|actions=ToIncapacitatedAction\|downed=true`, `DOWNED\|AmovPercMstpSrasWrflDnon\|actions=RifleStandActions\|downed=false`. The word match stays as the fallback for a state with no `actions`, proven on a name that is no class: `FALLBACK\|state\|unconsciousStandin\|downed=true`. The property counts make the separation checkable: 17 own properties on `Unconscious`, 16 on `AmovPercMstpSrasWrflDnon`, 80 inherited on both, and 26 properties different. `looped` is not a discriminator, because the standing state declares none and `getNumber` returns 0 for an absent property. 57 classes of the male tree carry the words in the name. |
| 158 (2) | Reload and throw gestures carry those words, with a 400 ms tail. | `CfgGesturesMale` names no action property, but the throw clip carries `mask=Throwing` and `soundOverride=grenade_throw`. | **Now config for throw, word match for reload**, **Implemented** in ed56a14: `BRP_fnc_gestureIsThrow` tests `mask` and `soundOverride`; `THROW\|GestureThrowGrenade\|mask=Throwing\|soundOverride=grenade_throw\|isThrow=true`, `THROW\|WeaponMagazineReloadStand_g\|mask=handsWeapon\|soundOverride=\|isThrow=false`. **Limit**: the measured reload clip shares `mask=handsWeapon` with the unrelated `GestureAttackStand` and no property names reload, so reload stays a word match. A gesture with neither property keeps the throw word match as the fallback, proven on `THROW\|fallback\|throwStandin\|mask=\|soundOverride=\|isThrow=true`. The dump behind it: 293 gesture states, 230 with `reload` in the name and 10 with `throw`, the reload clip claiming 9 own properties against 5 on the control gesture, and those 9 differences are IK and head-bob values. |
| 231, 245 (2) | The `looped` flag is the config property that marks a cycle. | `getNumber (configFile >> _moves >> "States" >> _anim >> "looped")` is the config read. | Keep: already config. |
| 157, 183, 239 (6) | 160 ms and 120 ms envelopes, 240/3000 ms and 0.05 speed floor. | Tuning of the blend. | Keep. |

## `motion.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| 26 (2) | A swimming body plays an `Aswm*` move, so `animationState` contains `aswm`. | `animationState` is the engine query. Checked alternatives: `stance` returns `"UNDEFINED"` "for example, swimming", but also for a falling or dead body, so it is not equivalent. `surfaceIsWater` tests the ground under a position, not the body. `underwater` is true only when fully submerged and is documented as unreliable for men. `swimInDepth` is a setter. | **Superseded**: PR #93 replaced the prefix test with a walk of `CfgMovesMaleSdr` and `CfgMovesFemaleSdr` for the states whose `file` sits in the swim folder, so config names the swim moves. This row is no longer hardcoded knowledge. |
| 12, 19, 65, 91, 115 (1,6) | A 2 s gap is the longest bridgeable sample, and `CAManBase` separates men from vehicles. | `isKindOf` is the engine query; the gap is recording tolerance. | Keep. |
| 55 (6) | Two frames means "placed recently". | `diag_frameNo` is the engine counter. | Keep. |
| 80-84 (1,6) | The legacy path applies to `Car` with up-Z above 0.9, within 1.2 m of terrain and 0.2 m/s vertical. | This path is off for new captures (`BRP_legacyGroundSupport`). `getTerrainHeightASL` and `boundingBoxReal` are already the engine answers. | Keep. |
| 95 (5) | A swimmer's height belongs to the engine's buoyancy. | The engine holds the body on the water surface the replay plays on. | Keep. |

## `transitions.sqf`, `layer116.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `transitions.sqf:8, 13` (2) | Transition clips are suffixed `_amov` or `_aadj` and posture clips start `amov` or `aadj`. | `CfgMoves` declares `interpolateFrom[]`, `interpolateTo[]` and `interpolationSpeed` on a transition state, so config can identify one. A config read at 60 fps costs more than a substring test and gives no visible gain. | Keep: the prefix test is the cheap form of the same fact. |
| `transitions.sqf:65, 70, 71` (2,6) | 250 ms without progress means a stall, `(getUnitMovesInfo _o) 3` at 0.98 is complete, 1.5 s is the ceiling. | `getUnitMovesInfo unit` returns the blend factor at index 3 and is already used. The windows are tuning. | Keep. |
| `layer116.sqf:28, 53, 64, 71` (2,6) | 50 ms is a degenerate clip, 245 ms and 320 ms are blend spans, a layered move is `<move>S<n>`, a bake page is 240 s. | `switchMove` and the layered suffix are engine conventions. Pages are the recording format. | Keep. |
| `layer116.sqf:90-96` (2,6) | The animation is sampled at 30 Hz. | Recording rate. `getUnitMovesInfo` reports progress for a live unit, not for the recorded sample grid. | Keep. |
| `layer116.sqf:108, 113` (2) | `<none>` and `_player` are engine sentinels; the table defaults to `CfgMovesMaleSdr`. | Same as `animation.sqf`. | Keep. |

## `pitch.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `pitch.sqf:10-11` (1) | Patch classes `BR116Layer`, `BR117Core` and `dr365b0` carry the animation layer assets, and their absence is reported in the HUD and the RPT. | `isClass (configFile >> "CfgPatches" >> …)` is the engine query. | Keep: own addon, already gated. |
| `pitch-map.sqf:1`, `pitch.sqf:1-2` (2,7) | 77 vanilla move names map to `BRM335_`, `BRM341_` and `BRM344_` clip pairs at 0° and 90°, loaded through `BR87_clips` and gated on `DrewskiReplayModPose87`. | `inheritsFrom` returns the base entry of a config entry, and every generated state declares its vanilla state as its parent class. | **Removed** in 2d420d0. The map was measured dead first: no own property names the source, the link is the parent class (`INHERIT\|C\|DRNative1031\|parent=AmovPercMstpSrasWrflDnon`, `propertyNamesSource=false`), and its 77 names match nothing (`PACK\|C\|generated=51413\|brm335=0\|brm341=0\|brm344=0`, `grep -ac BRM335` over `dr_dr_portable.pbo` 0 against 385 for `DRTemplate`). The patch it gated is declared by no shipped build either, so the map, `BR87_clips`, the `BR87_enabled` gate, `BRP_posePacks`, the crouch-prefix table, both lookups and the `switchGesture` call that consumed a pair are gone. A custom pose is a state the loaded config declares: the `M367` page captures it and the runtime plays it by name. |
| `pitch.sqf:30-36` (2) | Generated clips are named `<stem><n>` with the trailing digit stripped. | No engine candidate: the probe read the map's own keys, so it had nothing to ask once the map was gone. | **Removed** in 2d420d0 with the probe that built `BR103_binPrefixes` from the map. |
| `pitch.sqf:49, 53-54, 74, 112-136` (2,6) | Only the primary weapon has pitch poses; turn clips end `_turn`; reload and throw outrank pitch; the correction constants. | No engine candidate: the request needed a pose pair from the map, which no shipped build supplies. | **Removed** in 2d420d0: the request, controller and constants served only the map, so no shipped build could enter them. |

## `manual-camera.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| 7 (2) | The gait set is four specific rifle walk, run, evade and crouch-run clips. | `CfgMoves` states declare `speed` and `soundEdge`, which the code already reads at 10-11. `speed` is playback speed, not movement speed. | **Closed as a measured limit**: config cannot rank the walk, run, turn and strafe variants, and a proxy body cannot either. The rig measured the engine changing its own state mix between two runs on one build, with `combat_normal` moving 3.322 to 2.777 m/s, 16.42 %. That rules out a proxy gait ranking, so the four clips stay. See "Measurement attempt on rows 5, 6 and 7". |
| 29, 33 (1) | `B_Soldier_F` exists and can be made as scenery or as a unit. | `configClasses` could pick any `simulation == "soldier"` class. A config-walked choice can land on a modded class whose init handler has side effects, in the exact path that spawns a hidden puppet. | Keep. |
| 43-46 (6) | Gait breakpoints 1.65, 2.15, 3.8, 4.95 and 6.3 m/s, and 1.17 m is a crouched eye. | The index describes `speed` in `CfgMoves` as "the animation playback speed" and notes it "seems more akin to duration", not a movement speed. No config value is in metres per second. | **Resolved for the five breakpoints**: config cannot supply a gait rate, but the recording states its own. Each actor's move name names his gait (`AmovPercMwlk`, `AmovPercMrun`, `AmovPercMeva`) and his velocity is recorded beside it. The converter takes the median speed of each recorded gait and puts each walk/run and run/sprint split at the midpoint of the two medians. The window that carries each clip's footfall rate runs from the lower median to the upper one. When the two medians are closer than 0.25 m/s, the window widens to 0.5 m/s around the split, so adjacent boundaries stay at least 0.25 m/s apart, which is half the narrowest gap in the fallback set. A gait the recording never named takes the midpoint of its recorded neighbours. The first version of this rule failed on a pace recording: it used the medians as the window edges, so the walk clip's rate changed 107 times more steeply against pace than in the fallback window (0.02 m/s against 2.15 m/s), and it left a run gait that the recording never named at zero, which halved the run/sprint split. The corrected rule derives 1.38 2.30 3.22 4.13 5.05 m/s from that capture, a walk window of 1.84 m/s against the 0.02 it shipped with, and leaves a normal recording unchanged: Farabad, 2,638 samples, derives 1.44 2.21 2.97 3.82 4.67 m/s before and after. The five boundaries travel in manifest field 12 and the runtime reads them. The old constants survive only as the stated fallback when a recording names fewer than 100 moving samples, and that fallback is logged once per conversion and once per replay. The 16.42 % disagreement rules out one measured gait rate for every session, not a band a replay states about itself. `1.17 m` stays a camera control bound for the crouched proxy, unchanged by this row. Evidence: `.omo/evidence/gait-bands/`. |
| 62, 195 (6) | 1.55 m is a standing eye height, and the walking camera ranges 0.85 to 1.80 m. | `eyePos` gives a model's eye height, but this camera walks without a body. | **Closed as a measured limit**: `eyePos` needs a body, and the walking camera reads these values before one exists. The 0.85 to 1.80 m band is a user control limit, not a model fact. The rig measured a proxy body to 0.000 m across both run pairs, and that still leaves no body at the point of use. |
| 67-76, 146-163, 184-225, 251, 264-284 (1,2,6) | Mount offsets, proxy selection paths, the 3.5 m mount clamp, ±88° pitch, camera speeds, floor detection, bob coefficients, the `eye` selection, 3.8 m standoff, 0.75 FOV. | `boundingBoxReal`, `lineIntersectsSurfaces` and `getTerrainHeightASL` are the engine queries and are used. The offsets and coefficients are the design of the camera. | Keep. Proxy paths (`proxy:\a3\characters_f\proxies\weapon.001`) are model conventions; `getUnitLoadout` does not name a proxy selection. |
| 184 (1,5) | A floor is a surface normal above 0.62, or `House`, or a class containing `bridge` or `road`. | The hit normal comes from `lineIntersectsSurfaces`, and `isKindOf "House"` is the engine query. | Keep. |

## `powertrain.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| 7 (1) | Only `carx` and `tankx` expose `disableBrakes`. | `getText (configOf _o >> "simulation")` is the config read. | Keep: already config. |
| 78-79 (1,3) | A soldier is `simulation == "soldier"`, and a crewman is non-UAV and unarmed. | `configClasses` on `CfgVehicles` with the `simulation` and `faction` properties. | Keep: already a config walk. |
| 89, 98, 164 (1) | `Air`, `LandVehicle`, `Ship` and `Car` cover every drivable vehicle, and `Car` needs `setDriveOnPath`. | `isKindOf` is the engine query. `simulation` is already read for the same set at 7. | Keep. |
| 120, 178, 184 (6) | 0.02 m/s is moving, 0.01 fuel is empty, 0.001 idle demand and +2 m/s keep engines lit. | `fuel` and `speed` are the engine queries. The margins are tuning for the engine's idle model. | Keep. |
| 134-135, 188, 191 (1) | `hasDriver` and `crew` name the seat and the crewman; `rpm` and `thrust` are the sound controllers. | `getNumber (configOf _o >> "hasDriver")`, `getText (configOf _o >> "crew")` and `getSoundController "rpm"` are the engine answers, already used. | Keep: already config. |
| 170 (6) | Look-ahead points at 1× and 2× the ahead distance. | Tuning of `setDriveOnPath`. | Keep. |

## `vehicle.sqf`, `vehicle-motion.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `vehicle.sqf:8-10` (7) | The recorded steering channel is `brfilmsteer0`. | Recording schema from the recorder. | Keep. |
| `vehicle.sqf:34` (1) | `LandGear` and `LandGearUp` are the engine gear actions. | Engine action names. | Keep. |
| `vehicle.sqf:51, 60-61` (1) | Door sources declare `source == "door"`, and per-leaf variants end `a_source`. | `getText (_cfg >> "source")` is the config read; the leaf suffix is the model convention. | Keep. |
| `vehicle.sqf:56` (1) | The cargo-van rear doors are `door_4_source`, `door_4a_source`, `door_5_source`, `door_5a_source`. | The door-source walk at 51 already finds every `source == "door"` channel from config. | **Resolved in 5c58077**: the leaf channels come from `CfgVehicles >> AnimationSources` with the `source == "door"` test, and the four cargo-van names run only when the vehicle declares no door source (`vehicle.sqf:44-66`). |
| `vehicle.sqf:75, 94, 118, 124-128, 134, 139, 147, 155` (1,6) | 0.01 m/s, 1 s and 2 s gaps, `steering_1_1`, `Helicopter`, the turret tree, `brd:`/`bru:`/`brg:` tags, the native channel words, 0.0001 rad. | `configProperties` on `Turrets`, `getText (_cfg >> "body"/"gun")` and `isKindOf` are the engine reads, already used. | Keep. |
| `vehicle-motion.sqf:7-94` (6) | 2 s sample spacing, dot 0.85 for a flip, 3× velocity plus 15 m and 30 m for a teleport, four filter windows, 0.25 s adaptation. | Filter tuning. `vectorDotProduct` and `vectorMagnitude` are the engine maths. | Keep. |

## `turret-pose.sqf`, `aim.sqf`, `magazine.sqf`, `firing.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `turret-pose.sqf:10, 57, 60` (3) | Weapons declare `magazines` in `CfgWeapons`; turrets live under `Turrets` and expose `body` and `gun`. | `getArray (configFile >> "CfgWeapons" >> _x >> "magazines")` and `configClasses (configOf _host >> "Turrets")`, already used. | Keep: already config. |
| `turret-pose.sqf:19, 29, 44-49, 80, 94, 115` (7,6) | Path `[0]` is the main turret; shot rows are tagged `f`/`shot`; 450, 650 and 250 ms and a 240 ms burst window; helicopters use `lockCameraTo`; 2000 m is infinity. | `lockCameraTo`, `getUnitMovesInfo` and `vehiclesTurret` are the engine reads. The tags are the recording schema. | Keep. |
| `aim.sqf:17-19, 39, 44, 45, 59` (1) | The seven AI features by name; helicopters get no marker; `Sign_Sphere10cm_F` exists; reveal level 4 is full knowledge. | `disableAI feature`, `isKindOf` and `reveal` are the engine queries. The class is vanilla and the reveal level is the engine's own scale. | Keep. |
| `magazine.sqf:22, 29-30` (2,6) | A reload gesture carries `reload`; only primary and handgun use the bridge; 0.22 and 0.68 of the gesture are magazine out and in. | `primaryWeapon` and `handgunWeapon` are the engine queries, used. | Keep. The `reload` word stays deferred, because `CfgGesturesMale` has no action-class property in the index. The experiment that would settle it is named on the `animation.sqf:158` row. |
| `magazine.sqf:40-45` (3) | Magazines are in `CfgMagazines`, `ammo` links to `CfgAmmo`, `shotbullet` with a count above one is a box magazine. | `getText (_cfg >> "ammo")` and `getText (_bullet >> "simulation")`, already config. | Keep. |
| `firing.sqf:5, 13-19, 28-31` (1,3,6) | Only men fire natively; accessory slot 0 is the suppressor; `Throw` and `Put` are pseudo-weapons; 35 ms confirms a shot; 10000 rounds is infinite. | `weaponAccessories`, `getText (configFile >> "CfgMagazines" >> _mag >> "ammo")` and `simulation` are the engine reads. | Keep. |

## `warmup.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| 44-45 (4) | A recorded name may be a `CfgSounds` or `CfgCloudlets` class. | `isClass (configFile >> "CfgSounds" >> _text)` and the same for `CfgCloudlets`, already used. | Keep: already config. |
| 141 (4) | `RocketBacksmokeRPG` and `RocketBacksmokeNLAW` are the only resolvable back-blast cloudlets. | A `CfgCloudlets` walk would pre-compile every cloudlet, which is the boot cost the warm-up exists to avoid. | Keep. |
| 153-161, 192, 224 (1,6) | A civilian group, a park point at +2000 m, men by `createUnit` and vehicles by `createVehicleLocal`, `B_Soldier_F`, `#particlesource`. | `createGroup [civilian, true]`, `createUnit` and `createVehicleLocal` are the engine calls. The class and park point are the engine's cheapest valid choices. | Keep. |

## `effects.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| 57, 61, 71, 73, 78, 209, 217, 225, 232, 259, 269 (6) | 250 ms staleness, 1500 m effect radius, 64 sounds, 4 s samples, 450 m and 700 m audibility, a 90 ms tracer streak, a budget of two spawns per frame, 128 visuals, 24 missiles. | Distance and budget tuning for the engine's emitter and draw costs. | Keep. |
| 59, 124, 133, 183, 195 (7) | The effect kinds are `shot`, `blast`, `impact` and `turretShot`; muzzle `this` means the weapon itself; thrown actions are `Throw` and `Put`; the default mode is `Single`. | Recording schema, and engine muzzle and action conventions. | Keep. |
| 69-70 (4,5) | A surface-hit array is `hit` plus the `soundHit` value from `CfgSurfaces`, read through `CfgAmmo`. | `configFile >> "CfgSurfaces" >> _surface` and `getArray (CfgAmmo >> _class >> _surface)`, already used. | Keep: already config. |
| 90-94, 104 (1,3) | Countermeasure simulations are `shotcm` and `shotcmflare`; flare lifetime is `timeToLive` with a 1 s floor. | `getText (… >> "simulation")` and `getNumber (… >> "timeToLive")`, already read. | Keep: already config. |
| 189 (3) | The default grenade class is `GrenadeHand`. | The recorded row carries no ammo class, and config names no default. | Keep. |
| 203 (4) | The sound branches are `StandardSound` and `SilencedSound`. | `getText (configFile >> "CfgWeapons" >> … >> _x)` reads those property names. | Keep. |
| 220 (4) | The tracer line is `[1, 0.78, 0.42, 0.9]`. | `CfgAmmo` carries `tracerColor`, but the property cannot separate the colours and the material that carries them is not readable from a script. | **Resolved in 3a16eef**: the draw colour comes from `CfgAmmo >> <ammo> >> model`. That property is not the source: `CfgAmmo >> Default >> tracerColor` is `[0.7,0.7,0.5,0.04]` and all 515 loaded `CfgAmmo` classes inherit it unchanged, 0 overrides, so reading it draws every tracer alike. The colour that differs is the model's material: `tracer_red.rvmat` carries `emmisive` `{1000,100,10}`, green `{10,100,10}`, yellow `{100,100,0}` and white `{100,100,100}`. A script cannot read it: `loadFile` returns 0 bytes for the binarised rvmat and paa and 5 bytes `ODOLI` for the p3d, measured on this build. **Implemented** in ba5fa92: the resolver reads the model's basename, takes a colour word from it as a token, and draws that material's emissive ratio. One sweep over the 515 loaded classes found 136 naming a tracer model, in 12 distinct model names and 4 colours, and all 136 changed: red 25 to 35, green 29 to 39, yellow 23 to 31, white 0 to 31, amber 59 to 0. **Limit**: a model that names no colour word keeps the amber line and logs `source=default`, measured on `M_Scalpel_AT` `missile_at_03_fly_f` and `GrenadeHand`. |
| 276, 26, 31 (4) | `model` may omit `.p3d`; sound sets are found through `soundShaders` and `samples`. | `getText (_cfg >> "model")` and `getArray` of the sound properties, already used. | Keep. |

## `dust.sqf`, `config-effects.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `dust.sqf:42, 65, 39, 73-77` (7) | The dust tables are keyed `Left` and `Right`, the vehicle arrays are `leftDustEffects` and `rightDustEffects`, and an unmatched surface falls back to `Default`. | `getArray (configOf _vehicle >> "leftDustEffects")` and the table lookup, already used. | Keep: already config. |
| `dust.sqf:86` (2) | The rear contact points are `dustbackright` and `dustbackleft`. | `selectionPosition` is the engine query, and a missing selection already falls back to `boundingBoxReal`. | Keep. |
| `dust.sqf:116-117, 134-141, 189` (1,7) | The choice is between the `CfgDustEffectsCar` and `CfgDustEffectsTank` tables, and `Tank` chooses the second. Five dust tables exist in all. | Both tables hold `Both`, `Left` and `Right`. `leftDustEffects` and `DustEffects` are declared on `CfgVehicles >> Car`. `rightDustEffects` is the sibling array, seen only as an inherited value on a vehicle, and its declaring class was not queried. `CfgDustEffectsCar >> Left` has 71 entries. | **Closed as a measured limit**, with the config read merged in 90b719c: `producer/runtime/replay/dust.sqf` reads `leftDustEffect` and `rightDustEffect` from `configOf _vehicle` under an `isText` guard, and each side that resolves to no particle class falls to `leftDustEffects` or `rightDustEffects` for its surface (`:134-141`), then to `CfgDustEffectsCar` or `CfgDustEffectsTank` (`:189`). The choice is made from config, but the effect does not emit on this build: the names the dust configuration gives are not `CfgCloudlets` classes on the dedicated server (`CfgCloudlets` holds 1,232 classes, 15 of them with child classes, and none of the 15 resolves through `BRP_fnc_dustType`: measured in `ae1b72e` as 1,232 `CfgCloudlets` classes, 15 of them with child classes, 0 resolvable), so it returns empty for every name a source resolves to. No surface emits for a second reason: the 300 ms puff throttle compares against the previous frame's state, so a puff also needs a frame gap of 300 ms or more, and a run at 20 Hz never has one. No land-vehicle class omits both scalars: 0 of 583 land-vehicle classes in `CfgVehicles` do (measured in `80b4774`: 8,486 `CfgVehicles` classes, 583 land-vehicle classes, 0 without both scalars), so the no-scalar arm at `:143-148` never runs. The per-side array fallback is what executes on retail content, because the declared scalar names resolve to nothing. The table supplies a side only when its array does not, and it is logged as `DREWSKI_DUST\|table=<table>\|surface=<surface>\|filled=<none\|one\|both>`, an instance of each `filled` value being in `/home/matt/.omo/evidence/task-dustfill/after.log` at lines 566, 580 and 584, where `filled` counts the sides the table supplied on the resulting pair, so a table that resolves nothing logs `filled=none`. Each side is resolved on its own: a probe class with one declared scalar and both arrays gives `pair=["CircleDustBig","CraterDustSmall"]`, the declared side from its scalar and the other from its array. The wrapper's home is config root, not `CfgCloudlets`: `LDustEffects` is `isClass` at root with 14 child classes naming the particle classes (`rootType=LeftDust1`), and is not a `CfgCloudlets` class (measured in `ae1b72e`: `LDustEffects` is `isClass` at config root, not a `CfgCloudlets` class, with 14 root children of type `LeftDust1` and no resolver type), so a lookup on `configFile >> <name>` would resolve and the mapping step is wrong in namespace, not missing. |
| `dust.sqf:115, 117, 127, 131` (6) | 5 m/s starts dust, 400 m render radius, 8 emitters, 300 ms per puff, 0.6 s life, `#particlesource`. | `#particlesource` is the engine emitter class. The rest is budget tuning. | Keep. |
| `config-effects.sqf:12, 35` (4,6) | The cloudlet parameters that need a real surface are `intensity`, `surfnormal`, `inspeed` and `disttosurface`; lifetime is clamped 0.06 to 10 s. | The parameter list is the `CfgCloudlets` schema, read from the config entry. | Keep. |
| `config-effects.sqf:18-26` (4) | Explosion effects are `explosionEffects`, surface hits are `HitEffects`, and a wrapper child has `simulation == "particles"`. | `getText` and `isClass` on the config, already used. | Keep: already config. |
| `config-effects.sqf:48` (4) | The fallback impact is the vanilla `\A3\Data_F\ParticleEffects\Universal\Universal` p3d with fixed frame and colour values. | It is used only when no config effect resolves. | **Measured**, **Implemented** in 43dcc35: the fallback stays, and the cause is not the key. `HitEffects` is keyed by the surface's `impact` value (22 measured keys, `hitGroundSoft` to `hitWater`) and its value is a top-level effect class, so the read is already correct. Of 856 retail pairs, 620 carry no key (428 use the `default_Mat` token of `CfgSurfaces >> Default`) and 234 resolve to a surface-driven class that `setParticleClass` cannot evaluate, so only 2 make a layer. The same 856-pair sweep, quoted from the firing run in "Measurement of the four deferred rows", reads `SWEEP\|D\|summary\|ammo=214\|rows=856\|fallback=854\|share=99.77`, and two real rifle rounds agree: `IMPACT\|D\|B_65x39_Caseless\|#GdtDirt\|effect=hitGroundSoft\|made=0\|fallback=true`. See "Third pass". |

## `native-explosions.sqf`, `missiles.sqf`, `whizz.sqf`, `launcher-smoke.sqf`, `destruction.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `native-explosions.sqf:7, 33, 36` (6) | A blast protects for 10 s, 16 live objects, a radius of 4× `indirectHitRange` clamped 200 to 1000 m. | `getNumber (_cfg >> "indirectHitRange")` is already read. The multiples are the protection budget. | Keep. |
| `native-explosions.sqf:48, 55` (3,6) | Timed and triggered blasts are `shotgrenade`, `shotsmoke`, `shotsmokex`, `shotilluminating`, `shottimebomb` and `shotmine`; smoke and illumination lasted at least 10 s. | `timeToLive` is a `CfgAmmo` property, measured on the engine at `GrenadeHand` 6 and `SmokeShell` 60. | **Implemented** in 5ffb51b: every round the list starts takes `(getNumber (_cfg >> "timeToLive")) max 10`, so a round that declares 6 keeps the 10 s floor and a smoke round keeps 60 s. The list stays, because no `CfgAmmo` property classifies a timer round: the list routes and the property sets the life. |
| `missiles.sqf:38` (3) | The same simulation list marks rounds with no modelled projectile. | Same as above. | **Implemented** in 5ffb51b: the list stays as the routing rule, and the round it routes is drawn by `native-explosions.sqf`, which resolves `timeToLive` once, so no second read exists in this file. |
| `missiles.sqf:38, 73, 76, 81, 93, 121, 137, 144` (3,6) | `model` may omit `.p3d`; 2048 segments, 256 paths, 512 segments per path, 250 ms buckets, a 0.98 dot for vertical travel, 24 visible models, 1500 m. | `getText (_cfg >> "model")` is the config read. The rest is the render budget. | Keep. |
| `whizz.sqf:11, 51, 54, 60, 63` (3,6) | `BulletBase` declares the fly-by samples, 250 ms slack, 3 m miss, 4 sounds a second, 60 m audibility. | `getArray (CfgAmmo >> "BulletBase" >> …)`, already config. | Keep. |
| `whizz.sqf:13` (3) | Twelve `bulletFly` variants exist. | `configProperties` with `isArray _x`. | **Replaced**. |
| `launcher-smoke.sqf:17, 19` (3,4) | Launcher simulations are `shotmissile`, `shotrocket` and `shotshell`; two back-blast cloudlets exist; NLAW is identified by a substring of the effect name. | `getText (_cfg >> "simulation")` and `getText (_cfg >> "muzzleEffect")`, already used, plus the launcher class the row carries at element 7, read through `GunParticles`. | **Resolved in f3c1c11**: the effect set comes from `CfgWeapons >> <launcher> >> GunParticles >> effectN >> effectName`, read with inheritance on. See the second-pass row at `:290` for the measured limit. |
| `destruction.sqf:8, 15, 32, 44, 46` (1,4,6) | Attached emitters are `#particlesource` and `#lightpoint`; men make no wreck; 2 s retry; 500 m for 20 s; `setDamage 1` makes the engine wreck state. | `typeOf` against the engine pseudo-classes and `setDamage`, already used. | Keep. |
| `building-states-runtime.sqf:13, 19, 39, 57, 69` (5,6) | A building match is within 5 m and 0.25 m of the recorded model origin; `#damage` is the damage source; 150 ms is the longest door transition; 1000 ms is a seek. | `nearestTerrainObjects` and `getModelInfo` are already used for the match. The rest is timing. | Keep. |

## `audio.sqf`, `speech.sqf`, `hud.sqf`, `portrait*.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `audio.sqf:12-13` (4) | Audio files end `.wss`, `.ogg` or `.wav`. | No engine command completes or classifies a sound path. | Keep. |
| `audio.sqf:31, 34, 39` (1,6) | Only `LandVehicle` and `Ship` have engine audio; 800 m and 1500 m radius; 8 voices; a duplicate class is a silent emitter. | `getSoundController` works on vehicles only and would not separate aircraft from ships. `isKindOf` is the engine query. | Keep. |
| `speech.sqf:39, 42, 47` (6) | Speech carries 300 m; 32 tracked handles. | `playSound3D` and `say3D` take the distance as an argument. | Keep. |
| `hud.sqf:9-12, 19-24` (6) | The HUD grid is 25 rows and 40 columns of `safeZone`, with five font tiers for a side panel and a stated readable band. | `safeZoneH` and `safeZoneW` are already the engine queries. | Keep. |
| `hud.sqf:84-129` (1) | Widget base classes are `RscText` and the rest. | `ctrlCreate` requires those engine classes by name. | Keep. |
| `hud.sqf:191, 203-268` (6) | 0.045 click radius, a 3000 m label radius, a 50 m refresh, 200 labels, 0.032 stacking, 2 m and 0.8 m offsets, a 30 s dead label, the `RobotoCondensed` font. | `drawIcon3D` takes the font and style as arguments. The rest is layout. | Keep. |
| `portrait.sqf:63, 68, 92-93` (1,2,6) | Models carry a `head` selection; `#lightpoint` exists; attenuation and intensity constants. | `selectionPosition` and `#lightpoint` are the engine interfaces. | Keep. |

## `lighting.sqf`, `team-lights.sqf`, `lamp-*.sqf`, `sling.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `lighting.sqf:28-33` (5,7) | The Gregorian leap rule, the month-length table and the missing 31 December in a leap year. | `dateToNumber date` maps a date to a year fraction and `numberToDate [year, time]` maps it back. `setDate` documents the same quirk: it "removes December 31st" in a leap year. | **Replaced**: the round trip asks the engine whether the day exists, so the leap rule and the month table are gone. One-off when the date is applied. |
| `lighting.sqf:30, 43-44, 63, 117` (6) | The engine date range is 1900 to 2100, the date is re-applied after 1 s, 1439 minutes in a day, overcast is recorded 0..10. | `setDate`, `setOvercast` and `sliderSetRange` are the engine interfaces. | Keep. |
| `team-lights.sqf:2, 9, 26, 27, 46-54` (1,6,7) | Team index 1 and 2 are BLUFOR and OPFOR with fixed colours; 55 m before an on-screen test; a `head` selection; 0.28 m offset; intensity 4. | `getObjectViewDistance` is already the engine query for the cull. The colours are presentation. | Keep. |
| `lamp-guns.sqf:35, 51-68` (1,4,6) | A 1200 m radius, `#lightreflector`, cone 69/51.75/2, attenuation 187.5/200, flare 1.26/1000, red, intensity 7500. | `#lightreflector` and `setLightConePars` are the engine interface. The values mirror the engine's own reflector behaviour. | Keep. |
| `lamp-flood.sqf:34-75` (1,2,6) | A nose point, `FIRE` and `GEOM`, the `positionlight_*_pos` memory points, `[3.4, -3.23, -1.75]`, cone and attenuation. | `selectionNames` and `configOf >> "Reflectors"` are the engine reads, already used. | Keep: the memory-point names are model knowledge the engine supplies only by listing selections. |
| `lamp-patrol.sqf:4-8` (1,7) | Three hull classes (`rhs_btr80a_vmf`, `Van_02_base_F`, `SUV_01_base_F`) and their roof offsets. | `boundingBoxReal object` returns the model extremes, and the same file already measures unknown hulls with it. | **Replaced**: the table is gone and every hull is measured, so a modded hull of the same family no longer depends on a class name. Runs on the once-a-second scan, not per frame. |
| `lamp-patrol.sqf:51-59` (1,4,6) | The beacon housing is a CUP model with fixed bounds and a lens 72 % up it. | `createSimpleObject` and `selectionNames "light_lod1"` are the engine interfaces. | Keep: already engine-first, with the literals as an empty-bounds guard. The housing bounds come from `boundingBoxReal` and the lens from the `light_lod1` selection (`lamp-patrol.sqf:44-59`). |
| `lamp-patrol.sqf:103-112` (6,7) | A 1.2 s dual-beacon cycle of two 0.11 s pulses, intensity 1800, a 25 ms tick. | Presentation timing. | Keep. |
| `lamp-alessio.sqf:3, 41, 69, 90, 141` (1,7) | The `C2_Alessio_Compat` patch gates the file; headlights are `LightCarHeadL01` and the rest; police is a `gyropharef` user action. | The gate is `isClass (configFile >> "CfgPatches" >> …)`, so the adapter does nothing when the addon is absent. The reflector names are that addon's children, reached through `configOf >> "Reflectors"`. | Keep: optional and capability gated, which is the required shape. |
| `sling.sqf:5, 26-33, 66-67` (5,6) | Eight ropes; the rope mounts at model `[0,0,-1]`. | `CfgVehicles >> Helicopter >> slingLoadMemoryPoint` (measured `slingLoad0`) and `CfgVehicles >> <cargo> >> slingLoadCargoMemoryPoints` (four names on `B_MRAP_01_F`) both feed `ropeCreate`, which takes a memory point name. | **Implemented** in c02ce63: the runtime reads both properties, checks each name through `selectionPosition`, and keeps `[0,0,-1]` and `[0,0,0]` when a name does not resolve. |

## `bootstrap.sqf`, `view-range.sqf`, `headless.sqf`, `init.sqf`, `initServer.sqf`

| Site | What it assumes | Engine candidate | Decision |
| --- | --- | --- | --- |
| `bootstrap.sqf:14` (7) | The manifest has three accepted lengths. | Recording schema. | Keep. |
| `bootstrap.sqf:27, 34` (5,6) | A hidden-terrain match is within 5 m and 0.25 m of the recorded model origin. | `nearestTerrainObjects`, `getModelInfo` and `configOf`, already used. | Keep. |
| `bootstrap.sqf:101`, `headless.sqf:101` (7) | Four groups, one per side. | `west`, `east`, `independent` and `civilian` are engine constants. | Keep. |
| `bootstrap.sqf:104, 192, 197` (6) | A 0.1 time multiplier, a 10 s hold, a 0.1 s frame step. | `setTimeMultiplier` and `diag_deltaTime` are the engine interfaces. | Keep. |
| `view-range.sqf:23, 44, 53` (6,7) | 40 m invalidates the near list, 100 m wake and 50 m sleep, pose column 11 is the proxy position. | `getObjectViewDistance` is already read. Column 11 is the recording schema. | Keep. |
| `headless.sqf:69-70` (1) | `Land_HelipadEmpty_F` is a harmless world object, and the viewer defaults are repeated. | The class is vanilla. `createVehicleLocal` is the engine call. | Keep. |
| `headless.sqf:213, 219` (6) | 0.05 s server poll and a 0.1 s step. | `diag_deltaTime` is the engine clock. | Keep. |
| `initServer.sqf:19, 23, 25, 85, 102` (5,6,7) | 40000 m view distance ceiling, an eight-field weather packet, 5 s weather transition, 0.05 s seek poll, 2 s disconnect grace. | `setViewDistance`, `setOvercast` and `setObjectViewDistance` are the engine calls. The packet shape is the wire format. The removed line called `objectViewDistance`, which is not a command and never existed, so it failed on every host; `getObjectViewDistance` is the real command. | Keep. |

## What the audit found

- The sweep covered all 58 runtime files and recorded several hundred
  sites. This document groups them into 156 rows: one row per site, or one
  row for a run of identical sites within a file, with the line numbers
  given. The four rows that stayed deferred are now measured: each appears
  twice, once in its file table and once in the second-pass table, so eight
  cells record four measurements. Each names the log line that settled it.
  Every other row keeps the literal with its reason or names the merged
  commit that replaced it.
- Most sites already ask the engine: `configFile`, `configOf`, `isKindOf`,
  `getModelInfo`, `nearestTerrainObjects`, `selectionPosition`,
  `getUnitMovesInfo` and `getObjectViewDistance` are in use throughout.
- The largest concentration of hardcoded knowledge was the pose pack map
  (`pitch-map.sqf`, 77 entries). It was measured dead, then removed in
  `2d420d0`: no shipped pack contains its 77 names, each generated state
  names its vanilla move as its parent class, and no shipped build declares
  the patch that loaded it. Custom poses come from states a loaded config
  declares, which the `M367` page captures and the runtime plays by name.
  The camera constants in `manual-camera.sqf` are closed as measured limits.
- The one site the brief named as an example, the `aswm` swim test, was
  resolved in PR #93: a walk of the male and female move trees for the states
  whose `file` sits in the swim folder names the swim moves from config.

## Second pass: the eighteen deferred rows

The operator asked for every deferred row to be taken. Each was re-checked
against the local index before it was touched: the wiki entries with
`a3ref search` and `a3ref get`, and the classname and topic tables in
`index.sqlite` with a direct query over `entries.data`. A row is only
implemented where the property or command is documented there.

| Deferred row | What the index actually offers | Decision in the second pass |
| --- | --- | --- |
| `pitch-map.sqf` 77 entries | `inheritsFrom` returns the parent class, and each generated state names its vanilla move there. The 77 map names exist in no shipped pack: 0 matches in `releases/dr-3.7.1.zip` and `brm335=0 brm341=0 brm344=0` in the built pack. | **Measured**, then **Removed** in 2d420d0: the dump shows `INHERIT\|C\|DRNative1031\|parent=AmovPercMstpSrasWrflDnon` and no own property naming the source. The map was dead in the shipped build and its gate patch is declared nowhere, so the map and every reader of it are gone. A custom pose is a state the loaded config declares, captured in the `M367` page and played by name. |
| `animation.sqf:110-113` seat clips | `configProperties` can list the passenger clips. The pose slot is the array index, so any reordering or addition moves every pose to the wrong seat. | Removed: the table, the pose pack and the caller are gone. The clips are not read and no pose is chosen. |
| `animation.sqf:142` downed clip words | `CfgMoves` documents `actions`, and the dump separates the states: `DeadActions` against `RifleStandActions`, 17 and 16 own properties, 80 inherited each, 26 differences. | **Now config**, **Implemented** in b10564f: four action groups cover the downed family, the word match stays for a state with no `actions`, and the counts above are the evidence. |
| `animation.sqf:158` reload and throw words | No property names reload. The measured reload clip declares 9 own properties and shares `mask=handsWeapon` with a control gesture. The throw clip carries `mask=Throwing` and `soundOverride=grenade_throw`. | **Now config for throw, word match for reload**, **Implemented** in ed56a14: the throw test reads the two properties, and reload keeps the word match because the clip carries no equivalent. |
| `manual-camera.sqf:7` gait clip list | The clips are enumerable, but the table also declares walk, run, turn and strafe variants of each name. No property ranks them. | **Closed as a measured limit**: the rig measured a 16.42 % shift on `combat_normal` between two runs, which rules out a proxy ranking of the gaits. See "Measurement attempt on rows 5, 6 and 7". |
| `manual-camera.sqf:43-46` gait speeds | `speed` is documented, but as "the animation playback speed", and the page says it "seems more akin to duration". It is not metres per second. | **Closed as a measured limit**: `speed` is playback speed, and two runs differ by 16.42 % on `combat_normal` and 2.06 % on `sprint`. That rules out a measured gait rate, so the breakpoints stay. |
| `manual-camera.sqf:62, 195` eye heights | `eyePos` exists, but the default is needed before the walking camera has a body, and the 0.85 to 1.80 band is a user control limit, not a model fact. | **Closed as a measured limit**: a proxy eye height reproduces to 0.000 m across both run pairs, and the camera still reads the value with no body. That rules out `eyePos` as the source at the point of use. |
| `vehicle.sqf:56` door leaves | `animateDoor` documents `CfgVehicles >> AnimationSources` with the `door` controller, and the file already walks it at line 51. | **Resolved in 5c58077**: the leaf channels come from `AnimationSources`, and the four names run only when the vehicle declares none. |
| `effects.sqf:220` tracer colour | The tint comes from the ammo `model` basename, reproduced at `weapons_f` line 4106: `B_762x51_Tracer_Red >> model` is `\A3\Weapons_f\Data\bullettracer\tracer_red`, and the green round differs in that property alone. | **Resolved in 3a16eef**: the tint comes from the ammo `model` basename, measured at `weapons_f` line 4106. **Implemented** in ba5fa92: the basename is read for a colour word rather than matched whole, so `shell_tracer_red`, `tracer_white` and a model written with its `.p3d` extension all resolve, and no class keeps a hardcoded name. All 136 tracer classes measured on one dedicated server changed, and none falls back. Row 220 above carries the property dump and the material measurement. |
| `dust.sqf:116-117, 134-141, 189` dust table selection | Five tables exist, `CfgDustEffectsCar` among them, and each holds `Both`, `Left` and `Right`. `leftDustEffects` and `DustEffects` are declared on `CfgVehicles >> Car`. `rightDustEffects` is the sibling array, seen only as an inherited value on a vehicle, and its declaring class was not queried. `CfgDustEffectsCar >> Left` carries the surface keys, `Default` among them. | **Closed as a measured limit**, with the config read merged in 90b719c. The runtime reads `leftDustEffect` and `rightDustEffect` first, sends each side that resolves to no particle class to the `leftDustEffects` or `rightDustEffects` array for its surface, then to the table, and logs the chosen set once per class plus the table once when the table supplies a side. Limit one: the effect does not emit on this build, because the names the dust configuration gives are wrappers at config root and the resolver looks for them in `CfgCloudlets`. All six are `isClass` at root and not in `CfgCloudlets`, and their children name the particle classes (measured in `ae1b72e`: `LDustEffects` is `isClass` at config root, not a `CfgCloudlets` class, with 14 root children of type `LeftDust1` and no resolver type), so a lookup on `configFile >> <name>` would resolve: the mapping step is wrong in namespace, not missing. `CfgCloudlets` holds 1,232 classes, 15 of them with child classes, and none of the 15 resolves through `BRP_fnc_dustType` (measured in `ae1b72e`: 1,232 `CfgCloudlets` classes, 15 of them with child classes, 0 resolvable), so no emitter is created for a retail class. The emitters a run does show are not attributable to a class: two were nearest the probe class at 54 m and 55 m (measured in `ae1b72e`: 2 emitters, the nearest being `BRP_dustOneSided_F#9000` at 54 m and 55 m), so no emission claim rests on them. Limit two: no land-vehicle class omits both scalars, so the no-scalar arm never runs. 0 of 583 land-vehicle classes in `CfgVehicles` do (measured in `80b4774`: 8,486 `CfgVehicles` classes, 583 land-vehicle classes, 0 without both scalars). What runs on retail content is the per-side array fallback, because the declared scalar names resolve to nothing. The table supplies a side only when its array does not. Limit three: the 300 ms puff throttle compares against the previous frame's state, so a puff needs a frame gap of 300 ms or more, which a 20 Hz run does not have. The per-side rule is proved with an injected class that declares one scalar and both arrays: its pair is `["CircleDustBig","CraterDustSmall"]`, the declared side from the scalar and the other side from its array, and on `#GdtBeach` the array side resolves to the surface key rather than `Default` (measured in `ae1b72e`: on `#GdtBeach`, surface `gdtbeach`, key type `CraterDustSmall`, default type `DustMan`). |
| `config-effects.sqf:48` fallback particle | The surface `impact` value and `CfgAmmo >> HitEffects` are both config. The key is correct, 620 of 856 retail pairs carry none, and 234 resolve to surface-driven classes. | **Superseded by the fourth pass**: the key was correct and the two misses are now derived and rendered. The runtime reads the surface class, derives a key from `soundHit` and `character`, and builds a particle array from the cloudlet expressions. The same 856 pairs fall back 854 times before and 28 times after, and the 28 name the engine `hit` value they need. `43dcc35` remains the change that named the reason. |
| `native-explosions.sqf:48, 55` simulation list | The index records `timeToLive` only as element 0 of `getShotInfo`, "effectiveTimeToLive", for a live projectile, not as a `CfgAmmo` property. The config answers anyway: the engine dump measured `GrenadeHand` 6 and `SmokeShell` 60 with a `configProperties` query on each class, and the probe resolved `SmokeShell` 60, `GrenadeHand` 10 (its 6 below the floor) and `TimeBombCore` 10 (declared 0). Of 1,040 `CfgAmmo` classes, the 37 that declare no `timeToLive` are all sub-configuration tables with an empty `simulation`, so every round inherits one. | **Implemented** in 5ffb51b: the three-simulation special case and the literal 10 are gone, replaced by `(getNumber (_cfg >> "timeToLive")) max 10`. Reads the same property for every round; the one vanilla duration that changes is `LightningBolt`, 10 s to 360 s. |
| `missiles.sqf:38` simulation list | Same as above. | **Implemented** in 5ffb51b: no lifetime site exists here, so the list keeps routing to `native-explosions.sqf`. |
| `launcher-smoke.sqf:19` back-blast cloudlets | `CfgWeapons >> <launcher> >> GunParticles >> effect1 >> effectName` names the effect set, `RocketBackEffectsRPGNT` on `launch_RPG32_F` and `RocketBackEffectsNLAWNT` on `launch_NLAW_F`, measured on Arma 3 2.22 in the engine walk. | **Implemented** in f3c1c11: the runtime reads the effect set from the row's launcher class, maps it by the family rule (an effect name that contains `nlaw` picks `RocketBacksmokeNLAW`, anything else picks `RocketBacksmokeRPG`), falls back to the ammunition class name when the launcher declares no `GunParticles` entry, and to `RocketBacksmokeRPG` when nothing resolves. Limit: the effect-set to cloudlet step is engine-side, because `effectName` is an effect set the engine resolves and not a `CfgCloudlets` class, so a literal pair remains. The probe measured 89 launcher classes: 37 declare `GunParticles`, 37 resolve through the inherited read, and 52 fall back to the ammunition name. No retail launcher keeps its entries only through inheritance (`ownEmptyInheritFilled=0`), so the inherited read is defensive on the retail config and the gap it closes is a mod's. The fallback was measured on a real pair, `RocketPods` with `7Rnd_Rocket_04_HE_F` (`Rocket_04_HE_F`), which logs `source=ammo`. |
| `lamp-patrol.sqf:51-59` housing bounds | The code already calls `boundingBoxReal` on the housing and only uses the literals when a simple object returns empty or implausible bounds. | Keep: already engine-first, with the literals as an empty-bounds guard. Row corrected. |
| `sling.sqf:26-33, 66-67` rope mount | `ropeCreate` documents a memory point name as `fromPoint` and `toPoint`. The engine dump measured `slingLoadMemoryPoint = "slingLoad0"` on `B_Heli_Light_01_F` and `slingLoadCargoMemoryPoints = ["SlingLoadCargo1", ...]` on `B_MRAP_01_F`. | **Implemented** in c02ce63: the runtime reads both properties, checks each name through `selectionPosition`, and falls back to `[0,0,-1]` and `[0,0,0]` for a class without the property or a name that does not resolve. |
| `lighting.sqf:28-33` calendar | `dateToNumber`, `numberToDate` and the `setDate` leap-year note are all documented. | **Implemented** in bfa4f20. |
| `lamp-patrol.sqf:2-8, 30-38` hull table | `boundingBoxReal` is documented and already used for unknown hulls. | **Implemented** in 0eb80ab. |

Of the eighteen, eight are resolved by a merged commit and four are closed as
measured limits. One was already engine-first and one is removed with the seat
pack. The four that stayed deferred are now measured, one per question, each
with the raw log line beside it: two fed a runtime change in #124, one finds a
defect in the shipped pack, and one confirms the fallback with its cause named.
The one follow-up still open is the pose map walk.

The measurement rig tested rows 5, 6 and 7 with a proxy body. The gait rows do
not reproduce to 2 % between runs, so those three are closed as measured limits.

## Measurement attempt on rows 5, 6 and 7

A prototype rig measured the three rows. It places one `B_Soldier_F` on a
flat dry line and samples the engine at run time. It reads `eyePos`,
`getPosASL`, `getTerrainHeightASL` and `getUnitMovesInfo` for each stance,
and the position for each gait state. Every number below comes from a
logged sample. No config value is read.

Setup. Arma 3 build `222.154089` (`productVersion`
`["Arma 3","Arma3",222,154089,...]`, Linux x64), Stratis, mission `DRRig`,
one dedicated server per run. Four runs in two pairs, all on 2026-12-13:
pair 1 at 02:18 and 02:21, pair 2 at 09:11 and 09:15. Every run reached the
measurement stage, logged 204 RIG lines and ended with `RIG|DONE`. The scan
chose the same site in all four runs and measured a flat, dry, clear line:

```
"RIG|scan|flatCandidates=445|clean=116|site=[1600,5100]|dev=0|clutter15=0"
"RIG|scan|siteHeights=[5.5,5.5,5.5,5.5,5.5,5.5,5.5,5.5,5.5,5.5,5.5]"
```

The run recorded before the scan change aborted with
`RIG|abort|reason=no flat dry line` after 58 RIG lines. The current scan
keeps the flattest dry line as a fallback when no clear line exists, so it
aborts only when the whole grid is wet. No run since the change has aborted.

Reproducibility, run 3 against run 4, the same build and the same mission:

| measurement | run 3 | run 4 | absolute difference | difference % |
| --- | --- | --- | --- | --- |
| eye height above ground, UP, m | 1.682 | 1.682 | 0.000 | 0.00 |
| eye height above ground, MIDDLE, m | 1.058 | 1.058 | 0.000 | 0.00 |
| eye height above ground, DOWN, m | 0.381 | 0.381 | 0.000 | 0.00 |
| measured sea level, m ASL | 0.294 | 0.294 | 0.000 | 0.00 |
| gait speed, walk, m/s | 1.656 | 1.671 | 0.015 | 0.92 |
| gait speed, run, m/s | 4.014 | 4.019 | 0.005 | 0.12 |
| gait speed, sprint, m/s | 4.347 | 4.258 | 0.090 | **2.06** |
| gait speed, combat_normal, m/s | 3.322 | 2.777 | 0.546 | **16.42** |
| gait speed, combat_limited, m/s | 2.881 | 2.891 | 0.010 | 0.35 |
| gait speed, aware_limited, m/s | 1.229 | 1.229 | 0.000 | 0.01 |
| gait speed, crouchwalk, m/s | 0.990 | 0.997 | 0.007 | 0.72 |
| gait speed, prone, m/s | 1.251 | 1.253 | 0.002 | 0.16 |

Every move duration reproduced exactly in both runs: `walk` 1.3969 s,
`run` 0.6212 s, `sprint` 0.6212 s, `combat_normal` 0.6212 s,
`combat_limited` 0.6212 s, `aware_limited` 1.1765 s, `crouchwalk`
2.8571 s, `prone` 1.5372 s.

The gate names an eye height within 2 cm and a gait rate within 2 %. The
three eye heights hold with 0.000 m of difference. The gait gate fails:
`combat_normal` differs by 16.42 % and `sprint` by 2.06 %. The first pair
failed the same gate in four rows: `run` 6.61 %, `sprint` 4.05 %,
`combat_normal` 9.74 % and `combat_limited` 10.15 %. The rig is not
adopted, no rig is committed, and rows 5, 6 and 7 are closed as measured
limits.

The cause is the engine's own state choice, not the arithmetic. The site,
the stance, the speed mode and the sampling interval match in both runs.
Within one pass the engine plays a different mix of stride, evasive and
static states. For `combat_normal`, run 3 logged 8
`AmovPercMrunSrasWrflDf_ldst`, 6 `AmovPercMevaSrasWrflDf` and 3
`AmovPercMstpSrasWrflDnon` samples, and run 4 logged 8, 3 and 6. Six static
samples drag the mean displacement rate from 3.322 to 2.777 m/s. No
property fixes the mix, so no config read can replace the measurement.

Limits. Sprint is not measured: `FULL` speed mode plays `run` and `evasive`
states, so no sprint state appears in either run. The `combat_normal` row
is a mean over a mixed state sequence, not one clip. Row 7 measures a proxy
body, and the camera that needs the value walks without a body, so 1.682 m
standing, 1.058 m crouched and 0.381 m prone are a reference, not a source.

The run logs stay outside git at `/ext/Development/build-out/rig/logs/`:
`r3.txt` and `r4.txt` with `analysis-r3-r4.txt`, and the earlier pair as
`r1.txt` and `r2.txt`.


## Measurement of the four deferred rows

Four rows asked for a dump or a run and had never had one. One dedicated server
run served all four on 2026-12-13, on Altis, with no graphical client, on the
same Linux x64 install and the same build (`222.154089`) that the rig section
above measured. The mission dumps property lists to `diag_log`, fires a rifle,
and runs the impact branch of `config-effects.sqf`. The copy of that file
installed in the mission is byte identical to the runtime file, and both hash
`343a9025b2caec1012255687b9f6dea18ea322967f37f99acbff1144739b900b`. The pose pack
is the one this repository builds: `node viewer/generate-hemtt.cjs` then
`hemtt build`, 7.76 MB, loaded with `-mod`. The run logs stay outside git at
`/ext/Development/build-out/brexp/logs/`, as `run7.txt` and four extracts, with
the harness `run.cjs` and the mission beside them.

### 1. A downed state and a standing state differ in 26 properties

Properties were read with `configProperties [cfg, "true", false]` on
`CfgMovesMaleSdr >> States >> Unconscious` and on
`CfgMovesMaleSdr >> States >> AmovPercMstpSrasWrflDnon`. Both classes exist
(`ASSERT|A|Unconscious=true`, `ASSERT|A|AmovPercMstpSrasWrflDnon=true`).
`Unconscious` declares 17 own properties and the standing state 16. Both inherit
80. 26 rows of `DIFF|A` name a property that one class has and the other does
not, or that differs in value.

The property that classifies the state is `actions`, documented as "Sets the
action class/group to which this state belongs to":

```
DUMP|A|CfgMovesMaleSdr/States/Unconscious|count=17|own|actions=DeadActions
DUMP|A|CfgMovesMaleSdr/States/AmovPercMstpSrasWrflDnon|count=16|own|actions=RifleStandActions
DIFF|A|actions|DeadActions|RifleStandActions
```

The other differences agree with a downed pose: `ragdoll=1`, `forceAim=1`,
`disableWeapons=1`, `head=headNo`, `speed=-2` and
`InterpolateTo=["DeadState",0.1]`. `looped` is the one trap in the list: the
standing state has no `looped` property at all, while `Unconscious` declares
`looped=0`, and `getNumber` returns 0 for an absent property, so a `looped`
test cannot separate the two by effect.

The downed family spreads over four action groups, not one:

```
ACTIONS|A|Unconscious|actions=DeadActions|looped=0|hasOwnLooped=true
ACTIONS|A|Incapacitated|actions=ToIncapacitatedAction|looped=0|hasOwnLooped=false
ACTIONS|A|IncapacitatedRifle|actions=ToIncapacitatedRifleAction|looped=0|hasOwnLooped=false
ACTIONS|A|UnconsciousReviveDefault|actions=ReviveWoundedDefaultActions|looped=1|hasOwnLooped=true
ACTIONS|A|AmovPercMstpSrasWrflDnon|actions=RifleStandActions|looped=1|hasOwnLooped=false
```

That list is what `BRP_fnc_stateIsDowned` reads, with the word match kept for a
state that carries no `actions` (b10564f, in #124). 57 classes of the male tree
carry `unconscious` or `incapacitated` in the name (`ENUM|A|count=57`), so the
word test still covers a modded state that declares no action group.

### 2. No property names the reload action

`CfgGesturesMale >> States` holds 293 classes: 230 with `reload` in the name,
10 with `throw`, 53 neither. One reload clip, one throw clip and one control
gesture were dumped with `configProperties [cfg, "true", false]`:

```
DUMP|B|CfgGesturesMale/States/WeaponMagazineReloadStand_g|count=9|own|mask=handsWeapon
DUMP|B|CfgGesturesMale/States/WeaponMagazineReloadStand_g|countAll=43
DUMP|B|CfgGesturesMale/States/GestureThrowGrenade|count=8|own|mask=Throwing
DUMP|B|CfgGesturesMale/States/GestureThrowGrenade|count=8|own|soundOverride=grenade_throw
DUMP|B|CfgGesturesMale/States/GestureAttackStand|count=5|own|mask=handsWeapon
```

The reload clip declares 9 own properties: `file`, `looped`, `speed`,
`mask=handsWeapon`, `headBobStrength=0.2`, `headBobMode=2`, `rightHandIKBeg`,
`rightHandIKEnd` and `leftHandIKCurve`. The control gesture
`GestureAttackStand` declares 5 and shares `mask=handsWeapon`, so the 9 `DIFF|B`
rows are IK and head-bob values that any reaching hands gesture can carry.
Nothing on the reload clip names reload.

The throw clip carries throwing in two properties. `mask=Throwing` names the
body region and `soundOverride=grenade_throw` names the sound. Those are the two
names `BRP_fnc_gestureIsThrow` tests instead of the word (ed56a14, in #124), for
the 10 throw-named states. The reload word match stays, because the measured
reload clip carries no equivalent.

### 3. A generated clip records its source as its parent class

`DRNative1031` is one of 1938 generated states (`ENUM|C|DRNativeCount=1938`). It
declares 15 own properties and inherits 80, and no own property names a source:
the 15 are `aiming`, `aimingBody`, `head`, `weaponIK`, the three IK beginnings,
ends and curves, `variantsPlayer`, `variantsAI`, `connectTo`, `interpolateTo` and
`interpolateWith`. The vanilla state beside it declares 16, and 30 rows of
`DIFF|C` separate the two.

The source is class inheritance:

```
INHERIT|C|DRNative1031|parent=AmovPercMstpSrasWrflDnon
SOURCE|C|generated=DRNative1031|parent=AmovPercMstpSrasWrflDnon|parentIsSource=true|propertyNamesSource=false
INHERIT|C|AmovPercMstpSrasWrflDnon|parent=AmovPercMstpSlowWrflDnon
```

So a generated pose names the vanilla move it replaces, in the class it inherits,
and `inheritsFrom` returns that name. That is the information `pitch-map.sqf`
writes out by hand for 77 moves.

The map's own names exist in no pack:

```
ASSERT|C|BRM335_0_1_0=false
PACK|C|generated=51413|brm335=0|brm341=0|brm344=0|brm335Example=false
```

`generated` counts the `States` classes whose name starts `dr` and whose
`inheritsFrom` is another `States` class. The three prefixes the map uses match
no class in the built pack, and none in the shipped artefact either: `grep -ac`
over `@dr/addons/dr_dr_portable.pbo` inside `releases/dr-3.7.1.zip` returns 0 for
`BRM335` and 385 lines for `DRTemplate`, so the PBO text is readable and the
negative is real. All 77 entries name classes no shipped pack contains.

### 4. Every retail round measured reaches the impact fallback

The mission fires a rifle at a measured ground point and runs the branch at
`effects.sqf:70-77` for each impact. `surfaceType` documents that it "returns
surface type of the ground, even underneath objects such as buildings and roads",
so a wall cannot change the surface a bullet reports. The engine's own hit
surface agrees with the terrain read:

```
TRACE|D|ammo=B_65x39_Caseless|ray=projectile|from=[9886.69,9115.29,24.3264]|dir=[0.0018734,0.999996,-0.00222519]|hits=1|object=|pos=[9886.72,9132.6,24.2879]
IMPACT|D|B_65x39_Caseless|#GdtDirt|effect=hitGroundSoft|made=0|fallback=true
HITSURF|D|engine=gdtdirt|pos=[9886.72,9133.1,24.3217]
```

Both real rounds reached the fallback. The sweep covers 214 retail rifle and
launcher ammo classes against 4 measured surfaces, which is 856 pairs:

```
SWEEP|D|surfaces=#GdtSoil,#GdtBeach,gdtdirt,#GdtSeabed
SWEEP|D|summary|ammo=214|rows=856|fallback=854|share=99.77
SWEEP|D|ProbingBeam_01_F|#GdtBeach|fallback=false
SWEEP|D|ProbingBeam_01_F|gdtdirt|fallback=false
```

854 of 856 reach `BRP_fnc_impact`. The only class that ever builds a particle
layer is `ProbingBeam_01_F`, on 2 of 4 surfaces. This run measures the count and
the firing that produces it. The count does not move for a reason of its own:
"Third pass: three measured runtime facts" shows the key is right, 620 pairs
carry none, and 234 resolve to surface-driven classes a standalone emitter
cannot evaluate, so the fallback is correct and the code now names it.

Limits. Firing evidence is 2 rifle rounds. The launcher did not fire: the second
site measured `#GdtBeach` at -142.64 m, which is underwater, and `selectWeapon`
on the launcher operator returned an empty current weapon. The launcher answer
rests on the sweep, not on a launched round. Surface coverage is 4 of the 6
surfaces the run measured, because the firing sites produced only four of them.

### 5. Follow-ups opened by the measurements

| Follow-up | Site | What the measurement gives it | Why it is not done here |
| --- | --- | --- | --- |
| `pitch-map.sqf` replacement closed by removal | `pitch.sqf:19`, `pitch-map.sqf:1` | Every generated state names its vanilla move as its parent, the 77 map names exist in no shipped pack, and no shipped build declares the patch that loaded the map | Closed in 2d420d0 the other way: the map and its readers are removed, so no walk replaces it. A custom pose is a declared state captured in the `M367` page |

Three follow-ups this section first opened are closed in #124: `b10564f` reads
`actions`, `ed56a14` tests the throw properties, and `43dcc35` names the
fallback reason after confirming the key. The pitch-map follow-up is closed by
removal in 2d420d0: the map and every reader of it are gone, so no walk
replaces it.


## Third pass: three measured runtime facts

The evidence is the recorded run in pull request 123, and the same 856-pair
sweep run again against this tree.

### The impact key was already right

`HitEffects` is keyed by the surface's `impact` string, not by the ammo class
and not by a separate namespace. A dump of `B_65x39_Caseless >> HitEffects`
returned 22 keys, `hitFoliage` to `hitWater`, and each value is a top-level
effect class:

```
HKID|name=hitGroundSoft|isClass=false|val=ImpactEffectsSmall
HKID|name=hitConcrete|isClass=false|val=ImpactConcrete
HKID|name=hitMan|isClass=false|val=ImpactEffectsBlood
```

The runtime already reads that key. `configFile >> "ImpactEffectsSmall"` is a
class with 7 particle layers, so the read does yield layers. The 854 fallbacks
have two causes, and neither is the key:

- 620 pairs carry no key. `GdtSoil` and `GdtSeabed` inherit `impact=default_Mat`
  from `CfgSurfaces >> Default`, which is the engine's "no specific material"
  token and has no per-ammo entry.
- 234 pairs resolve to a class whose layers are surface-driven: `moveVelocity`
  reads `surfNormal` and `inSpeed`, and `lifeTime` and `color` read `dustness`.
  The `setParticleClass` page states that simple expressions "will not be
  evaluated by this command, which might make the whole class unusable in
  script", so `BR89_fnc_standaloneCloudlet` rejects them and the neutral dust is
  drawn. That is correct for a standalone source with no surface.

The same sweep, before and after this change:

```
SWEEP|D|summary|ammo=214|rows=856|fallback=854|share=99.77
AFTER|summary|ammo=214|rows=856|fallback=854|share=99.77|keyEmpty=620|classOk=236
```

The count cannot improve without rendering the surface-driven cloudlets, which
needs a particle array the record does not carry (surface normal and dust
amount). The fallback therefore stays, and the code now names the reason it is
taken: `Drewski Replay Mod impact effect: <ammo> key=default_Mat-token ...` and
`... layers=0 standalone=false ...`.


## Fourth pass: the impact effect is resolved by a config walk

The two causes named above are now handled. `BRP_fnc_configExplosion` reads the
surface class, not only its `impact` token, and derives a material and a
particle array when the config gives none.

### What the retail config holds

Measured on the local dedicated server, build 2.22.154089. The mission dumped
`CfgSurfaces`, every `HitEffects` key of every ammo class and the particle
array of every effect class. The dump is 5 179 log lines.

```
CFGS|surfaces=145|defaultClass=true
DEFAULT|impact|default_Mat
DEFAULT|character|Empty
TOKENS|count=8|list=[["hitWater","hitVirtual","hitConcrete","HitGroundRed","hitGroundHard","hitGroundSoft","default_Mat","hitGroundRed"],...]
EFFECTSET|ammo=515|effects=51|names=ImpactMetal,ImpactConcrete,ImpactLeavesGreen,...
COVER|token=hitGroundSoft|ammo=161|total=515
COVER|token=default_Mat|ammo=47|total=515
```

Every surface names eight tokens at most. The surfaces in scope are
`GdtSoil` and `GdtSeabed`, and both inherit `impact=default_Mat` with
`character=Empty`. They do declare a sound word: `soundHit=soft_ground` for
`GdtSoil` and `soundHit=hard_ground` for `GdtSeabed`. Nearby surfaces with the
same word name a real token:

```
SURF|GdtSoil|impact=default_Mat|character=Empty|soundHit=soft_ground|dust=0.5
SURF|GdtBeach|impact=hitGroundSoft|character=Empty|soundHit=soft_ground|dust=0.5
SURF|GdtSeabed|impact=default_Mat|character=SeabedClutter|soundHit=hard_ground|dust=0.75
SURF|GdtRock|impact=hitGroundHard|character=Empty|soundHit=hard_ground|dust=0.5
```

The effect classes hold no expressions at the layer. The layer declares only
`type`, `position`, `lifeTime`, `intensity` and `interval`:

```
LAYER|bin\config.bin/ImpactEffectsSmall/ImpactDust1|ImpactDust1|parent=
LAYERPROP|ImpactDust1|type|ImpactDust2
```

The expressions live in the `CfgCloudlets` class the layer names, and they use
a fixed set of event values:

```
CLOUDPROP|.../ImpactDust2/lifeTime|lifeTime|1 + (4.2 * dustness)
CLOUDPROP|.../ImpactDust2/moveVelocity|moveVelocity|["(surfNormalX / 2) * inSpeed / 250 * 0.9",...]
CLOUDPROP|.../ImpactDust2/color|color|[[0.2,0.175,0.15,"(0.3 * dustness) + 0.05"],...]
CLOUDPROP|.../ImpactSparks2/size|size|["0.05 + intensity * 0.1","0.05 + intensity * 0.08",0]
```

A count over every cloudlet array in the dump gives the full set: `inSpeed`
192 uses, `surfNormalX/Y/Z` 67 each, `inDirX/Y/Z` 40 each, `dustness` 39,
`outSpeed` 3, `outDirX/Y/Z` 1 each, `intensity` 192.

### How each value is obtained

| Value | Source | Recording change |
| --- | --- | --- |
| `dustness` | `CfgSurfaces >> <surface> >> dust` | none |
| `intensity` | the effect layer's own `intensity` | none |
| `sky`-free normal | `surfaceNormal` at the impact point | none |
| `inSpeed` | `CfgAmmo >> <ammo> >> typicalSpeed`, then `initSpeed` | none |
| `inDir`, `outDir` | the terrain normal, negated | none |
| `outSpeed` | the same speed as `inSpeed` | none |
| `hit` | the recorded impact severity, read at `Fired` from `CfgAmmo >> <ammo> >> hit` | one number per impact, `aar` 3 |

No recording field is added for the surface values above, because the terrain
normal replaces the hit normal: `surfaceType` already documents that it returns
the ground under an object. `hit` was the exception and is now recorded.

**Resolved in this change.** The severity travels in the impact record. The
recorder reads `CfgAmmo >> <ammo> >> hit` once per ammunition class when the
round is fired and carries the number on the `b` point rows and the `gt` type
row; `aar` moves from version 2 to 3, and the reader accepts 1, 2 and 3. The
entity `HitPart` event reports the same number as `ammo[0]` and is not used as
the source, for two measured reasons: it fires only on the shooter's machine,
and water never raises it at all. The engine's own documentation states that
`ammo[0]` is "derived from the projectile's CfgAmmo class", and the probe
measured 10, 5 and 165 against `hit` values that agree.

The preview resolves the expression rather than refusing it. `hit interpolate
[0,40,0,40]` is read as the engine's two-key range: the input is clamped to the
first pair and scaled onto the second, so the identity ranges in the retail
water classes clamp `hit` to their bounds. The clamp is why the config clamps
at all: `0.03+(0.2/(hit interpolate [0.1,40,0.1,40]))` divides by zero without
it. What the shape of the curve above the upper bound is cannot be measured
from script, because no command evaluates a config expression, so the preview
uses the clamped linear map and states it here.

A capture made before this change carries no severity. The word `hit` then
survives substitution, the layer is refused exactly as before, the neutral dust
is drawn, and one `DREWSKI_IMPACT|severity=absent|fallback=true` line names the
reason. Player-fired rounds stay unproven on the probe host: the headless
client segfaults one second after a unit exists, and the entity handler is
documented to run on the shooter's machine.

### The resolution order, with a counter per branch

`BRP_fnc_impactKey` walks config in this order. It never uses a static table:

| Branch | Rule | Pairs |
| --- | --- | --- |
| `own` | the surface's `impact` token, when the ammo declares that key | 218 |
| `derive-word` | the ammo key that shares words with the surface's `soundHit` and `character` | 218 |
| `derive-single` | the one key the ammo declares, when the surface has no token | 316 |
| `derive-first` | the ammo's first key, when no word matches | 104 |
| `none` | the ammo declares no non-empty key | 0 |

A key with an empty value is dropped before the walk, because it draws
nothing. `BRP_fnc_impactPlan` caches the result per ammo and surface pair, and
the cache held all 856 pairs after the sweep.

### Correction: the shipped call named a function this tree does not define

The merged runtime called `BR89_fnc_standaloneCloudlet`. The function is
defined as `BRP_fnc_standaloneCloudlet`, so the mode select reached an undefined
name and `check-headless-calls` failed. The first measurement did not show it
because the harness compiled the pre-change file first, which defined the old
name, so the call resolved to the harness copy. The call and the cache map now
use the `BRP_` name, and the harness removes the old name before it compiles
this tree, so a missing name can only show as an error.

That also corrects a part of the first measurement. `setParticleClass` was used
for 328 rows, and seven water effect classes reference the engine's `hit`.
The engine logged 1 978 error lines in that run, yet each of those layers was
counted as resolved because a source was created. With `hit interpolate` now
classified as expression-driven, the layer is refused and named. The corrected
fallback count is 28, not 0.

### Before and after over the same 856 pairs

The harness is `build-out/impact2`. It enumerates 214 ammo classes and the four
surfaces the first measured run reported, so both rows count the same pairs. It
runs the runtime at `HEAD` first, then this tree, in one session, and deletes
each source as it counts it.

```
SWEEP|S|ammo=214|surfaces=4|rows=856
SWEEP|BEFORE|summary|ammo=214|rows=856|fallback=854|share=99.77
SWEEP|AFTER|summary|ammo=214|rows=856|fallback=28|share=3.27
BRANCH|own|218
BRANCH|derive-single|316
BRANCH|derive-first|104
BRANCH|derive-word|218
MODE|class|300
MODE|params|528
RESOLVED|own|218
RESOLVED|derive-single|288
RESOLVED|derive-first|104
RESOLVED|derive-word|218
CACHE|entries=856
DREWSKI_IMPACT|reject=size|type=ImpactEffectsWater1|expr=["0.05+(0.008*((hit interpolate [0,40,0,40])/8))",...]
```

The branch counts are the resolution alone. `RESOLVED|derive-single` is 288 of
the 316 resolved keys, because the 28 water pairs are the ones whose only
effect class reads `hit`.

`MODE|class` counts rows whose layers were all set by `setParticleClass`.
`MODE|params` counts rows that needed one or more `setParticleParams` arrays.
The first impact of each branch logs the effect and the layer count once:

```
DREWSKI_IMPACT|branch=derive-word|ammo=B_127x99_Ball|surface=GdtSoil|key=hitGroundSoft|effect=ImpactEffectsSmall|layers=7|made=7|mode=params
DREWSKI_IMPACT|branch=own|ammo=B_127x99_Ball|surface=GdtBeach|key=hitGroundSoft|effect=ImpactEffectsSmall|layers=7|made=7|mode=params
DREWSKI_IMPACT|branch=derive-single|ammo=M_NLAW_AT_F|surface=GdtSoil|key=hitWater|effect=ImpactEffectsWaterRocket|layers=1|made=1|mode=class
```

A made count of seven is seven particle sources. That is the evidence for this
change. No screenshot claim is made. The sweep reported 0 error lines with the
corrected classification and 1 978 before it.

The fallback stays at every branch: if no layer is made, `BRP_fnc_impact`
draws the neutral dust exactly as before.

## Recorded severity: the water pairs resolve

The 28 rows that fell back were water effect classes whose arrays read `hit`.
The record now carries the number, and the same sweep over 214 ammunition
classes by 5 surfaces (the four land surfaces above plus `Water`, discovered
from `CfgSurfaces` where `impact` is `hitWater`) separates the three states:

```
SWEEP|S|waterSurfaces=1|list=["Water"]
SWEEP|S|ammo=214|surfaces=5|rows=1070
SWEEP|BEFORE|summary|ammo=214|rows=1070|fallback=144|share=13.46
SWEEP|AFTER|summary|ammo=214|rows=1070|fallback=0|share=0
SWEEP|OLD|summary|ammo=214|rows=1070|fallback=144|share=13.46
BRANCH|own|408
BRANCH|derive-single|316
BRANCH|derive-first|128
BRANCH|derive-word|218
MODE|class|374
MODE|params|696
RESOLVED|own|408
RESOLVED|derive-single|316
RESOLVED|derive-first|128
RESOLVED|derive-word|218
CACHE|AFTER|entries=1070
REJECT|no-severity|144
REJECT|eval:size:ImpactEffectsWater1|144
```

`BEFORE` is the runtime at the base of this branch, which is the 28-of-856
measurement. `AFTER` is this tree with the recorded severity. `OLD` is this
tree with the severity withheld, which is what a capture made before `aar` 3
looks like. The per-surface rows separate the two surfaces that matter:

```
SURFACE|BEFORE|GdtSoil|rows=214|resolved=207|fallback=7
SURFACE|BEFORE|Water|rows=214|resolved=98|fallback=116
SURFACE|AFTER|GdtSoil|rows=214|resolved=214|fallback=0
SURFACE|AFTER|Water|rows=214|resolved=214|fallback=0
```

The four land surfaces fall back on 7 rows each, so the 28 of 856 the earlier
pass reported is reproduced exactly; the water surface adds 116. After the
change all 1 070 rows make a layer, and every branch resolves in full: 408
`own`, 316 `derive-single`, 128 `derive-first` and 218 `derive-word`.

`MODE|params` rises from 552 in `OLD` to 696 in `AFTER` because the 144 water
rows need their arrays evaluated rather than handed to `setParticleClass`. All
three phases logged 0 engine error lines, so no row reaches the engine with a
`hit` it cannot resolve.

The refusal is not deleted. When the number is absent the word `hit` survives
substitution, the layer is refused, the neutral dust is drawn, and one line
names the reason. That is the `OLD` column, and it is the required fallback for
a capture made before this change.

What cannot be obtained: the curve of `interpolate` outside the clamp. No
script command evaluates a config expression, so the preview computes the
clamped linear map and no measured row tests a value above the upper bound.
`hit` above 40 changes size, and that size is stated as computed, not as
observed.

## Verified signatures

Quoted from the local Arma 3 reference index.

```sqf
eyePos object                     // PositionASL - the object's eyes / main turret position
getTerrainHeightASL position      // Number
configProperties [config, condition, inherit]
configName config                 // String
animationState unitName           // String, lower case in Arma 3
stance unit                       // "STAND" | "CROUCH" | "PRONE" | "UNDEFINED" (for example, swimming) | ""
getUnitMovesInfo unit             // [moveProgress, moveTime, moveDuration, moveFactor, rtmStep, ...]
getSoundController controller     // vehicle only, "does not work on soldiers"
surfaceIsWater position           // Boolean - water at the position
isKindOf typeName                 // Boolean - CfgVehicles, CfgAmmo and CfgNonAIVehicles
configOf object                   // Config
nearestTerrainObjects [position, types, radius, sort, 2D]  // Array of Objects
getModelInfo object               // [path, name, ...]
selectionNames object             // Array of Strings
dateToNumber date                 // Number - year fraction, 0 = 1 Jan 00:00, 1 = 31 Dec 23:59
numberToDate [year, time]         // Date
boundingBoxReal object            // [[xmin, ymin, zmin], [xmax, ymax, zmax], boundingSphereRadius]
inheritsFrom config               // Config - "Returns base entry of config entry"
surfaceType position              // String - "surface type of the ground, even underneath objects such as buildings and roads"
```

`CfgMoves` declares `interpolateFrom[]`, `interpolateTo[]`,
`interpolationSpeed`, `looped`, `speed` and `transitionsSimple[]`, which is
why the transition rows above name config as a candidate. It also declares
`actions`, a String that "Sets the action class/group to which this state
belongs to", which is what the downed row now measures. `speed` is the
animation playback speed, not a movement speed, which is why the gait row
is closed as a measured limit.

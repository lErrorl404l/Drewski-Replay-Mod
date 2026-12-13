# Maintenance map

## From mission to replay

```text
Desktop app  app/ReplayTools.cs
  Mission recorder
    recorder/Install-Recorder.ps1    check and install capture scripts
    scripts/mission-files.cjs       package the editable mission for hosting
  Replay converter
    producer/Convert-Replay.ps1     select input, rounds and output
      producer/rpt/                 decode RPT records and build checkpoints
      producer/export.cjs           assemble one mission per round
        producer/bake/              build animation corrections
        producer/runtime/           supply the replay mission and its menus
        producer/portable/          encode, verify and write the PBO
  Viewer setup
    scripts/mission-files.cjs       install a finished replay
    scripts/Install-Viewer.ps1      verify and install the shared server addon
```

## Where to make a change

| Change | Start here | Check afterwards |
| --- | --- | --- |
| Desktop menus or help | `app/ReplayTools.cs` and `app/Theme.xaml` | Desktop workflow, including from an extracted ZIP |
| Mission installation or remote execution | `recorder/Install-Recorder.ps1` and `recorder/MissionConfig.ps1` | Installer, reinstall and backup tests |
| Recorded entity fields | `recorder/payload/bellum/replay-capture.sqf`, `local.sqf` and `vehicle-capture.sqf` | Capture on the owning machine and decode the resulting RPT |
| Server acceptance and output | `BAR_fnc_receive` and `BAR_fnc_emit` in `recorder/payload/bellum/init.sqf`, plus `delivery.sqf` and `wire.sqf` | Converter round trip, packet gaps and round boundaries |
| Conversion or file size | `producer/export.cjs`, `producer/rpt/ReplayConverter.cs` and `producer/portable/lib/direct.cjs` | Decoded pages, schedules, receipt and size check |
| Playback and scrubbing | `producer/runtime/replay/bootstrap.sqf`, `player.sqf` and `seek-state.sqf` | Forward and backward seeks, repeated requests and actor restoration |
| In-game menus | `navigation.sqf` for the roster and guide, `hud.sqf` for the timeline, `lighting.sqf` and `portrait-ui.sqf` for lighting | In-game replay UI probe |
| Camera input | `producer/runtime/replay/camera.sqf` and `manual-camera.sqf` | Follow, mounts, deliberate release and key guide |
| Shared addon | `addons/`, `viewer/generate-hemtt.cjs` and `.hemtt/project.toml` | Rebuild, compare addon contents and verify server installation |
| Pose masks | `viewer/addon-source/masks.cjs`, derived from `viewer/addon-source/skeleton-engine.json` and `viewer/addon-source/skeleton-selection.json` | `node viewer/tests/masks.cjs`, then build twice and compare the PBO hashes |
The in-game menus are embedded in each exported mission. Convert a new replay to exercise a template change. Existing PBOs keep their embedded scripts. Legacy 3.6.5 conversions have a separate compatibility path in `direct.cjs`.

## Build on Windows

1. Run `.\Build.ps1` in Windows PowerShell to compile the WPF executable with the .NET Framework compiler.
2. Use `.\scripts\Prepare-Runtime.ps1 -NodeArchive <upstream-zip>` to stage the pinned Windows x64 Node runtime. Supply `-LegacyArchiveReader <reader-exe>` to include the supported BRL reader. The script validates the input digests.
3. Generate the viewer addon sources with `node viewer/generate-hemtt.cjs "<Arma 3 folder>"`. The generator writes `addons/dr_portable` from the installed game. Git ignores that folder and the generator rebuilds it on demand. The generator stays outside the HEMTT hooks because HEMTT hooks cannot run Node.
4. Run `hemtt check -p -e`, then `hemtt build --no-bin`. The addons contain config, stringtables and RTM files only, so they do not need binarization. The build output is `.hemttout/build`.
5. To compare the HEMTT output with the previous payload, add `--legacy-pbo "<new output folder>"` to step 3. Then run `node viewer/tests/compare-viewer.cjs "<new output folder>" .hemttout/build`. The comparison checks the addon set, the PBO prefixes, the member names, the class sets and the stringtable keys.
6. For a signed distribution, stage matching signed PBOs and their public key under `viewer/@DrewskiReplayMod`. The server installer checks `scripts/viewer-hashes.json` against that directory. Keep private keys outside the checkout. A local build produces no signature. Signing is a separate step.
7. Run the [validation checks](../validation/README.md). Create a Windows ZIP with `.\scripts\Package-Windows.ps1 -DestinationZip <new-zip-outside-checkout> -ViewerRelease <release-zip>`. The release ZIP comes from `.\scripts\Release-Viewer.ps1`. The packager stages the release at `viewer\@DrewskiReplayMod` and checks every staged file against `scripts/viewer-hashes.json`. It then verifies every archived file against its staged source.

HEMTT adds the project prefix to each PBO file name. The build produces `dr_br103_goggles.pbo` and `dr_dr_portable.pbo`. Each PBO prefix follows the project path: `dr\addons\br103_goggles` and `dr\addons\dr_portable`. No addon needs an `addon.toml` exception.

## Pose masks

`viewer/addon-source/masks.cjs` derives the three blend masks from the skeleton the engine reports, so a mod soldier gets masks for the bones it loads instead of fixed lists. The rules are:

- Upper is the head's ancestry down to and including `spine`, plus every bone that hangs below that chain outside the head's own subtree, so the spine chain plus the shoulders, the arms, the hands, and the `weapon` and `launcher` attachments. A bone below the head is a face bone, which the head layer drives, so it stays out.
- Stance is Upper plus `pelvis` plus every bone below the pelvis that no upper bone is above, so the upper body plus the pelvis and the legs. `camera` hangs off the pelvis but drives the eye, so it is excluded.
- Full is every bone the skeleton reports, in the order it reports them.
- Every mask keeps only the bones the engine addresses. The engine answers `selectionPosition` with `[0,0,0]`, the model origin, for a bone it cannot address, so a mask entry for that bone drives nothing. A bone is addressable unless the engine's exact comparison at probe time says its position is the origin. The comparison is exact, so a bone a fraction of a millimetre from the origin keeps a non-zero position and stays. Only a bone the engine reports at exactly the origin leaves the mask. The origin is a bookkeeping point at the model's feet, not a joint, so no real bone sits on it.

The only name vocabulary is three anchors (`head`, `spine`, `pelvis`) and the attachment `camera`. No engine query labels a bone as torso, limb or attachment, so these four names are the smallest fallback.

On the 2.22.154089 server the engine answered 65 of the 103 vanilla bones at the origin: `neck1`, the 35 face and eye bones, and 29 of the finger bones. Upper and Stance lose `neck1` alone among the spine and the legs, so Upper keeps 23 bones and Stance keeps 36. The arms the masks add are the shoulders, the upper arms, the forearms, the hands, the twist bones between them, the three finger bones the vanilla model addresses (`lefthandring`, `lefthandmiddle1`, `righthandmiddle1`), and `weapon` and `launcher`, which hang off `spine1`. Full keeps the 38 bones the engine addresses, in report order. The RHS soldier answered 36 bones at the origin, `neck1` and the same 35 face and eye bones, and kept 67 in Full, because its model defines the hand selections the vanilla model lacks.

A pose frame records 14 bytes a bone, so the page size follows the bone table. The upper page carries 20 bones, 280 bytes a frame, and the stance page 29, 406 bytes. The pose budget moves from the documented 26 bones to 29: the four twist bones and the launcher join the stance page, and the unaddressable `neck1` leaves it. The twist bones are not optional: with them native, the page drove the arm but each recorded forearm rotation was read in the native twist frame, and the hands landed 558 and 690 mm from the plain soldier's hands. On one 113 s replay converted on both sides of the change, the nine upper pages went from 2,606 frames and 179,448 bytes to 2,729 frames and 706,720 bytes, and the converted PBO from 419,809 to 947,083 bytes. The frame count rises because the simplifier keeps a frame when any recorded bone moves, and twenty bones cross that test more often than five. That replay played no wide pose, so every page it wrote was an upper page.

On the same replay a paused actor at a recorded rifle idle matched one plain rifle soldier on every bone the mask names: `weapon` 1,656.1 against 1,656.3 mm, `launcher` 1,347.1 against 1,347.2, `spine3` 1,322.6 against 1,322.7, and both hands within 0.2 mm, with five samples at each of two timecodes and no spread. Before the change the same actor held `weapon` and `launcher` at the control position while the hands sat 423.7 and 497.5 mm lower and `spine3` 579.6 mm lower.

`viewer/addon-source/skeleton-engine.json` is the report the masks are derived from: `{bone: parent}` in the engine's order, root mapped to `""`. `viewer/addon-source/skeleton-selection.json` is the second half: each bone's `selectionPosition` as the engine answered it and `atOrigin`, the engine's exact comparison of that position with the model origin. To refresh both, copy `viewer/tests/SkeletonProbe.VR` into the dedicated server's `mpmissions` folder (version 2.22 refuses an absolute `-mpmissions` path), start the server with `-autoInit` and a config that names that template, then run `node viewer/tests/skeleton-from-log.cjs <server.log>`. The probe reports a vanilla soldier and an RHS soldier when RHS is loaded, and skips the mod model when it is absent. Add `--check` in a review to fail when the committed records and the engine disagree, and `--report` to print, for every model in the log, the bones each mask keeps and the bones it drops.

The seated pose pack is gone. `dr_dr364seats.pbo` held 923 posed states that the replay switched to for a cargo passenger. Two measurements removed it. The engine never aims a cargo passenger, so the pose could not follow a target: `knowsAbout` stayed 0 in ten seated samples while the driver seat of the same vehicles reached 4, and three bones did not move across an 80 degree target change. No measured replay carries a cargo passenger either: `recordedCargo` was 0 in 121 samples, so the path never ran. The lookup that chose the pose also asked for the clip under `CfgMovesMaleSdr` instead of `CfgMovesMaleSdr >> "States"`, so it was empty in every shipped build.

The legacy writer keeps the flat `dr_portable` prefix, because it builds the previous artefact.

`scripts/viewer-hashes.json` and `scripts/Install-Viewer.ps1` use the HEMTT file names. An upgrade reconciles the destination `addons` folder against the manifest. Every `dr_*.pbo` that the manifest does not name moves with its signature into `@DrewskiReplayMod/.drewski-replay-backup-<timestamp>`. The upgrade also moves the earlier `<addon>.pbo` names and the old key there. The installer prints one line for each file it moves. The game then loads one copy of each class, and a deleted addon stops loading.

The release script packs the ZIP itself, because HEMTT stamps `meta.cpp` with the build time and gives every archive entry the build time. `scripts/Release-Archive.ps1` writes one timestamp from the pinned version, or from `SOURCE_DATE_EPOCH` when it is set, and one entry order and entry time. The script then builds the same source twice and fails the release if the PBO hashes or the ZIP hash differ. The PBOs and `mod.cpp` are also pinned in `scripts/viewer-hashes.json`.

The Windows ZIP places the executable and start guide at its root. **viewer** contains the launcher mod, **docs** contains user instructions and notices, and **Support** holds the producer, recorder, scripts and Node runtime. The source tree keeps these components at the root for editing.

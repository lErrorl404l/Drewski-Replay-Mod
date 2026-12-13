#requires -Version 7
# Executes producer/portable/lib/move-reader.sqf on the dedicated server: the
# M367 schedule, the archived M366 schedule, the unpacked MT1 page, a page with
# an unknown tag, and a recorded page that names a mod state. Each case logs the
# decoded shape. It then loads the runtime's animation.sqf and resolves clips
# from the config, from the recorded table and from the default, so the source
# order, the static-sentinel rule and the seconds-per-cycle unit are proven by
# the shipped functions in the engine. One plausible speed (0.7 cycles per
# second) is carried by both sources, so their durations and 3 s phases compare.
# The reader is copied into the mission at run time, so the committed probe
# always runs the current library file.
param(
    [string]$ServerDirectory = '/ext/SteamLibrary/steamapps/common/Arma 3 Server',
    [int]$TimeoutSeconds = 180,
    # Optional mod folders, joined by ';'. With a mod that declares a recorded
    # state, the resolver's source for that state moves from the recorded table
    # to the config, and the rate must not change.
    [string[]]$ModFolders = @()
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$reader = Join-Path $root 'producer/portable/lib/move-reader.sqf'
$pages = Join-Path $PSScriptRoot 'tests/move-reader'
if (!(Test-Path -LiteralPath $reader -PathType Leaf)) { throw "Missing reader: $reader" }
foreach ($name in 'm367','m366','mt1','unknown','modstate') {
    if (!(Test-Path -LiteralPath (Join-Path $pages "$name.sqf") -PathType Leaf)) { throw "Missing probe page: $name.sqf" }
}
$serverBinary = Join-Path $ServerDirectory 'arma3server_x64'
if (!(Test-Path -LiteralPath $serverBinary -PathType Leaf)) { throw "No arma3server_x64 in $ServerDirectory" }

$area = Join-Path ([IO.Path]::GetTempPath()) ('DrewskiMoveReader-' + [guid]::NewGuid().ToString('N'))
$profiles = Join-Path $area 'profiles'
$out = Join-Path $area 'out'
$log = Join-Path $area 'probe.rpt'
$workspace = Join-Path $ServerDirectory ('drewski-movereader-' + [guid]::NewGuid().ToString('N'))
$mission = Join-Path $workspace 'missions/MoveReaderProbe.VR'

function Write-Text([string]$File,[string]$Text) { [IO.File]::WriteAllText($File,$Text,[Text.UTF8Encoding]::new($false)) }

try {
    foreach ($path in @($area,$profiles,$out,(Join-Path $workspace 'missions'),(Join-Path $mission 'probe'))) {
        [void][IO.Directory]::CreateDirectory($path)
    }
    Copy-Item -LiteralPath (Join-Path $root 'recorder/tests/RecorderSmoke.VR/mission.sqm') -Destination (Join-Path $mission 'mission.sqm')
    Copy-Item -LiteralPath $reader -Destination (Join-Path $mission 'move-reader.sqf')
    Copy-Item -LiteralPath (Join-Path $root 'producer/runtime/replay/animation.sqf') -Destination (Join-Path $mission 'animation.sqf')
    foreach ($name in 'm367','m366','mt1','unknown','modstate') {
        Copy-Item -LiteralPath (Join-Path $pages "$name.sqf") -Destination (Join-Path $mission "probe/$name.sqf")
    }
    Write-Text (Join-Path $mission 'init.sqf') @'
if (!isServer) exitWith {};
[] spawn {
    BR116_fnc_readPage = { loadFile _this };
    call compile preprocessFileLineNumbers "move-reader.sqf";
    {
        private _name = _x;
        private _rows = (format ["probe\%1.sqf", _name]) call DRM366_fnc_readMoves;
        private _first = if (count _rows > 0) then {_rows select 0} else {[]};
        private _id = if (count _first > 0) then {_first select 0} else {-1};
        private _moves = if ((count _first > 1) && {(_first select 0) isEqualType 0}) then {count ((_first select 1) select 0)} else {-1};
        diag_log format ["PROBE|%1|rows=%2|id=%3|moves=%4", _name, count _rows, _id, _moves];
    } forEach ["m367", "m366", "mt1", "unknown", "modstate"];
    // The recorded page that names a mod state. The reader reads past the table,
    // so the table is logged here to show what the page carried.
    private _data = parseSimpleArray (loadFile "probe\modstate.sqf");
    private _table = (_data select 1) select 0;
    diag_log format ["MODSTATE|table=%1|declared=%2|rows=%3", _table select 0, _table select 1, count (_table select 2)];
    {
        diag_log format ["MODSTATE|state=%1|file=%2|looped=%3", _x select 0, _x select 1, _x select 3];
    } forEach (_table select 2);
    // The runtime resolves a clip's loop flag and duration from the config first,
    // the capture's recorded table second and the fixed default last. The same
    // shipped function is called here for each source. Every expected value is a
    // literal, never the shipped expression, so a change in unit or formula fails.
    call compile preprocessFileLineNumbers "animation.sqf";
    private _probe = {
        params ["_root", "_state", "_want"];
        private _meta = [_root, _state] call BRP_fnc_clipMeta;
        private _sameLoop = (_meta select 0) isEqualTo (_want select 0);
        private _diff = abs ((_meta select 1) - (_want select 1));
        private _tol = 1e-4 * (abs (_want select 1) max 1);
        private _ok = _sameLoop && {_diff <= _tol};
        diag_log format ["RESOLVE|root=%1|state=%2|loop=%3|duration=%4|want=%5|ok=%6", _root, _state, _meta select 0, _meta select 1, _want select 1, _ok];
    };
    // The engine declares 1e+10 for this state, which is the static sentinel, so
    // both sources must fall to the default: non-looping, 1000 s.
    ["CfgMovesMaleSdr", "AmovPercMstpSnonWnonDnon", [false, 1000]] call _probe;
    diag_log format ["CFG|state=AmovPercMstpSnonWnonDnon|speed=%1", getNumber (configFile >> "CfgMovesMaleSdr" >> "States" >> "AmovPercMstpSnonWnonDnon" >> "speed")];
    // The same sentinel reached through the recorded page with no mod loaded.
    ["CfgMovesMaleSdr", "RHS_HMMWV_Driver", [false, 1000]] call _probe;
    diag_log format ["CFG|state=RHS_HMMWV_Driver|speed=%1", getNumber (configFile >> "CfgMovesMaleSdr" >> "States" >> "RHS_HMMWV_Driver" >> "speed")];
    // A plausible speed that both sources carry: 0.7 cycles per second, so one
    // cycle is 1.4285714 s. The config answers this state; the recorded page
    // carries the same number, and the phase must be the same as the synthetic
    // recorded-only clip below with the same speed.
    private _page = (_table select 2) select {(_x select 0) == "AmovPknlMrunSlowWrflDf"};
    private _pageRow = _page param [0, []];
    private _cfgRow = configFile >> "CfgMovesMaleSdr" >> "States" >> "AmovPknlMrunSlowWrflDf";
    diag_log format ["TWO|state=AmovPknlMrunSlowWrflDf|configSpeed=%1|configLooped=%2|recordedSpeed=%3|recordedLooped=%4",
        getNumber (_cfgRow >> "speed"), getNumber (_cfgRow >> "looped") > 0,
        _pageRow param [2, -1], _pageRow param [3, false]];
    ["CfgMovesMaleSdr", "AmovPknlMrunSlowWrflDf", [true, 1.4285714]] call _probe;
    BRP_time = 0;
    private _t0 = [objNull, "AmovPknlMrunSlowWrflDf", 0, "CfgMovesMaleSdr", 0, [], [], 0] call BRP_fnc_posePhase;
    BRP_time = 3000;
    private _t3 = [objNull, "AmovPknlMrunSlowWrflDf", 0, "CfgMovesMaleSdr", 0, [], [], 0] call BRP_fnc_posePhase;
    diag_log format ["PHASE|state=AmovPknlMrunSlowWrflDf|t0=%1|t3000=%2", _t0, _t3];
    DRM366_probeSynth = '["M367",[["CfgMovesProbe",2,[["DR_SyntheticClip","x",0.00833333,true],["DR_SyntheticSlow","x",0.7,true]]]],[],[],[]]';
    DRM366_probeRead = BR116_fnc_readPage;
    BR116_fnc_readPage = {
        if (_this isEqualTo ["probe\synthetic.sqf"]) exitWith {DRM366_probeSynth};
        _this call DRM366_probeRead;
    };
    private _synthetic = ["probe\synthetic.sqf"] call DRM366_fnc_readMoves;
    ["CfgMovesProbe", "DR_SyntheticClip", [true, 120]] call _probe;
    ["CfgMovesProbe", "DR_SyntheticSlow", [true, 1.4285714]] call _probe;
    BRP_time = 0;
    private _s0 = [objNull, "DR_SyntheticSlow", 0, "CfgMovesProbe", 0, [], [], 0] call BRP_fnc_posePhase;
    BRP_time = 3000;
    private _s3 = [objNull, "DR_SyntheticSlow", 0, "CfgMovesProbe", 0, [], [], 0] call BRP_fnc_posePhase;
    diag_log format ["PHASE|state=DR_SyntheticSlow|t0=%1|t3000=%2", _s0, _s3];
    ["CfgMovesMaleSdr", "DR_NoSuchState_Xyz", [false, 1000]] call _probe;
    diag_log "PROBE_DONE";
};
'@
    Write-Text (Join-Path $area 'server.cfg') @"
hostname = "Drewski move reader probe";
password = "";
passwordAdmin = "pw";
verifySignatures = 0;
kickDuplicate = 0;
allowedFilePatching = 2;
BattlEye = 0;
logFile = "server_console.log";
allowedLoadFileExtensions[] = {"hpp","sqf","csv","log"};
allowedPreprocessFileExtensions[] = {"hpp","sqf"};
class Missions
{
    class Probe
    {
        template = "MoveReaderProbe.VR";
        difficulty = "custom";
    };
};
persistent = 1;
"@
    Write-Text (Join-Path $area 'basic.cfg') "language=`"English`";`nadapter=-1;`n"
    Write-Text (Join-Path $area 'launch.sh') "#!/bin/sh`ncd '$ServerDirectory'`nexec '$serverBinary' `"`$@`" > '$log' 2>&1`n"
    & /bin/chmod '+x' (Join-Path $area 'launch.sh')
    $arguments = @(
        '-server','-nosound','-noPause','-noSplash',
        "-config=$(Join-Path $area 'server.cfg')","-cfg=$(Join-Path $area 'basic.cfg')",
        "-profiles=$profiles",'-name=move-reader-probe',
        "-mpmissions=$([IO.Path]::GetFileName($workspace))/missions",'-autoInit')
    if ($ModFolders.Count) { $arguments += "-mod=$($ModFolders -join ';')" }
    $process = Start-Process -FilePath '/bin/sh' -WorkingDirectory $ServerDirectory -PassThru `
        -ArgumentList (@((Join-Path $area 'launch.sh')) + $arguments)
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ($true) {
        Start-Sleep -Seconds 2
        if (Test-Path -LiteralPath $log) {
            $text = Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue
            if ($text -and $text -match 'PROBE_DONE') { break }
        }
        if ($process.HasExited) { break }
        if ([DateTime]::UtcNow -gt $deadline) { throw "No probe marker after $TimeoutSeconds seconds" }
    }
    if (!$process.HasExited) { & /bin/kill '-TERM' $process.Id; $process.WaitForExit(20000) | Out-Null }
    $lines = @(Select-String -LiteralPath $log -Pattern '"PROBE\|' | ForEach-Object { $_.Line.Trim() })
    if ($lines.Count -ne 5) { throw "Expected five probe lines, got $($lines.Count)" }
    $states = @(Select-String -LiteralPath $log -Pattern '"MODSTATE\|' | ForEach-Object { $_.Line.Trim() })
    if (!$states.Count) { throw 'The mod-state page logged no table row' }
    $lines | ForEach-Object { Write-Output $_ }
    $states | ForEach-Object { Write-Output $_ }
    $resolved = @(Select-String -LiteralPath $log -Pattern '"RESOLVE\|' | ForEach-Object { $_.Line.Trim() })
    $clips = @(Select-String -LiteralPath $log -Pattern '"DREWSKI_CLIP\|' | ForEach-Object { $_.Line.Trim() })
    $cfg = @(Select-String -LiteralPath $log -Pattern '"CFG\|' | ForEach-Object { $_.Line.Trim() })
    $phase = @(Select-String -LiteralPath $log -Pattern '"PHASE\|' | ForEach-Object { $_.Line.Trim() })
    $two = @(Select-String -LiteralPath $log -Pattern '"TWO\|' | ForEach-Object { $_.Line.Trim() })
    $resolved | ForEach-Object { Write-Output $_ }
    $clips | ForEach-Object { Write-Output $_ }
    $cfg | ForEach-Object { Write-Output $_ }
    $phase | ForEach-Object { Write-Output $_ }
    $two | ForEach-Object { Write-Output $_ }
    if ($resolved.Count -ne 6) { throw "Expected six resolver lines, got $($resolved.Count)" }
    foreach ($line in $resolved) {
        if ($line -notmatch 'ok=true') { throw "The resolver disagreed with the expected value: $line" }
    }
    # 0.7 is cycles per second, so one cycle is 1.42857 s and 3 s is 2.1 cycles,
    # which leaves phase 0.1. 0.0167 s is one frame interval at 60 fps.
    foreach ($pair in @(@('state=DR_SyntheticSlow','recorded-only 0.7'),@('state=AmovPknlMrunSlowWrflDf','config 0.7'))) {
        $line = $phase | Where-Object { $_ -match [regex]::Escape($pair[0]) }
        if (!$line) { throw "No phase line for the $($pair[1]) case" }
        if (!($line -match 't3000=([-\d.eE+]+)')) { throw "No 3 s phase in: $line" }
        if ([Math]::Abs([double]$Matches[1] - 0.1) -gt 0.0167) { throw "The $($pair[1]) 3 s phase must be 0.1 within one frame interval: $line" }
    }
    $rhsFound = if ($ModFolders.Count) { 'config' } else { 'recorded' }
    # Check the mod actually loaded before blaming a missing resolver line on the code.
    if ($ModFolders.Count -and !($cfg -match 'CFG\|state=RHS_HMMWV_Driver\|speed=(1e\+10|10000000000)')) {
        throw "The mod did not declare the recorded state's own speed: $cfg"
    }
    $expected = @(
        'state=AmovPercMstpSnonWnonDnon\|source=default\|found=config\|duration=1000\|sentinel=true',
        "state=RHS_HMMWV_Driver\|source=default\|found=$rhsFound\|duration=1000\|sentinel=true",
        'state=AmovPknlMrunSlowWrflDf\|source=config\|found=config\|duration=1\.42857\|sentinel=false',
        'state=DR_SyntheticClip\|source=recorded\|found=recorded\|duration=120\|sentinel=false',
        'state=DR_SyntheticSlow\|source=recorded\|found=recorded\|duration=1\.42857\|sentinel=false',
        'state=DR_NoSuchState_Xyz\|source=default\|found=default\|duration=1000\|sentinel=false'
    )
    foreach ($want in $expected) {
        if (!($clips -match $want)) { throw "No resolver line for $want" }
    }
    $twoLine = $two | Where-Object { $_ -match 'state=AmovPknlMrunSlowWrflDf' }
    if (!$twoLine) { throw 'No two-source line for AmovPknlMrunSlowWrflDf' }
    if (!($twoLine -match 'configSpeed=0.7\|configLooped=true\|recordedSpeed=0.7\|recordedLooped=true')) {
        throw "The two sources disagree on the plausible duration: $twoLine"
    }
    $cases = @{}
    foreach ($line in $lines) {
        if ($line -match 'PROBE\|(\w+)\|rows=(\d+)\|id=([^|]+)\|moves=(-?\d+)') { $cases[$Matches[1]] = @($Matches[2],$Matches[3],$Matches[4]) }
    }
    if ($cases['m367'][0] -ne '2' -or $cases['m366'][0] -ne '2' -or $cases['mt1'][0] -ne '2') { throw 'A schedule page did not decode to two actors' }
    if ($cases['m367'][2] -ne $cases['mt1'][2]) { throw 'The packed M367 page and the unpacked MT1 page disagree on the move count' }
    if ($cases['unknown'][0] -ne '2') { throw 'An unknown tag was not passed through unchanged' }
    if ($cases['modstate'][0] -ne '2') { throw 'The mod-state page did not decode to two actors' }
    if (!($states -match 'MODSTATE\|state=RHS_HMMWV_Driver\|')) { throw 'The mod-state page did not name RHS_HMMWV_Driver' }
    Write-Output 'PASS: M367, M366, the unpacked MT1 page, an unknown tag and a page naming a mod state all execute in the engine. The clip resolver takes the config, the recorded table and the default in that order, maps the static sentinel to the default, and gives the same duration and 3 s phase from both sources for 0.7 cycles per second.'
} finally {
    if ($process -and !$process.HasExited) { & /bin/kill '-KILL' $process.Id }
    if (Test-Path -LiteralPath $workspace) { Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $area) { Remove-Item -LiteralPath $area -Recurse -Force -ErrorAction SilentlyContinue }
}

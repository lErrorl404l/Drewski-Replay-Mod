#requires -Version 7
# Executes producer/portable/lib/move-reader.sqf on the dedicated server: the
# M367 schedule, the archived M366 schedule, the unpacked MT1 page, a page with
# an unknown tag, and a recorded page that names a mod state. Each case logs the
# decoded shape. It then loads the runtime's animation.sqf and resolves a clip
# from the config, from the recorded table and from the default, so the source
# order and the rate unit are proven by the shipped functions in the engine.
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
    // shipped function is called here for each source, and for a recorded state
    // with a realistic playback number so a unit slip shows.
    call compile preprocessFileLineNumbers "animation.sqf";
    private _probe = {
        params ["_root", "_state", "_want"];
        private _meta = [_root, _state] call BRP_fnc_clipMeta;
        private _sameLoop = (_meta select 0) isEqualTo (_want select 0);
        private _diff = abs ((_meta select 1) - (_want select 1));
        private _tol = 1e-4 * (abs (_want select 1) max 1);
        private _ok = _sameLoop && {_diff <= _tol};
        diag_log format ["RESOLVE|root=%1|state=%2|loop=%3|rate=%4|want=%5|ok=%6", _root, _state, _meta select 0, _meta select 1, _want select 1, _ok];
    };
    private _cfg = configFile >> "CfgMovesMaleSdr" >> "States" >> "AmovPercMstpSnonWnonDnon";
    private _speed = getNumber (_cfg >> "speed");
    ["CfgMovesMaleSdr", "AmovPercMstpSnonWnonDnon", [getNumber (_cfg >> "looped") > 0, if (_speed < 0) then {-_speed} else {1 / (_speed max 0.001)}]] call _probe;
    private _row = (_table select 2) select {(_x select 0) == "RHS_HMMWV_Driver"};
    private _recorded = if (count _row > 0) then {_row select 0} else {[]};
    ["CfgMovesMaleSdr", "RHS_HMMWV_Driver", [(if (count _recorded > 0) then {_recorded select 3} else {false}), 1 / ((_recorded param [2, 0]) max 0.001)]] call _probe;
    diag_log format ["CFG|state=RHS_HMMWV_Driver|speed=%1", getNumber (configFile >> "CfgMovesMaleSdr" >> "States" >> "RHS_HMMWV_Driver" >> "speed")];
    // The phase path consumes only the resolved loop flag and duration, so the
    // same pair must give the same phase at the same replay time in both runs.
    BRP_time = 0;
    private _p0 = [objNull, "RHS_HMMWV_Driver", 0, "CfgMovesMaleSdr", 0, [], [], 0] call BRP_fnc_posePhase;
    BRP_time = 3000;
    private _p3 = [objNull, "RHS_HMMWV_Driver", 0, "CfgMovesMaleSdr", 0, [], [], 0] call BRP_fnc_posePhase;
    diag_log format ["PHASE|state=RHS_HMMWV_Driver|t0=%1|t3000=%2", _p0, _p3];
    DRM366_probeSynth = '["M367",[["CfgMovesProbe",2,[["DR_SyntheticClip","x",0.00833333,true],["DR_SyntheticSlow","x",0.7,true]]]],[],[],[]]';
    DRM366_probeRead = BR116_fnc_readPage;
    BR116_fnc_readPage = {
        if (_this isEqualTo ["probe\synthetic.sqf"]) exitWith {DRM366_probeSynth};
        _this call DRM366_probeRead;
    };
    private _synthetic = ["probe\synthetic.sqf"] call DRM366_fnc_readMoves;
    ["CfgMovesProbe", "DR_SyntheticClip", [true, 1 / 0.00833333]] call _probe;
    ["CfgMovesProbe", "DR_SyntheticSlow", [true, 1 / 0.7]] call _probe;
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
    $phase | ForEach-Object { Write-Output $_ }
    $slow = $phase | Where-Object { $_ -match 'state=DR_SyntheticSlow' }
    if ($slow -and ($slow -match 't3000=([-\d.eE+]+)')) {
        $at3 = [double]$Matches[1]
        if ([Math]::Abs($at3 - 0.1) -gt 0.01) { throw "A 3 s phase at 0.7 s per cycle must be 0.1, got $at3" }
    }
    $resolved | ForEach-Object { Write-Output $_ }
    $clips | ForEach-Object { Write-Output $_ }
    $cfg | ForEach-Object { Write-Output $_ }
    if ($resolved.Count -ne 5) { throw "Expected five resolver lines, got $($resolved.Count)" }
    foreach ($line in $resolved) {
        if ($line -notmatch 'ok=true') { throw "The resolver disagreed with the expected value: $line" }
    }
    $rhsSource = if ($ModFolders.Count) { 'config' } else { 'recorded' }
    foreach ($want in @('state=AmovPercMstpSnonWnonDnon\|source=config',"state=RHS_HMMWV_Driver\|source=$rhsSource",'state=DR_SyntheticClip\|source=recorded','state=DR_SyntheticSlow\|source=recorded','state=DR_NoSuchState_Xyz\|source=default')) {
        if (!($clips -match $want)) { throw "No resolver line for $want" }
    }
    if ($ModFolders.Count -and !($cfg -match 'CFG\|state=RHS_HMMWV_Driver\|speed=(1e\+10|10000000000)')) {
        throw "The mod did not declare the recorded state's own speed: $cfg"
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
    Write-Output 'PASS: M367, M366, the unpacked MT1 page, an unknown tag and a page naming a mod state all execute in the engine, and the clip resolver takes the config, the recorded table and the default in that order.'
} finally {
    if ($process -and !$process.HasExited) { & /bin/kill '-KILL' $process.Id }
    if (Test-Path -LiteralPath $workspace) { Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $area) { Remove-Item -LiteralPath $area -Recurse -Force -ErrorAction SilentlyContinue }
}

#requires -Version 7
# Executes producer/portable/lib/move-reader.sqf on the dedicated server: the
# M367 schedule, the archived M366 schedule, the unpacked MT1 page and a page
# with an unknown tag. Each case logs the decoded shape.
# The reader is copied into the mission at run time, so the committed probe
# always runs the current library file.
param(
    [string]$ServerDirectory = '/ext/SteamLibrary/steamapps/common/Arma 3 Server',
    [int]$TimeoutSeconds = 180
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$reader = Join-Path $root 'producer/portable/lib/move-reader.sqf'
$pages = Join-Path $PSScriptRoot 'tests/move-reader'
if (!(Test-Path -LiteralPath $reader -PathType Leaf)) { throw "Missing reader: $reader" }
foreach ($name in 'm367','m366','mt1','unknown') {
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
    foreach ($name in 'm367','m366','mt1','unknown') {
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
    } forEach ["m367", "m366", "mt1", "unknown"];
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
    $lines = @(Select-String -LiteralPath $log -Pattern 'PROBE\|' | ForEach-Object { $_.Line.Trim() })
    if ($lines.Count -ne 4) { throw "Expected four probe lines, got $($lines.Count)" }
    $lines | ForEach-Object { Write-Output $_ }
    $cases = @{}
    foreach ($line in $lines) {
        if ($line -match 'PROBE\|(\w+)\|rows=(\d+)\|id=([^|]+)\|moves=(-?\d+)') { $cases[$Matches[1]] = @($Matches[2],$Matches[3],$Matches[4]) }
    }
    if ($cases['m367'][0] -ne '2' -or $cases['m366'][0] -ne '2' -or $cases['mt1'][0] -ne '2') { throw 'A schedule page did not decode to two actors' }
    if ($cases['m367'][2] -ne $cases['mt1'][2]) { throw 'The packed M367 page and the unpacked MT1 page disagree on the move count' }
    if ($cases['unknown'][0] -ne '2') { throw 'An unknown tag was not passed through unchanged' }
    Write-Output 'PASS: M367, M366, the unpacked MT1 page and an unknown tag all execute in the engine.'
} finally {
    if ($process -and !$process.HasExited) { & /bin/kill '-KILL' $process.Id }
    if (Test-Path -LiteralPath $workspace) { Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $area) { Remove-Item -LiteralPath $area -Recurse -Force -ErrorAction SilentlyContinue }
}

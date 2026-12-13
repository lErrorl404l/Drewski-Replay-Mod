#requires -Version 7
# pwsh 7 leg for the viewer installer's upgrade path. It plants the retired seat
# pack in an existing install and checks that an upgrade moves it to the backup
# folder instead of refusing the install or reinstalling it. The test then drops
# an addon the manifest no longer names and checks the same reconciliation.
$ErrorActionPreference = 'Stop'
$scripts = Split-Path $PSScriptRoot
$install = Join-Path $scripts 'Install-Viewer.ps1'
$area = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'Drewski-viewer-install-' + [guid]::NewGuid().ToString('N'))
function Expect([bool]$Pass, [string]$Description) {
    if (!$Pass) { throw $Description }
}
function Write-Bytes([string]$File, [string]$Text) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($File)) | Out-Null
    [IO.File]::WriteAllText($File, $Text, [Text.UTF8Encoding]::new($false))
}
function New-Build([string]$Root) {
    Write-Bytes (Join-Path $Root 'source/addons/dr_br103_goggles.pbo') 'goggles bytes'
    Write-Bytes (Join-Path $Root 'source/addons/dr_dr_portable.pbo') 'portable bytes'
    Write-Bytes (Join-Path $Root 'source/mod.cpp') 'name = "Drewski Replay Mod";'
    [IO.Directory]::CreateDirectory((Join-Path $Root 'scripts')) | Out-Null
    Copy-Item -LiteralPath $install -Destination (Join-Path $Root 'scripts/Install-Viewer.ps1')
    $manifest = @(
        [pscustomobject]@{ path = 'addons/dr_br103_goggles.pbo'; sha256 = (Get-FileHash -LiteralPath (Join-Path $Root 'source/addons/dr_br103_goggles.pbo') -Algorithm SHA256).Hash.ToLowerInvariant() },
        [pscustomobject]@{ path = 'addons/dr_dr_portable.pbo'; sha256 = (Get-FileHash -LiteralPath (Join-Path $Root 'source/addons/dr_dr_portable.pbo') -Algorithm SHA256).Hash.ToLowerInvariant() },
        [pscustomobject]@{ path = 'mod.cpp'; sha256 = (Get-FileHash -LiteralPath (Join-Path $Root 'source/mod.cpp') -Algorithm SHA256).Hash.ToLowerInvariant() }
    )
    ConvertTo-Json -InputObject @($manifest) -Depth 3 | Set-Content -LiteralPath (Join-Path $Root 'scripts/viewer-hashes.json') -Encoding utf8NoBOM
}
# An install of the previous release: the two shipped PBOs, mod.cpp and the seat
# pack that this release no longer carries.
function New-Server([string]$Root) {
    Write-Bytes (Join-Path $Root 'server/arma3server_x64.exe') ''
    Write-Bytes (Join-Path $Root 'server/@DrewskiReplayMod/addons/dr_br103_goggles.pbo') 'goggles bytes'
    Write-Bytes (Join-Path $Root 'server/@DrewskiReplayMod/addons/dr_dr_portable.pbo') 'portable bytes'
    Write-Bytes (Join-Path $Root 'server/@DrewskiReplayMod/mod.cpp') 'name = "Drewski Replay Mod";'
    Write-Bytes (Join-Path $Root 'server/@DrewskiReplayMod/addons/dr_dr364seats.pbo') 'seat pack bytes'
    Write-Bytes (Join-Path $Root 'server/@DrewskiReplayMod/addons/dr_dr364seats.pbo.DrewskiReplayMod2026.bisign') 'signature'
    Write-Bytes (Join-Path $Root 'server/@DrewskiReplayMod/addons/dr364seats.pbo') 'older seat pack bytes'
    Write-Bytes (Join-Path $Root 'server/@DrewskiReplayMod/addons/dr_br103_goggles.pbo.DrewskiReplayMod2026.bisign') 'goggles signature'
    Write-Bytes (Join-Path $Root 'server/keys/SomeOtherMod.bikey') 'another mod key'
}
try {
    $root = Join-Path $area 'migration'
    New-Build $root
    New-Server $root
    $server = Join-Path $root 'server'
    $addons = Join-Path $server '@DrewskiReplayMod/addons'

    $first = (@(& (Join-Path $root 'scripts/Install-Viewer.ps1') -ServerDirectory $server -SourceDirectory (Join-Path $root 'source') 6>&1) -join "`n")
    Expect ($first -match 'Moved the previous viewer files') 'the upgrade did not move the retired pack'
    Expect ($first -match 'Moved dr_dr364seats\.pbo to ') 'the upgrade did not name the retired addon it moved'
    $backup = @(Get-ChildItem -LiteralPath (Join-Path $server '@DrewskiReplayMod') -Directory -Force -Filter '.drewski-replay-backup-*')
    Expect ($backup.Count -eq 1) "expected one backup folder, found $($backup.Count)"
    $moved = @(Get-ChildItem -LiteralPath (Join-Path $backup[0].FullName 'addons') -File | ForEach-Object { $_.Name } | Sort-Object)
    Expect ($moved -contains 'dr_dr364seats.pbo') 'the shipped seat PBO was not moved'
    Expect ($moved -contains 'dr_dr364seats.pbo.DrewskiReplayMod2026.bisign') 'the seat signature was not moved'
    Expect ($moved -contains 'dr364seats.pbo') 'the older seat PBO was not moved'
    $kept = @(Get-ChildItem -LiteralPath $addons -File | ForEach-Object { $_.Name } | Sort-Object)
    Expect ($kept.Count -eq 3) "expected two shipped PBOs and one signature, found $($kept -join ',')"
    Expect ($kept -contains 'dr_br103_goggles.pbo' -and $kept -contains 'dr_dr_portable.pbo') 'a shipped PBO is missing'
    Expect ($kept -contains 'dr_br103_goggles.pbo.DrewskiReplayMod2026.bisign') 'the signature of a shipped PBO was moved'
    Expect (Test-Path -LiteralPath (Join-Path $server 'keys/SomeOtherMod.bikey')) 'a key file outside the viewer addons was touched'

    $second = (@(& (Join-Path $root 'scripts/Install-Viewer.ps1') -ServerDirectory $server -SourceDirectory (Join-Path $root 'source') 6>&1) -join "`n")
    Expect ($second -match 'Verified viewer files') 'the second upgrade did not verify the install'
    Expect (-not ($second -match 'Moved the previous viewer files')) 'the second upgrade moved files again'
    $backups = @(Get-ChildItem -LiteralPath (Join-Path $server '@DrewskiReplayMod') -Directory -Force -Filter '.drewski-replay-backup-*')
    Expect ($backups.Count -eq 1) 'the second upgrade made a second backup'
    Expect (-not (Test-Path -LiteralPath (Join-Path $addons 'dr_dr364seats.pbo'))) 'the seat pack was installed again'

    # The guard for an unknown PBO is not weakened by the migration list.
    $other = Join-Path $area 'unknown'
    New-Build $other
    New-Server $other
    $otherAddons = Join-Path $other 'server/@DrewskiReplayMod/addons'
    Write-Bytes (Join-Path $otherAddons 'something_else.pbo') 'unknown bytes'
    $threw = $false
    try { $null = & (Join-Path $other 'scripts/Install-Viewer.ps1') -ServerDirectory (Join-Path $other 'server') -SourceDirectory (Join-Path $other 'source') 6>&1 }
    catch { $threw = $_.Exception.Message -like '*Existing viewer also loads*' }
    Expect $threw 'an unknown PBO no longer refuses the install'

    Write-Output 'PASS: the upgrade moves the retired seat pack and its signature to the backup folder, reinstalls nothing, and still refuses an unknown PBO.'
} finally {
    Remove-Item -LiteralPath $area -Recurse -Force -ErrorAction SilentlyContinue
}

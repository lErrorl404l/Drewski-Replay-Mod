[CmdletBinding()]
param(
    [switch]$Check,
    # Write a fresh manifest that holds only the current digest of each payload
    # file. Use it to prove the committed manifest ends at the same digests.
    [switch]$Rebuild,
    [string]$Out
)
$ErrorActionPreference = 'Stop'
$repository = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..')).FullName
$manifestPath = Join-Path $repository 'recorder/upgrade-hashes.json'
$payload = Join-Path $repository 'recorder/payload/bellum'
if (!(Test-Path -LiteralPath $payload -PathType Container)) { throw "No payload folder at $payload." }
if (!(Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw "No manifest at $manifestPath." }

# A shipped digest that the manifest lacks makes the next payload revision
# reject a mission installed at this one as customized.
$manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
$computed = [ordered]@{}
foreach ($file in @(Get-ChildItem -LiteralPath $payload -File | Sort-Object -Property Name)) {
    $computed[$file.Name] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}

$missing = [Collections.Generic.List[string]]::new()
foreach ($name in $computed.Keys) {
    $knownList = @()
    if ($manifest.PSObject.Properties.Name -contains $name) { $knownList = @($manifest.$name) }
    if ($computed[$name] -notin $knownList) { $missing.Add($name) }
}

if ($Check) {
    if ($missing.Count) {
        throw ('The recorder manifest is missing the current digest for: ' + ($missing -join ', '))
    }
    Write-Output 'Recorder hashes current.'
    return
}

if ($Rebuild) {
    if (!$Out) { throw 'Rebuild needs -Out <path>.' }
    $fresh = [ordered]@{}
    foreach ($name in $computed.Keys) { $fresh[$name] = @($computed[$name]) }
    [IO.File]::WriteAllText($Out,(($fresh | ConvertTo-Json -Depth 3) + [Environment]::NewLine),( [Text.UTF8Encoding]::new($false)))
    Write-Output "Wrote $Out with the current digest of $($fresh.Count) files."
    return
}

if (!$missing.Count) {
    Write-Output 'Recorder hashes current.'
    return
}

# Append only. An existing digest keeps its place, so the manifest stays a
# history of shipped payload revisions.
$updated = [ordered]@{}
foreach ($entry in $manifest.PSObject.Properties) {
    $list = [Collections.Generic.List[string]]::new()
    foreach ($digest in @($entry.Value)) { $list.Add([string]$digest) }
    if ($computed.Contains($entry.Name) -and $computed[$entry.Name] -notin $list) { $list.Add($computed[$entry.Name]) }
    $updated[$entry.Name] = $list
}
foreach ($name in $computed.Keys) {
    if (!$updated.Contains($name)) { $updated[$name] = @($computed[$name]) }
}
$text = ($updated | ConvertTo-Json -Depth 3) + [Environment]::NewLine
[IO.File]::WriteAllText($manifestPath,$text,[Text.UTF8Encoding]::new($false))
foreach ($name in $missing) { Write-Output "Appended $($computed[$name])  $name" }

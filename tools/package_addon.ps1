param(
    [string]$VerificationReport = '.local/verification_logs/report.json',
    [switch]$RequirePostApocSoak,
    [switch]$RequireModernSoak,
    [switch]$RequireZombieSoak,
    [switch]$RequireScifiSoak,
    [switch]$RequireSpaceSoak,
    [string]$SoakReport = '.local/post_apoc_soak_logs/report.json',
    [string]$ModernSoakReport = '.local/modern_soak_logs/report.json',
    [string]$ZombieSoakReport = '.local/zombie_soak_logs/report.json',
    [string]$ScifiSoakReport = '.local/scifi_soak_logs/report.json',
    [string]$SpaceSoakReport = '.local/space_soak_logs/report.json',
    [string]$EditorReport = '.local/editor_lifecycle_logs/report.json',
    [string]$DistributionReport = '.local/distribution_logs/report.json'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
$report = Get-Content -LiteralPath (Join-Path $repo $VerificationReport) -Raw | ConvertFrom-Json
$source = Get-FrameworkFingerprint $repo
if ($report.passed -ne $true -or $report.sourceFingerprint -ne $source.digest) {
    throw 'Packaging requires a passing tools/verify_framework.ps1 report for the current source fingerprint.'
}
$soak = $null
$editor = $null
$distribution = $null
$modern = $null
$zombie = $null
$scifi = $null
$space = $null
if ($RequireSpaceSoak) { $RequireScifiSoak = $true }
if ($RequireScifiSoak) { $RequireZombieSoak = $true }
if ($RequireZombieSoak) { $RequireModernSoak = $true }
if ($RequireModernSoak) { $RequirePostApocSoak = $true }
if ($RequirePostApocSoak) {
    . (Join-Path $PSScriptRoot 'runtime_fingerprint.ps1')
    $soak = Get-Content -LiteralPath (Join-Path $repo $SoakReport) -Raw | ConvertFrom-Json
    if (-not $soak.passed -or $soak.requestedSeconds -lt 1800 -or -not $soak.measurement.complete -or $soak.measurement.elapsed_seconds -lt 1800 -or $soak.measurement.failures.Count -ne 0 -or
        $soak.runtimeFingerprint -ne (Get-RuntimeFingerprint $repo).digest) {
        throw 'Production post-apocalyptic packaging requires a passing 30-minute soak for the current runtime.'
    }
    $engine = $soak.measurement.engine
    if ($engine.major -ne 4 -or $engine.minor -ne 6 -or $engine.patch -ne 3) { throw 'The production profile requires Godot 4.6.3.' }
    $editor = Get-Content -LiteralPath (Join-Path $repo $EditorReport) -Raw | ConvertFrom-Json
    $distribution = Get-Content -LiteralPath (Join-Path $repo $DistributionReport) -Raw | ConvertFrom-Json
    if (-not $editor.passed -or $editor.sourceFingerprint -ne $source.digest -or -not $distribution.passed -or $distribution.sourceFingerprint -ne $source.digest) {
        throw 'Production packaging requires current passing editor lifecycle and distribution reports.'
    }
    if ($distribution.sha256 -ne (Get-FileHash -LiteralPath $distribution.pack -Algorithm SHA256).Hash.ToLowerInvariant()) { throw 'Distribution pack hash mismatch.' }
}
if ($RequireModernSoak) {
    $modern = Get-Content -LiteralPath (Join-Path $repo $ModernSoakReport) -Raw | ConvertFrom-Json
    if (-not $modern.passed -or $modern.requestedSeconds -lt 1800 -or -not $modern.measurement.complete -or
        $modern.measurement.elapsed_seconds -lt 1800 -or $modern.measurement.failures.Count -ne 0 -or
        $modern.runtimeFingerprint -ne (Get-RuntimeFingerprint $repo).digest) {
        throw 'Production modern packaging requires a passing 30-minute modern soak for the current runtime.'
    }
    $engine = $modern.measurement.engine
    if ($engine.major -ne 4 -or $engine.minor -ne 6 -or $engine.patch -ne 3) { throw 'The modern profile requires Godot 4.6.3.' }
}
$releaseRoot = Join-Path $repo '.local/releases'
if ($RequireZombieSoak) {
    $zombie = Get-Content -LiteralPath (Join-Path $repo $ZombieSoakReport) -Raw | ConvertFrom-Json
    if (-not $zombie.passed -or $zombie.requestedSeconds -lt 1800 -or -not $zombie.measurement.complete -or
        $zombie.measurement.elapsed_seconds -lt 1800 -or $zombie.measurement.failures.Count -ne 0 -or
        $zombie.runtimeFingerprint -ne (Get-RuntimeFingerprint $repo).digest) {
        throw 'Production zombie packaging requires a passing 30-minute zombie soak for the current runtime.'
    }
    $engine = $zombie.measurement.engine
    if ($engine.major -ne 4 -or $engine.minor -ne 6 -or $engine.patch -ne 3) { throw 'The zombie profile requires Godot 4.6.3.' }
}
if ($RequireScifiSoak) {
    $scifi = Get-Content -LiteralPath (Join-Path $repo $ScifiSoakReport) -Raw | ConvertFrom-Json
    if (-not $scifi.passed -or $scifi.requestedSeconds -lt 1800 -or -not $scifi.measurement.complete -or
        $scifi.measurement.elapsed_seconds -lt 1800 -or $scifi.measurement.failures.Count -ne 0 -or
        $scifi.runtimeFingerprint -ne (Get-RuntimeFingerprint $repo).digest) {
        throw 'Production sci-fi packaging requires a passing 30-minute sci-fi soak for the current runtime.'
    }
    $engine = $scifi.measurement.engine
    if ($engine.major -ne 4 -or $engine.minor -ne 6 -or $engine.patch -ne 3) { throw 'The sci-fi profile requires Godot 4.6.3.' }
}
if ($RequireSpaceSoak) {
    $space = Get-Content -LiteralPath (Join-Path $repo $SpaceSoakReport) -Raw | ConvertFrom-Json
    if (-not $space.passed -or $space.requestedSeconds -lt 1800 -or -not $space.measurement.complete -or
        $space.measurement.elapsed_seconds -lt 1800 -or $space.measurement.failures.Count -ne 0 -or
        $space.runtimeFingerprint -ne (Get-RuntimeFingerprint $repo).digest) {
        throw 'Production space packaging requires a passing 30-minute space soak for the current runtime.'
    }
    $engine = $space.measurement.engine
    if ($engine.major -ne 4 -or $engine.minor -ne 6 -or $engine.patch -ne 3) { throw 'The space profile requires Godot 4.6.3.' }
}
$stage = Join-Path $releaseRoot ('stage-' + [Guid]::NewGuid().ToString('N'))
$addon = Join-Path $stage 'addons/skelerealms'
New-Item -ItemType Directory -Force $addon | Out-Null
foreach ($folder in @('scripts', 'tools', 'docs')) {
    Copy-Item -LiteralPath (Join-Path $repo $folder) -Destination $addon -Recurse -Force
}
Get-ChildItem -LiteralPath $repo -File | Where-Object {
    $_.Extension -in '.gd', '.tscn', '.cfg', '.svg', '.png', '.obj', '.mtl' -or $_.Name -in 'LICENSE', 'README.md', 'CHANGELOG.md', 'INSTALL.md'
} | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $addon -Force }
$archive = Join-Path $releaseRoot ('skelerealms-' + $source.digest.Substring(0, 12) + '.zip')
Compress-Archive -LiteralPath (Join-Path $stage 'addons') -DestinationPath $archive -Force
# Verify every archived file against its staged input, including paths/license.
Add-Type -AssemblyName System.IO.Compression
$zip = [IO.Compression.ZipFile]::OpenRead($archive)
try {
    foreach ($entry in $zip.Entries) {
        if ($entry.Name -eq '') { continue }
        $stagedPath = Join-Path $stage $entry.FullName
        if (-not (Test-Path -LiteralPath $stagedPath -PathType Leaf)) { throw "Unexpected archive entry: $($entry.FullName)" }
        $stream = $entry.Open()
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $archivedHash = [Convert]::ToHexString($sha.ComputeHash($stream)) }
        finally { $stream.Dispose(); $sha.Dispose() }
        if ($archivedHash -ne (Get-FileHash -LiteralPath $stagedPath -Algorithm SHA256).Hash) { throw "Archive mismatch: $($entry.FullName)" }
    }
    if (-not $zip.GetEntry('addons/skelerealms/LICENSE') -or -not $zip.GetEntry('addons/skelerealms/plugin.cfg')) {
        throw 'Archive is missing the addon entry point or license.'
    }
    foreach ($file in Get-ChildItem -LiteralPath $addon -Recurse -File) {
        $entryPath = [IO.Path]::GetRelativePath($stage, $file.FullName).Replace('\', '/')
        if (-not $zip.GetEntry($entryPath)) { throw "Missing archive entry: $entryPath" }
    }
} finally { $zip.Dispose() }
$manifest = [ordered]@{ sourceFingerprint = $source.digest; verification = $report; postApocSoak = $soak; modernSoak=$modern; zombieSoak=$zombie; scifiSoak=$scifi; spaceSoak=$space; editorLifecycle=$editor; distribution=$distribution;
    archive = [IO.Path]::GetFileName($archive); sha256 = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant();
    files = $source.files; createdUtc = [DateTime]::UtcNow.ToString('o') }
[IO.File]::WriteAllText(($archive + '.manifest.json'), ($manifest | ConvertTo-Json -Depth 8))
Write-Output $archive

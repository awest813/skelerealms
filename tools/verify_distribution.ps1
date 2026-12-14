param(
    [string]$GodotPath = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe',
    [ValidateRange(30, 1800)][int]$TimeoutSeconds = 120
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
$fingerprint = (Get-FrameworkFingerprint $repo).digest
$godot = (Resolve-Path -LiteralPath (Join-Path $repo $GodotPath)).Path
$relative = '.local/distribution/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $relative
$logDir = Join-Path $repo '.local/distribution_logs'
$appData = Join-Path $hostDir 'userdata'
$releaseDir = Join-Path $repo '.local/releases'
New-Item -ItemType Directory -Force $logDir, $releaseDir | Out-Null
$pack = Join-Path $releaseDir ('skelerealms-examples-' + $fingerprint.Substring(0,12) + '.pck')
$steps = [Collections.Generic.List[object]]::new()
$lock = [IO.File]::Open((Join-Path $logDir 'distribution.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
$passed = $false

function Invoke-DistributionEngine([string]$Label, [string[]]$EngineArgs, [string]$Required = '') {
    $info = [Diagnostics.ProcessStartInfo]::new($godot)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.Environment['APPDATA'] = $appData
    foreach ($argument in $EngineArgs) { $info.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        $timeout = -not $process.WaitForExit($TimeoutSeconds * 1000)
        if ($timeout) { $process.Kill($true); $process.WaitForExit() }
        $stdout = $out.GetAwaiter().GetResult()
        $stderr = $err.GetAwaiter().GetResult()
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.out"), $stdout)
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.err"), $stderr)
        $success = -not $timeout -and $process.ExitCode -eq 0 -and
            ($stdout + $stderr) -notmatch 'SCRIPT ERROR:|ERROR:|ObjectDB instances leaked|resources still in use at exit|CrashHandlerException'
        if ($Required -and $stdout -notmatch $Required) { $success = $false }
        $steps.Add([pscustomobject]@{name=$Label; passed=$success; exitCode=$process.ExitCode; timedOut=$timeout})
        Write-Output "$Label : exit $($process.ExitCode), passed=$success"
        if (-not $success) { throw "Distribution verification failed at $Label. Inspect $logDir." }
    } finally { $process.Dispose() }
}

try {
    & (Join-Path $PSScriptRoot 'prepare_example.ps1') -OutputPath $relative
    Copy-Item -LiteralPath (Join-Path $repo 'LICENSE') -Destination (Join-Path $hostDir 'LICENSE')
    $preset = Join-Path $hostDir 'export_presets.cfg'
    [IO.File]::WriteAllText($preset, ([IO.File]::ReadAllText($preset).Replace('include_filter=""', 'include_filter="LICENSE"')))
    # This check stays outside the pack (capture*.gd is excluded). It verifies
    # the actual packed filesystem, rather than trusting preset text alone.
    $probe = Join-Path $hostDir 'capture_pack_check.gd'
    $probeText = @'
extends SceneTree
func _initialize() -> void:
    var good:bool = FileAccess.get_sha256("res://LICENSE") == "__LICENSE_SHA256__"
    good = good and not ResourceLoader.exists("res://post_apoc_soak.tscn") and not FileAccess.file_exists("res://post_apoc_soak.gd")
    good = good and not FileAccess.file_exists("res://fantasy_soak.gd") and not FileAccess.file_exists("res://capture_pack_check.gd")
    good = good and not ResourceLoader.exists("res://modern_soak.tscn") and not FileAccess.file_exists("res://modern_soak.gd")
    good = good and not ResourceLoader.exists("res://zombie_soak.tscn") and not FileAccess.file_exists("res://zombie_soak.gd")
    good = good and not ResourceLoader.exists("res://scifi_soak.tscn") and not FileAccess.file_exists("res://scifi_soak.gd")
    good = good and not ResourceLoader.exists("res://space_soak.tscn") and not FileAccess.file_exists("res://space_soak.gd")
    print("PACK CONTENTS: ", "PASS" if good else "FAIL")
    quit(0 if good else 1)
'@
    $probeText = $probeText.Replace('__LICENSE_SHA256__', (Get-FileHash -LiteralPath (Join-Path $repo 'LICENSE') -Algorithm SHA256).Hash.ToLowerInvariant())
    [IO.File]::WriteAllText($probe, $probeText)
    Invoke-DistributionEngine 'import' @('--headless', '--path', $hostDir, '--editor', '--import')
    Invoke-DistributionEngine 'export' @('--headless', '--path', $hostDir, '--export-pack', 'Windows Data Pack', $pack)
    Invoke-DistributionEngine 'contents' @('--headless', '--main-pack', $pack, '-s', $probe) 'PACK CONTENTS: PASS'
    Invoke-DistributionEngine 'baseline' @('--headless', '--main-pack', $pack, 'res://smoke_test.tscn') 'EXAMPLE SMOKE: 0 failures'
    Invoke-DistributionEngine 'fantasy' @('--headless', '--main-pack', $pack, 'res://fantasy_playback.tscn') 'FANTASY INPUT SMOKE: 0 failures'
    Invoke-DistributionEngine 'post-apoc' @('--headless', '--main-pack', $pack, 'res://post_apoc_playback.tscn') 'POST APOC INPUT SMOKE: 0 failures'
    Invoke-DistributionEngine 'modern' @('--headless', '--main-pack', $pack, 'res://modern_playback.tscn') 'MODERN INPUT SMOKE: 0 failures'
    Invoke-DistributionEngine 'zombie' @('--headless', '--main-pack', $pack, 'res://zombie_playback.tscn') 'ZOMBIE INPUT SMOKE: 0 failures'
    Invoke-DistributionEngine 'scifi' @('--headless', '--main-pack', $pack, 'res://scifi_playback.tscn') 'SCIFI INPUT SMOKE: 0 failures'
    Invoke-DistributionEngine 'space' @('--headless', '--main-pack', $pack, 'res://space_playback.tscn') 'SPACE INPUT SMOKE: 0 failures'
    Invoke-DistributionEngine 'launcher' @('--headless', '--main-pack', $pack, 'res://launcher_playback.tscn') 'LAUNCHER SMOKE: 0 failures'
    Invoke-DistributionEngine 'engine-features' @('--headless', '--main-pack', $pack, 'res://engine_features_playback.tscn') 'ENGINE FEATURES INPUT: 0 failures'
    Invoke-DistributionEngine 'aeternum' @('--headless', '--main-pack', $pack, 'res://aeternum_blues_playback.tscn') 'AETERNUM INPUT: 0 failures'
    if ((Get-FrameworkFingerprint $repo).digest -ne $fingerprint) { throw 'Source changed during distribution verification.' }
    $passed = $true
} finally {
    [IO.File]::WriteAllText((Join-Path $logDir 'report.json'), ([ordered]@{
        passed=$passed; completedUtc=[DateTime]::UtcNow.ToString('o'); engine=$godot; host=$hostDir; sourceFingerprint=$fingerprint
        pack=$pack; sha256=if(Test-Path -LiteralPath $pack){(Get-FileHash -LiteralPath $pack -Algorithm SHA256).Hash.ToLowerInvariant()}else{''}
        steps=$steps.ToArray()
    } | ConvertTo-Json -Depth 6))
    $lock.Dispose()
}

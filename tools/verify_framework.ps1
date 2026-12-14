param(
    [string]$GodotPath = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe',
    [string]$GutPath = '.local/gut-9.6.1/Gut-9.6.1/addons/gut',
    [ValidateRange(1, 10)][int]$Repeats = 2,
    [ValidateRange(30, 1800)][int]$TimeoutSeconds = 180
)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Verification requires PowerShell 7 or newer.' }
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
$sourceFingerprint = Get-FrameworkFingerprint $repo
$godot = (Resolve-Path -LiteralPath (Join-Path $repo $GodotPath)).Path
$gut = (Resolve-Path -LiteralPath (Join-Path $repo $GutPath)).Path
$logDir = Join-Path $repo '.local/verification_logs'
$hostRelative = '.local/verification_host/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $hostRelative
$appDataDir = Join-Path $repo '.local/verification_appdata'
New-Item -ItemType Directory -Force $logDir, $appDataDir | Out-Null
$steps = [Collections.Generic.List[object]]::new()
$lock = $null
$passed = $false

function Invoke-EngineStep([string]$Label, [string[]]$EngineArgs, [string]$RequiredOutput = '') {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $godot
    $start.WorkingDirectory = $repo
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.Environment['APPDATA'] = $appDataDir
    foreach ($argument in $EngineArgs) { $start.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    try {
        $null = $process.Start()
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $timedOut = -not $process.WaitForExit($TimeoutSeconds * 1000)
        if ($timedOut) { $process.Kill($true); $process.WaitForExit() }
        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.out"), $stdout)
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.err"), $stderr)
        # GUT can report success even when a script aborts on a runtime error.
        # Expected validation push_error fixtures are allowed; script failures,
        # crashes, retained resources and leaked instances always fail the gate.
        $diagnosticFailure = ($stdout + "`n" + $stderr) -match 'SCRIPT ERROR:|CrashHandlerException|ObjectDB instances? (?:was |were )?leaked|resources still in use at exit'
        if ($Label -notlike 'framework-*' -and ($stdout + $stderr) -match 'ERROR:') { $diagnosticFailure = $true }
        $success = -not $timedOut -and $process.ExitCode -eq 0 -and -not $diagnosticFailure
        if ($RequiredOutput -and $stdout -notmatch $RequiredOutput) { $success = $false }
        $steps.Add([pscustomobject]@{ name = $Label; passed = $success; exitCode = $process.ExitCode; timedOut = $timedOut })
        Write-Output "$Label : exit $($process.ExitCode), passed=$success"
        if (-not $success) { throw "Verification failed at $Label. Inspect $logDir/$Label.out and .err." }
    } finally { $process.Dispose() }
}

try {
    # Prevent two invocations from sharing the generated host and user:// state.
    $lock = [IO.File]::Open((Join-Path $logDir 'verification.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    & (Join-Path $PSScriptRoot 'prepare_example.ps1') -GutPath $gut -OutputPath $hostRelative
    Invoke-EngineStep 'import' @('--headless', '--path', $hostDir, '--editor', '--import')
    for ($run = 1; $run -le $Repeats; $run++) {
        Invoke-EngineStep "framework-$run" @('--headless', '--verbose', '--path', $hostDir, '-s', 'addons/gut/gut_cmdln.gd', '-gdir=res://tests', '-gpost_run_script=res://tests/teardown_hook.gd', '-gexit') '---- All tests passed! ----'
    }
    Invoke-EngineStep 'example-smoke' @('--headless', '--path', $hostDir, 'res://smoke_test.tscn') 'EXAMPLE SMOKE: 0 failures'
    Invoke-EngineStep 'fantasy-input-smoke' @('--headless', '--path', $hostDir, 'res://fantasy_playback.tscn') 'FANTASY INPUT SMOKE: 0 failures'
    Invoke-EngineStep 'post-apoc-input-smoke' @('--headless', '--path', $hostDir, 'res://post_apoc_playback.tscn') 'POST APOC INPUT SMOKE: 0 failures'
    Invoke-EngineStep 'modern-input-smoke' @('--headless', '--path', $hostDir, 'res://modern_playback.tscn') 'MODERN INPUT SMOKE: 0 failures'
    Invoke-EngineStep 'zombie-input-smoke' @('--headless', '--path', $hostDir, 'res://zombie_playback.tscn') 'ZOMBIE INPUT SMOKE: 0 failures'
    Invoke-EngineStep 'scifi-input-smoke' @('--headless', '--path', $hostDir, 'res://scifi_playback.tscn') 'SCIFI INPUT SMOKE: 0 failures'
    Invoke-EngineStep 'space-input-smoke' @('--headless', '--path', $hostDir, 'res://space_playback.tscn') 'SPACE INPUT SMOKE: 0 failures'
    Invoke-EngineStep 'launcher-smoke' @('--headless', '--path', $hostDir, 'res://launcher_playback.tscn') 'LAUNCHER SMOKE: 0 failures'
    Invoke-EngineStep 'engine-features-input' @('--headless', '--path', $hostDir, 'res://engine_features_playback.tscn') 'ENGINE FEATURES INPUT: 0 failures'
    Invoke-EngineStep 'aeternum-input' @('--headless', '--path', $hostDir, 'res://aeternum_blues_playback.tscn') 'AETERNUM INPUT: 0 failures'
    if ((Get-FrameworkFingerprint $repo).digest -ne $sourceFingerprint.digest) {
        throw 'Source changed during verification. Re-run against the final source.'
    }
    $passed = $true
} finally {
    if ($lock) {
        [IO.File]::WriteAllText((Join-Path $logDir 'report.json'), ([ordered]@{
            passed = $passed; completedUtc = [DateTime]::UtcNow.ToString('o');
            engine = $godot; host = $hostDir; repeats = $Repeats; steps = $steps.ToArray()
            sourceFingerprint = $sourceFingerprint.digest
        } | ConvertTo-Json -Depth 5))
        $lock.Dispose()
    }
}

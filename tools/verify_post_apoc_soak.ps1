param(
    [string]$GodotPath = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe',
    [ValidateRange(30, 86400)][int]$Seconds = 1800
)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Soak verification requires PowerShell 7 or newer.' }
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'runtime_fingerprint.ps1')
$runtime = Get-RuntimeFingerprint $repo
$godot = (Resolve-Path -LiteralPath (Join-Path $repo $GodotPath)).Path
# Every measurement gets a fresh editor/resource cache and cannot reuse a
# previous report. The fixed log lock still prevents overlapping soak runners.
$hostRelative = '.local/post_apoc_soak/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $hostRelative
$logDir = Join-Path $repo '.local/post_apoc_soak_logs'
$appDataDir = Join-Path $repo '.local/post_apoc_soak_userdata'
New-Item -ItemType Directory -Force $logDir, $appDataDir | Out-Null
$lock = [IO.File]::Open((Join-Path $logDir 'soak.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
$passed = $false
$steps = [Collections.Generic.List[object]]::new()

function Invoke-SoakEngine([string]$Label, [string[]]$EngineArgs, [int]$Timeout) {
    $info = [Diagnostics.ProcessStartInfo]::new($godot)
    $info.WorkingDirectory = $repo
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.Environment['APPDATA'] = $appDataDir
    foreach ($argument in $EngineArgs) { $info.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $info
    try {
        $null = $process.Start()
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $timedOut = $false
        $cancelled = $false
        while (-not $process.WaitForExit(1000)) {
            $timedOut = $timer.Elapsed.TotalSeconds -gt $Timeout
            $cancelled = Test-Path -LiteralPath (Join-Path $logDir 'cancel.request')
            if ($timedOut -or $cancelled) { $process.Kill($true); $process.WaitForExit(); break }
        }
        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.out"), $stdout)
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.err"), $stderr)
        $success = -not $timedOut -and -not $cancelled -and $process.ExitCode -eq 0 -and ($stdout + $stderr) -notmatch 'SCRIPT ERROR:|ERROR:|ObjectDB instances leaked|resources still in use at exit|CrashHandlerException'
        $steps.Add([pscustomobject]@{name=$Label; passed=$success; exitCode=$process.ExitCode; timedOut=$timedOut; cancelled=$cancelled})
        Write-Output "$Label : exit $($process.ExitCode), passed=$success"
        if (-not $success) { throw "Soak validation failed at $Label. Inspect $logDir." }
    } finally { $process.Dispose() }
}

try {
    & (Join-Path $PSScriptRoot 'prepare_example.ps1') -OutputPath $hostRelative
    $manifestPath = Join-Path $hostDir 'validation-runtime.json'
    [IO.File]::WriteAllText($manifestPath, ($runtime | ConvertTo-Json -Depth 6))
    Invoke-SoakEngine 'import' @('--headless', '--path', $hostDir, '--editor', '--import') 120
    Invoke-SoakEngine 'soak' @('--headless', '--verbose', '--path', $hostDir, 'res://post_apoc_soak.tscn', '--', "--duration=$Seconds") ($Seconds + 120)
    $measurement = Get-Content -LiteralPath (Join-Path $hostDir 'post-apoc-soak-report.json') -Raw | ConvertFrom-Json
    if (-not $measurement.complete -or $measurement.failures.Count -ne 0 -or $measurement.elapsed_seconds -lt $Seconds) { throw 'Soak report is incomplete or failed.' }
    if ($measurement.runtime_manifest_sha256 -ne (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()) { throw 'Soak runtime manifest mismatch.' }
    if ((Get-RuntimeFingerprint $repo).digest -ne $runtime.digest) { throw 'Runtime source changed during the soak.' }
    $passed = $true
} finally {
    $measurementPath = Join-Path $hostDir 'post-apoc-soak-report.json'
    $measurement = if (Test-Path -LiteralPath $measurementPath) { Get-Content -LiteralPath $measurementPath -Raw | ConvertFrom-Json } else { $null }
    [IO.File]::WriteAllText((Join-Path $logDir 'report.json'), ([ordered]@{
        passed=$passed; completedUtc=[DateTime]::UtcNow.ToString('o'); engine=$godot; host=$hostDir; requestedSeconds=$Seconds
        runtimeFingerprint=$runtime.digest; steps=$steps.ToArray(); measurement=$measurement
    } | ConvertTo-Json -Depth 10))
    $lock.Dispose()
}

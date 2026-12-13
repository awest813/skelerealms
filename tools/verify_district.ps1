param(
    [string]$GodotPath = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe',
    [switch]$Rendered,
    [switch]$Scale
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
$fingerprint = (Get-FrameworkFingerprint $repo).digest
$godot = (Resolve-Path -LiteralPath (Join-Path $repo $GodotPath)).Path
$relative = '.local/district_verification/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $relative
& (Join-Path $PSScriptRoot 'prepare_example.ps1') -OutputPath $relative
Copy-Item -LiteralPath (Join-Path $repo 'tests/district_probe.gd') -Destination $hostDir

function Invoke-DistrictStep([string]$Step, [string[]]$EngineArgs, [string]$Marker = '') {
    $info = [Diagnostics.ProcessStartInfo]::new($godot)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.Environment['APPDATA'] = Join-Path $hostDir 'userdata'
    $info.Environment['XDG_DATA_HOME'] = Join-Path $hostDir 'userdata'
    foreach ($argument in $EngineArgs) { $info.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        $timedOut = -not $process.WaitForExit(120000)
        if ($timedOut) { $process.Kill($true); $process.WaitForExit() }
        $stdout = $outTask.GetAwaiter().GetResult()
        $stderr = $errTask.GetAwaiter().GetResult()
        [IO.File]::WriteAllText((Join-Path $hostDir "$Step.out"), $stdout)
        [IO.File]::WriteAllText((Join-Path $hostDir "$Step.err"), $stderr)
        if ($timedOut -or $process.ExitCode -ne 0 -or ($stdout + $stderr) -match 'SCRIPT ERROR:|ERROR:|CrashHandlerException|ObjectDB instances leaked|resources still in use at exit' -or
            ($Marker -and -not $stdout.Contains($Marker))) {
            throw "District $Step failed. See $hostDir."
        }
        Write-Output "District $Step passed."
    } finally { $process.Dispose() }
}

Invoke-DistrictStep 'import' @('--headless', '--path', $hostDir, '--editor', '--import')
$runArgs = @('--path', $hostDir, '-s', 'res://district_probe.gd', '--')
foreach ($step in @('record', 'restore')) {
    $arguments = @('--headless', '--max-fps', '60') + $runArgs + $step
    if ($step -eq 'restore') { $arguments += '--require-exploration' }
    Invoke-DistrictStep $step $arguments "DISTRICT ${step}: PASS"
}
$steps = @('record', 'restore')
if ($Scale) {
    Invoke-DistrictStep 'scale' (@('--headless', '--max-fps', '60') + $runArgs + 'scale') 'DISTRICT scale: PASS'
    $steps += 'scale'
}
if ($Rendered) {
    Invoke-DistrictStep 'rendered' (@('--resolution', '1280x720', '--disable-vsync') + $runArgs + 'rendered') 'DISTRICT rendered: PASS'
    $steps += 'rendered'
}
if ((Get-FrameworkFingerprint $repo).digest -ne $fingerprint) { throw 'Source changed during district verification.' }
$measurements = [ordered]@{}
foreach ($step in $steps) {
    $measurements[$step] = Get-Content -LiteralPath (Join-Path $hostDir "district-$step.json") -Raw | ConvertFrom-Json
}
$report = Join-Path $hostDir 'report.json'
[IO.File]::WriteAllText($report, (@{ passed = $true; sourceFingerprint = $fingerprint; measurements = $measurements } | ConvertTo-Json -Depth 8))
Write-Output $report

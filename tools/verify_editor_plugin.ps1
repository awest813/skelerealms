param([string]$GodotPath = '.local/godot-4.6.3/Godot_v4.6.3-stable_win64_console.exe')
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$godot = (Resolve-Path -LiteralPath (Join-Path $repo $GodotPath)).Path
$relative = '.local/editor_lifecycle/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $relative
$logDir = Join-Path $repo '.local/editor_lifecycle_logs'
New-Item -ItemType Directory -Force $logDir | Out-Null
. (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
$fingerprint = (Get-FrameworkFingerprint $repo).digest
& (Join-Path $PSScriptRoot 'prepare_example.ps1') -OutputPath $relative
$helperDir = Join-Path $hostDir 'addons/production_validation'
New-Item -ItemType Directory -Force $helperDir | Out-Null
Copy-Item -LiteralPath (Join-Path $repo 'tests/editor_plugin_lifecycle_check.gd') -Destination (Join-Path $helperDir 'check.gd')
[IO.File]::WriteAllText((Join-Path $helperDir 'plugin.cfg'), "[plugin]`nname=`"Production editor validation`"`ndescription=`"Disposable lifecycle check`"`nauthor=`"Skelerealms`"`nversion=`"1`"`nscript=`"check.gd`"`n")
$project = Join-Path $hostDir 'project.godot'
$text = [IO.File]::ReadAllText($project).Replace('enabled=PackedStringArray("res://addons/skelerealms/plugin.cfg")', 'enabled=PackedStringArray("res://addons/skelerealms/plugin.cfg", "res://addons/production_validation/plugin.cfg")')
[IO.File]::WriteAllText($project, $text)
$info = [Diagnostics.ProcessStartInfo]::new($godot)
$info.UseShellExecute = $false
$info.CreateNoWindow = $true
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
$info.Environment['APPDATA'] = Join-Path $hostDir 'userdata'
foreach ($argument in @('--headless', '--path', $hostDir, '--editor', '--import')) { $info.ArgumentList.Add($argument) }
$process = [Diagnostics.Process]::Start($info)
try {
    $outTask = $process.StandardOutput.ReadToEndAsync()
    $errTask = $process.StandardError.ReadToEndAsync()
    $timeout = -not $process.WaitForExit(120000)
    if ($timeout) { $process.Kill($true); $process.WaitForExit() }
    $stdout = $outTask.GetAwaiter().GetResult()
    $stderr = $errTask.GetAwaiter().GetResult()
    [IO.File]::WriteAllText((Join-Path $logDir 'editor.out'), $stdout)
    [IO.File]::WriteAllText((Join-Path $logDir 'editor.err'), $stderr)
    $reportPath = Join-Path $hostDir 'editor-lifecycle-report.json'
    $measurement = if (Test-Path $reportPath) { Get-Content $reportPath -Raw | ConvertFrom-Json } else { $null }
    $passed = -not $timeout -and $process.ExitCode -eq 0 -and $measurement.passed -and
        $stdout -match 'EDITOR PLUGIN LIFECYCLE: 10 checks, 0 failures' -and
        ($stdout + $stderr) -notmatch 'SCRIPT ERROR:|ERROR:|ObjectDB instances leaked|resources still in use at exit|CrashHandlerException' -and
        (Get-FrameworkFingerprint $repo).digest -eq $fingerprint
    [IO.File]::WriteAllText((Join-Path $logDir 'report.json'), ([ordered]@{
        passed=$passed; engine=$godot; host=$hostDir; sourceFingerprint=$fingerprint
        exitCode=$process.ExitCode; timedOut=$timeout; measurement=$measurement
    } | ConvertTo-Json -Depth 5))
    Write-Output "Editor lifecycle : exit $($process.ExitCode), passed=$passed"
    if (-not $passed) { throw "Editor lifecycle verification failed. Inspect $logDir." }
} finally { $process.Dispose() }

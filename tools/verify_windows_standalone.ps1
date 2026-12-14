param(
    [string]$WindowsTemplate = '.local/windows_export_4_7_2/templates/windows_release_x86_64.exe',
    [string]$GodotPath = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe',
    [ValidateRange(30, 1800)][int]$TimeoutSeconds = 120
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'tools/source_fingerprint.ps1')
$source = (Get-FrameworkFingerprint $repo).digest
$template = (Resolve-Path (Join-Path $repo $WindowsTemplate)).Path
$engine = (Resolve-Path (Join-Path $repo $GodotPath)).Path
$relative = '.local/windows_standalone/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $relative
& (Join-Path $repo 'tools/prepare_example.ps1') -OutputPath $relative
$build = Join-Path $hostDir 'standalone'
New-Item -ItemType Directory -Force $build | Out-Null
$exe = Join-Path $build 'Skelerealms.exe'
$preset = Join-Path $hostDir 'export_presets.cfg'
$settings = [IO.File]::ReadAllText($preset).Replace('binary_format/embed_pck=false', 'binary_format/embed_pck=true')
$settings += "`ncustom_template/release=" + (ConvertTo-Json -Compress ($template.Replace('\', '/'))) + "`n"
[IO.File]::WriteAllText($preset, $settings)
Copy-Item -LiteralPath (Join-Path $repo 'LICENSE') -Destination $build
$steps = [Collections.Generic.List[object]]::new()

function Invoke-Step([string]$Name, [string]$Binary, [string[]]$Arguments, [string]$Marker = '') {
    $log = Join-Path $hostDir "$Name.log"
    $info = [Diagnostics.ProcessStartInfo]::new($Binary)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.WorkingDirectory = $build
    $info.Environment['APPDATA'] = Join-Path $hostDir 'userdata'
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    foreach ($argument in (@('--log-file', $log) + $Arguments)) { $info.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) { $process.Kill($true); $process.WaitForExit(); throw "$Name timed out." }
        $diagnostics = $output.GetAwaiter().GetResult() + $errors.GetAwaiter().GetResult()
        [IO.File]::WriteAllText((Join-Path $hostDir "$Name.console.log"), $diagnostics)
        if (Test-Path -LiteralPath $log) { $diagnostics += [IO.File]::ReadAllText($log) }
        if ($process.ExitCode -ne 0 -or $diagnostics -match 'SCRIPT ERROR:|ERROR:|CrashHandlerException|ObjectDB instances leaked|resources still in use at exit' -or
            ($Marker -and -not $diagnostics.Contains($Marker))) {
            throw "$Name failed. See $log and the associated console log."
        }
        $steps.Add(@{name=$Name; exitCode=$process.ExitCode})
        Write-Output "$Name passed."
    } finally { $process.Dispose() }
}

Invoke-Step 'import' $engine @('--headless', '--path', $hostDir, '--editor', '--import')
$projectFile = Join-Path $hostDir 'project.godot'
$projectText = [IO.File]::ReadAllText($projectFile)
function Export-Entry([string]$Name, [string]$Scene, [string]$Destination) {
    $entry = [regex]::Replace($projectText, '(?m)^run/main_scene=.*$', ('run/main_scene="res://' + $Scene + '.tscn"'))
    [IO.File]::WriteAllText($projectFile, $entry)
    Invoke-Step "export-$Name" $engine @('--headless', '--path', $hostDir, '--export-release', 'Windows Data Pack', $Destination)
}
$worldFixture = Join-Path $hostDir 'WorldValidation.exe'
$flightFixture = Join-Path $hostDir 'FlightValidation.exe'
Export-Entry 'world' 'smoke_test' $worldFixture
Invoke-Step 'standalone-world' $worldFixture @('--headless') 'EXAMPLE SMOKE: 0 failures'
Remove-Item -LiteralPath $worldFixture
Export-Entry 'flight' 'space_playback' $flightFixture
Invoke-Step 'standalone-flight' $flightFixture @('--headless') 'SPACE INPUT SMOKE: 0 failures'
Remove-Item -LiteralPath $flightFixture
Export-Entry 'district' 'district' $exe
if (-not (Test-Path -LiteralPath $exe)) { throw 'Standalone executable is missing.' }
if (Get-ChildItem -LiteralPath $build -Filter '*.pck') { throw 'Expected the data pack to be embedded.' }
Invoke-Step 'standalone-district' $exe @('--headless', '--max-fps', '60', '--quit-after', '120')
if ((Get-FrameworkFingerprint $repo).digest -ne $source) { throw 'Source changed during standalone validation.' }
$report = Join-Path $build 'verification.json'
[IO.File]::WriteAllText($report, (@{sourceFingerprint=$source; executable=$exe; sha256=(Get-FileHash $exe).Hash;
    templateSha256=(Get-FileHash $template).Hash; steps=$steps.ToArray()} | ConvertTo-Json -Depth 5))
Write-Output $report

param(
    [string]$GodotPath = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe',
    [string]$WindowsTemplate = '.local/windows_export_4_7_2/templates/windows_release_x86_64.exe',
    [string]$NashvilleAssetsPath = ''
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$engine = (Resolve-Path (Join-Path $repo $GodotPath)).Path
$template = (Resolve-Path (Join-Path $repo $WindowsTemplate)).Path
$stage = '.local/aeternum-build/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $stage
& (Join-Path $PSScriptRoot 'prepare_example.ps1') -OutputPath $stage
$build = Join-Path $hostDir 'Windows'
New-Item -ItemType Directory -Force $build | Out-Null
$exe = Join-Path $build 'AeternumBlues.exe'

function Invoke-GodotStep([string]$Name, [string]$Binary, [string[]]$Arguments, [string]$Marker = '') {
    $log = Join-Path $hostDir "$Name.log"
    $info = [Diagnostics.ProcessStartInfo]::new($Binary)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.Environment['APPDATA'] = Join-Path $hostDir 'userdata'
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    foreach ($argument in (@('--headless', '--log-file', $log) + $Arguments)) {
        $info.ArgumentList.Add($argument)
    }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(120000)) {
            $process.Kill($true)
            throw "$Name timed out. See $log."
        }
        $console = $output.GetAwaiter().GetResult() + $errors.GetAwaiter().GetResult()
        [IO.File]::WriteAllText((Join-Path $hostDir "$Name.console.log"), $console)
        if (Test-Path -LiteralPath $log) { $console += [IO.File]::ReadAllText($log) }
        if ($process.ExitCode -ne 0 -or $console -match 'ERROR:|CrashHandlerException|ObjectDB instances leaked|resources still in use at exit' -or
            ($Marker -and -not $console.Contains($Marker))) {
            throw "$Name failed. See $log and $Name.console.log in $hostDir."
        }
        Write-Output "$Name passed."
    } finally {
        $process.Dispose()
    }
}

$project = Join-Path $hostDir 'project.godot'
$config = [IO.File]::ReadAllText($project).Replace('config/name="Skelerealms Minimal Example"', 'config/name="Aeternum Blues - The First Row"')
$config = [regex]::Replace($config, '(?m)^run/main_scene=.*$', 'run/main_scene="res://aeternum_blues.tscn"')
[IO.File]::WriteAllText($project, $config)
$preset = Join-Path $hostDir 'export_presets.cfg'
$settings = [IO.File]::ReadAllText($preset).Replace('binary_format/embed_pck=false', 'binary_format/embed_pck=true')
$settings += "`ncustom_template/release=" + (ConvertTo-Json -Compress ($template.Replace('\', '/'))) + "`n"
[IO.File]::WriteAllText($preset, $settings)

$licenseDir = Join-Path $build 'Third-party licenses'
New-Item -ItemType Directory -Force $licenseDir | Out-Null
Get-ChildItem -LiteralPath (Join-Path $hostDir 'aeternum_credits') -File | Copy-Item -Destination $licenseDir
$artArgs = @()
if ($NashvilleAssetsPath) {
    & (Join-Path $PSScriptRoot 'stage_aeternum_assets.ps1') -NashvilleAssetsPath $NashvilleAssetsPath -OutputPath $stage
    $artArgs = @('--', '--expect-nashville-art')
    Get-ChildItem -LiteralPath (Join-Path $hostDir 'aeternum_licenses') -File | Copy-Item -Destination $licenseDir
}
Invoke-GodotStep 'import' $engine @('--path', $hostDir, '--editor', '--import')
Invoke-GodotStep 'playback' $engine (@('--path', $hostDir, '--fixed-fps', '60', 'res://aeternum_blues_playback.tscn') + $artArgs) 'AETERNUM INPUT: 0 failures'
Invoke-GodotStep 'export' $engine @('--path', $hostDir, '--export-release', 'Windows Data Pack', $exe)
$standaloneMarker = if ($NashvilleAssetsPath) { 'NASHVILLE ART: ready' } else { '' }
Invoke-GodotStep 'standalone' $exe (@('--fixed-fps', '60', '--quit-after', '90') + $artArgs) $standaloneMarker
Copy-Item -LiteralPath (Join-Path $repo 'LICENSE'), (Join-Path $repo 'example/AETERNUM_README.md') -Destination $build
Write-Output $exe

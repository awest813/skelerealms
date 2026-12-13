param(
    [string]$GodotPath = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe',
    [switch]$WithTerrain,
    [ValidateRange(30, 1800)][int]$TimeoutSeconds = 180
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$godot = (Resolve-Path -LiteralPath (Join-Path $repo $GodotPath)).Path
$relative = '.local/editor_lifecycle/run-' + [Guid]::NewGuid().ToString('N')
$hostDir = Join-Path $repo $relative
$logDir = Join-Path $repo $(if ($WithTerrain) { '.local/editor_terrain_logs' } else { '.local/editor_lifecycle_logs' })
New-Item -ItemType Directory -Force $logDir | Out-Null
. (Join-Path $PSScriptRoot 'source_fingerprint.ps1')
$fingerprint = (Get-FrameworkFingerprint $repo).digest
& (Join-Path $PSScriptRoot 'prepare_example.ps1') -OutputPath $relative -EditorFixture
if ($WithTerrain) {
    & (Join-Path $PSScriptRoot 'install_hterrain.ps1') -ProjectPath $hostDir
    [IO.File]::WriteAllText((Join-Path $hostDir 'terrain_fixture_prop.tscn'), "[gd_scene format=3]`n`n[node name=`"FixtureProp`" type=`"Node3D`"]`n")
    [IO.File]::WriteAllText((Join-Path $hostDir 'terrain_fixture_replacement.tscn'), "[gd_scene format=3]`n`n[node name=`"FinishedProp`" type=`"Node3D`"]`n`n[node name=`"Detail`" type=`"Node3D`" parent=`".`"]`n")
}
$helperDir = Join-Path $hostDir 'addons/production_validation'
New-Item -ItemType Directory -Force $helperDir | Out-Null
$testScript = if ($WithTerrain) { 'editor_terrain_check.gd' } else { 'editor_plugin_lifecycle_check.gd' }
Copy-Item -LiteralPath (Join-Path $repo "tests/$testScript") -Destination (Join-Path $helperDir 'check.gd')
[IO.File]::WriteAllText((Join-Path $helperDir 'plugin.cfg'), "[plugin]`nname=`"Production editor validation`"`ndescription=`"Disposable lifecycle check`"`nauthor=`"Skelerealms`"`nversion=`"1`"`nscript=`"check.gd`"`n")
$project = Join-Path $hostDir 'project.godot'
$examplePlugins = 'enabled=PackedStringArray("res://addons/skelerealms/plugin.cfg")'
$existingPlugins = if ($WithTerrain) { '"res://addons/zylann.hterrain/plugin.cfg"' } else { '' }
$projectText = [IO.File]::ReadAllText($project).Replace($examplePlugins, "enabled=PackedStringArray($existingPlugins)")
$projectText = [regex]::Replace($projectText, '(?ms)^\[autoload\]\r?\n.*?(?=^\[|\z)', '')
$projectText = [regex]::Replace($projectText, '(?m)^hours_per_day=[^\r\n]+\r?\n', '')
[IO.File]::WriteAllText($project, $projectText)
$installer = Join-Path $hostDir 'addons/skelerealms/tools/install_addon.ps1'
& $installer -ProjectPath $hostDir
$fixtureProject = [IO.File]::ReadAllText($project)
& $installer -ProjectPath $hostDir
if ([IO.File]::ReadAllText($project) -cne $fixtureProject) {
    throw "Addon setup must leave an already-configured project unchanged. Fixture: $hostDir."
}
$corePlugins = if ($WithTerrain) {
    $existingPlugins + ', "res://addons/skelerealms/plugin.cfg"'
} else { '"res://addons/skelerealms/plugin.cfg"' }
$enabled = "enabled=PackedStringArray($corePlugins)"
if (-not $fixtureProject.Contains($enabled)) {
    throw "Addon setup must preserve existing editor plugins and enable Skelerealms. Fixture: $hostDir."
}
$validationPlugins = $corePlugins + ', "res://addons/production_validation/plugin.cfg"'

function Invoke-EditorCheck([string]$Label, [string[]]$Arguments) {
    $info = [Diagnostics.ProcessStartInfo]::new($godot)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.Environment['APPDATA'] = Join-Path $hostDir 'userdata'
    foreach ($argument in @('--headless', '--path', $hostDir) + $Arguments) {
        $info.ArgumentList.Add($argument)
    }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        $timeout = -not $process.WaitForExit($TimeoutSeconds * 1000)
        if ($timeout) { $process.Kill($true); $process.WaitForExit() }
        $stdout = $outTask.GetAwaiter().GetResult()
        $stderr = $errTask.GetAwaiter().GetResult()
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.out"), $stdout)
        [IO.File]::WriteAllText((Join-Path $logDir "$Label.err"), $stderr)
        return @{
            stdout=$stdout; exitCode=$process.ExitCode; timedOut=$timeout
            passed=(-not $timeout -and $process.ExitCode -eq 0 -and
                ($stdout + $stderr) -notmatch 'SCRIPT ERROR:|ERROR:|ObjectDB instances? (?:was |were )?leaked|resources still in use at exit|CrashHandlerException')
        }
    } finally {
        $process.Dispose()
    }
}

$initialImport = Invoke-EditorCheck 'fixture-import' @('--editor', '--import')
if (-not $initialImport.passed) {
    $reason = if ($initialImport.timedOut) { "timed out after $TimeoutSeconds seconds" } else { "failed with exit code $($initialImport.exitCode)" }
    throw "Editor fixture import $reason. Inspect fixture-import.out and fixture-import.err in $logDir. Fixture: $hostDir."
}
$fixtureProject = [IO.File]::ReadAllText($project)
if ($fixtureProject -notmatch '(?m)^hours_per_day=15(?:\.0)?\r?$') {
    throw "First import did not persist the default calendar settings. Fixture: $hostDir."
}
[IO.File]::WriteAllText($project, $fixtureProject.Replace($enabled, "enabled=PackedStringArray($validationPlugins)"))
$editor = Invoke-EditorCheck 'editor' @('--editor')
$reportPath = Join-Path $hostDir 'editor-lifecycle-report.json'
$measurement = if (Test-Path $reportPath) { Get-Content $reportPath -Raw | ConvertFrom-Json } else { $null }
$expected = if ($WithTerrain) { 'TERRAIN EDITOR: 109 checks, 0 failures' } else { 'EDITOR PLUGIN LIFECYCLE: 474 checks, 0 failures' }
$passed = $editor.passed -and ($WithTerrain -or $measurement.passed) -and $editor.stdout -match $expected
$runtimePassed = $null
$authoringMeasurement = $null
if (-not $WithTerrain -and $passed) {
    # Give freshly authored scenes their own editor session after the lifecycle
    # cases that exercise resource reloads, moves and external edits.
    $authoring = Invoke-EditorCheck 'editor-authoring' @('--editor', '--', '--authoring-only')
    $authoringReportPath = Join-Path $hostDir 'editor-authoring-report.json'
    if (Test-Path $authoringReportPath) {
        $authoringMeasurement = Get-Content -LiteralPath $authoringReportPath -Raw | ConvertFrom-Json
    }
    $passed = $authoring.passed -and $authoringMeasurement.passed -and
        $authoring.stdout.Contains('CELL ENTITY AUTHORING: 69 checks, 0 failures')
    if ($passed) {
        Copy-Item -LiteralPath (Join-Path $repo 'tests/cell_story_runtime_check.gd') -Destination $hostDir
        [IO.File]::WriteAllText((Join-Path $hostDir 'cell_story_runtime_check.tscn'), @'
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://cell_story_runtime_check.gd" id="1"]

[node name="CellStoryRuntime" type="Node"]
script = ExtResource("1")
'@)
        $runtime = Invoke-EditorCheck 'cell-story-runtime' @('--quit-after', '300', 'res://cell_story_runtime_check.tscn')
        $runtimePassed = $runtime.passed -and $runtime.stdout.Contains('CELL STORY RUNTIME: PASS')
        $passed = $runtimePassed
    }
}
if ($WithTerrain -and $passed) {
    [IO.File]::WriteAllText($project, $fixtureProject)
    Copy-Item -LiteralPath (Join-Path $repo 'tests/terrain_runtime_check.gd') -Destination $hostDir
    $assetImport = Invoke-EditorCheck 'terrain-import' @('--editor', '--import')
    $runtime = Invoke-EditorCheck 'terrain-runtime' @('--script', 'res://terrain_runtime_check.gd')
    $runtimePassed = $assetImport.passed -and $runtime.passed -and
        $runtime.stdout.Contains('TERRAIN RUNTIME: height persisted, collision matches streamed cell') -and
        $runtime.stdout.Contains('WORLD PREVIEW: selected cell streamed into the preview') -and
        $runtime.stdout.Contains('WORLD PREVIEW: orbit preserves streaming focus and controls restore the starting view') -and
        $runtime.stdout.Contains('INTERIOR PREVIEW: isolated scene opens at its marker and fly controls recenter') -and
        $runtime.stdout.Contains('DOOR ARRIVAL PREVIEW: standalone scene starts at the destination pose') -and
        $runtime.stdout.Contains('DOOR ARRIVAL PREVIEW: transformed streamer mounts the arrival cell and Home resets the pose') -and
        $runtime.stdout.Contains('PRIVATE TERRAIN: copied scene reloads its independently edited heightmap')
    $passed = $passed -and $runtimePassed
}
$passed = $passed -and (Get-FrameworkFingerprint $repo).digest -eq $fingerprint
[IO.File]::WriteAllText((Join-Path $logDir 'report.json'), ([ordered]@{
    passed=$passed; engine=$godot; host=$hostDir; sourceFingerprint=$fingerprint
    exitCode=$editor.exitCode; timedOut=$editor.timedOut; measurement=$measurement
    authoringMeasurement=$authoringMeasurement; runtimePassed=$runtimePassed
} | ConvertTo-Json -Depth 5))
if (-not $passed) { throw "Editor verification failed. Inspect $logDir." }
Write-Output $expected
if ($authoringMeasurement) {
    Write-Output 'CELL ENTITY AUTHORING: 69 checks, 0 failures'
    Write-Output 'CELL STORY RUNTIME: PASS'
}

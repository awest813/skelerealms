#Requires -Version 7
param(
    [Parameter(Mandatory)][string]$ProjectPath
)

$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath $ProjectPath).Path
$settingsPath = Join-Path $project 'project.godot'
$addonPath = Join-Path $project 'addons/skelerealms'
$manifestPath = Join-Path $addonPath 'tools/runtime_autoloads.cfg'
$pluginPath = 'res://addons/skelerealms/plugin.cfg'
if (-not (Test-Path -LiteralPath $settingsPath -PathType Leaf)) {
    throw 'ProjectPath must point to a directory containing project.godot.'
}
if (-not (Test-Path -LiteralPath (Join-Path $addonPath 'plugin.cfg') -PathType Leaf)) {
    throw 'Install the addon at addons/skelerealms before configuring the project.'
}
$autoloads = [ordered]@{}
foreach ($line in Get-Content -LiteralPath $manifestPath) {
    if ($line -match '^(?<name>[A-Za-z_][A-Za-z0-9_]*)="(?<path>\*res://[^"]+)"$') {
        $autoloads.Add($Matches.name, $Matches.path)
    }
}
if ($autoloads.Count -eq 0) { throw "No autoloads were found in $manifestPath." }
foreach ($path in $autoloads.Values) {
    $relative = $path.Substring('*res://'.Length)
    if (-not (Test-Path -LiteralPath (Join-Path $project $relative) -PathType Leaf)) {
        throw "Missing Skelerealms autoload script $relative."
    }
}

function Update-ProjectSection([string]$Text, [string]$Section, [scriptblock]$Update) {
    $headings = [regex]::Matches($Text, '(?m)^\[([^\]\r\n]+)\][ \t]*(?:;[^\r\n]*)?(?:\r?\n|\z)')
    for ($i = 0; $i -lt $headings.Count; $i++) {
        $heading = $headings[$i]
        if ($heading.Groups[1].Value -cne $Section) { continue }
        $start = $heading.Index + $heading.Length
        $end = if ($i + 1 -lt $headings.Count) { $headings[$i + 1].Index } else { $Text.Length }
        $body = & $Update ($Text.Substring($start, $end - $start))
        $prefix = $Text.Substring(0, $start)
        if ($body -and -not $heading.Value.EndsWith("`n")) { $prefix += $newline }
        return $prefix + $body + $Text.Substring($end)
    }
    return $Text.TrimEnd([char[]]"`r`n") + "$newline$newline[$Section]$newline" + (& $Update '')
}

function Add-SectionLines([string]$Body, [string[]]$Lines) {
    if ($Lines.Count -eq 0) { return $Body }
    $content = $Body.TrimEnd([char[]]"`r`n")
    if ($content.Length -gt 0) { $content += $newline }
    return $content + ($Lines -join $newline) + $newline + $newline
}

$original = [IO.File]::ReadAllText($settingsPath)
$newline = if ($original.Contains("`r`n")) { "`r`n" } else { "`n" }
$updated = Update-ProjectSection $original 'autoload' {
    param($body)
    $missing = @(foreach ($name in $autoloads.Keys) {
        $key = [regex]::Escape($name)
        $setting = [regex]::Match($body, "(?m)^[ \t]*$key[ \t]*=[ \t]*(?<value>[^\r\n]+)")
        if (-not $setting.Success) {
            '{0}="{1}"' -f $name, $autoloads[$name]
        } elseif ($setting.Groups['value'].Value -notmatch '^"\*') {
            throw "Autoload $name already exists without the Singleton setting. Enable Singleton before running setup."
        }
    })
    Add-SectionLines $body $missing
}

$updated = Update-ProjectSection $updated 'editor_plugins' {
    param($body)
    $setting = [regex]::Match($body, '(?m)^[ \t]*enabled[ \t]*=[ \t]*PackedStringArray\((?<paths>(?:[\s,]|"[^"\r\n]*")*)\)')
    if (-not $setting.Success) {
        if ($body -match '(?m)^[ \t]*enabled[ \t]*=') {
            throw 'The editor_plugins enabled setting is not a PackedStringArray.'
        }
        return Add-SectionLines $body @('enabled=PackedStringArray("{0}")' -f $pluginPath)
    }
    $paths = $setting.Groups['paths']
    if ([regex]::IsMatch($paths.Value, '"' + [regex]::Escape($pluginPath) + '"')) { return $body }
    $existing = $paths.Value.TrimEnd()
    $separator = if (-not $existing -or $existing.EndsWith(',')) { '' } else { ', ' }
    return $body.Substring(0, $paths.Index) + $existing + $separator + '"' + $pluginPath + '"' +
        $body.Substring($paths.Index + $paths.Length)
}

if ($updated -cne $original) {
    $temporary = Join-Path $project ('.skelerealms-setup-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temporary, $updated)
        if ([IO.File]::ReadAllText($settingsPath) -cne $original) {
            throw 'project.godot changed during setup. Close the editor and run setup again.'
        }
        [IO.File]::Move($temporary, $settingsPath, $true)
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary }
    }
}
Write-Output "Skelerealms configured for $project."

param(
    [Parameter(Mandatory)][string]$ProjectPath,
    [string]$ArchivePath = ''
)

$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath $ProjectPath).Path
if (-not (Test-Path -LiteralPath (Join-Path $project 'project.godot') -PathType Leaf)) {
    throw 'ProjectPath must point to a Godot project directory.'
}
$destination = Join-Path $project 'addons/zylann.hterrain'
if (Test-Path -LiteralPath $destination) {
    throw "HTerrain is already present at $destination."
}

$revision = '49887ff956f02263d9013006fa1994d34643a199'
$hash = '5349C490C9C73DC3E94E517C24F29F704E8A43247571055D23E30A1A05FE3D48'
if (-not $ArchivePath) {
    $repo = Split-Path $PSScriptRoot -Parent
    $cache = (New-Item -ItemType Directory -Force (Join-Path $repo '.local/hterrain')).FullName
    $ArchivePath = Join-Path $cache "hterrain-$revision.zip"
    if (-not (Test-Path -LiteralPath $ArchivePath -PathType Leaf)) {
        $url = "https://codeload.github.com/Zylann/godot_heightmap_plugin/zip/$revision"
        Invoke-WebRequest -Uri $url -OutFile "$ArchivePath.download"
        if ((Get-FileHash -LiteralPath "$ArchivePath.download").Hash -ne $hash) {
            throw 'The downloaded HTerrain archive failed SHA-256 verification.'
        }
        Move-Item -LiteralPath "$ArchivePath.download" -Destination $ArchivePath
    }
}
$archiveFile = (Resolve-Path -LiteralPath $ArchivePath).Path
if ((Get-FileHash -LiteralPath $archiveFile).Hash -ne $hash) {
    throw 'The HTerrain archive does not match the pinned revision.'
}

$archive = [IO.Compression.ZipFile]::OpenRead($archiveFile)
$prefix = "godot_heightmap_plugin-$revision/addons/zylann.hterrain/"
try {
    foreach ($entry in $archive.Entries) {
        if (-not $entry.Name -or -not $entry.FullName.StartsWith($prefix, [StringComparison]::Ordinal)) { continue }
        $relative = $entry.FullName.Substring($prefix.Length)
        $file = [IO.Path]::GetFullPath((Join-Path $destination $relative))
        $root = [IO.Path]::GetFullPath($destination) + [IO.Path]::DirectorySeparatorChar
        if (-not $file.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'The addon archive contains an invalid file path.'
        }
        New-Item -ItemType Directory -Force (Split-Path $file -Parent) | Out-Null
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file)
    }
} finally {
    $archive.Dispose()
}

# Godot 4.6's canvas shader compiler cannot pass TEXTURE to a user function.
# The pinned heightmap stores heights in the red channel of an RF texture.
$shaderPath = Join-Path $destination 'tools/bump2normal_tex.gdshader'
$shader = [IO.File]::ReadAllText($shaderPath)
$shader = [regex]::Replace($shader, 'get_height\(TEXTURE, (uv \+ vec2\([^\)]*\))\)', 'texture(TEXTURE, $1).r')
[IO.File]::WriteAllText($shaderPath, $shader)

# A freshly created cell can open before Godot imports its generated PNGs.
# Use source pixels during that window. Exported games use imported textures.
$dataScript = Join-Path $destination 'hterrain_data.gd'
$dataSource = [IO.File]::ReadAllText($dataScript)
$dataSource = $dataSource.Replace('var tex : Resource = ResourceLoader.load(fpath, "", resource_loader_cache_mode)', @'
var tex: Resource
	if Engine.is_editor_hint() and fpath.ends_with(".png") and FileAccess.file_exists(fpath):
		var config := ConfigFile.new()
		config.load(fpath + ".import")
		var imported_path: String = config.get_value("remap", "path", "")
		if imported_path.is_empty() or not FileAccess.file_exists(imported_path):
			var source := Image.load_from_file(ProjectSettings.globalize_path(fpath))
			if source != null:
				tex = _ensure_map_format(source, map_type, index)
	if tex == null:
		tex = ResourceLoader.load(fpath, "", resource_loader_cache_mode)
'@)
[IO.File]::WriteAllText($dataScript, $dataSource)

# Stop the editor cache thread before releasing the last plugin references.
# Waiting until NOTIFICATION_PREDELETE leaves a reference held by the thread.
$cacheScript = Join-Path $destination 'util/image_file_cache.gd'
$cacheSource = [IO.File]::ReadAllText($cacheScript)
$cacheSource = $cacheSource.Replace('if what == NOTIFICATION_PREDELETE:', 'if what == NOTIFICATION_PREDELETE and _save_thread_running:')
$cacheSource = $cacheSource.Replace('func clear() -> void:', @'
func stop() -> void:
	if _save_thread_running:
		_save_thread_running = false
		_save_semaphore.post()
		if USE_THREAD:
			_saving_thread.wait_to_finish()


func clear() -> void:
'@)
[IO.File]::WriteAllText($cacheScript, $cacheSource)
$pluginScript = Join-Path $destination 'tools/plugin.gd'
$pluginSource = [IO.File]::ReadAllText($pluginScript)
[IO.File]::WriteAllText($pluginScript, $pluginSource.Replace('_image_cache.clear()', "_image_cache.stop()`n`t_image_cache.clear()"))

Write-Output "Installed pinned HTerrain with Godot 4.6 editor fixes at $destination."

param(
    [Parameter(Mandatory)][string]$NashvilleAssetsPath,
    [Parameter(Mandatory)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$local = [IO.Path]::GetFullPath((Join-Path $repo '.local')) + [IO.Path]::DirectorySeparatorChar
$hostDir = [IO.Path]::GetFullPath((Join-Path $repo $OutputPath))
if (-not $hostDir.StartsWith($local, [StringComparison]::OrdinalIgnoreCase) -or
    -not (Test-Path -LiteralPath (Join-Path $hostDir 'project.godot') -PathType Leaf)) {
    throw 'OutputPath must point to a prepared Godot project under .local.'
}
$downloads = (Resolve-Path -LiteralPath $NashvilleAssetsPath).Path
$assets = Join-Path $hostDir 'aeternum_art'
$licenses = Join-Path $hostDir 'aeternum_licenses'
New-Item -ItemType Directory -Force $assets, $licenses | Out-Null

$selection = @(
    @{
        Archive = 'PSX_Farm.zip'; Folder = 'PSX_Farm/GLB/'; License = 'PSX_Farm/License.txt'
        Models = @{'Barn.glb'='barn'; 'Silo.glb'='silo'; 'Crate.glb'='crate'; 'Wheat_Big_Multiple.glb'='wheat'}
    }
    @{
        Archive = 'PSX_Houses_2.zip'; Folder = 'PSX_Houses_2/GLB/'; License = 'PSX_Houses_2/License.txt'
        Models = @{'House_1.glb'='farmhouse'}
    }
    @{
        Archive = 'PSX_Guns_V1.4.zip'; Folder = 'PSX_Guns/GLB/'; License = 'PSX_Guns/License.txt'
        Models = @{'Assault_Rifle_Simple.glb'='rifle'; 'Pistol.glb'='pistol'; 'Shotgun.glb'='shotgun'}
    }
    @{
        Archive = 'PSX_Trees_V2.zip'; Folder = 'PSX_Trees/GLB/'; License = 'PSX_Trees/License.txt'
        Models = @{'Tree_1.glb'='tree_1'; 'Tree_2.glb'='tree_2'; 'Tree_6.glb'='tree_6'; 'Tree_9.glb'='tree_9'}
    }
    @{
        Archive = 'psx-community-pool-rec-center-liminal-kit-36-models-sample.zip'; Folder = 'GLB/'; License = 'LICENSE.txt'
        Models = @{'floor_deck_2x2m.glb'='deck'; 'hall_wall_tile_full_2m.glb'='tile_wall'; 'hall_wall_doorframe_2m.glb'='tile_door'}
    }
)

function Copy-ZipEntry([IO.Compression.ZipArchive]$Archive, [string]$EntryPath, [string]$Destination) {
    $entry = $Archive.GetEntry($EntryPath)
    if (-not $entry) { throw "Missing asset archive entry $EntryPath." }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $Destination, $true)
}

foreach ($pack in $selection) {
    $archivePath = Join-Path $downloads $pack.Archive
    $archive = [IO.Compression.ZipFile]::OpenRead($archivePath)
    try {
        $packName = [IO.Path]::GetFileNameWithoutExtension($pack.Archive)
        Copy-ZipEntry $archive $pack.License (Join-Path $licenses "$packName.txt")
        foreach ($model in $pack.Models.GetEnumerator()) {
            Copy-ZipEntry $archive ($pack.Folder + $model.Key) (Join-Path $assets ($model.Value + '.glb'))
        }
    } finally {
        $archive.Dispose()
    }
}
Write-Output "Staged Nashville art in $assets"

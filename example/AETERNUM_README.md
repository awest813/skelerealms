# Aeternum Blues · The First Row

A Windows desktop prototype built with Godot 4.7.2. Leave Bunker 615 with its last heirloom seeds, survey Stones River Farm, and follow the road east to Olivia at the Cedar Ridge Rec Center. Your goal is to plant the first row.

The PDA clips into a quarterback-style forearm strap. It starts with a field sketch. Visiting landmarks charts the roads that connect them. After you make a deal with Olivia, the survey locker holds a receiver that adds a live position and manual pins on surveyed ground.

| Input | Action |
| --- | --- |
| WASD and mouse | Move and look |
| E | Interact at the quarry, with Olivia, at the locker, at the solar well, or at the plot |
| 1 / 2 / 3 / 4 | Equip rifle / hatchet / sidearm / shotgun |
| Left mouse / R | Attack / reload the equipped gun |
| I / M | Open the wrist PDA / open its map |
| Esc | Lower the PDA or leave a conversation |
| F5 / F9 | Quicksave / quickload |
| Enter | Restart the run |
| Alt+F4 | Exit the Windows build |

The rifle and hatchet are in your starting kit. Recover the sidearm just outside the quarry and the shotgun beside the barn. Each uses its own ammunition. The sidearm wakes fewer nearby Husks, and the shotgun is loudest and strongest up close. The hatchet is quiet and costs stamina. You can close Olivia's conversation as soon as you've accepted the deal and read her reply.

The prototype covers one quest, two Husks, and one restored plot. The Nashville art build includes farmhouse, barn, silo, trees, crops, tiled rec-center scenery, and low-poly firearm models. The repairable solar well, wrist terminal, and first-person gloves were modeled for the prototype in Blender. Olivia and the Soil-Buried Husks use rigged characters adapted in Blender from Quaternius’s CC0 base characters and animations. Some of the scenery still uses blockout pieces. Followers, crop growth, and the trading hall are still design work.

## Run from source

From the repository root in PowerShell:

```powershell
pwsh -File tools/prepare_example.ps1 -OutputPath .local/aeternum
$godot = '.local/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe'
& $godot --headless --path .local/aeternum --editor --import
& $godot --path .local/aeternum res://aeternum_blues.tscn
```

To build a standalone Windows executable, run `pwsh -File tools/build_aeternum.ps1`. It expects the Godot 4.7.2 editor and matching Windows release template in the repository's local tool directories. It prints the executable path after the opening input test and exported startup check pass. Use `-GodotPath` and `-WindowsTemplate` to override the repository-relative tool paths.

## Build with the Nashville assets

```powershell
pwsh -File tools/build_aeternum.ps1 -NashvilleAssetsPath 'C:/Users/allen/Downloads/Nashville'
```

Use `-NashvilleAssetsPath` with your own archive folder when building on another machine. The build stages selected models from the original ZIPs inside its disposable local project and copies the bundled licenses beside the executable. The base source build uses placeholder geometry for third-party art when the archives are absent.

## Edit the cast in Blender

The opening uses `example/aeternum_art/olivia.glb` and `example/aeternum_art/soil_husk.glb`. To recreate both and produce editable Blender scenes, run the generator with the archive directory, a workspace for the intermediate files, and the game art directory:

```powershell
$blender = 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe'
& $blender --background --factory-startup --python-exit-code 1 --python tools/create_aeternum_cast.py -- 'C:/Users/allen/Downloads/Nashville' '.local/aeternum-art-authoring/cast' 'example/aeternum_art'
```

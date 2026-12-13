# Install Skelerealms 1.6.0

The production validation profile is Windows with Godot 4.7.2. See
[production readiness](docs/architecture/production_readiness.md) for scope.

For a packaged addon ZIP, extract its `addons/skelerealms` directory into your
Godot project. Keep the directory name `skelerealms` so Godot can resolve the
addon's scenes and scripts. With Godot closed, run the setup command from your
project directory in PowerShell 7.

```powershell
& ./addons/skelerealms/tools/install_addon.ps1 -ProjectPath .
```

Setup registers the required autoloads and enables the editor plugin before
Godot first imports it. Follow the [quick start](docs/user%20guide/quick_start.md)
to configure the game and open it in Godot.

The addon package includes source, editor tools, documentation and the original
MIT license. For the playable examples and full verification suite, use the
[complete repository](https://github.com/awest813/skelerealms). The repository
contains `example/FANTASY_README.md`, `example/POST_APOC_README.md` and
`example/MODERN_README.md` with launch
instructions and controls. Example data packs require the pinned Godot engine;
they are not standalone platform executables.

Pin the framework and engine versions for a game release. Save schema 3 reads
older schemas through migrations; older framework versions cannot load schema-3
saves. Preserve a backup before upgrading a game project.

To verify Windows x86-64 standalone exports, extract
`templates/windows_release_x86_64.exe` from the
[Godot 4.7.2 export templates](https://godotengine.org/download/archive/4.7.2-stable/).
Run `./tools/verify_windows_standalone.ps1 -WindowsTemplate <repository-relative-path>`.
It builds embedded world and flight test executables, runs their normal startup
scenes, and builds a playable Burnside executable with the license. Results
and SHA-256 values are under `.local/windows_standalone`.

The adjacent `*.manifest.json` records the archive's SHA-256, source fingerprint
and verification report. Check the ZIP's hash with `Get-FileHash -Algorithm SHA256`
before distributing it as your tested addon version.

For a production post-apocalyptic release, run the full framework, editor,
distribution and 30-minute soak gates from the
[production profile](docs/architecture/post_apoc_readiness.md), then package with
`-RequirePostApocSoak`. That manifest includes every gate's report. Disabling and
re-enabling the editor plugin preserves authored Skelerealms project settings;
uninstalling or resetting configuration is a separate deliberate project edit.

The modern profile also requires `verify_modern_soak.ps1 -Seconds 1800` and uses
`package_addon.ps1 -RequireModernSoak`, preserving the existing post-apocalyptic
gate. See [modern integration](docs/architecture/modern_readiness.md).

The zombie profile adds `verify_zombie_soak.ps1 -Seconds 1800` and packages with
`package_addon.ps1 -RequireZombieSoak`, requiring all three genre soaks. See
[zombie integration](docs/architecture/zombie_readiness.md) and the
[Last Light launch instructions](example/ZOMBIE_README.md).

The sci-fi profile adds `verify_scifi_soak.ps1 -Seconds 1800` and packages with
`package_addon.ps1 -RequireScifiSoak`, requiring all four genre soaks. See
[sci-fi integration](docs/architecture/scifi_readiness.md) and the
[Starward Relay launch instructions](example/SCIFI_README.md).

The spaceflight profile adds `verify_space_soak.ps1 -Seconds 1800` and packages
with `package_addon.ps1 -RequireSpaceSoak`, requiring all five genre soaks. See
[space integration](docs/architecture/space_readiness.md) and the
[Starlane Frontier launch instructions](example/SPACE_README.md).

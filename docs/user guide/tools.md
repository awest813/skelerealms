# Tools

Skelerealms offers a few tools to help with your development.

## Components

Components will tell you if any other components they depend on are absent, using the ditor warnings feature.

## Node Bundles

If you want to compose a set of AI Modules, Loot table items, etc. the `NodeBundle` class aims to help with that. All it does is take all of its children and reparent them to be siblings of itself, and then removes itself afterwards. Since some systems rely on a tree's structure to determine functionality, this is handy for having a scene you can drag in while making an entity, helping for composability. Simply make a scene with a NodeBundle as a root and all your items below it, and it will flatten out during runtime.

## SKWorldEntity

The premiere way to spawn unique entities into the world is by using an SKWorldEntity. Put your entity in, and do with it as you wish.  

There is a work-in-progress tool you can use to create entities based on an archetype (see [entities](entities.md)). You can add paths to each archetype you want to use in the project settings, and then create new ones using the menu in the inspector. It's not perfect, but it will get better support once instancing scenes directly within code gets supported (an active PR).  

You can sync any placed entity by pressing the button in the inspector. Syncing does three things:

- It sets the entity's position to the World Entity node's **global** position, and its rotation to the node's global rotation.
- It sets the entity's world to the world being edited, which is the name of the edited scene's root node.
- It saves the entity scene to disk.

Only the preview the marker creates is replaced when you change the entity. Nodes you add under the marker are left alone.

## Scene Check

The **Scene Check** page of the Skelerealms workspace audits the open world scene. It has three columns:

- **Worlds**: every world scene under `skelerealms/worlds_path`. Double-click one to open it. A world's id is its file name, and the runtime `WorldLoader` uses the same ids.
- **Placed**: what the open world contains, grouped into world entities, doors and loose entities. Each row shows the entity reference or the door's destination. Double-click a row to select that node. The filter box narrows both lists.
- **Issues**: press **Validate** to list problems, errors first. Double-click an issue to select the node it is about. Validate reports:
  - a world entity with no entity scene, or a scene that is not an `SKEntity`;
  - a unique entity placed twice;
  - an entity saved in another world, or at a position or rotation that differs from its marker;
  - a door with no destination, no destination world, or an unknown destination world;
  - a door whose own `instance` data is missing, names another world, or is out of place;
  - `SKEntity` nodes dropped straight into the world instead of through a marker;
  - a world whose root node is not named after its file, so doors cannot find it.

  Tick **Check return doors** to also open each destination world and flag one-way doors, where no door stands at the arrival point.

The toolbar also has two editing buttons:

- **Sync all** syncs every world entity, saving each entity scene, and records every door's own position, rotation and world in its instance data.
- **Place entity…** adds an `SKWorldEntity` for a chosen entity scene. The marker goes at the selected node's position, or the origin if nothing is selected, gets a unique name and is selected. This can be undone.

The checks live in `SKWorldAuthoring`, a plain class with no editor dependencies, so CI and content tests can run them too:

```gdscript
var worlds := SKWorldAuthoring.scan_worlds("res://worlds")
var root := (load(worlds["town"]) as PackedScene).instantiate()
add_child(root) # validation reads global positions
var problems := SKWorldAuthoring.validate(root, worlds, true)
assert(SKWorldAuthoring.errors_in(problems).is_empty())
```

## Doors

A `Door` teleports an interacting entity that has a `TeleportComponent`.
Add a direct `Marker3D` child named `Arrival` to control the arrival point
and orientation. The door's transform is used when the marker is absent.
The first-person player arrives at that position and faces the authored
direction after the destination loads.

1. Open the destination world, select its door, and click **Capture
   Arrival**. The scene must be saved under `skelerealms/worlds_path`
   with a unique filename. The filename supplies the runtime world ID.
2. Select the door the player will enter from and click **Use Captured
   Arrival**. Save that scene. The destination is a copy of the captured
   pose. Capture it again after moving the arrival point.
3. For a return trip, repeat in the opposite direction.

**Open Destination World** opens the scene matching a door's
destination world ID. **Preview Arrival** opens a fly-through camera at
the stored arrival position and orientation. Press **Home** to return to
that pose. For shared, hand-authored `DoorInstance` resources,
use **Sync Arrival Data** to update the `instance` field in place and save
the resource if it lives in a separate file.

For a streamed exterior arrival, first open its layout in **World Editor**.
In the registered runtime world scene, select the authored `CellStreamer`
that mounts this layout and click **Use as Door Arrival Host**. Click
**Save World** to store the binding with the layout. Back in
**World Editor**, select the specific exterior square and open its cell
scene. **Capture Arrival** then uses that square's grid position and the
streamer's transform. Reopen the saved layout to capture or preview
arrivals in a later session. Repeat the host selection if its transform
changes, or use **Clear Arrival Host** in **World Settings** to remove it.

## NPC Spawn Points

Select an `NPCSpawnPoint` and use **Add Spawn Template** to choose a
configured archetype or browse for a saved entity scene. Click an option
to edit its chance. The Inspector shows the effective chance of selecting
each option after the earlier options fail, plus the chance of selecting
no template. Use the row menu to reorder or remove options. These edits
are undoable and save with the scene.

The spawn gizmo's arrow shows the authored forward direction. A spawn
point inherits its parent's position and facing in a streamed cell.
Each placed cell remembers its own one-shot spawns, including cells that
share a scene. Set a unique **Persistence ID** on points you expect to
rename or move within a cell. Older streamed saves used runtime node
paths and may roll those one-shot points again after upgrading.

## Loot Tables

Choose **Add Loot Table** on a `LootDropComponent` to set up death loot.
Select any `SKLootTable` and use **Add Loot Entry** to create items,
chance entries, currencies, weighted pools, or nested lists. Click an
entry to edit its fields in the Inspector.

On a weighted pool, use **Add Weighted Item** and assign an item scene
and weight to each entry. The pool shows each entry's odds on the first
pick and flags missing item scenes. New quantity and conditional lists
include a nested table. Use **Add Nested Loot Table** to repair an empty
list created elsewhere.

Choose **Add Loot Entry → Leveled List** to unlock items as levels rise.
Use **Add Leveled Item** and assign each entry's scene, minimum level, and
weight. **Highest Tier Only** rolls among items in the highest unlocked
tier. Otherwise, all unlocked tiers contribute. Choose **Player** as
the level source to read the player's current character level when the
table rolls, with **Authored Level** as a fallback. Choose **Authored**
to use that fixed level for the list.

The list's **Test Level** shows first-pick odds at a chosen level.
Use the same field in **Preview Loot** to simulate the whole table
at that level, including multiple picks and nested lists.

Adding entries is undoable. Save the scene to keep the table.

**Preview Loot** rolls the current table with a repeatable seed. The
report shows how often each result appeared and its average amount per
roll. **Include conditional lists** treats every conditional list as
active for that preview. Custom entries are excluded and conditional
expressions are left unevaluated.

## Skelerealms Workspace

Open **Skelerealms** in Godot’s bottom panel to switch among **Content**,
**World**, **Quests**, **Dialogue**, **Factions**, **Schedules**, and **Scene Check**.
Opening a supported record from the Inspector or Content Browser selects its
tab. Quest and dialogue edits stay open while you switch tools. Use **Close
Record** to return to Content. If the graph has unsaved changes, you can save
it, keep a draft, or keep editing.

### Content Browser

Select the **Content** tab or choose **Project → Tools → Browse Skelerealms
Content**. Search by display name, record ID, or folder
and filter to worldspaces, quests, dialogue, factions, weapons, spells,
status effects, settlement blueprints, or ship modules. **ID Issues** shows records with missing IDs
or IDs duplicated within the same record type.

Double-click a worldspace, quest, or dialogue record to open its editor.
Other records open in Godot's Inspector. **Inspect** opens the selected
record in the Inspector regardless of type. **Show in Files** locates its
source file, and **Copy ID** copies its identifier for use in another
record. **Where Used** finds direct resource references and supported ID
links in saved files. It covers quest and faction conditions and effects
in dialogue, dialogue scene targets, faction opinions, and faction
membership declared on a scene's Coven component. Select a result to
see its matching fields. For a supported resource rule, choose the field
and click **Inspect Rule** to jump to its ID in the Inspector.
Double-click a result to open its file.

**Audit Links** checks those same saved fields across the project. It
reports empty IDs, IDs with multiple matching records, and IDs unresolved
in the project. Each result shows the target type, field, and source
file. Use **Inspect Rule** on a supported resource field to open the
exact rule and focus its ID in the Inspector. If the rule has moved or
changed, open the source to review your edits, then save and rerun the
audit. **Open Source** and double-click open the full resource or scene.
Unresolved IDs may be supplied by an external content pack.

**Audit Worlds** checks saved layouts, cell scenes, door links,
navigation regions, NPC spawn points, and loot tables.
When HTerrain is enabled, it also checks the saved footprints and
shared borders of generated terrain across exterior cells.
It reports missing destinations, unknown or ambiguous world IDs, and
invalid arrival poses in registered worlds and assigned cell scenes.
For a registered arrival host with one saved layout, it also reports
door arrivals that land outside assigned exterior cells. Choose
**Locate Arrival Cell** to inspect the destination square in the World
Editor or **Locate Door** to select the source. Reopening the report
keeps the search filter and restores the selected finding when it still
appears in the results. **Refresh Report** also restores that selection.
Spawn checks cover missing or invalid templates, unusable chances, and
duplicate persistence IDs.
Loot checks cover missing item scenes, invalid odds, empty tables, and
missing nested tables. Conditional expressions are checked for syntax.
Navigation checks flag active regions with missing layers, missing or
unbaked meshes, or disconnected islands in the saved mesh. Choose
**Locate Navigation Region** to select the region, then use **Bake & Check
Navigation** in the cell's Navigation tab. Review disconnected islands
against your intended routes, including any navigation links.
Search by worldspace, coordinates, door path, destination, or file and
filter by issue type. **Locate Cell** jumps to the flagged square.
**Locate Door**, **Locate Spawn Point**, and **Locate Loot Node** open
the source scene and select the flagged node.
For a terrain seam, search by either cell and use **Locate Cell** or
**Locate Neighbor** to jump to either side.
**Refresh Report** checks the saved files again with your current filters.

In the Inspector, the **…** button beside supported quest, dialogue, or
faction ID fields opens a picker. Search by name, ID, or file, then choose
**Use ID**. The picker shows matching records of the field's type and
warns when records share an ID. You can also type an ID directly for
records supplied by an external content pack. From the dialogue graph,
**Inspect Choice** opens the choice's conditions and effects in the
Inspector.
**New Record** creates a standalone resource and sets its
first ID from the filename. The browser indexes saved top-level resources
and refreshes when project files change.

Choose **New Record → NPC Template** or **Item Template** to create an entity
scene with its standard components. The picker opens in the configured entities
folder. The filename becomes the reusable form ID and must be unique across
that folder and its subfolders. The editor opens the new scene so you can
configure components and add its 3D puppet.
On an NPC template, select **InventoryComponent → Add Starting Loot Table**.
In the table, pick **Add Loot Entry → Item** and assign an item template to
the entry's **Data** field. **Preview Loot** checks the table before you save.

### Connect an NPC to a quest

1. Create a quest and a dialogue from **New Record**. In the dialogue graph,
   give the NPC a greeting and add a player choice. Add the **Activate Quest**
   effect to that choice and select the quest's ID.
2. Select each record in the **Content Browser** and click **Add to Story**.
   This saves the record in the project's startup catalog. In the project's
   `SKConfig`, enable **Story → Use Stock Conversation Panel** to show the
   built-in conversation UI during play. The catalog registers at startup,
   before saved progress is restored.
3. Open the NPC's scene and select **InteractiveComponent**. Use the picker
   beside **Dialogue ID** to select the conversation. Set the interaction verb
   to **Talk** if it should appear in the player's interaction prompt.
4. Save the NPC scene and place it with **Place NPC Spawn**. Interacting as the
   player opens the dialogue, and choosing the authored response activates the
   quest. **Where Used** and **Audit Links** can check the saved NPC's dialogue ID.

## World Editor

Open **Skelerealms → World** in the bottom panel, or select a
`WorldspaceDefinition` and click **Open World Editor** in the Inspector.
Create or open a world resource, then click a square on the X/Z grid to
add or edit a cell. Middle-drag pans and the mouse wheel zooms. **Frame
World** fits the authored cells in view, and **Go to Entry** finds the
arrival cell. Use **Go to Cell** to enter X and Z and jump directly to
an authored cell or an empty square. Search by cell ID, coordinate, or
scene path, and narrow the results to **Exteriors**, **Interiors**, or
**Needs Scene**. **Needs Scene** finds blank and missing assignments.
The grid dims the other cells so you can still see which squares are
occupied. Double-click an authored cell to open its scene. With the grid
focused, use the arrow keys to move and **Enter** to open the scene.
Right-click a square for cell actions. On an authored cell, open or
preview its scene, see where the scene is used, duplicate the cell, or
set the exterior arrival. On an empty square, assign a scene, create
one, or start a terrain cell. With the grid focused, **Shift+F10** opens
the same menu for the selected square.

**Find in World** searches linked scenes and directly authored 3D nodes
in saved exterior and interior cells, including objects inherited from a
base cell scene. Search by object path, asset filename, node or script
class, cell ID, or X/Z coordinates.
Select a result and click **Locate Object** to open its cell scene and
select the object. Pressing **Enter** in the search field opens the
selected result. Shared scenes show a result for each matching cell.
Reopen **Find in World** to return to the same query, asset filter, and
highlighted result. Save scene edits and use **Refresh Saved Scenes** to
update the results while the search is open.

Assign an existing cell scene or create an empty 3D cell scene.
Use **Regions → Add Region** to build a rectangle of exterior cells from the
selected square to the end coordinates. The preview shows new squares
in green and reports how many occupied squares will be skipped. You can
leave the new cells unassigned or choose a shared scene. One undo reverses
the whole batch. Click **Save World** to keep the layout.
Use **Regions → Assign Scene in Region** to assign a shared scene to
existing exterior cells in a rectangle. Choose the end coordinates and
browse for a 3D scene. The preview highlights changed cells in green.
By default the batch fills blank assignments. Enable **Replace existing
scene assignments** to include cells with a different scene. The batch
keeps cell IDs and coordinates, skips interiors, and takes one undo.
Hold **Shift** and drag across the grid to select a rectangle. With the
grid focused, **Shift+arrow keys** extend the rectangle and **Enter**
opens its preview. **Move Cells** is selected by default. Use **Action**
to switch to **Assign Scene** or **Add Cells** with the same corners.
You can also choose **Regions → Move Region** and enter the corners manually.
Click the preview square where the start cell should go, or enter the X/Z
offset in cells. Middle-drag to pan and scroll to zoom. Amber outlines show
the source cells, green shows the destinations, and red marks occupied
destinations that block the move. Click **Move Cells** to apply the preview.
The cells keep their IDs, relative positions, and scene assignments.
One Undo restores the region. Save the world layout and review door
arrivals or other content authored at absolute coordinates.
Use **Duplicate Cell** to reuse the selected cell's settings in an empty
square. The editor suggests a neighboring square and generates a unique
cell ID. The new cell shares the assigned scene. Use **Save World** to
keep the duplicate.
**Scene Use** shows how many cells in the open world share the scene
named in the cell form. Open the list to see their coordinates and
use **Locate Cell** to jump to an assignment. Drafts count after you
add or update the cell.
For a moved or missing scene, use **Replace in All** in that list and
choose the replacement 3D scene. The picker shows how many assignments
will change in the open world. One undo restores the old assignments,
and **Save World** keeps the revised layout.
Use **Copy Scene** to save a separate copy of the assigned scene, then
click **Update Cell** or **Add Cell** to use it in that square. This copies the saved node
layout and embedded resources. External assets and HTerrain heightmaps
stay shared. Undo restores the previous assignment and leaves the
copied file in the project.
For separate sculpting, click **Make Terrain Unique** on the copied
cell. It copies the saved height and paint maps into a private terrain
folder. Save the cell scene to keep the new assignment. Undo restores
its previous terrain resource and leaves the private map files in the
project.
**World Objects** opens the cell and a reusable scene catalog. Search by
filename or folder, filter to configured entity archetypes, or bookmark
frequent assets with **Favorite**. Drag a scene into Godot's 3D viewport
for native placement and snapping, or click **Place** to use the selected
node's position or the cell origin. Choose **Place in View** and click
in the 3D viewport to place on a surface with collision or on the cell's
ground plane. Hover in the viewport to preview the landing point and
facing. Assets with saved meshes show a translucent preview, and the
arrow marks the pivot and orientation. Use **Stamp in View** to place a
copy at each click.
Use **Place NPC Spawn** to select an NPC template from the entities folder.
The new one-shot spawn point starts at the selected node or the cell origin.
Move it with the 3D gizmo and use its Inspector to adjust the spawn rules.
Save the cell scene to keep the placement.

Use **World Objects → Layers** to group a cell's authored 3D objects. Enter a
name, click **Add**, select objects in the scene, and click **Assign Selection**.
Picking a child assigns its whole top-level branch, including linked instances.
Use **Unassigned** to clear membership. Save the scene to keep the layers and
their viewport locks. **Hide** and **Isolate** change the current editor preview.
Isolation and hide settings reset when you change cells. **Lock** uses Godot’s
viewport lock for the layer’s objects.

Use **Bake & Check Navigation** from the World Editor or the **Navigation**
tab. Configure an owned `NavigationRegion3D` with a `NavigationMesh` and the
source meshes or source group for its walkable geometry. The action bakes
copies of those resources, reports missing geometry and disconnected polygon
islands per region, and applies successful bakes in one undo step. Save the
cell scene to keep them. Connections through navigation links and neighboring
streamed cells can be checked in playtest.
For exact joins between modular meshes, select the piece in Godot’s 3D viewport.
Hold **B** to highlight a source vertex, then drag it onto a target vertex.
[Godot 4.7 vertex snapping](https://godotengine.org/releases/4.7/)

Under **Placement Settings**, set a **Yaw** or enable **Snap X/Z** and
choose a grid spacing measured from the cell origin. Snapping follows
the clicked collision surface at the grid point. While placing or
stamping, press **[** or **]** to turn the next copy by 15°.
Undo steps through the copies one at a time. Press **Esc** in the viewport
to leave either placement mode.
Use **Place Line** for a row of up to 128 linked copies. Click a start,
then hover to preview the copies and click to place them. **Line Spacing**
sets the exact horizontal distance between copies. The last copy lands
at the final whole spacing interval within the line. **Snap X/Z** snaps
the two clicked endpoints. Enable
**Face Along Line** to orient copies along the row with **Yaw** as an
offset. Undo removes the entire row at once.

The **In Cell** tab
lists linked scenes authored in the cell. Search by node path or source
scene. Space-separated words can match across both fields. Select an asset
and open **Find Uses → In Current Cell** to see every instance of that
scene in the active cell. Choose **Across World** to search saved uses
of that exact asset in the open world. Narrow those results by cell or
object name, or use **Clear Asset Filter** to search all assets.
Double-click an instance to open its Inspector, or use **Ctrl** or
**Shift** to highlight several rows. **Highlight All** highlights the
current results. Click **Select in Scene** to work with the highlighted
instances together. To settle those objects onto collision surfaces,
use Godot's **Transform → Snap Object to Floor** in the 3D editor.
Save the cell scene to keep changes. The streamer
mounts cell scenes at their grid centers.
To swap placeholders, select one or more linked props in the cell and
choose a different asset in **Assets**. Click **Replace Instance** or
**Replace** with the selection count, then review the confirmation.
Each new instance keeps its node path, sibling order, unique-name setting,
and transform and uses the new asset's properties and children. Choose
standalone instances without editable children or scene signal connections
to other nodes. One Undo restores all original instances.
The editor checks saved properties and current Inspector edits before
replacing. It blocks stored Node references to the removed instance or
its children, including references in arrays and dictionaries. It also
blocks paths into the replaced branch. Paths to the instance root keep
working. Click **Inspect Referrer** to open a blocked field, then
reselect the instances after updating the link.
**Set Entry** selects an exterior arrival cell, while **World Settings**
opens cell size and streaming settings in the Inspector.

Apply cell changes to record them in Godot's undo history. The editor
prompts before navigating away from an unapplied cell edit or switching
away from an unsaved world layout. **Validate**
checks layout conflicts, missing scenes, scene root types, and interior
cells assigned as exterior arrivals. Cell scenes need a `Node3D` root.
Select a result to read its full details. Click **Locate Cell** or
double-click the result to jump to the affected cell. **Save World**
writes the standalone resource used by the runtime streamer.
For standalone world resources, the editor also keeps a local recovery
draft of applied layout changes. Reopen the same world and choose
**Recover Draft** to restore the edit as one undoable action. The draft
is stored under `.godot` and **Save World** writes the result to the
world resource. If the saved resource changed since the draft started,
choose **Save Draft as New World** to review the draft in a separate
world resource. The copy shares the existing cell scenes and needs its
own door arrival host. The original draft remains available.
If the world file changes while it is open, **Save World** pauses the
save and offers to open the saved version. Applied edits can then be
reviewed through the recovery draft.

**Preview World** saves the world layout and starts a top-down preview
at the selected square. It uses the runtime streamer and saved cell
scenes. Use the arrow keys to pan across cell boundaries and the mouse
wheel to zoom. Press **O** to switch between top-down and orbit views,
then right-drag to inspect terrain and object placement from another
angle. The stream follows the center of the view as you move. Press
**Home** to recenter on the square where you started. Stop the preview
the same way you stop a game in Godot.

In an exterior preview, click **Test Route**, choose the navigation layer
your agent uses, and click a start and a destination on the walkable
surfaces. The preview draws Godot's route and shows the two cell
coordinates. Green means the route reaches the destination. Amber marks
a route that stops short or a destination with no route. If streaming
changes the navigation map, pick the points again. Press **Esc** to exit
route testing.

Select an interior cell and click **Preview Interior** to fly through its
assigned scene. Save the cell scene first. Arrow keys move horizontally,
**Page Up** and **Page Down** adjust elevation, and right-drag looks
around. **Home** returns to the starting position. Add a `Marker3D`
named `PreviewStart` to choose the starting position and direction.
Without a marker, the camera starts at the center of the visible
geometry, or at eye level above the scene origin for an empty room.

### Sculpt terrain with HTerrain

With Godot closed, install the optional addon into your Godot project.
Run the installer from the Skelerealms repository, using your project
directory for `-ProjectPath`.

```powershell
pwsh -File tools/install_hterrain.ps1 -ProjectPath "C:\Games\MyProject"
```

The installer uses a [pinned HTerrain revision](https://github.com/Zylann/godot_heightmap_plugin/tree/49887ff956f02263d9013006fa1994d34643a199)
with compatibility fixes for Godot 4.6. It preserves existing addon
installs. Open the project, select an exterior grid square, choose
**Terrain…**, and save a new scene. Apply the cell and use **Sculpt Terrain**
to open the scene and select its terrain brushes. For brush and
texture controls, see the [HTerrain guide](https://hterrain-plugin.readthedocs.io/en/latest/).

Each generated heightmap starts flat and spans the cell in X and Z. Keep
the scene and its sibling `_terrain` folder together. After sculpting,
save both terrains and choose **Check Terrain Edges** on an exterior cell.
The report compares its four borders against adjacent exterior cells that
use centered HTerrain. It flags mismatched footprints and reports the
largest vertical gap above 2 cm and its distance from the low-X or
low-Z corner. Select a row and click **Locate Cell** to jump to that
neighbor. To repair a gap, select its row and choose **Match This Edge**.
The selected cell's border takes the neighboring cell's saved heights.
The edit affects a single row or column of height samples and can be
undone in the destination scene. Save that scene to keep the repair.
If the destination scene is shared in this world, make a separate scene
and private terrain first. Create the heightmaps after
settling on a world cell size because existing scenes retain their scale.

For Windows export, use **Export all resources** and add `*.hterrain` to
the preset's filters for non-resource files. With a selective preset,
explicitly include the cell scenes and their data folders.

## Quest Graph Editor

Open **Template…** to edit quest aliases and parameter defaults.
Aliases fill from top to bottom. Restrict candidates by faction or
form, exclude individual references, or choose the closest candidate
to the player or an earlier alias. Placeholders use `{Name}`. Renaming
a unique alias or parameter updates its references in quest text,
objective targets, and journal stages. **Apply Template** applies the
entire draft as one undo step.

On an objective, click **Choose…** beside **Target ID** to search the
quest's aliases and template parameters. The picker shows each alias's
fill rules or the parameter's default. **Empty Target** matches events
whose target ID is blank. **Edit Template…** opens the settings for the same quest.
You can also type a literal ID directly in the field.

Use **Playtest…** to run the current quest draft. Select an objective to
fill in its trigger and target. **Fire Event** applies that event and
shows which objectives and journal stages changed. **Run Stage**
simulates a script setting a stage. **Test Inputs** lets you supply
parameter values and simulated alias targets. Click **Restart** to
start from those inputs. Playtesting keeps progress inside the preview.

Open **Quest Rules…** to choose which objectives start the quest and which
must all be finished to complete it. Changes take effect together when you
click **Apply Rules**, and one undo restores the previous settings. The graph
labels explicit choices **Start** and **Required**. **Use Automatic Starts**
starts at objectives with no prerequisites. **Require All Objectives**
restores the default completion rule. Missing IDs appear in the list so you
can remove them.

Use **Journal Stages…** to write journal entries, set the current
objective text, and choose when the quest continues, completes, or fails.
The lowest stage number opens when the quest starts. Later stages can
advance after all checked objectives finish. A later stage with no
checked objectives is available to scripts. If several stages qualify
on the same update, the quest checks them in list order. Use **Move Up**
and **Move Down** to change that order. **Apply Stages** records the
whole draft as one undo step.

Connect the blue **Prerequisites** ports from an earlier objective to
the objective it unlocks. Click **Prerequisites…** on the receiving node
to pick objectives from a list and choose whether **All** or **Any** must
be finished. Use the green and orange ports for explicit next-objective
links. A quest objective marked as an explicit **Start** activates at
quest start, even when it has prerequisites.

Use **Find Node** or **Ctrl+F** to search by node ID, objective
description, trigger type, or target ID. Press **Enter** or click
**Go to Node** to select and center the result at your current zoom.
In either graph editor, **Validate** lists findings. Select a finding to
read its details, then click **Go to Node** or double-click the row to
jump to its source when the node ID is unique.
Deleting quest objectives removes links, prerequisites, stage triggers,
and start or completion entries that refer to the deleted IDs. Review
starts and completion after deletion, since an empty list uses the
default quest rules. Use **Ctrl+Z** to undo the batch or **Ctrl+Y** to redo.
The same shortcuts apply to adding nodes and connecting or disconnecting them.
Select a single node and choose **Rename Node…** to give it a new ID.
This updates references in the open graph, including quest starts,
completion objectives, prerequisites, stage triggers, and dialogue
success and failure branches. If two nodes share an ID, renaming one
keeps existing references pointing to the ID that remains. One undo
restores the ID and its links. Review scripts and existing player save
compatibility before renaming an ID already used in a shipped game.
Dragging one or more nodes records their layout changes as a single undo
step in either graph editor.
Select a group and use **Duplicate** or **Ctrl+D** to copy a branch in
either editor. Links between copied nodes follow the new IDs, and links
to unselected nodes keep their targets. One undo removes the group.
Use **Ctrl+C** and **Ctrl+V** to reuse a selection in another record of
the same type during the editor session. Pasting across records copies
links within the selection and clears links and prerequisites to
uncopied nodes.
Each quest and dialogue keeps its own graph undo history during the
editor session. Each graph editor retains up to 128 steps for each of
the 24 most recently opened records.
An asterisk on **Save Resource** marks unsaved graph changes. Saving
clears it once the resource is written. Undoing back to the saved
contents also clears it.
If the source file changed or was moved while the record was open,
**Save Graph Copy** writes your graph to a new resource with an ID based
on its filename and opens that copy.
Closing or switching away from a changed graph offers **Save and
Continue**, **Keep Draft and Continue**, or **Keep Editing**. Reopen
kept drafts from **Drafts** in the graph toolbar during the current
session. The editor checkpoints standalone graph changes shortly
after editing pauses. Reopen the original record after a restart to
restore the draft from Godot's local project cache. Restoring is one
undo step. Saving or undoing back to the saved graph clears that
checkpoint. If the source changed, save the
draft as a separate graph to preserve both versions. Untitled and
embedded drafts stay in memory for the current session.
Use **Graph Drafts…** in the **Content Browser** to find recovery
files by name, type, or original path. If the original file was moved
or deleted, save its draft as a new graph directly from this list.
If saving requires a copy, the pending close or switch waits for that
copy to be written.

Select a `QuestDefinition` resource to open its graph. Drag between nodes to
set their next objectives. New nodes get the first unused `node_N` ID.
Resources without a saved layout open in an automatic grid. **Validate**
checks reachability, dead ends, cycles, objective IDs, links, prerequisites,
quest rules, and stage triggers. **Save Resource** writes the graph and its
layout to the resource file.

## Dialogue Tree Editor

Open **Conditions and Effects…** on a player choice to edit availability,
success effects, and persuasion failure effects. Every condition must
pass. Effects run in the order shown in their list. **Apply Rules**
applies all three lists as one undo step. Use **Playtest…** to verify
which choices become available and which effects run.

Use **Playtest…** to run the open dialogue from its start node with the
current edits. **Test State** lists the values used by its conditions
and persuasion checks. Set those values and try a normal roll or force
a success or failure. The log shows choices and simulated effects.
**Restart** restores the configured test state, and **Show Node in
Graph** takes you to the current line. Playtest effects stay inside the
preview.

Select a node and click **Set as Start** to make it the conversation entry.
Choose a line in a choice's **Next Node** menu or wire its gold port.
Use **Persuasion Check…** to set the skill, difficulty, and failure target.
Pink **On Failure** ports can be wired to the same input as other branches.
If the failure target is empty, a failed attempt stays on the current line.
Changing the starting node or applying a persuasion check can be undone.

Use **Find Node** or **Ctrl+F** to search the open graph by node ID,
speaker, dialogue text, voice ID, or player choice. Press **Enter** or
click **Go to Node** to center the selected result and open its properties
at your current graph zoom.
Deleting a dialogue node clears success and failure branches that
target it. If it was the start node, assign a new start node. Use
**Ctrl+Z** to restore the node and its links together.
Adding nodes, adding or removing choices, and changing a choice's target
also use graph undo and redo.

Select a `DialogueDefinition` resource to open its tree: each choice row has its own output port, so drag from a choice to its target node to set `next_node_id`. Deleting a node clears the choices that pointed at it; deleting a choice re-indexes the remaining ports. Properties (speaker, text, terminal flag, choices, conditions/effects counts) edit in the right-hand panel. Node layout persists like the quest editor. Validate reports duplicate ids, missing start nodes, dangling choices, and dead ends.

## Coven Relationship Matrix

Select any `Coven` resource to open the full opinion grid (rows/columns sorted by coven id). Edit scores inline — cells recolour by disposition — then Save All Covens to write every `.tres`.

## Save Inspector

The bottom-panel Save Inspector opens `user://saves/*.dat` files, verifies the checksum (honouring the `savegame_indents` project setting), and browses the full JSON tree with schema version and entity counts in the status bar.

## Schedule Editor

Select a `Schedule` node in the scene tree and click **Open Schedule Timeline**
in the Inspector. In the **Schedules** tab, choose an event type and click
**Add Event**. Drag the left handle to move an event or the right handle to
change its end time. Overlapping events automatically spread across tracks.
Use **Open in Inspector** to set conditions, priority, and type-specific
properties. **Remove** deletes the event from the scene.

Schedule edits support Godot’s scene undo. Save the scene to persist them.
For a schedule inside a read-only instance, open its source scene to make
changes.

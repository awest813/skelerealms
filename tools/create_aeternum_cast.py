"""Build the two Aeternum cast GLBs from the CC0 Nashville character packs.

Run in Blender with arguments for the archive folder, scratch folder and output folder.
"""
import math
from pathlib import Path
import random
import shutil
import sys
from zipfile import ZipFile

import bpy
import numpy as np


ARCHIVES, WORK, OUTPUT = map(Path, sys.argv[sys.argv.index("--") + 1:])
WORK.mkdir(parents=True, exist_ok=True)
OUTPUT.mkdir(parents=True, exist_ok=True)


def unpack_gltf(archive, entry, aliases):
    path = WORK / Path(entry).name
    path.write_bytes(archive.read(entry))
    import json

    model = json.loads(path.read_bytes())
    for part in model.get("buffers", []) + model.get("images", []):
        name = part["uri"]
        source_dir = entry.rsplit("/", 1)[0]
        (WORK / name).write_bytes(archive.read(f"{source_dir}/{aliases.get(name, name)}"))
    return path


characters = "Universal Base Characters[Standard]"
with ZipFile(ARCHIVES / f"{characters}.zip") as base:
    prefix = f"{characters}/Base Characters/Godot - UE"
    aliases = {"T_Eye_Normal_png.png": "T_Eye_Normal.png",
               "T_Hair_1_Normal_png.png": "T_Hair_1_Normal.png"}
    female_path = unpack_gltf(base, f"{prefix}/Superhero_Female_FullBody.gltf", aliases)
    male_path = unpack_gltf(base, f"{prefix}/Superhero_Male_FullBody.gltf", aliases)
    hair_path = unpack_gltf(base,
        f"{characters}/Hairstyles/Rigged to Head Bone/glTF (Godot -Unreal)/Hair_Buns.gltf", {})

motion = "Universal Animation Library[Standard]"
with ZipFile(ARCHIVES / f"{motion}.zip") as library:
    animations_path = WORK / "UAL1_Standard.glb"
    with library.open(f"{motion}/Unreal-Godot/UAL1_Standard.glb") as source:
        with animations_path.open("wb") as dest:
            shutil.copyfileobj(source, dest)


def imported(path):
    existing = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    added = set(bpy.context.scene.objects) - existing
    return next(obj for obj in added if obj.type == "ARMATURE"), added


def surface(title, color, roughness=0.85):
    material = bpy.data.materials.new(title)
    material.diffuse_color = (*color, 1)
    material.use_nodes = True
    shader = material.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = roughness
    return material


def body_materials(body, is_husk):
    # The atlas contains exposed skin details. Assign new wardrobe materials
    # by position while keeping the head and any exposed hands on the atlas.
    if is_husk:
        colors = [(0.10, 0.12, 0.073), (0.15, 0.16, 0.094), (0.079, 0.082, 0.054),
                  (0.026, 0.029, 0.022), (0.23, 0.24, 0.123)]
    else:
        colors = [(0.29, 0.108, 0.045), (0.38, 0.15, 0.066), (0.047, 0.086, 0.097),
                  (0.055, 0.037, 0.025), (0.19, 0.20, 0.123)]
    wardrobe = ["Work jacket", "Sleeves", "Work trousers", "Boots", "Undershirt"]
    for label, color in zip(wardrobe, colors):
        body.data.materials.append(surface(label, color))
    for poly in body.data.polygons:
        p = body.matrix_world @ poly.center
        if p.z > 1.51:
            continue
        if p.z < 0.19:
            poly.material_index = 4
        elif p.z < 0.92:
            poly.material_index = 3
        elif abs(p.x) > 0.72:
            continue
        elif abs(p.x) > 0.22:
            poly.material_index = 2
        elif p.z > 1.32 and abs(p.x) < 0.052:
            poly.material_index = 5
        else:
            poly.material_index = 1

    if is_husk:
        mat = body.data.materials[0]
        image = next(node.image for node in mat.node_tree.nodes
                     if node.type == "TEX_IMAGE" and "Male_Dark" in node.image.name)
        image.scale(512, 512)
        pixels = np.empty(512 * 512 * 4, dtype=np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape((-1, 4))
        luma = pixels[:, :3] @ np.array([0.21, 0.72, 0.07])
        pixels[:, :3] = luma[:, None] * np.array([0.69, 0.76, 0.47])[None, :]
        image.pixels.foreach_set(pixels.ravel())
        image.name = "Husk skin"
        image.pack()


def bind_cluster(obj, rig, bone):
    group = obj.vertex_groups.new(name=bone)
    group.add(list(range(len(obj.data.vertices))), 1.0, "ADD")
    deform = obj.modifiers.new("Cast skeleton", "ARMATURE")
    deform.object = rig


def fungal_growth(rig):
    shades = [
        surface("Dry moss", (0.16, 0.22, 0.065)),
        surface("Fungal plates", (0.42, 0.33, 0.11)),
        surface("Burnt rind", (0.23, 0.15, 0.054)),
    ]
    randomizer = random.Random(615)
    for bone, center, spread, count in [
        ("clavicle_l", (0.20, -0.032, 1.50), (0.12, 0.12, 0.079), 8),
        ("spine_03", (-0.095, 0.126, 1.38), (0.14, 0.10, 0.20), 10),
        ("Head", (-0.030, -0.027, 1.74), (0.11, 0.096, 0.092), 9),
    ]:
        for _ in range(count):
            location = [center[i] + randomizer.uniform(-spread[i], spread[i]) for i in range(3)]
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=randomizer.uniform(0.031, 0.072),
                                                 location=location)
            obj = bpy.context.object
            obj.name = "Moss and fungal growth"
            obj.scale = (1.8, 1.25, 0.64)
            obj.rotation_euler.y = randomizer.uniform(-0.9, 0.9)
            obj.data.materials.append(randomizer.choice(shades))
            bind_cluster(obj, rig, bone)


def retarget(rig, source, name, alias):
    # Both Quaternius packs use the same hierarchy. Rotate each local delta
    # into the destination bone's rest axes while keeping its own proportions.
    original = bpy.data.actions[name]
    source.animation_data.action = original
    source.animation_data.action_slot = original.slots[0]
    mapping = []
    for bone in rig.pose.bones:
        base = source.pose.bones[bone.name]
        adjust = base.bone.matrix_local.to_quaternion().inverted() @ bone.bone.matrix_local.to_quaternion()
        mapping.append((bone, base, adjust))
        bone.rotation_mode = "QUATERNION"
    rig.animation_data_create()
    clip = bpy.data.actions.new(alias)
    rig.animation_data.action = clip
    last = math.ceil(original.frame_range[1])
    for frame in range(last + 1):
        bpy.context.scene.frame_set(frame)
        for bone, base, adjust in mapping:
            delta = base.matrix_basis
            bone.rotation_quaternion = adjust.inverted() @ delta.to_quaternion() @ adjust
            bone.keyframe_insert(data_path="rotation_quaternion", frame=frame, group=bone.name)
            if bone.name in {"root", "pelvis"}:
                bone.location = adjust.inverted() @ delta.to_translation()
                bone.keyframe_insert(data_path="location", frame=frame, group=bone.name)
    slot = rig.animation_data.action_slot
    rig.animation_data.action = None
    return clip, slot


def build(filename, path, is_husk, clips):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30
    source, reference_objects = imported(animations_path)
    # The glTF importer may put its actions into NLA. Use just the explicit
    # reference action being copied at any given time.
    for track in list(source.animation_data.nla_tracks):
        source.animation_data.nla_tracks.remove(track)
    rig, cast = imported(path)
    body = next(obj for obj in cast if obj.type == "MESH" and len(obj.data.vertices) > 3000)
    body_materials(body, is_husk)
    if is_husk:
        fungal_growth(rig)
    else:
        hair_rig, hair_objects = imported(hair_path)
        for obj in hair_objects:
            if obj.type == "MESH" and obj.parent == hair_rig:
                world = obj.matrix_world.copy()
                obj.parent = rig
                obj.matrix_world = world
                for modifier in obj.modifiers:
                    if modifier.type == "ARMATURE":
                        modifier.object = rig
        bpy.data.objects.remove(hair_rig, do_unlink=True)
    baked = [retarget(rig, source, name, alias) for name, alias in clips]
    for obj in reference_objects:
        if bpy.data.objects.get(obj.name):
            bpy.data.objects.remove(obj, do_unlink=True)
    for clip, slot in baked:
        track = rig.animation_data.nla_tracks.new()
        track.name = clip.name
        strip = track.strips.new(clip.name, 0, clip)
        strip.action_slot = slot
        track.mute = True
    for action in list(bpy.data.actions):
        if action not in [clip for clip, _slot in baked]:
            bpy.data.actions.remove(action)
    for image in bpy.data.images:
        if image.users > 0 and image.size[0] > 512 and image.source == "FILE":
            image.scale(512, 512)
            image.pack()
    for track in rig.animation_data.nla_tracks:
        track.mute = False
    bpy.context.scene.frame_set(0)
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / f"{filename}.blend"))
    bpy.ops.export_scene.gltf(filepath=str(OUTPUT / f"{filename}.glb"),
                             export_animation_mode="NLA_TRACKS",
                             export_anim_slide_to_zero=True)


build("olivia", female_path, False, [("Idle_Loop", "idle"), ("Idle_Talking_Loop", "talk")])
build("soil_husk", male_path, True, [("Crouch_Idle_Loop", "idle"), ("Walk_Loop", "walk"),
    ("Punch_Jab", "lunge"), ("Hit_Chest", "hit"), ("Death01", "fall")])

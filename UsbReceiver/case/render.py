"""Render preview.png from the STLs: blender -b --factory-startup -P render.py"""

from math import pi, radians
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
TOTAL = 7.96   # closed height, printed by build.py
BOARD_TOP = 3.25

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def material(name, rgb, rough=0.5, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n = m.node_tree.nodes["Principled BSDF"]
    n.inputs["Base Color"].default_value = (*rgb, 1)
    n.inputs["Roughness"].default_value = rough
    n.inputs["Metallic"].default_value = metal
    return m


WHITE = material("white", (0.86, 0.87, 0.9))
BLUE = material("blue", (0.02, 0.13, 0.83), 0.4)
PCB = material("pcb", (0.012, 0.014, 0.018), 0.4)
METAL = material("metal", (0.6, 0.62, 0.65), 0.3, 0.9)
GROUND = material("ground", (0.62, 0.7, 0.82), 0.9)


def place(obj, mat, at, turn, lift=0.0, flip=False):
    """flip puts the lid, stored in its print position, back on the case."""
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    pivot = bpy.data.objects.new("pivot", None)
    scene.collection.objects.link(pivot)
    pivot.location, pivot.rotation_euler = at, (0, 0, radians(turn))
    obj.parent = pivot
    if flip:
        obj.rotation_euler, obj.location = (pi, 0, 0), (0, 0, TOTAL + lift)
    else:
        obj.location.z += lift


def stl(name, *args, **kw):
    bpy.ops.wm.stl_import(filepath=str(HERE / f"deck-case-{name}.stl"))
    place(bpy.context.object, *args, **kw)


def slab(x0, x1, y0, y1, z0, z1, radius, *args, **kw):
    bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.object
    o.scale = (x1 - x0, y1 - y0, z1 - z0)
    bpy.ops.object.transform_apply(scale=True)
    o.location = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    bev = o.modifiers.new("bevel", "BEVEL")
    bev.width, bev.segments = radius, 6
    place(o, *args, **kw)


def base(at, turn):
    stl("base", WHITE, at, turn)
    stl("base-borders", BLUE, at, turn)
    stl("base-dou", BLUE, at, turn)


def lid(at, turn, lift=0.0):
    stl("lid", WHITE, at, turn, lift, flip=True)
    stl("lid-border", BLUE, at, turn, lift, flip=True)


closed, opened = ((8, -27, 0), -20), ((8, 27, 0), -20)
base(*closed)
lid(*closed)
base(*opened)
slab(-10.48, 10.48, -8.89, 8.89, 2.0, BOARD_TOP, 0.3, PCB, *opened, lift=6)
slab(-7.06, 3.55, -5.3, 6.3, BOARD_TOP, BOARD_TOP + 2, 0.2, METAL, *opened, lift=6)
slab(4.7, 12.01, -4.47, 4.47, BOARD_TOP, BOARD_TOP + 3.21, 1.1, METAL, *opened, lift=6)
slab(7.17, 9.97, 4.42, 7.02, BOARD_TOP, BOARD_TOP + 0.8, 0.1, METAL, *opened, lift=6)
lid(*opened, lift=14)

bpy.ops.mesh.primitive_plane_add(size=2000)
bpy.context.object.data.materials.append(GROUND)

for loc, power, size in (((60, -40, 90), 60000, 50), ((50, 70, 50), 20000, 60)):
    light = bpy.data.lights.new("area", "AREA")
    light.energy, light.size = power, size
    o = bpy.data.objects.new("area", light)
    scene.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (-Vector(loc)).to_track_quat("-Z", "Y").to_euler()

scene.world = bpy.data.worlds.new("world")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.7, 0.78, 0.9, 1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.45

cam = bpy.data.cameras.new("cam")
cam.lens = 52
o = bpy.data.objects.new("cam", cam)
scene.collection.objects.link(o)
o.location = (125, 0, 95)
o.rotation_euler = (Vector((0, 0, 9)) - o.location).to_track_quat("-Z", "Y").to_euler()
scene.camera = o

scene.render.engine = "CYCLES"
scene.cycles.samples = 64
scene.cycles.use_denoising = True
scene.view_settings.view_transform = "Standard"
scene.render.resolution_x, scene.render.resolution_y = 1400, 800
scene.render.filepath = str(HERE / "preview.png")
bpy.ops.render.render(write_still=True)

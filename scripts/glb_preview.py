"""Render a glTF/GLB model to PNGs from several angles around it.

Run by engine.core.model_preview:
    Blender --background --factory-startup --python glb_preview.py -- <model> <outdir> <views> <size>

Writes <outdir>/0.png .. <outdir>/<views-1>.png, front view first, and
prints "PREVIEW_VIEW <n>" as each one lands so Neovim can show the front
before the rest are done. Each file is rendered under a private name and
renamed into place, so a reader never sees half a PNG and two Neovims
rendering the same model cannot clobber each other. Uses Workbench with the
model's own textures: about a second per model.
"""

import math
import os
import sys

import bpy
from mathutils import Vector

model, outdir, views, size = sys.argv[sys.argv.index("--") + 1 :]
views, size = int(views), int(size)

bpy.ops.wm.read_factory_settings(use_empty=True)

def fail(message):
    # engine.core.media shows the text after this prefix to the user.
    print("PREVIEW_ERROR: " + message)
    sys.exit(1)


try:
    bpy.ops.import_scene.gltf(filepath=model)
except RuntimeError as err:
    fail(str(err).removeprefix("Error: ").strip())
scene = bpy.context.scene

points = [
    obj.matrix_world @ Vector(corner)
    for obj in scene.objects
    if obj.type in {"MESH", "CURVE", "SURFACE", "META", "FONT"}
    for corner in obj.bound_box
]
if not points:
    fail("the model has no geometry")

lo = Vector(min(p[i] for p in points) for i in range(3))
hi = Vector(max(p[i] for p in points) for i in range(3))
center = (lo + hi) / 2
radius = max((hi - lo).length / 2, 1e-6)

camera = bpy.data.objects.new("PreviewCamera", bpy.data.cameras.new("PreviewCamera"))
scene.collection.objects.link(camera)
scene.camera = camera
camera.data.clip_start = radius / 1000
camera.data.clip_end = radius * 100
# Back off until the bounding sphere fits the narrower field of view.
distance = radius / math.sin(camera.data.angle / 2) * 1.05

scene.render.engine = "BLENDER_WORKBENCH"
shading = scene.display.shading
shading.light = "STUDIO"
shading.color_type = "TEXTURE"
shading.show_cavity = True
shading.show_specular_highlight = True
scene.render.film_transparent = True  # lets the terminal background show
scene.render.resolution_x = scene.render.resolution_y = size
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"

elevation = math.radians(25)
for i in range(views):
    # glTF is Y-up; Blender's importer converts it to Z-up.
    azimuth = math.radians(-90 + 360 * i / views)  # view 0 looks at the front
    camera.location = center + distance * Vector(
        (
            math.cos(elevation) * math.cos(azimuth),
            math.cos(elevation) * math.sin(azimuth),
            math.sin(elevation),
        )
    )
    camera.rotation_euler = (center - camera.location).to_track_quat("-Z", "Y").to_euler()
    partial = f"{outdir}/.{i}.{os.getpid()}.png"
    scene.render.filepath = partial
    bpy.ops.render.render(write_still=True)
    os.replace(partial, f"{outdir}/{i}.png")
    print(f"PREVIEW_VIEW {i}", flush=True)

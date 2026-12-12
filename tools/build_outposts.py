"""Rebuild the four vertex-painted Cosmato outpost props in Blender 4.3.
Run from the root with blender --background --factory-startup --python tools/build_outposts.py.
The selected objects of the current file are never included in the exported GLB.
"""
from pathlib import Path
from math import cos, sin, tau

import bpy
import bmesh
from mathutils import Euler

base = Path(PROJECT_ROOT) if "PROJECT_ROOT" in globals() else Path(__file__).resolve().parents[1]
out = base / "assets/orbit/outposts.glb"
for old in list(bpy.context.selected_objects):
    old.select_set(False)
assets, vertices, faces, colours, smoothing = [], [], [], [], []
milk, navy, marine, sun, coral, glow = "faefd5", "233555", "1987a4", "ffbc53", "ff746c", "83fff3"


def lump(hexcolor, at, size, bevel=0, angle=(0, 0, 0)):
    # Coordinates are already expressed in the game camera frame.
    rgb = tuple((int(hexcolor[i:i+2], 16) / 255.0) ** 2.2 for i in [0, 2, 4]) + (1.0,)
    mesh = bmesh.new()
    if bevel:
        bmesh.ops.create_cube(mesh, size=1.)
    else:
        bmesh.ops.create_uvsphere(mesh, u_segments=12, v_segments=8, radius=.5)
    for vertex in mesh.verts:
        for index in range(3):
            vertex.co[index] *= size[index]
    if bevel:
        bmesh.ops.bevel(mesh, geom=[*mesh.verts, *mesh.edges], offset=min(bevel, min(size) * .44),
                        segments=2, affect="EDGES", profile=.55, clamp_overlap=True)
    mesh.verts.index_update()
    transform = Euler(angle, "XYZ").to_matrix()
    offset = len(vertices)
    for vertex in mesh.verts:
        p = transform @ vertex.co
        vertices.append((p.x + at[0], -p.z - at[2], p.y + at[1]))
        colours.append(rgb)
    for face in mesh.faces:
        faces.append([offset + vertex.index for vertex in face.verts])
        smoothing.append(not bevel or max(abs(i) for i in face.normal) < .99)
    mesh.free()


def finish(title):
    data = bpy.data.meshes.new(title)
    data.from_pydata(vertices, [], faces)
    data.update()
    palette = data.color_attributes.new(name="Glaze", type="FLOAT_COLOR", domain="POINT")
    for item, rgba in zip(palette.data, colours):
        item.color = rgba
    for polygon, smooth in zip(data.polygons, smoothing):
        polygon.use_smooth = smooth
    asset = bpy.data.objects.new(title, data)
    bpy.context.collection.objects.link(asset)
    assets.append(asset)
    for values in (vertices, faces, colours, smoothing):
        values.clear()


# The last automated postman, still sorting the lost parcels.
lump("e66743", (0, .03, 0), (3.4, 1.64, 1.72), .42)
lump(navy, (0, -.62, 0), (3.09, .58, 1.58), .235)
lump(milk, (0, .74, 0), (3.26, .32, 1.68), .14)
lump(navy, (0, 1.07, 0), (.83, .44, .68), .084)
for sign in [-1, 1]:
    lump(milk, (.24, .12, sign*.85), (1.66, .90, .12), .055)
    for half in [-1, 1]:
        lump("ef8048", (.24 + half*.39, .24, sign*.926), (.948, .085, .044), .022, (0, 0, half*.57))
    for x in [-1.12, 1.38]:
        lump(sun, (x, -.46, sign*.83), (.21, .22, .08), .023)
lump(navy, (1.61, .095, 0), (.30, .79, 1.34), .145)
for sign in [-1, 1]:
    lump(glow, (1.75, .12, sign*.31), (.09, .24, .16))
finish("Postman")

lump("db8858", (0, .40, 0), (.99, .79, .84), .085)
lump(sun, (0, .403, 0), (.19, .809, .854), .023)
lump("ffc578", (0, .411, 0), (1.012, .81, .12), .017)
lump(milk, (.309, .55, .424), (.29, .226, .016), .008)
for i in range(3):
    lump(navy, (.29, .602-i*.053, .435), (.201-i*.019, .025, .01), .004)
finish("Parcel")

# Stargazer ray, with lantern spots along both wings and a tapering tail.
lump("465392", (0, 0, 0), (1.55, .68, 2.76))
lump("a7fafa", (0, -.122, -.1), (1.28, .55, 2.42))
for side in [-1, 1]:
    for j in range(4):
        t = j / 4.
        x = side * (.68 + j*.44)
        lump("515cac" if j < 3 else "7588d6", (x, .20*t*t, -.12 + .5*t),
             (.92, .47-.24*t, 1.93-1.42*t), 0, (0, .18*side, (.18*t+.01)*side))
        lump(glow, (x, -.19+.21*t*t, -.53+.67*t), (.162, .086, .196))
    lump(sun, (side*.43, .04, -1.02), (.276, .277, .32))
    lump(navy, (side*.438, .048, -1.117), (.225, .219, .19))
    lump(milk, (side*.431, .089, -1.209), (.086, .085, .063))
    lump("454081", (side*.295, -.023, -1.372), (.264, .197, .766), 0, (.15, .16*side, 0))
for i in range(5):
    lump("5b64a3", (0, .1 - i*.02, 1.19+i*.29), (.23-i*.032, .21-i*.03, .61))
lump("f8a5ae", (0, .001, 2.59), (.16, .15, .30))
finish("Stargazer")

for branch in range(8):
    a = tau*branch/8
    for i in range(3):
        spread = .18+.27*i
        level = .37+.26*i+.134*cos(a*3)
        tint = [coral, "ff9862", "ffc88a"][i]
        lump(tint, (cos(a)*spread, level, sin(a)*spread), (.28, .78-.075*i, .27), 0,
             (.51*sin(a), 0, -.51*cos(a)))
    lump(glow, (.74*cos(a), level+.248, .74*sin(a)), (.22, .234, .22))
lump("824a99", (0, .14, 0), (1.1, .53, 1.22))
lump("bd76b6", (0, .76, 0), (.31, 1.38, .36))
lump(milk, (0, 1.48, 0), (.33, .40, .33))
finish("FanCoral")

for asset in assets:
    asset.select_set(True)
bpy.context.view_layer.objects.active = assets[0]
bpy.ops.export_scene.gltf(filepath=str(out), export_format="GLB", use_selection=True,
                          export_texcoords=False, export_normals=True, export_materials="NONE",
                          export_animations=False, export_yup=True, export_vertex_color="ACTIVE",
                          export_active_vertex_color_when_no_material=True, export_cameras=False)
print("COSMATO_OUTPOSTS_OK", [x.name for x in assets], out.stat().st_size)

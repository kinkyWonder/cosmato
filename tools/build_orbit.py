"""Rebuild the original soft-space ornaments. Use a fresh Blender 4.3 scene:
blender --background --factory-startup --python tools/build_orbit.py
Coordinates in this source follow Godot. Every ornament is a single static
vertex-painted mesh with no skin, collision, imported images or animation.
The live gameplay rigs remain the single source of articulated motion.
"""
from pathlib import Path
from math import cos, sin, tau
import bpy
import bmesh
from mathutils import Matrix

BASE = Path(PROJECT_ROOT) if "PROJECT_ROOT" in globals() else Path(__file__).resolve().parents[1]
OUT = BASE / "assets/orbit/orbit.glb"
OUT.parent.mkdir(exist_ok=True, parents=True)
for old in list(bpy.context.selected_objects):
    old.select_set(False)
created = []
points, faces, colors, smooth = [], [], [], []
ink, slate, blue, mist, brass = "202942", "384961", "6388a8", "cadeeb", "ed9d54"
ember, sky, mint, candy, pink, ice = "ffbe69", "91d9ff", "6becc8", "fa8caf", "ff8678", "d2fcff"


def lin(rgb):
    rgb = [int(rgb[i:i+2], 16) / 255 for i in [0, 2, 4]]
    return tuple(((v + .055) / 1.055) ** 2.4 if v > .04045 else v / 12.92 for v in rgb) + (1,)


def part(color, pos, size, bevel=0, angle=0, oval=False):
    bm = bmesh.new()
    if oval:
        bmesh.ops.create_uvsphere(bm, u_segments=12, v_segments=8, radius=.5)
    else:
        bmesh.ops.create_cube(bm, size=1.)
    for v in bm.verts:
        for i in range(3):
            v.co[i] *= size[i]
    if not oval and bevel:
        bmesh.ops.bevel(bm, geom=[*bm.verts, *bm.edges], offset=min(bevel, min(size) * .46),
                        segments=2, affect="EDGES", profile=.55, clamp_overlap=True)
    if angle:
        bmesh.ops.rotate(bm, verts=list(bm.verts), cent=(0., 0., 0.), matrix=Matrix.Rotation(angle, 3, 'Z'))
    offset = len(points)
    bm.verts.index_update()
    for v in bm.verts:
        points.append((v.co.x+pos[0], -v.co.z-pos[2], v.co.y+pos[1]))
        colors.append(lin(color))
    for f in bm.faces:
        faces.append([offset+v.index for v in f.verts])
        smooth.append(oval or (bevel > 0 and max(abs(i) for i in f.normal) < .99))
    bm.free()


def oval(color, pos, size, angle=0):
    part(color, pos, size, angle=angle, oval=True)


def finish(name):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points, [], faces)
    mesh.update()
    for f, sm in zip(mesh.polygons, smooth):
        f.use_smooth = sm
    palette = mesh.color_attributes.new(name="Paint", type="FLOAT_COLOR", domain="POINT")
    for item, rgba in zip(palette.data, colors):
        item.color = rgba
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    created.append(obj)
    points.clear()
    faces.clear()
    colors.clear()
    smooth.clear()


# Ceramic fins, copper pinstripes and one luminous vent per kit family.
# The same six accents recur on the locker cards and each model's tail.
for title, accent, width, mid, front, rear, height, tail in [
        ("Comet", sky, .113, .010, -.319, -.026, .068, .143),
        ("Orion", ember, .059, -.004, -.463, -.139, .051, None),
        ("Halo", mint, .096, .014, -.194, -.028, .077, .035),
        ("Pico", candy, .068, .039, -.209, -.026, .048, .004),
        ("Vega", "c6a4ff", .108, .010, -.235, -.014, .062, .103),
        ("Lyra", pink, .095, .014, -.094, .018, .073, .035)]:
    length = rear - front
    z = (rear + front) * .5
    for side in (-1, 1):
        x = side * (width*.5 + .003)
        part(slate, (x, mid, z), (.014, height, length), .006)
        part(blue, (x+side*.005, mid+.008, z), (.011, height*.58, length*.92), .004)
        part(ink, (x+side*.01, mid+.005, z), (.009, height*.32, length*.80), .004)
        part(accent, (x+side*.014, mid+.005, z+.09*length), (.003, .005, length*.48), .001)
        for i in range(2):
            part(brass, (x+side*.013, mid+.005, z+(-.31+i*.064)*length), (.005, .012, length*.043), .001)
        oval(mist, (x+side*.012, mid-.010, z+.40*length), (.004, .005, .005))
    if tail:
        w = min(.086, width*.92)
        part(ink, (0, mid+.002, tail), (w, height*.84, .017), .007)
        part(slate, (0, mid+.003, tail+.008), (w*.83, height*.64, .011), .005)
        part(brass, (0, mid+.003, tail+.014), (w*.60, .011, .005), .002)
        part(accent, (0, mid+.003, tail+.016), (w*.44, .005, .004), .001)
    if title in ("Halo", "Lyra"):
        z1 = -.365 if title == "Halo" else -.195
        part(ink, (0, .009, z1), (.097, .099, .032), .014)
        part(brass, (0, .009, z1+.014), (.101, .102, .011), .005)
        part(accent, (0, .009, z1-.006), (.103, .104, .006), .002)
    finish(title)

# Short opaque presentation shell for the near-camera view only.
# Covers the opening left by hiding the intersecting long world mesh.
part(ink, (0, -.007, .019), (.067, .109, .226), .018)
part(slate, (0, -.010, .094), (.084, .106, .114), .021)
part(blue, (0, -.008, .139), (.071, .095, .039), .014)
part(ink, (0, -.008, .151), (.064, .084, .024), .009)
part(slate, (0, -.015, .160), (.055, .061, .016), .007)
for side in [-1, 1]:
    part(brass, (.011*side, .010, .167), (.026, .006, .005), .002, .32*side)
    part(sky, (.010*side, .003, .168), (.023, .004, .005), .001, .32*side)
    part(brass, (.038*side, -.003, .117), (.009, .055, .014), .004)
finish("EyeCup")

# An expressive glass face, headset hinges and a stitched mission badge.
oval("354467", (0, .165, -.136), (.398, .329, .232))
oval("101d38", (0, .166, -.148), (.381, .305, .229))
for side in (-1, 1):
    oval(slate, (side*.207, .155, -.01), (.082, .171, .127))
    oval(brass, (side*.227, .154, -.026), (.055, .123, .104))
    oval(mist, (side*.24, .154, -.029), (.035, .083, .076))
    oval(pink, (side*.108, .119, -.235), (.036, .015, .012), -side*.29)
    oval("7088ad", (side*.096, .259, -.213), (.031, .012, .012), -side*.36)
oval("a0c2e9", (-.049, .280, -.224), (.064, .014, .010), .19)
finish("Helmet")

for side in (-1, 1):
    oval(sky, (side*.059, 0, -.256), (.039, .082, .02))
    oval(ice, (side*.059, .007, -.260), (.036, .069, .02))
finish("Blink")

part(ink, (0, .322, -.217), (.160, .100, .037), .015)
part(blue, (0, .322, -.239), (.145, .087, .016), .007)
part(slate, (0, .322, -.246), (.132, .073, .014), .005)
for side in (-1, 1):
    part(ember, (side*.013, .323, -.256), (.049, .012, .01), .004, -side*.84)
    part(mist, (side*.047, .313, -.254), (.015, .021, .01), .004)
oval(mint, (0, .307, -.255), (.013, .013, .008))
finish("Patch")

for side in (-1, 1):
    oval("eb8896", (side*.141, .076, -.153), (.069, .026, .044), -.23*side)
    oval("e6fdff", (side*.094-.009, .154, -.233), (.032, .046, .022))
    oval("bcf5ff", (side*.106+.011, .137, -.229), (.013, .016, .011))
    oval("f3dfa9", (side*.171, .17, -.121), (.013, .012, .026))
    oval(ink, (side*.013, .07, -.197), (.034, .012, .015), .25*side)
finish("Dimples")
oval(slate, (0, .48, .00), (.414, .095, .347))
oval(brass, (0, .50, .00), (.417, .061, .353))
oval(ink, (0, .470, -.169), (.118, .096, .046))
oval(mint, (0, .470, -.183), (.084, .069, .046))
finish("Scarf")

# Sharply faceted legacy flowers/crystals become milk-glass and soft leaves.
for n in range(8):
    a = tau*n/8
    for shift, scale, h, shade in [(0, .29, .38, "397c78"), (.37, .22, .62, "6ec99b")]:
        pos = (cos(a+shift)*scale, h, sin(a+shift)*scale)
        oval(shade, pos, (.225, .70, .225), -.63*cos(a+shift))
for n in range(6):
    a = tau*n/6
    oval(candy if n%2 else "ed6e7c", (cos(a)*.16, .86, sin(a)*.16), (.235, .305, .223), -.47*cos(a))
oval(ember, (0, .967, 0), (.203, .253, .208))
finish("Buds")
for x,y,z,w,h,ang,col in [(0,.52,0,.39,1.10,-.13,"4666aa"),(-.25,.25,-.12,.24,.63,.36,"5379c4"),
                           (.18,.27,.15,.25,.71,-.31,"7c89d6"),(.11,.20,-.26,.24,.51,-.22,"597ece")]:
    part(col, (x,y,z), (w,h,w), .087, ang)
    part("96dcfb", (x-sin(ang)*h*.39,y+cos(ang)*h*.39,z), (w*1.012,h*.23,w*1.012), .063,ang)
finish("Prism")

for o in created:
    o.select_set(True)
bpy.context.view_layer.objects.active = created[0]
bpy.ops.export_scene.gltf(filepath=str(OUT), export_format="GLB", use_selection=True,
                          export_texcoords=False, export_normals=True, export_materials="NONE",
                          export_animations=False, export_yup=True, export_vertex_color="ACTIVE",
                          export_active_vertex_color_when_no_material=True, export_cameras=False)
print("COSMATO_ORBIT_OK", len(created), "meshes", OUT.stat().st_size, "bytes")

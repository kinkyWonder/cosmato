"""Original Solar Drift art. Blender 4.3+, via Blender MCP or -b -P.

No downloads and no changes to the user's scene: only objects made here are
selected for export. The generated GLBs and textures ship with the game.
"""
from pathlib import Path
import math
import random

import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(PROJECT_ROOT) if 'PROJECT_ROOT' in globals() else Path(__file__).resolve().parents[2]
ART = ROOT / "assets" / "drift"
ART.mkdir(parents=True, exist_ok=True)
rng = random.Random(217)
tau = math.tau


def bake(name, signal):
    dim = signal.shape[0]
    image = bpy.data.images.new(name, width=dim, height=dim, alpha=False, float_buffer=True)
    pixels = np.ones((dim, dim, 4), dtype=np.float32)
    pixels[:, :, :3] = np.clip(signal, 0.02, 1)[:, :, None]
    image.pixels.foreach_set(pixels.reshape(-1))
    image.filepath_raw = str(ART / (name + ".png"))
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)


def textures():
    # Tileable low contrast plates: baked bevels, docking screws and inlay.
    y,x = np.mgrid[0:256,0:256]
    a,b = np.minimum(x,255-x), np.minimum(y,255-y)
    seam = np.minimum(np.minimum(a,b), (a+b-18)*.707)
    grain = np.random.default_rng(39).normal(0,.009,x.shape)
    value = .83 + grain + .015*np.sin(tau*x/16)
    value = np.where(seam<=1,.14,np.where(seam<=3,.45,np.where(seam<=5,1.0,value)))
    value = np.where((seam==10)&(a+b>48),.60,value)
    screw = np.hypot(a-22,b-22)
    value = np.where(screw<3,.35,np.where(screw<4.2,.96,value))
    value = np.where((a>76)&(b>23)&(b<34) & ((a+2*b)%14<7),.55,value)
    value = np.where((a>54)&(a<69)&(b>92)&(b<96),.48,value)
    bake("deck",value)
    # Periodic mineral veins and a little striation. No runtime noise shader.
    sx=x+4*np.sin(y*tau/64)+2*np.cos(x*tau/32+y*tau/128)
    sy=y+5*np.sin(x*tau/128)+2*np.cos(y*tau/32)
    samples=[]
    for i in range(34):
        dx=(sx-rng.randrange(256)+128)%256-128
        dy=(sy-rng.randrange(256)+128)%256-128
        samples.append(dx*dx+dy*dy)
    d=np.sqrt(np.partition(samples,1,axis=0)[:2])
    vein=d[1]-d[0]
    rock=.67+grain*2.7+.036*np.sin((x+y*2)*tau/32)+.068*np.sin(sx*tau/128+sy*tau/64)
    bake("basalt",np.where(vein<.88,.18,np.where(vein<2.1,.90,rock)))


def rgb(code):
    return tuple((int(code[i:i+2],16)/255)**2.2 for i in (0,2,4))+(1,)


def point(p):
    # Compose in Godot's coordinate system (Y up, camera toward -Z).
    return Vector((p[0],-p[2],p[1]))


class Mesh:
    def __init__(self):
        self.verts=[]
        self.faces=[]
        self.colors=[]

    def face(self,points,color):
        self.faces.append(tuple(range(len(self.verts),len(self.verts)+len(points))))
        self.verts.extend(point(v) for v in points)
        self.colors.append(rgb(color))

    def band(self, base, top, colors, caps=False):
        for i,p in enumerate(base):
            n=(i+1)%len(base)
            self.face([p,base[n],top[n],top[i]],colors[i%len(colors)])
        if caps:
            self.face(base[::-1],colors[0])
            self.face(top,colors[-1])

    def lathe(self,rows,colors,segments=12):
        def loop(z,r,y):
            return [(r*math.cos(tau*n/segments),y+r*math.sin(tau*n/segments),z) for n in range(segments)]
        for idx,(a,b) in enumerate(zip(rows,rows[1:])):
            self.band(loop(*a),loop(*b),[colors[idx%len(colors)]])

    def block(self,center,size,color,bevel=.007):
        x,y,z=center
        w,h,l=(n*.5 for n in size)
        r=min(w*.7,h*.7,bevel)
        def row(at):
            return [(x+dx,y+dy,z+at) for dx,dy in
                    [(-w+r,-h),(w-r,-h),(w,-h+r),(w,h-r),(w-r,h),(-w+r,h),(-w,h-r),(-w,-h+r)]]
        self.band(row(-l),row(l),[color],True)

    def finish(self,name,at=(0,0,0),glow=0):
        mesh=bpy.data.meshes.new(name)
        mesh.from_pydata(self.verts,[],self.faces)
        mesh.update()
        attr=mesh.color_attributes.new(name="Tint",type="FLOAT_COLOR",domain="CORNER")
        for poly,color in zip(mesh.polygons,self.colors):
            for i in poly.loop_indices:
                attr.data[i].color=color
        mat=bpy.data.materials.new(name+"Paint")
        mat.use_nodes=True
        nodes=mat.node_tree.nodes
        lit=nodes.get("Principled BSDF")
        lit.inputs['Roughness'].default_value=.57
        color=nodes.new("ShaderNodeVertexColor")
        color.layer_name="Tint"
        mat.node_tree.links.new(color.outputs["Color"],lit.inputs["Base Color"])
        if glow:
            lit.inputs["Emission Color"].default_value=rgb(glow)
            lit.inputs["Emission Strength"].default_value=.72
        mesh.materials.append(mat)
        obj=bpy.data.objects.new(name,mesh)
        bpy.context.collection.objects.link(obj)
        obj.location=point(at)
        return obj


def export(name,objs):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active=objs[0]
    result=bpy.ops.export_scene.gltf(filepath=str(ART/(name+".glb")),export_format="GLB",
            use_selection=True,export_yup=True,export_animations=False,export_texcoords=False)
    assert 'FINISHED' in result
    for obj in objs:
        bpy.data.objects.remove(obj,do_unlink=True)


def flora():
    m=Mesh()
    for i in range(22):
        a=i*2.39996
        direction=Vector((math.cos(a),0,math.sin(a)))
        right=Vector((-math.sin(a),0,math.cos(a)))
        reach=.78-i*.026
        height=.36+i*.041+rng.random()*.15
        colors=["12695c","1e8061","47a663","94cf62","d6e65c"]
        def leaf(s,span):
            return direction*(.12+reach*s)+right*span+Vector((0,height*(math.sin(s*1.95)-.18*s),0))
        for seg in range(4):
            t=seg/4
            p=leaf(t,0)
            q=leaf(t+.25,0)
            for side in (-1,1):
                u=leaf(t,math.sin(math.pi*t)*side*.135)-Vector((0,.027,0))
                v=leaf(t+.25,math.sin(math.pi*(t+.25))*side*.135)-Vector((0,.027,0))
                face=[p,q,v,u]
                if side>0:
                    face.reverse()
                m.face(face,colors[seg+(1 if side==1 else 0)])
                m.face(face[::-1],colors[max(0,seg-1)])
    for i in range(9):
        a=i*tau/9
        dx,dz=math.cos(a),math.sin(a)
        def p(s,width,y):return (s*dx-width*dz,y,s*dz+width*dx)
        petals=[p(.03,0,.92),p(.21,-.12,1.24),p(.49,0,1.33),p(.21,.12,1.24)]
        m.face(petals[::-1],"ff9464" if i%2 else "ff5075")
        m.face(petals,"db4c71")
    export("bloom",[m.finish("Bloom")])


def mineral():
    m=Mesh()
    for i in range(8):
        a=tau*i/7
        r=.45 if i else 0
        h=1.84 if not i else .55+rng.random()*.75
        spread=.42 if i==0 else .19
        def loop(y,width):
            return [((r+y*.19)*math.cos(a)+width*math.cos(tau*n/5),y,
                     (r+y*.19)*math.sin(a)-width*math.sin(tau*n/5)) for n in range(5)]
        m.band(loop(-.12,spread),loop(h*.77,.81*spread),["24447c","477dc8","3069a4","285291","6bc5cc"])
        m.band(loop(h*.77,.81*spread),loop(h,.01),["9bf2df","55b9ee","afefff","67c6eb","eedcff"],True)
    export("spire",[m.finish("Spire",glow="0a1839")])


def pulse(large):
    # Two completely fictional props: corkscrew rotor and paired flying fins.
    blue="64fce5" if large else "ffc153"
    edge="146f77" if large else "ad506a"
    body=Mesh()
    body.block((0,-.055,-.019),(.043,.13,.066),"203149")
    body.block((0,.017,-.09),(.084,.086,.23),"213449")
    body.block((0,.02,-.085),(.089,.035,.16),"e6e8df")
    body.block((0,.018,.024),(.077,.061,.014),edge)
    body.block((0,.023,.032),(.050,.012,.004),blue)
    for sign in (-1,1):
        for j in range(3):
            body.block((sign*.045,.028,-.079-j*.021),(.003,.01,.012),blue)
    rotor=Mesh()
    if large:
        body.lathe([(-.4,.022,.021),(-.376,.043,.021),(-.22,.037,.021),(-.18,.046,.021)],
                   [edge,"192947","b1bdc6"])
        body.block((0,-.016,-.21),(.063,.048,.155),"e0e9e9")
        for z in [-.232,-.324,-.395]:
            body.lathe([(z,.043,.021),(z+.006,.043,.021)],[blue])
        for strand in range(3):
            def ring(t):
                a=t*3.55+strand*tau/3
                return [(math.cos(a)*(r)-math.sin(a)*s,math.sin(a)*r+math.cos(a)*s,-.165*t)
                        for r,s in [(.045,-.012),(.045,.012),(.060,.012),(.060,-.012)]]
            for j in range(9):
                rotor.band(ring(j/9),ring((j+1)/9),[edge,blue,"9cbacb",blue])
        rotor_at=(0,.021,-.212)
    else:
        body.block((0,-.005,-.19),(.036,.039,.096),"321f46")
        body.block((0,.014,-.226),(.022,.031,.042),blue)
        for side in [-1,1]:
            rotor.block((side*.05,0,-.016),(.025,.037,.153),"813c68")
            rotor.block((side*.05,.019,-.026),(.017,.006,.132),blue)
            rotor.block((side*.05,.003,-.095),(.015,.021,.015),"f6d5aa")
        rotor_at=(0,.018,-.158)
    cell=Mesh()
    cell.block((0,0,0),(.054,.058,.06),edge)
    cell.block((0,-.025,0),(.059,.021,.065),blue)
    cell.block((0,-.034,0),(.062,.015,.069),"25314b")
    export("helix" if large else "wisp",[body.finish("Housing"),rotor.finish("Slide",rotor_at,glow="04312e" if large else "481831"),
            cell.finish("Magazine",(0,-.108,-.022))])


textures()
flora()
mineral()
pulse(True)
pulse(False)
print("DRIFT_ART_OK",sorted(p.name for p in ART.iterdir() if p.suffix in {".glb",".png"}))

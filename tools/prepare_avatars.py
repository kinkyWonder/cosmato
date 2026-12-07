#!/usr/bin/env python3
"""Build mobile-ready GLBs from the two supplied rigged source files.

Only preview texture resolution/tangents/normal maps and mesh grouping change.
Skin joints, inverse bind matrices, material IDs, UVs and authored tracks survive.
Each original triangle stays exactly once, assigned to the strongest body segment
across its vertices so room limb visibility still works with a skinned model.
"""
import argparse
import copy
import hashlib
import io
import json
from pathlib import Path
import struct

from PIL import Image
import numpy as np

PARTS = {"Root": 0, "Hips": 0, "Spine": 1, "Chest": 1, "UpperChest": 1,
         "Neck": 1, "Head": 2, "LeftShoulder": 1, "RightShoulder": 1}
for side, arm, leg in (("Left", 3, 9), ("Right", 6, 12)):
    PARTS.update({side+"UpperArm": arm, side+"LowerArm": arm+1, side+"Hand": arm+2,
                  side+"UpperLeg": leg, side+"LowerLeg": leg+1, side+"Foot": leg+2,
                  side+"Toes": leg+2})
LAYOUTS = {"SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4,"MAT4":16}
COMPONENTS = {5121:"u1",5123:"<u2",5125:"<u4",5126:"<f4"}


def read_glb(path):
    raw = path.read_bytes()
    magic, version, n = struct.unpack_from("<4sII", raw)
    assert (magic, version, n) == (b"glTF", 2, len(raw))
    size, tag = struct.unpack_from("<I4s", raw, 12)
    assert tag == b"JSON"
    js = json.loads(raw[20:20+size])
    bsize, btag = struct.unpack_from("<I4s", raw, 20+size)
    assert btag == b"BIN\0" and bsize == len(raw)-(28+size)
    return js, raw[28+size:]


def encode(source, output):
    old, data = read_glb(source)
    model = copy.deepcopy(old)
    model["bufferViews"] = []
    model["accessors"] = []
    blob = bytearray()

    def view_bytes(view_id):
        v = old["bufferViews"][view_id]
        b = v.get("byteOffset", 0)
        return data[b:b+v["byteLength"]]

    def read_accessor(idx):
        a = old["accessors"][idx]
        v = old["bufferViews"][a["bufferView"]]
        dtype = np.dtype(COMPONENTS[a["componentType"]])
        cols = LAYOUTS[a["type"]]
        off = v.get("byteOffset", 0)+a.get("byteOffset",0)
        return np.ndarray((a["count"],cols), dtype=dtype, buffer=data,offset=off,
                          strides=(v.get("byteStride",cols*dtype.itemsize),dtype.itemsize))

    def view(raw, target=None):
        blob.extend(b"\0" * ((-len(blob))%4))
        v = {"buffer":0, "byteOffset":len(blob), "byteLength":len(raw)}
        if target:
            v["target"] = target
        blob.extend(raw)
        model["bufferViews"].append(v)
        return len(model["bufferViews"])-1

    def attribute(values, component, dtype, target=None, bounds=False):
        a = {"bufferView":view(values.tobytes(),target), "componentType":component, "type":dtype,
             "count":len(values)}
        if bounds:
            a.update(min=values.min(axis=0).tolist(),max=values.max(axis=0).tolist())
        model["accessors"].append(a)
        return len(model["accessors"])-1

    def reused(idx):
        a=old["accessors"][idx]
        return attribute(read_accessor(idx),a["componentType"],a["type"],bounds="min" in a)

    assert len(old["skins"]) == len(old["meshes"]) == 1
    skin = model["skins"][0]
    skin["inverseBindMatrices"] = reused(skin["inverseBindMatrices"])
    remapped = {}
    for anim in model["animations"]:
        for sampler in anim["samplers"]:
            for name in ("input", "output"):
                old_id = sampler[name]
                if old_id not in remapped:
                    remapped[old_id] = reused(old_id)
                sampler[name] = remapped[old_id]

    images = []
    textures = []
    for mat in model["materials"]:
        mat.pop("normalTexture",None)
        tex = mat.get("pbrMetallicRoughness",{}).get("baseColorTexture")
        if not tex:
            continue
        texture = copy.deepcopy(old["textures"][tex["index"]])
        meta = old["images"][texture["source"]]
        img = Image.open(io.BytesIO(view_bytes(meta["bufferView"]))).convert("RGB")
        img.thumbnail((256,256),Image.Resampling.LANCZOS)
        buf=io.BytesIO()
        img.save(buf,format="PNG",optimize=True)
        images.append({"name":meta.get("name",""),"mimeType":"image/png","bufferView":view(buf.getvalue())})
        texture["source"] = len(images)-1
        tex["index"] = len(textures)
        textures.append(texture)
    model["images"] = images
    model["textures"] = textures

    bone_to_part=np.array([PARTS[old["nodes"][idx]["name"]] for idx in skin["joints"]])
    split=[[] for _ in range(15)]
    original_triangles=0
    kept_triangles=0
    for prim in old["meshes"][0]["primitives"]:
        fields={}
        for name,idx in prim["attributes"].items():
            if name=="TANGENT":
                continue
            fields[name]=(old["accessors"][idx],read_accessor(idx))
        triangles=read_accessor(prim["indices"]).reshape(-1,3)
        original_triangles+=len(triangles)
        joints=fields["JOINTS_0"][1][triangles]
        weights=fields["WEIGHTS_0"][1][triangles]
        mapped=bone_to_part[joints]
        influence=np.stack([((mapped==i)*weights).sum(axis=(1,2)) for i in range(15)],axis=1)
        assignment=influence.argmax(axis=1)
        for part in range(15):
            indices=triangles[assignment==part].reshape(-1)
            if not len(indices):
                continue
            # Keep exact original float values after eliminating identical GLTF vertices.
            vertices=np.concatenate([np.ascontiguousarray(v[indices]).view("u1").reshape(len(indices),-1)
                                     for _,v in fields.values()],axis=1)
            _,first,mapping=np.unique(vertices,return_index=True,return_inverse=True,axis=0)
            unique=indices[first]
            assert len(unique)<65536
            attrs={name:attribute(vals[unique],spec["componentType"],spec["type"],34962,name=="POSITION")
                   for name,(spec,vals) in fields.items()}
            out_indices=attribute(mapping.astype("<u2"),5123,"SCALAR",34963)
            split[part].append({"attributes":attrs,"indices":out_indices,"material":prim["material"],"mode":4})
            kept_triangles+=len(indices)//3
    assert kept_triangles==original_triangles
    body_idx = next(i for i,n in enumerate(old["nodes"]) if n.get("mesh")==0 and n.get("skin")==0)
    root = model["nodes"][model["scenes"][0]["nodes"][0]]
    root["children"].remove(body_idx)
    model["nodes"][body_idx]={"name":"RetiredBody"}
    model["meshes"]=[]
    for part,primitives in enumerate(split):
        if not primitives:
            continue
        name="Part%02d"%part
        model["meshes"].append({"name":name,"primitives":primitives})
        root["children"].append(len(model["nodes"]))
        model["nodes"].append({"name":name,"mesh":len(model["meshes"])-1,"skin":0})
    blob.extend(b"\0"*((-len(blob))%4))
    model["buffers"]=[{"byteLength":len(blob)}]
    js=json.dumps(model,separators=(",",":"),ensure_ascii=True).encode()
    js+=b" "*((-len(js))%4)
    output.write_bytes(struct.pack("<4sIII4s",b"glTF",2,28+len(js)+len(blob),len(js),b"JSON")+
                       js+struct.pack("<I4s",len(blob),b"BIN\0")+blob)
    print(f"{source.name}: {source.stat().st_size} -> {output.stat().st_size} bytes, "
          f"{kept_triangles} triangles / {len(model['meshes'])} parts")
    print(" source", hashlib.sha256(source.read_bytes()).hexdigest())
    print(" output", hashlib.sha256(output.read_bytes()).hexdigest())


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("source_dir",type=Path)
    p.add_argument("output_dir",type=Path)
    args=p.parse_args()
    args.output_dir.mkdir(parents=True,exist_ok=True)
    for name in ("Astronaut","Alien"):
        encode(args.source_dir/f"Cosmato-{name}.glb",args.output_dir/f"Cosmato-{name}.glb")

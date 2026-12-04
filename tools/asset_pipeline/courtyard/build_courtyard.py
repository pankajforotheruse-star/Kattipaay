"""Original courtyard geometry with verified CC0 photographic materials."""
import bpy
import math
import json
import pathlib
import sys
import numpy as np
from mathutils import Vector

out = pathlib.Path(sys.argv[sys.argv.index("--")+1]).resolve()
out.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
scene.unit_settings.system="METRIC"
rng=np.random.default_rng(4137)
colliders=[]
groups={}
scans=pathlib.Path(sys.argv[sys.argv.index("--")+2]).resolve()
scan_by_style={"soil":"dirt","plaster":"plastered_wall","wood":"fine_grained_wood"}
if not (scans/"material-provenance.json").is_file():
    raise RuntimeError("Photographic material provenance missing")

# Use actual photographed surface detail on major surfaces. Material variants
# are baked to texture pixels, so glTF imports the same appearance in Godot.
def periodic_noise(n, freq):
    grid=rng.normal(0,1,(freq,freq))
    x=np.arange(n)*freq/n
    i=np.floor(x).astype(int); f=x-i
    t=f*f*(3-2*f)
    a=grid[i[:,None]%freq,i[None,:]%freq]
    b=grid[i[:,None]%freq,(i[None,:]+1)%freq]
    c=grid[(i[:,None]+1)%freq,i[None,:]%freq]
    d=grid[(i[:,None]+1)%freq,(i[None,:]+1)%freq]
    return (a*(1-t[None,:])+b*t[None,:])*(1-t[:,None])+(c*(1-t[None,:])+d*t[None,:])*t[:,None]

def image_from_pixels(name,rgb):
    h,w,_=rgb.shape
    image=bpy.data.images.new(name,width=w,height=h,alpha=False)
    pixels=np.concatenate([np.clip(rgb,.008,.94),np.ones((h,w,1))],axis=2).astype(np.float32)
    image.pixels.foreach_set(pixels.reshape(-1))
    image.filepath_raw=str(out/(name.replace(" ","_")+".png"))
    image.file_format="PNG"
    image.save()
    image.pack()
    return image

def material(name,color,roughness,style):
    mat=bpy.data.materials.new(name)
    mat.use_nodes=True
    mat.diffuse_color=(*color,1)
    nodes=mat.node_tree.nodes
    bsdf=nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value=roughness
    if style in scan_by_style:
        asset=scan_by_style[style]
        original=bpy.data.images.load(str(scans/(asset+"-diffuse.jpg")),check_existing=True)
        w,h=original.size
        pixels=np.empty(w*h*4,dtype=np.float32)
        original.pixels.foreach_get(pixels)
        rgb=pixels.reshape(h,w,4)[:,:,:3].copy()
        # Modest tint rather than repainting high frequency photographic detail.
        tint=np.array(color,dtype=np.float32)
        tint=tint/max(float(tint.max()),.001)
        rgb=rgb*(.62+.38*tint[None,None,:])
        # Larger, naturally varying repeat scale; tone down contrast for chalk readability.
        mean=rgb.mean(axis=(0,1),keepdims=True)
        rgb=mean+(rgb-mean)*(.68 if style=="plaster" else .85)
        if style=="plaster":
            rgb*=1.12
        image=image_from_pixels(name+" Albedo",rgb)
        normal=bpy.data.images.load(str(scans/(asset+"-normal.jpg")),check_existing=True)
        normal.colorspace_settings.name="Non-Color"
        normal.pack()
        ntex=nodes.new("ShaderNodeTexImage"); ntex.image=normal
        nmap=nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value=.65 if style=="soil" else .45
        mat.node_tree.links.new(ntex.outputs["Color"],nmap.inputs["Color"])
        mat.node_tree.links.new(nmap.outputs["Normal"],bsdf.inputs["Normal"])
        rough=bpy.data.images.load(str(scans/(asset+"-roughness.jpg")),check_existing=True)
        rough.colorspace_settings.name="Non-Color"
        rough.pack()
        rtex=nodes.new("ShaderNodeTexImage");rtex.image=rough
        mat.node_tree.links.new(rtex.outputs["Color"],bsdf.inputs["Roughness"])
    else:
        n=512
        y,x=np.mgrid[0:n,0:n]/n
        # Random smooth periodic noise replaces coherent sinusoidal cross-hatching.
        noise=sum(a*periodic_noise(n,f) for f,a in [(3,.027),(7,.018),(17,.012),(43,.009),(103,.006)])
        noise+=rng.normal(0,.006,(n,n))
        if style=="brick":
            row=np.floor(y*8)
            u=(x*4+.5*(row%2))%1
            v=(y*8)%1
            mortar=(u<.04)|(v<.07)
            noise+=np.where(mortar,.11,-.012)
        elif style=="woven":
            noise+=.022*np.sin(2*np.pi*40*x)*np.sin(2*np.pi*40*y)
        image=image_from_pixels(name+" Albedo",np.array(color)[None,None,:]+noise[:,:,None])
    tex=nodes.new("ShaderNodeTexImage")
    tex.image=image
    tex.extension="REPEAT"
    mat.node_tree.links.new(tex.outputs["Color"],bsdf.inputs["Base Color"])
    return mat

m={
 "soil":material("Compacted ochre earth",(.46,.35,.24),.96,"soil"),
 "plaster":material("Limewashed warm plaster",(.70,.59,.43),.91,"plaster"),
 "ochre":material("Ochre clay plaster",(.60,.43,.27),.94,"plaster"),
 "brick":material("Fired brick plinth",(.43,.23,.14),.91,"brick"),
 "stone":material("Sandstone paving",(.47,.43,.36),.94,"stone"),
 "roof":material("Terracotta tiles",(.43,.19,.105),.87,"roof"),
 "wood":material("Weathered timber",(.26,.17,.10),.82,"wood"),
 "blue":material("Faded indigo shutters",(.14,.28,.30),.81,"wood"),
 "clay":material("Earthenware",(.54,.27,.15),.88,"clay"),
 "rope":material("Woven jute",(.58,.47,.29),.98,"woven"),
 "leaf":material("Dusty olive leaves",(.23,.33,.15),.92,"leaf"),
}
def xyz(x,h,z): return (x,-z,h)
def dim(w,h,d): return (w,d,h)

def collect(obj, key):
    groups.setdefault(key,[]).append(obj)
    return obj

def box(name, at, size, key, bevel=.025, solid=False, yaw=0.0, tiling=1.0):
    bpy.ops.mesh.primitive_cube_add(size=1,location=xyz(*at))
    obj=bpy.context.object
    obj.name=name
    obj.dimensions=dim(*size)
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    obj.rotation_euler.z=yaw
    # Face-local projected UVs in metre units, including large surfaces.
    uv=obj.data.uv_layers.active.data
    for polygon in obj.data.polygons:
        axis=max(range(3),key=lambda k:abs(polygon.normal[k]))
        axes=tuple(i for i in range(3) if i!=axis)
        for i in polygon.loop_indices:
            p=obj.data.vertices[obj.data.loops[i].vertex_index].co
            scale={"soil":.34,"plaster":.38,"ochre":.38,"wood":.60,"blue":.60,"brick":.46}.get(key,1.0)
            uv[i].uv=((p[axes[0]]+obj.location[axes[0]])*tiling*scale,(p[axes[1]]+obj.location[axes[1]])*tiling*scale)
    if bevel>0:
        mod=obj.modifiers.new("Rounded joinery","BEVEL")
        mod.width=min(bevel,min(size)*.25)
        mod.segments=2
        bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.materials.append(m[key])
    if solid:
        colliders.append({"name":name,"center":list(at),"size":list(size),"yaw":yaw})
    return collect(obj,key)

def mesh_object(name, verts, faces, key, uv_scale=1):
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata([xyz(*v) for v in verts],[],faces)
    mesh.update()
    obj=bpy.data.objects.new(name,mesh)
    scene.collection.objects.link(obj)
    layer=mesh.uv_layers.new(name="UVMap")
    for p in mesh.polygons:
        axis=max(range(3),key=lambda k:abs(p.normal[k]))
        axes=tuple(i for i in range(3) if i!=axis)
        for i in p.loop_indices:
            v=mesh.vertices[mesh.loops[i].vertex_index].co
            layer.data[i].uv=(v[axes[0]]*uv_scale*.6,v[axes[1]]*uv_scale*.6)
    obj.data.materials.append(m[key])
    return collect(obj,key)

def roof(cx,cz,w,d,eave):
    # Gable runs along X. Each face has actual curved tile channels and courses.
    width=w+.66
    half=d/2+.38
    rise=.88
    verts=[]; faces=[]
    for side in (-1,1):
        for row in range(8):
            a=half*row/8; b=half*(row+1)/8+.025
            for col in range(max(1,round(width/.29))):
                cols=max(1,round(width/.29))
                x0=cx-width/2+width*col/cols
                x1=cx-width/2+width*(col+1)/cols+.012
                base=len(verts)
                for distance in (a,b):
                    for j in range(5):
                        t=j/4
                        y=eave+rise*(1-distance/half)+.045*math.sin(math.pi*t)
                        verts.append((x0+(x1-x0)*t,y,cz+side*distance))
                for j in range(4):
                    f=(base+j,base+j+1,base+j+6,base+j+5)
                    faces.append(f if side<0 else tuple(reversed(f)))
        # timber bar at eaves
        box("Eave fascia",(cx,eave-.02,cz+side*half),(width,.15,.13),"wood",.015)
    mesh_object("Modelled terracotta courses",verts,faces,"roof",2)
    box("Ridge cap",(cx,eave+rise+.025,cz),(width,.13,.20),"roof",.035)

def house(cx,cz,w,d,key):
    h=2.75
    front=cz+d/2
    back=cz-d/2
    wall=.24
    # Real opening and real interior. No decorative plane pretending to be a doorway.
    door=1.35
    for side in (-1,1):
        length=(w-door)/2
        x=cx+side*(door/2+length/2)
        box("Front wall pier",(x,h/2,front),(length,h,wall),key,solid=True)
        box("Side masonry",(cx+side*(w/2-wall/2),h/2,cz),(wall,h,d),key,solid=True)
        box("Brick base",(x,.23,front+.025),(length,.46,.28),"brick",.016)
        # Recessed shutters read as window openings, not floating text.
        wx=cx+side*(door/2+length*.56)
        box("Window surround",(wx,1.66,front+.16),(.94,1.07,.15),"wood",.035)
        box("Indigo shutter",(wx,1.66,front+.25),(.77,.90,.05),"blue",.012)
        for j in range(5):
            box("Shutter slat",(wx,1.32+j*.16,front+.29),(.73,.028,.05),"wood",.004)
        box("Stone sill",(wx,1.12,front+.25),(1.05,.11,.32),"stone")
    box("Rear masonry",(cx,h/2,back),(w,h,wall),key,solid=True)
    box("Door lintel",(cx,2.50,front),(door,.50,wall),key,solid=True)
    for side in (-1,1):
        box("Door jamb",(cx+side*(door/2-.055),1.08,front+.15),(.11,2.16,.16),"wood",.012,True)
    box("Door header",(cx,2.15,front+.15),(door,.14,.17),"wood",.012)
    box("Threshold",(cx,.013,front+.18),(door,.026,.55),"stone",.006)
    box("Interior paving",(cx,.006,cz),(w-.45,.012,d-.45),"stone",.004,tiling=.9)
    box("Ceiling",(cx,h+.02,cz),(w,.14,d),"wood",.016,True)
    for side in (-1,1):
        verts=[(cx+side*w/2, h, cz-d/2),(cx+side*w/2,h+.88,cz),(cx+side*w/2,h,cz+d/2)]
        mesh_object("Gable infill",verts,[(0,1,2)],key)
    roof(cx,cz,w,d,h+.14)

# Court: 15m x 17m. Open, readable route with authored boundary and courtyard furniture.
box("Courtyard ground",(0,-.10,0),(15.6,.20,17.6),"soil",.0,True,tiling=.75)
house(0,-5.7,6.3,4.1,"plaster")
house(-5.4,-5.8,3.8,3.8,"ochre")
for side in (-1,1):
    box("Boundary masonry",(side*7.5,1.02,0),(.28,2.04,17),"plaster",.025,True)
    box("Boundary brick skirting",(side*7.5,.20,0),(.34,.40,17),"brick",.018)
    box("Boundary coping",(side*7.5,2.08,0),(.42,.12,17),"stone")
for z in (-8.5,8.5):
    box("End wall",(0,1.02,z),(15,2.04,.28),"ochre",.025,True)
    box("End coping",(0,2.08,z),(15.15,.12,.44),"stone")
# Porch shade, physically supported by posts.
for x in (-2.8,2.8):
    box("Porch pier",(x,1.18,-2.62),(.22,2.36,.22),"wood",.018,True)
    box("Pier foot",(x,.11,-2.62),(.38,.22,.38),"stone",.018,True)
box("Porch lintel",(0,2.43,-2.62),(6,.23,.20),"wood",.018,True)
for x in np.linspace(-2.8,2.8,13):
    box("Shade rafter",(float(x),2.56,-3.15),(.075,.12,1.30),"wood",.008)
box("Shade tiles",(0,2.67,-3.17),(6.1,.10,1.45),"roof",.015)
# Courtyard charpai: modelled turned legs, wooden rails, visibly woven bed.
cx,cz=3.4,-1.7
for dx in (-.99,.99):
    for dz in (-.43,.43):
        box("Charpai leg",(cx+dx,.23,cz+dz),(.12,.46,.12),"wood",.027)
for dz in (-.49,.49):
    box("Charpai rail",(cx,.47,cz+dz),(2.15,.13,.12),"wood",.018)
for dx in (-1.02,1.02):
    box("Charpai rail",(cx+dx,.47,cz),(.12,.13,1.02),"wood",.018)
for i in range(34):
    x=cx-.95+1.90*i/33
    box("Jute warp",(x,.515,cz),(.033,.016,.92),"rope",.003)
for i in range(16):
    z=cz-.45+.90*i/15
    box("Jute weft",(cx,.53,z),(1.91,.013,.036),"rope",.003)
colliders.append({"name":"Charpai representative static prop","center":[cx,.28,cz],"size":[2.18,.56,1.08],"yaw":0})
def pot(x,z,scale):
    profile=[(.12,0),(.20,.05),(.27,.20),(.29,.34),(.23,.48),(.15,.55),(.19,.57),(.19,.61),(.15,.61),(.145,.54),(.16,.48)]
    verts=[]; faces=[]; n=24
    for r,h in profile:
        for i in range(n):
            angle=2*math.pi*i/n
            verts.append((x+scale*r*math.cos(angle),scale*h,z+scale*r*math.sin(angle)))
    for k in range(len(profile)-1):
        for i in range(n):
            j=(i+1)%n
            faces.append((k*n+i,k*n+j,(k+1)*n+j,(k+1)*n+i))
    obj=mesh_object("Turned earthenware vessel",verts,faces,"clay",1.3)
    for face in obj.data.polygons: face.use_smooth=True
    colliders.append({"name":"Earthenware vessel","center":[x,.30*scale,z],"size":[.58*scale,.60*scale,.58*scale],"yaw":0})
for p in [(5.9,-2.9,1.0),(6.5,-2.4,.74),(-3.2,-2.7,.85)]:pot(*p)
# Small storage crate with separate planks and cross bracing.
box("Crate core",(-5.7,.32,1.0),(1.0,.64,.76),"wood",.025,True)
for j in range(4):
    box("Crate slat",(-5.7,.09+j*.15,1.395),(1.04,.125,.045),"wood",.009)
for side in (-1,1):
    box("Crate batten",(-5.7+side*.43,.33,1.43),(.09,.65,.06),"wood",.012)
# Broken bricks and irregular paving detail stay outside the primary circulation route.
for i in range(18):
    x=float(rng.uniform(-6.8,-4.7)); z=float(rng.uniform(3.0,6.7))
    box("Loose brick",(x,.045,z),(.23,.09,.11),"brick",.012,yaw=float(rng.uniform(-math.pi,math.pi)))
# Landscape dressing candidate: non-playable context entirely outside the
# existing boundary, with independent deterministic seed. No navigation or
# collision contracts inside the courtyard change.
landscape_rng=np.random.default_rng(20261205)
# Extend the earth below the courtyard, not over its walkable surface.
box("Exterior earth context",(0,-.245,0),(68,.24,68),"soil",0,False,tiling=.85)

def branch_segment(verts, faces, a, b, ra, rb, sides=7):
    a=Vector(a); b=Vector(b)
    axis=(b-a).normalized()
    ref=Vector((0,1,0)) if abs(axis.y)<.9 else Vector((1,0,0))
    u=axis.cross(ref).normalized()
    v=axis.cross(u).normalized()
    base=len(verts)
    for center,r in ((a,ra),(b,rb)):
        for i in range(sides):
            ang=2*math.pi*i/sides
            p=center+r*(u*math.cos(ang)+v*math.sin(ang))
            verts.append(tuple(p))
    for i in range(sides):
        j=(i+1)%sides
        faces.append((base+i,base+j,base+sides+j,base+sides+i))
    faces.append(tuple(base+i for i in reversed(range(sides))))
    faces.append(tuple(base+sides+i for i in range(sides)))

def tree(x,z,height,spread):
    # Tapered, asymmetric trunks and branches; foliage is individual broad
    # leaves in overlapping sprays, not spherical primitive crowns.
    wood_v=[]; wood_f=[]; leaf_v=[]; leaf_f=[]
    root=Vector((x,0,z))
    fork=root+Vector((.12*spread,height*.46,-.08*spread))
    branch_segment(wood_v,wood_f,root,fork,height*.052,height*.029)
    for b in range(7):
        a=b*2.399963+float(landscape_rng.uniform(-.24,.24))
        reach=spread*float(landscape_rng.uniform(.56,1.0))
        tip=root+Vector((math.cos(a)*reach,height*float(landscape_rng.uniform(.74,1.0)),math.sin(a)*reach))
        elbow=fork.lerp(tip,.57)+Vector((0,.14,0))
        branch_segment(wood_v,wood_f,fork,elbow,height*.019,height*.010)
        branch_segment(wood_v,wood_f,elbow,tip,height*.010,height*.0025)
        for k in range(80):
            theta=float(landscape_rng.uniform(0,2*math.pi))
            radius=spread*.43*math.sqrt(float(landscape_rng.random()))
            center=tip+Vector((math.cos(theta)*radius,float(landscape_rng.uniform(-.42,.42))*spread,math.sin(theta)*radius))
            heading=float(landscape_rng.uniform(0,2*math.pi))
            length=float(landscape_rng.uniform(.18,.34))
            axis=Vector((math.cos(heading),float(landscape_rng.uniform(-.45,.45)),math.sin(heading))).normalized()*length
            cross=Vector((-math.sin(heading),float(landscape_rng.uniform(-.28,.28)),math.cos(heading))).normalized()*length*.43
            base=len(leaf_v)
            leaf_v.extend([tuple(center-axis),tuple(center-cross),tuple(center+axis),tuple(center+cross),tuple(center+Vector((0,.035,0)))])
            for i in range(4):
                face=(base+i,base+(i+1)%4,base+4)
                leaf_f.append(face)
    mesh_object("Tapered exterior tree trunk and branches",wood_v,wood_f,"wood",.8)
    mesh_object("Individual broadleaf exterior canopy",leaf_v,leaf_f,"leaf",.8)

# Layered context visible above walls from all sides; keep trunks and canopy
# outside the courtyard footprint and preserve the original collision set.
for x,z,h,s in [(-10.5,-5.7,5.4,2.1),(10.7,-6.8,6.1,2.3),
                 (-4.2,-12.1,6.8,2.4),(4.1,-13.0,5.8,2.2),
                 (11.5,4.7,5.4,2.0),(-11.5,5.3,5.8,2.2)]:
    tree(x,z,h,s)

# Merge render geometry by material for a bounded draw-call budget, while
# keeping original authored collision proxies separate.
for key,objects in groups.items():
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects: obj.select_set(True)
    bpy.context.view_layer.objects.active=objects[0]
    bpy.ops.object.join()
    obj=bpy.context.object
    obj.name="Courtyard_"+key
    bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
    for polygon in obj.data.polygons:
        if not math.isfinite(polygon.area): raise RuntimeError("Nonfinite geometry")
triangles=0
for obj in scene.objects:
    if obj.type=="MESH":
        obj.data.calc_loop_triangles()
        triangles+=len(obj.data.loop_triangles)
if triangles>65000 or len(colliders)<15: raise RuntimeError("Courtyard geometry budget or collision scope failed")
bpy.ops.file.pack_all()
assert bpy.ops.wm.save_as_mainfile(filepath=str(out/"courtyard.blend"))=={"FINISHED"}
assert bpy.ops.export_scene.gltf(filepath=str(out/"courtyard.glb"),export_format="GLB",
    export_yup=True,export_animations=False,export_cameras=False,export_lights=False)=={"FINISHED"}
(out/"courtyard-collision.json").write_text(json.dumps({"schema":1,"colliders":colliders,"triangles":triangles,"materials":sorted(groups)},indent=2))
print("COURTYARD_ART: PASS",triangles,"triangles",len(groups),"material groups",len(colliders),"collision proxies",flush=True)

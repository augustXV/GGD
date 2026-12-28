"""Original low-poly Soviet cargo-passenger lift facade for GGD.
Run: blender -b -t 4 --python tools/model_lift.py -- <output-directory>
The +Z glTF landing side (Blender -Y) preserves the gameplay mount.
Historical reference: ГОСТ 5746-83, 630 kg passenger/freight lift category.
"""
import bpy, math, pathlib, random, sys, tempfile
import numpy as np
from mathutils import Vector
from math import pi

OUT = pathlib.Path(sys.argv[sys.argv.index('--')+1]) if '--' in sys.argv else pathlib.Path(__file__).resolve().parent.parent / 'assets/props'
OUT.mkdir(parents=True, exist_ok=True)
M = {}
rng = np.random.default_rng(63083)

# Material textures are authored here and embedded in the GLB. No runtime shaders.
def noise(n, k):
    cells = rng.random((k,k))
    ix=np.arange(n)*k/n
    a=ix.astype(int); t=ix-a; t=t*t*(3-2*t)
    b=(a+1)%k
    return ((1-t)[None,:]*cells[a[:,None],a[None,:]]+t[None,:]*cells[a[:,None],b[None,:]])*(1-t)[:,None]+((1-t)[None,:]*cells[b[:,None],a[None,:]]+t[None,:]*cells[b[:,None],b[None,:]])*t[:,None]

def texture(name, base, roughness, metal=0., mode="plain", n=384):
    rgb=np.array(base,dtype=float)/255.0
    y,x=np.mgrid[0:n,0:n]/n
    f=noise(n,9)*.64+noise(n,30)*.26+noise(n,120)*.1
    tone=((f-.5)*.28)+(rng.random((n,n))-.5)*.044
    color=np.clip(rgb[None,None,:]+tone[:,:,None],0,1)
    if mode in ("paint","frame","door","plaster"):
        flow=noise(n,5)*.65+noise(n,29)*.35
        mask=flow>0.71
        color[mask]=np.array([.25,.23,.19])+(f[mask,None]-.5)*.15
    if mode=="door":
        # Dirt along sill, periodic shallow streaks, chips mostly at leaf edges.
        streak=(noise(n,45)*.5+noise(n,16)*.5-.5)*.09
        dirt=np.power(1-y,5)*.18 + .07*np.exp(-np.minimum(x,1-x)*32)
        color-=dirt[:,:,None]
        color+=streak[:,:,None]
        for _ in range(28):
            xx=int(rng.integers(2,n-2)); yy=int(rng.integers(0,n-10)); h=int(rng.integers(4,25))
            color[yy:yy+h,xx:xx+1] *= .62
    if mode=="plaster":
        flow=noise(n,8)
        color-=np.maximum(flow-.50,0)[:,:,None]*.11
    if mode=="metal":
        color += (np.sin(y*2*pi*80)*.025)[:,:,None]
    color=np.clip(color,0,1)
    pixels=np.ones((n,n,4),dtype=np.float32); pixels[:,:,:3]=color
    img=bpy.data.images.new(name+'_albedo',width=n,height=n,alpha=False)
    img.pixels.foreach_set(pixels.flatten()); img.update()
    mat=bpy.data.materials.new(name); mat.use_nodes=True
    mat.diffuse_color=tuple(rgb)+(1,)
    p=mat.node_tree.nodes.get("Principled BSDF")
    p.inputs["Roughness"].default_value=roughness
    p.inputs["Metallic"].default_value=metal
    tex=mat.node_tree.nodes.new("ShaderNodeTexImage"); tex.image=img
    tex.interpolation="Linear"; img.pack()
    mat.node_tree.links.new(tex.outputs["Color"],p.inputs["Base Color"])
    M[name]=mat

def box(name,pos,size,material,bevel=0, uv_half=-1):
    bpy.ops.mesh.primitive_cube_add(size=2,location=pos)
    o=bpy.context.object; o.name=name; o.scale=Vector(size)/2
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    if bevel:
        mod=o.modifiers.new("Stamped rounded edge","BEVEL")
        mod.segments=1; mod.width=min(bevel,min(size)*.22)
        bpy.ops.object.modifier_apply(modifier=mod.name)
    uv=o.data.uv_layers.active
    for p in o.data.polygons:
        axis=max(range(3), key=lambda a:abs(p.normal[a]))
        other=[i for i in range(3) if i!=axis]
        for l in p.loop_indices:
            v=o.data.vertices[o.data.loops[l].vertex_index].co
            u,w=tuple(v[i]/size[i]+.5 for i in other)
            uv.data[l].uv=(u*.5 + uv_half*.5 if uv_half>=0 else u,w)
    o.data.materials.append(M[material]); return o

def knob(name,x,y,z,r,depth,m):
    bpy.ops.mesh.primitive_cylinder_add(vertices=12,radius=r,depth=depth,location=(x,y,z),rotation=(pi/2,0,0))
    o=bpy.context.object; o.name=name; bpy.ops.object.transform_apply(location=False,rotation=True,scale=True)
    o.data.materials.append(M[m]); return o

def lettering(name, text, pos, size):
    bpy.ops.object.text_add(location=pos,rotation=(pi/2,0,0))
    o=bpy.context.object; o.name=name; o.data.body=text
    o.data.align_x="CENTER"; o.data.align_y="CENTER"
    o.data.size=size; o.data.resolution_u=2
    candidates=[pathlib.Path('/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed-Bold.ttf'), pathlib.Path(r'C:\Windows\Fonts\arialbd.ttf')]
    for fn in candidates:
        if fn.exists(): o.data.font=bpy.data.fonts.load(str(fn)); break
    bpy.ops.object.convert(target="MESH")
    o=bpy.context.object; o.data.materials.append(M["ink"])
    return o

def join_by_material():
    names=list(M)
    for name in names:
        objs=[o for o in bpy.context.scene.objects if o.type=="MESH" and o.data.materials and o.data.materials[0]==M[name]]
        if len(objs)<2: continue
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs: o.select_set(True)
        bpy.context.view_layer.objects.active=objs[0]
        bpy.ops.object.join()
        bpy.context.object.name="Lift_"+name

def bounds():
    xyz=[o.matrix_world@v.co for o in bpy.context.scene.objects if o.type=="MESH" for v in o.data.vertices]
    lo=tuple(min(v[i] for v in xyz) for i in range(3)); hi=tuple(max(v[i] for v in xyz) for i in range(3))
    print("LIFT_BOUNDS",lo,hi,"triangles",sum(len(o.data.loop_triangles) for o in bpy.context.scene.objects if o.type=="MESH"))
    assert hi[0]-lo[0] > 2.1 and hi[2]-lo[2] > 2.35 and max(abs(lo[2]),abs(hi[2]-2.45))<.06

bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete(use_global=False)
for k,c,r,m,mode,n in [
    ("plaster",(161,155,140),.92,0,"plaster",384),
    ("paint",(79,108,103),.86,0,"paint",384),
    ("concrete",(78,76,71),.96,0,"plain",384),
    ("doors",(147,151,136),.74,.05,"door",512),
    ("frame",(56,77,73),.82,.12,"frame",384),
    ("metal",(106,108,103),.56,.36,"metal",192),
    ("ink",(32,33,29),.94,0,"plain",16),
    ("plate",(196,186,155),.91,0,"plain",96),
    ("red",(111,49,37),.82,.02,"plain",32),
]: texture(k,c,r,m,mode,n)

# Blockout: concrete shaft, doorway mounted at front -Y. Every attached item
# overlaps the substrate; the 1.70 m door opening takes 77% of the shaft width.
# Rear/side casing is structural, not a freestanding decorative lift car.
box("Lower shaft oil paint",(0,.015,.54),(2.20,2.12,1.08),"paint")
box("Upper worn plaster shaft",(0,.015,1.73),(2.20,2.12,1.30),"plaster")
box("Concrete upper slab",(0,.015,2.416),(2.20,2.12,.072),"concrete",.004)
box("Concrete base skirting",(0,.015,.055),(2.202,2.124,.11),"concrete",.003)
# Uneven, restrained casing seams on the visible side, not a decorative cabinet.
for side in (-1,1):
    box("Expansion mortar seam",(side*1.1005,.20,1.24),(.004,.027,2.31),"concrete")
    box("Slab seam",(side*1.1005,.015,2.37),(.004,2.10,.023),"concrete")
# Heavy rolled steel landing portal. Shadowed central gasket under both leaves.
box("Deep dark landing opening",(-.073,-1.047,1.085),(1.77,.063,2.15),"ink",.003)
for side in (-1,1):
    box("Heavy steel jamb",(-.073+side*.872,-1.064,1.11),(.142,.15,2.20),"frame",.012)
    box("Inner rolled lip",(-.073+side*.802,-1.112,1.11),(.031,.045,2.06),"metal",.004)
box("Heavy steel header",(-.073,-1.065,2.208),(1.89,.15,.144),"frame",.012)
box("Recessed lintel lip",(-.073,-1.107,2.128),(1.61,.05,.028),"metal",.003)
# Broad opposing landing leaves. Panel edges, simple weld seam and kick plates.
for side in (-1,1):
    x=-.073+side*.392
    box("Wide steel sliding leaf",(x,-1.087,1.083),(.770,.038,2.036),"doors",.008, uv_half=int(side>0))
    box("Low steel kick plate",(x,-1.108,.252),(.736,.012,.308),"metal",.002)
    # vertical edge of stamped sheet, no exposed modern hardware.
    box("Folded leaf border",(x+side*.367,-1.111,1.243),(.018,.011,1.674),"frame",.002)
box("Central meeting edge",(-.073,-1.112,1.08),(.023,.021,2.02),"ink",.002)
box("Old solid landing sill",(-.073,-1.097,.070),(1.89,.14,.105),"metal",.007)
for j in range(3):
    box("Sill groove",(-.073,-1.044-j*.027,.124),(1.62,.007,.004),"ink")
# Rectangular enamel plaque and a single button plate; no digital displays.
box("Cargo capacity enamel plate",(-.073,-1.120,2.352),(.86,.012,.115),"plate",.003)
lettering("Cargo lift label","ГРУЗОВОЙ ЛИФТ",(-.073,-1.128,2.368),.067)
lettering("Capacity label","630 кг",(-.073,-1.128,2.326),.040)
box("Call station Bakelite backing",(.96,-1.060,1.215),(.205,.043,.285),"ink",.008)
box("Call station face",(.96,-1.087,1.215),(.177,.018,.249),"metal",.007)
knob("Incandescent red indicator",.96,-1.106,1.280,.031,.022,"red")
knob("Black spring call button",.96,-1.113,1.184,.046,.035,"ink")
for z in (1.104,1.326): knob("Call plate screw",.96,-1.100,z,.008,.007,"metal")
box("Enamel call label",(.96,-1.064,1.44),(.19,.014,.068),"plate",.003)
lettering("Call wording","ВЫЗОВ",(.96,-1.073,1.44),.038)
# Maintenance label on the door, large enough to read from a normal camera view.
box("Maintenance plaque",(.29,-1.111,1.69),(.30,.009,.15),"plate",.002)
lettering("Keep clear","НЕ ЗАГРОМОЖДАТЬ",(.29,-1.118,1.718),.026)
lettering("Door warning","ДВЕРИ",(.29,-1.118,1.676),.03)

join_by_material()
for o in bpy.context.scene.objects:
    if o.type=="MESH":
        o.data.calc_loop_triangles()
bounds()
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=str(OUT/"custom_elevator.glb"),export_format="GLB",use_selection=True,export_image_format="JPEG",export_jpeg_quality=90)
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"cargo_elevator.blend"))
# Camera test views use Workbench texture/material style and full render in Godot later.
scene=bpy.context.scene; scene.render.engine="CYCLES"; scene.cycles.samples=32; scene.cycles.use_denoising=False; scene.cycles.device="CPU"
scene.render.resolution_x=720; scene.render.resolution_y=720; scene.render.resolution_percentage=100
scene.world.color=(.25,.25,.25)
def area(loc,power,size):
    bpy.ops.object.light_add(type="AREA",location=loc)
    o=bpy.context.object; o.data.energy=power; o.data.shape="DISK"; o.data.size=size
    o.rotation_euler=(Vector((0,0,1.15))-o.location).to_track_quat("-Z","Y").to_euler()
area((3,-5,5),850,5); area((-4,-2,3),500,4); area((0,2,5),500,4)
bpy.ops.object.camera_add(); camera=bpy.context.object; scene.camera=camera; camera.data.type="ORTHO"; camera.data.ortho_scale=3.9
scene.view_settings.view_transform="Standard"
for name,loc in [("cargo_front",(0,-7,1.65)),("cargo_iso",(4,-6,4.2))]:
    camera.location=loc; camera.rotation_euler=(Vector((0,0,1.22))-camera.location).to_track_quat("-Z","Y").to_euler()
    scene.render.filepath=str(OUT/(name+".png")); bpy.ops.render.render(write_still=True)


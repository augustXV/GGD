import bpy, math, pathlib, random
from mathutils import Vector
from math import pi
ROOT=pathlib.Path(__file__).resolve().parent.parent
OUT=ROOT/'assets/props'; BUILD=ROOT/'.godot'/'model_previews'; BUILD.mkdir(parents=True,exist_ok=True)
M={}
def material(k,hex,metal=0):
    m=bpy.data.materials.new(k); m.diffuse_color=tuple(int(hex[i:i+2],16)/255 for i in (0,2,4))+(1,)
    m.use_nodes=True; p=m.node_tree.nodes.get("Principled BSDF"); p.inputs['Base Color'].default_value=m.diffuse_color;p.inputs['Metallic'].default_value=metal;p.inputs['Roughness'].default_value=.86
    M[k]=m
for k,c,m in [('steel','566660',.45),('dark','303733',.2),('rust','7b4938',.2),('cream','b3ac91',0),('wood','795441',0),('rubber','272a29',0),('blue','4a686c',.3),('brass','a78c4a',.5),('red','84534b',0),('glass','455d5b',.1),('concrete','777269',0),('paper','c1b598',0),('green','60735a',0)]:
    material(k,c,m)
def finish(o,name,k):
    o.name=name;o.data.materials.append(M[k]);return o
def box(name,pos,size,k,b=.014):
    bpy.ops.mesh.primitive_cube_add(size=2,location=pos);o=bpy.context.object;o.scale=Vector(size)/2;bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    if b:
        mod=o.modifiers.new('Worn edges','BEVEL');mod.width=min(b,min(size)*.19);mod.segments=1
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return finish(o,name,k)
def rod(name,a,b,r,k,n=12):
    a,b=Vector(a),Vector(b);delta=b-a
    bpy.ops.mesh.primitive_cylinder_add(vertices=n,radius=r,depth=delta.length, location=(a+b)/2)
    o=bpy.context.object;o.rotation_euler=delta.to_track_quat('Z','Y').to_euler();bpy.ops.object.transform_apply(location=False,rotation=True,scale=True)
    return finish(o,name,k)
def ring(name,pos,major,minor,k,front=True):
    bpy.ops.mesh.primitive_torus_add(major_segments=16,minor_segments=6,location=pos,major_radius=major,minor_radius=minor)
    o=bpy.context.object
    if front:o.rotation_euler.x=pi/2
    bpy.ops.object.transform_apply(location=False,rotation=True,scale=True);return finish(o,name,k)
def table():
    box('Top',(0,0,.79),(1.7,.8,.09),'wood')
    for x in [-.7,.7]:
        for y in [-.28,.28]:box('Leg',(x,y,.36),(.095,.095,.72),'wood')
    box('Drawer pack',(.44,0,.45),(.58,.67,.60),'wood')
    for j in range(3):
        z=.24+j*.2;box('Drawer face',(.44,-.35,z),(.55,.07,.18),'cream');rod('Handle',(.30,-.40,z),(.58,-.40,z),.022,'dark')
    box('Back support',(0,.33,.62),(1.48,.10,.21),'wood')
def bench():
    box('Top',(0,0,.86),(2.2,1.0,.12),'wood')
    for x in [-.93,.93]:
        for y in [-.36,.36]:box('Frame',(x,y,.42),(.14,.14,.84),'dark')
    box('Lower shelf',(0,0,.2),(1.92,.81,.09),'steel')
    box('Drawer set',(.66,-.10,.63),(.64,.68,.31),'steel')
    for z in [.56,.71]:box('Drawer face',(.66,-.46,z),(.59,.06,.13),'cream');rod('Pull',(.48,-.51,z),(.84,-.51,z),.025,'dark')
    box('Tool rail',(0,.39,.99),(2.1,.13,.17),'steel')
def motor():
    box('Mounting base',(0,0,.08),(1.35,.77,.16),'dark')
    rod('Cast body',(-.50,0,.53),(.50,0,.53),.42,'blue',16)
    for x in [-.50,.50]:rod('End casting',(x-.06,0,.53),(x+.06,0,.53),.43,'steel',16)
    for j in range(9):
        x=-.40+j*.10;rod('Cooling rib',(x-.02,0,.53),(x+.02,0,.53),.44,'dark',16)
    box('Terminal housing',(0,0,.98),(.5,.4,.24),'blue');box('Cover',(0,0,1.115),(.53,.43,.055),'steel')
    for x in [-.42,.42]:box('Foot',(x,0,.17),(.24,.72,.11),'steel')
    rod('End hub',(.56,0,.53),(.70,0,.53),.17,'steel',12)
def pump():
    box('Base',(0,0,.06),(1.1,.84,.12),'dark')
    rod('Pump casing',(0,-.25,.52),(0,.18,.52),.43,'blue',16)
    ring('Front flange',(0,-.29,.52),.32,.045,'steel')
    rod('Upper pipe',(0,0,.76),(0,0,1.13),.15,'steel')
    rod('Side pipe',(.24,0,.52),(.61,0,.52),.18,'steel')
    rod('Flange ring',(.59,0,.52),(.67,0,.52),.23,'dark')
    box('Mount',(0,0,.18),(.65,.65,.23),'steel')
def console():
    box('Pedestal',(0,0,.50),(.65,.54,1.0),'steel')
    cap=box('Control head',(0,-.06,1.05),(.82,.64,.26),'dark')
    box('Face',(0,-.385,1.05),(.72,.045,.21),'cream')
    for x,k in [(-.25,'red'),(-.1,'green'),(.05,'brass')]:
        rod('Button',(x,-.415,1.04),(x,-.449,1.04),.045,k)
    box('Meter',(.23,-.42,1.05),(.18,.04,.135),'glass')
    box('Access',(0,-.286,.49),(.47,.038,.55),'blue')
    rod('Latch',(.17,-.322,.49),(.17,-.322,.63),.019,'brass')
def washer():
    box('Enamel shell',(0,0,.51),(1,.79,1.02),'cream',.03)
    box('Control strip',(0,-.410,.885),(.94,.05,.22),'steel')
    rod('Dial',(.30,-.442,.888),(.30,-.49,.888),.075,'rubber')
    for x in [-.32,-.19,-.06]:box('Key',(x,-.448,.89),(.085,.04,.065),'cream')
    rod('Door recess',(0,-.41,.47),(0,-.45,.47),.31,'rubber',20)
    ring('Door trim',(0,-.47,.47),.279,.045,'steel')
    rod('Window',(0,-.47,.47),(0,-.49,.47),.237,'glass',20)
    box('Handle',(.29,-.50,.47),(.11,.055,.13),'cream')
    for x in [-.37,.37]:
        for y in [-.27,.27]:box('Foot',(x,y,.03),(.10,.10,.08),'rubber')
def sewing():
    box('Machine foot',(0,0,.045),(.67,.35,.09),'dark')
    box('Column',(.23,0,.24),(.16,.23,.43),'steel')
    box('Arm',(.035,0,.42),(.49,.23,.16),'steel')
    box('Head',(-.20,0,.32),(.11,.2,.22),'steel')
    rod('Hand wheel',(.31,0,.39),(.39,0,.39),.115,'dark',16)
    rod('Spool',(.18,0,.50),(.18,0,.60),.052,'cream')
    box('Work plate',(-.18,0,.105),(.24,.25,.028),'brass')
    rod('Needle decoration',(-.22,0,.12),(-.22,0,.22),.018,'brass')
def tub():
    box('Tub shell',(0,0,.33),(.8,1.55,.62),'cream',.05)
    box('Basin recess',(0,0,.645),(.60,1.32,.028),'dark',.012)
    for x in [-.35,.35]:box('Rim',(x,0,.67),(.10,1.55,.065),'cream')
    for y in [-.725,.725]:box('Rim',(0,y,.67),(.60,.10,.065),'cream')
    rod('Tap stem',(.21,.56,.69),(.21,.56,.85),.038,'steel')
    rod('Tap spout',(.21,.56,.85),(.21,.36,.85),.033,'steel')
def counter():
    box('Counter top',(0,0,.93),(1.6,.71,.08),'cream')
    box('Cabinet',(0,0,.46),(1.53,.64,.87),'wood')
    for x in [-.39,.39]:
        box('Door',(x,-.335,.43),(.72,.06,.75),'green')
        rod('Handle',(x+.22,-.38,.58),(x+.22,-.38,.72),.022,'brass')
    box('Kickplate',(0,-.20,.06),(1.53,.13,.11),'dark')
def debris():
    rng=random.Random(19)
    for idx in range(3):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=1,location=((idx-1)*.15,rng.uniform(-.06,.06),.16))
        o=bpy.context.object;o.scale=(.24,.25,.19);bpy.ops.object.transform_apply(location=False,rotation=False,scale=True);finish(o,'Broken fragment','concrete' if idx%2 else 'dark')
def salvage():
    box('Tin body',(0,0,.17),(.45,.30,.34),'green')
    box('Lid',(0,0,.35),(.47,.32,.05),'steel')
    box('Worn label',(0,-.155,.18),(.31,.018,.15),'paper')
    rod('Side clasp',(.20,-.17,.24),(.20,-.17,.34),.024,'dark')
def planter():
    box('Soil',(0,0,.30),(1.9,.85,.08),'dark')
    for y in [-.46,.46]:box('Side board',(0,y,.22),(2.0,.10,.44),'wood')
    for x in [-.95,.95]:box('End board',(x,0,.22),(.10,.84,.44),'wood')
    for j in range(6):
        x=-.76+j*.30
        for y in [-.27,.27]:
            rod('Stem',(x,y,.33),(x,y,.52),.025,'green',6)
            for s in [-1,1]:
                bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1,radius=1,location=(x+s*.06,y,.49))
                o=bpy.context.object;o.scale=(.11,.08,.04);o.rotation_euler.y=s*.35;bpy.ops.object.transform_apply(location=False,rotation=True,scale=True);finish(o,'Plant leaf','green')
def bench_seat():
    box('Seat',(0,0,.45),(1.7,.44,.09),'wood')
    for x in [-.66,.66]:box('Leg',(x,0,.22),(.11,.36,.44),'steel')
    box('Stretcher',(0,0,.14),(1.32,.08,.08),'dark')
MODELS={'custom_desk':table,'custom_workbench':bench,'custom_motor':motor,'custom_pump':pump,'custom_console':console,'custom_washer':washer,'custom_sewing':sewing,'custom_bathtub':tub,'custom_counter':counter,'custom_debris':debris,'custom_salvage':salvage,'custom_planter':planter,'custom_bench':bench_seat}
def clear():
    bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
def bounds(objs):
    pts=[o.matrix_world@Vector(v) for o in objs for v in o.bound_box]
    return Vector([min(v[i] for v in pts) for i in range(3)]),Vector([max(v[i] for v in pts) for i in range(3)])
clear()
for key,build in MODELS.items():
    clear();build(); objs=list(bpy.context.scene.objects);bpy.context.view_layer.update()
    lo,hi=bounds(objs);assert min(hi-lo)>.02,(key,lo,hi)
    for o in objs: assert o.type=='MESH' and all(abs(s-1)<.001 for s in o.scale) and len(o.data.materials)>0
    bpy.ops.object.select_all(action='SELECT');bpy.ops.export_scene.gltf(filepath=str(OUT/(key+'.glb')),export_format='GLB',use_selection=True,export_apply=True)
    print('AUDIT',key,len(objs),sum(len(o.data.polygons) for o in objs),list(hi-lo))
# One editable gallery, plus three visual QA renders.
clear()
for i,key in enumerate(MODELS):
    bpy.ops.import_scene.gltf(filepath=str(OUT/(key+'.glb')))
    objs=list(bpy.context.selected_objects)
    bpy.context.view_layer.update();lo,hi=bounds(objs);s=1.8/max(hi-lo); offset=Vector(((i%4)*2.7,(i//4)*2.6,0))-Vector(((lo.x+hi.x)/2,(lo.y+hi.y)/2,lo.z))*s
    for o in objs:
        if not o.parent:o.location=o.location*s+offset;o.scale*=s
scene=bpy.context.scene
bpy.ops.wm.save_as_mainfile(filepath=str(BUILD/'custom_props.blend'))
scene.render.engine='BLENDER_WORKBENCH';scene.display.shading.light='STUDIO';scene.display.shading.color_type='MATERIAL';scene.display.shading.show_shadows=True;scene.display.shading.show_cavity=True;scene.display.shading.cavity_type='BOTH';scene.display.shading.background_type='WORLD';scene.world.color=(.12,.12,.12)
scene.render.resolution_x=1200;scene.render.resolution_y=1000;scene.render.resolution_percentage=100
bpy.ops.object.camera_add(); cam=bpy.context.object;scene.camera=cam;cam.data.type='ORTHO';cam.data.ortho_scale=14.8
target=Vector((4.05,3.9,.5))
for name,vec in [('threeq',(9,-12,14)),('front',(0,-13,8)),('top',(1,-1,18))]:
    cam.location=target+Vector(vec);cam.rotation_euler=(target-cam.location).to_track_quat('-Z','Y').to_euler();scene.render.filepath=str(BUILD/(name+'.png'));bpy.ops.render.render(write_still=True)

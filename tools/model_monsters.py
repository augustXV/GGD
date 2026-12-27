import bpy, math, random, os, sys
from mathutils import Vector
from math import sin,cos,pi
from pathlib import Path
R=random.Random(274)
OUT=Path(sys.argv[-1]);OUT.mkdir(parents=True,exist_ok=True)

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def mat(name,c,rough=.85,metal=0,glow=0):
    m=bpy.data.materials.new(name);m.diffuse_color=(*c,1);m.use_nodes=True
    p=m.node_tree.nodes.get('Principled BSDF')
    p.inputs['Base Color'].default_value=(*c,1)
    p.inputs['Metallic'].default_value=metal;p.inputs['Roughness'].default_value=rough
    if glow:
        p.inputs['Emission Color'].default_value=(*c,1);p.inputs['Emission Strength'].default_value=glow
    return m

def parent(o,p):
    if p:
        o.parent=p
    return o

def pivot(n,p=None,loc=(0,0,0)):
    o=bpy.data.objects.new(n,None);bpy.context.collection.objects.link(o);o.location=loc;return parent(o,p)

def shape(o,n,m,p,sc=None):
    o.name=n
    if sc: o.scale=sc;bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    o.data.materials.append(m)
    return parent(o,p)

def ico(n,loc,sc,m,p,sub=2):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub,radius=1,location=loc)
    return shape(bpy.context.object,n,m,p,sc)

def box(n,loc,sc,m,p,tilt=0):
    bpy.ops.mesh.primitive_cube_add(size=2,location=loc)
    o=shape(bpy.context.object,n,m,p,sc);o.rotation_euler.y=tilt
    return o

def beam(n,a,b,r1,r2,m,p,verts=6):
    a,b=Vector(a),Vector(b);d=b-a
    bpy.ops.mesh.primitive_cone_add(vertices=verts,radius1=r1,radius2=r2,depth=d.length,location=(a+b)/2)
    o=shape(bpy.context.object,n,m,p);o.rotation_euler=d.to_track_quat('Z','Y').to_euler()
    return o

def cable(n,points,r,m,p):
    # Segmented copper curls, not dangling disconnected tubes.
    for i in range(len(points)-1):
        beam(n,points[i],points[i+1],r,r,m,p,5)

def limb(n,p,at,elbow,tip,m,r=.12,claw=None):
    j=pivot(n,p,at)
    beam(n+' upper',(0,0,0),elbow,r*1.24,r,m,j)
    ico(n+' joint',elbow,(r*1.08,r*1.03,r*1.15),m,j,1)
    beam(n+' lower',elbow,tip,r,r*.64,m,j)
    ico(n+' end',tip,(r*.85,r*1.1,r*.67),m,j,1)
    if claw:
        for k in range(3):
            a=(tip[0]+(k-1)*r*.43,tip[1]-.04,tip[2])
            b=(a[0]+(k-1)*.035,a[1]-.17,a[2]-.07)
            beam('claw',a,b,r*.25,.008,claw,j,5)
    return j

def merge_parts(root):
    # Collapse geometry on each pivot; preserve joint transforms and materials.
    for p in [root]+[o for o in root.children_recursive if o.type=='EMPTY']:
        if p.type!='EMPTY':continue
        parts=[o for o in p.children if o.type=='MESH']
        if len(parts)<2:continue
        bpy.ops.object.select_all(action='DESELECT')
        for o in parts:o.select_set(True)
        bpy.context.view_layer.objects.active=parts[0]
        bpy.ops.object.join()
        parts[0].name=p.name+'_mesh'

def animation(root,body,joints,kind):
    fps=24;bpy.context.scene.render.fps=fps
    # One named NLA strip per moving pivot, glTF merges shared clip names.
    clips={'idle':(48,.04,.035),'walk':(24,.09,.40),'run':(16,.15,.64),'attack':(19,.20,.90),'death':(30,.16,1.0)}
    if kind=='fused': clips={'idle':(48,.012,.025),'walk':(24,.012,.025),'run':(16,.012,.025),'attack':(19,.07,1.15),'death':(30,.02,.1)}
    if kind=='slime': clips={'idle':(48,.03,.04),'walk':(24,.04,.16),'run':(16,.06,.22),'attack':(19,.12,.30),'death':(30,.05,.65)}
    objs=[body]+joints
    bases={o:(o.location.copy(),o.rotation_euler.copy(),o.scale.copy()) for o in objs}
    for clip,(length,bob,amp) in clips.items():
        for idx,o in enumerate(objs):
            loc,rot,sc=bases[o]
            ad=o.animation_data_create();ad.action=bpy.data.actions.new(clip+'_'+o.name)
            for f in [1,1+length//4,1+length//2,1+length*3//4,length+1]:
                t=(f-1)/length; ph=2*pi*t
                o.location=loc;o.rotation_euler=rot;o.scale=sc
                if idx==0:
                    if kind=='slime':
                        wob=sin(ph)*amp
                        o.scale=(1+wob*.45,1+wob*.72,1-wob*.65)
                        o.location.z+=abs(sin(ph))*bob
                    elif kind=='fused':
                        o.scale=(1,1+sin(ph)*bob,1)
                    else:
                        o.location.z+=abs(sin(ph))*bob
                        o.rotation_euler.x+=sin(ph)*bob
                        o.rotation_euler.y+=sin(ph)*bob*.45
                    if clip=='attack':
                        o.rotation_euler.x+=sin(pi*t)*(-.17 if kind!='fused' else -.07)
                    if clip=='death':
                        o.scale.z=max(.12,1-.85*t)
                        o.rotation_euler.y+=.25*t
                else:
                    sign=1 if idx%2 else -1
                    if kind=='lamp':
                        # the short rear/stiff limb drags and never fully supports weight
                        o.rotation_euler.x+=sin(ph+idx*1.9)*amp*(.45 if idx==4 else 1)
                        o.rotation_euler.y+=sin(ph+idx)*amp*.25
                    elif kind=='fused':
                        o.rotation_euler.x-=sin(pi*t)*amp if clip=='attack' else sin(ph)*amp
                        o.rotation_euler.z+=sign*sin(pi*t)*amp*.18
                    else:
                        o.rotation_euler.x+=sin(ph+idx*pi)*amp
                        o.rotation_euler.z+=sign*sin(ph)*amp*.11
                    if clip=='attack':o.rotation_euler.x-=sin(pi*t)*amp*.65
                for path in ('location','rotation_euler','scale'):o.keyframe_insert(data_path=path,frame=f)
            action=ad.action;ad.action=None
            track=ad.nla_tracks.new();track.name=clip;strip=track.strips.new(clip,1,action);strip.name=clip;track.mute=True
            o.location=loc;o.rotation_euler=rot;o.scale=sc
    # Set all tracks active; exporter isolates by track name. Last clip first frame is neutral.
    for o in objs:
        for track in o.animation_data.nla_tracks:track.mute=False
    bpy.context.scene.frame_set(1)

def lamp():
    root=pivot('Lampovik');body=pivot('Hunch',root)
    hide=mat('charredhide',(.026,.029,.027));skin=mat('oil_slick',(.058,.063,.057),.58)
    plate=mat('painted_steel',(.11,.12,.087),.78,.40);rust=mat('rust',(.19,.09,.045),.86,.25)
    copper=mat('oxidized_copper',(.24,.115,.039),.48,.58)
    glass=mat('dead_fluorescent',(.48,.51,.35),.38,.12,.18);eyes=mat('eye_light',(.81,.92,.71),.35,.0,4.0)
    ico('low chest',(0,-.18,.66),(.46,.60,.47),hide,body)
    ico('arched back',(0,.25,.93),(.57,.73,.62),skin,body)
    ico('neck',(0,-.53,.65),(.29,.34,.28),hide,body)
    ico('sunken head',(0,-.75,.51),(.28,.28,.23),skin,body)
    # Eyes sit low beneath black brow, two pinpricks.
    for s in (-1,1):
        ico('Eye',(s*.104,-.974,.56),(.055,.052,.055),eyes,body,2)
        ico('Brow',(s*.10,-.94,.64),(.14,.09,.055),hide,body,1)
    box('fused distribution box',(0,.37,1.11),(.33,.25,.24),plate,body,.16)
    for x in (-.20,0,.20): box('burnt ceramic recess',(x,.112,1.17),(.074,.033,.115),rust,body)
    for i in range(9):
        x=R.uniform(-.48,.48); y=R.uniform(.07,.67);z=1.34-.40*abs(x)
        end=(x+R.uniform(-.15,.15),y+R.uniform(.15,.48),z+R.uniform(.12,.37))
        beam('shattered fluorescent shaft',(x,y,z),end,.034,.026,glass if i%3 else plate,body,6)
        beam('dark cap',(x,y,z),(x+(end[0]-x)*.25,y+(end[1]-y)*.25,z+(end[2]-z)*.25),.051,.051,rust,body,6)
    for i in range(15):
        side=1 if i%2 else -1
        y=R.uniform(-.03,.68); x=side*R.uniform(.24,.47)
        z=R.uniform(.94,1.25)
        # Black swept strands create the reference's jagged mantle silhouette.
        end=(x+side*R.uniform(.12,.30),y+R.uniform(.22,.47),z-R.uniform(.04,.25))
        beam('swept frayed casing',(x,y,z),end,.065,.006,hide,body,5)
    for i in range(9):
        x=R.uniform(-.4,.4);side=1 if x>0 else -1
        cable('copper cable',[(x,.2,1.24),(x+side*.12,.02,1.12),(x+side*.18,-.22,.91),(x+side*.1,-.42,.61)],.019,copper,body)
    for i in range(12):
        x=R.uniform(-.49,.49);y=R.uniform(-.11,.75);z=.91+R.uniform(-.29,.30)
        ico('encrusted slag',(x,y,z),(R.uniform(.09,.20),.14,.16),plate if i%4==0 else hide,body,1)
    joints=[limb('left_support',body,(-.38,-.28,.66),(-.29,-.26,-.29),(-.39,-.57,-.57),hide,.12,plate),
            limb('right_reaching',body,(.35,-.34,.64),(.38,-.26,-.14),(.42,-.68,-.30),skin,.12,plate),
            limb('left_hind',body,(-.40,.41,.57),(-.23,.30,-.21),(-.28,.63,-.48),hide,.13,plate),
            limb('right_drag',body,(.38,.46,.46),(.25,.45,-.29),(.32,.78,-.41),hide,.10,plate)]
    return root,body,joints,'lamp'

def slime():
    root=pivot('Slimeneek');body=pivot('PulsingMass',root)
    purple=mat('viscous_purple',(.075,.034,.096),.28);dark=mat('deep_ooze',(.030,.016,.043),.22)
    streak=mat('congealed_skin',(.17,.071,.18),.39);cloth=mat('trapped_fabric',(.25,.21,.15),.97)
    ico('main_mass',(0,0,.27),(.81,.85,.38),purple,body,3)
    for i in range(14):
        a=i*2*pi/14;r=R.uniform(.47,.73)
        ico('flowing_lobe',(cos(a)*r,sin(a)*r,.12),(.29,.26,R.uniform(.10,.23)),dark if i%3 else streak,body,2)
    for i in range(7):
        x,y=R.uniform(-.47,.47),R.uniform(-.50,.45)
        box('cloth scrap',(x,y,.27+.38*math.sqrt(max(.05,1-(x/.81)**2-(y/.85)**2))+.013),(.12,.085,.021),cloth,body,R.uniform(-.4,.4))
    for i in range(10):
        x,y=R.uniform(-.5,.5),R.uniform(-.5,.5)
        ico('blister',(x,y,.27+.37*math.sqrt(max(.05,1-(x/.81)**2-(y/.85)**2))),(.09,.11,.10),streak,body,1)
    return root,body,[],'slime'

def fused():
    root=pivot('FusedVictim');body=pivot('Relief',root)
    concrete=mat('spalled_concrete',(.23,.214,.185));gray=mat('stone_flesh',(.29,.254,.218));dark=mat('weathered_pores',(.13,.113,.095))
    # Rear plane presents a shallow irregular concrete relief, not a standing humanoid.
    for i in range(11):
        x=R.uniform(-.34,.34);z=R.uniform(.2,1.35)
        ico('spalled slab',(x,.06,z),(.26,.11,.33),concrete if i%3 else dark,body,1)
    ico('embedded torso',(0,-.07,.79),(.28,.14,.43),gray,body)
    ico('half face',(0,-.135,1.28),(.19,.125,.21),gray,body,2)
    for s in (-1,1):ico('hollow eye',(s*.073,-.25,1.31),(.05,.025,.033),dark,body,1)
    joints=[limb('grasp_l',body,(-.25,-.08,1.02),(-.21,-.18,-.25),(-.18,-.43,-.38),gray,.085,dark),
            limb('grasp_r',body,(.25,-.05,1.0),(.23,-.19,-.23),(.21,-.44,-.32),gray,.09,dark)]
    return root,body,joints,'fused'

def humanoid(kind):
    root=pivot(kind);body=pivot('Torso',root)
    flesh=mat('pallid_skin',(.26,.19,.16));dark=mat('rags',(.085,.083,.065));crust=mat('dried_slime',(.16,.135,.113),.55)
    eyes=mat('sunken_eyes',(.09,.055,.04))
    if kind=='mushroom':
        flesh=mat('swollen_skin',(.30,.17,.16));dark=mat('sectarian_rags',(.16,.117,.093))
        crust=mat('spore_sacs',(.46,.28,.27),.47);gills=mat('fungoid_ochre',(.31,.22,.12))
    elif kind=='mutant':
        flesh=mat('cold_flesh',(.22,.14,.12));dark=mat('damp_fabric',(.08,.10,.082));crust=mat('mottled_skin',(.29,.16,.15))
    wide=.42 if kind=='mushroom' else .28
    ico('pelvis',(0,.04,.87),(wide*.74,.22,.24),dark,body,2)
    ico('stooped torso',(0,.03,1.31),(wide,.29,.48),flesh if kind=='mutant' else dark,body,2)
    ico('neck',(0,-.11,1.66),(.15,.15,.16),flesh,body,1)
    ico('head',(0,-.15,1.78),(.18,.18,.22),flesh,body,2)
    for s in (-1,1):
        ico('eye_socket',(s*.07,-.315,1.80),(.055,.033,.043),eyes,body,1)
    ico('jaw',(0,-.24,1.65),(.13,.12,.09),crust,body,1)
    joints=[]
    for s in (-1,1):
        joints.append(limb('leg_'+str(s),body,(s*wide*.53,.02,.86),(s*.04,.07,-.42),(s*.09,-.12,-.76),dark,.13))
        joints.append(limb('arm_'+str(s),body,(s*wide*.92,-.02,1.49),(s*.16,-.09,-.38),(s*.2,-.29,-.79 if kind=='mutant' else -.65),flesh,.105,crust))
    if kind=='mushroom':
        for i in range(14):
            a=R.uniform(-pi/2,pi/2);x=R.uniform(-.38,.38);z=R.uniform(1.14,1.8)
            s=R.uniform(.19,.38);ico('spore_bladder',(x,.27+R.uniform(.05,.24),z),(s,s*.93,s*1.16),crust if i%3 else gills,body,2)
            for k in range(2):ico('surface nodules',(x+R.uniform(-.09,.09),.39,z+s*.65),(.05,.07,.045),gills,body,1)
        for i in range(4):
            x=R.uniform(-.34,.34);z=R.uniform(1.25,1.65)
            beam('fungal stalk',(x,.24,z),(x,.36,z+.22),.05,.08,gills,body)
            ico('fungal cap',(x,.36,z+.24),(.19,.15,.08),crust,body,2)
    else:
        for i in range(15):
            x=R.uniform(-wide,wide);z=R.uniform(1.05,1.6)
            ico('broken crust',(x,-.18,z),(.09,.08,.13),crust,body,1)
        if kind=='mutant':
            for i in range(7):
                x=R.uniform(-.23,.23);z=R.uniform(1.4,1.7)
                beam('deformed spine',(x,.20,z),(x,.46,z+.14),.075,.016,crust,body)
        else:
            for i in range(4):box('crust plate',(R.uniform(-.22,.22),-.25,1.1+i*.14),(.13,.045,.10),crust,body,R.uniform(-.5,.5))
    return root,body,joints,kind

def export(name,fn):
    reset();root,body,joints,kind=fn()
    merge_parts(root)
    animation(root,body,joints,kind)
    meshes=[o for o in root.children_recursive if o.type=='MESH']
    print('QA',name,len(meshes),sum(len(o.data.polygons) for o in meshes),[m.name for m in bpy.data.materials])
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',use_selection=True,export_animations=True,export_animation_mode='NLA_TRACKS',export_materials='EXPORT')
    # Editable source per creature.
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(name+'.blend')))

for name,fn in [('lamp_lore',lamp),('slime_lore',slime),('fused_lore',fused),('mushroom_lore',lambda:humanoid('mushroom')),('possessed_lore',lambda:humanoid('possessed')),('mutant_lore',lambda:humanoid('mutant'))]:
    export(name,fn)


"""Deterministic original ocular arachnids: Blender geometry, PBR and 60 Hz rigs.
Blender + bundled NumPy only; reference image is inspiration, not a build input.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import math
from pathlib import Path
import random
import struct
import sys
import bpy
import numpy as np
from mathutils import Vector, Quaternion

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import prepare_forest_mobs as meshlib
import forest_surface
ROOT = TOOLS.parent
FPS = 60
SEED = 20261210
DURATIONS = dict(idle=2.0, walk=.8, run=.48, gaze=2.4, stare=1.5,
                 jump=.35, land=.55, skewer=1.25, bite=.8, hit=.35, death=1.2)
CONTACTS = dict(gaze=.8, stare=.7, skewer=.6, bite=.3, jump=.35, land=0.0)
JOINTS = {}
PARENTS = {}
LEGS = []
PARTS = []
SAC = []
RIG = None
BABY = False
SCALE = 1.0
MATERIALS = {}


def bone(name, head, tail, parent='pelvis'):
    JOINTS[name] = (tuple(head), tuple(tail))
    PARENTS[name] = (parent, False)


def add(obj, bind, sac=False):
    meshlib.rigid_weight(obj, bind)
    (SAC if sac else PARTS).append(obj)
    return obj


def uv_grid(obj, cols, rows):
    uv = obj.data.uv_layers.new(name='UVMap')
    for face in obj.data.polygons:
        for loop in face.loop_indices:
            index = obj.data.loops[loop].vertex_index
            uv.data[loop].uv = ((index % cols) / (cols - 1), (index // cols) / (rows - 1))


def grid(name, rows, material, bind, sac=False):
    cols = len(rows[0])
    faces = []
    for j in range(len(rows)-1):
        for i in range(cols-1):
            a = j*cols+i
            faces.append((a, a+1, a+cols+1, a+cols))
    obj = meshlib.link_mesh(name, [p for row in rows for p in row], faces, MATERIALS[material])
    uv_grid(obj, cols, len(rows))
    return add(obj, bind, sac)


def tube(name, path, radii, material, bind, sides=10, sac=False):
    path = [Vector(p) for p in path]
    rows = []
    for j, point in enumerate(path):
        direction = path[min(j+1,len(path)-1)]-path[max(0,j-1)]
        a,b = meshlib.frame_vectors(direction.normalized())
        rows.append([point+radii[j]*(a*math.cos(i*math.tau/sides)+b*math.sin(i*math.tau/sides)) for i in range(sides+1)])
    if sides>=6 and max(radii)>.025 and (path[-1]-path[0]).length>.001:
        # Convex overlapping end caps, not black open pipe rims at the joints.
        for end,sign in [(0,-1),(-1,1)]:
            direction=(path[1]-path[0]).normalized() if end==0 else (path[-1]-path[-2]).normalized()
            a,b=meshlib.frame_vectors(direction)
            radius=radii[end]
            caps=[]
            for advance,width in [(radius*.42,radius*.72),(radius*.70,.0001)]:
                center=path[end]+direction*advance*sign
                caps.append([center+width*(a*math.cos(i*math.tau/sides)+b*math.sin(i*math.tau/sides)) for i in range(sides+1)])
            rows=(list(reversed(caps))+rows) if end==0 else rows+caps
    return grid(name, rows, material, bind, sac)


def smooth_support(obj):
    if BABY: return obj
    # Smooth the continuous supporting flesh while leaving separate torn flaps
    # and sinew edges authored. Weld only the coincident parametric UV seam.
    bm=meshlib.bmesh.new(); bm.from_mesh(obj.data)
    meshlib.bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=.00001)
    bm.to_mesh(obj.data); bm.free()
    meshlib.set_active(obj)
    modifier=obj.modifiers.new('Organic socket support','SUBSURF')
    modifier.levels=1; modifier.render_levels=1
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    return obj


def sphere(name, center, radius, material, bind, segments=64, rings=36, sac=False, distort=0.0):
    # Polar axis +Y; exact parametric UVs reserve the anterior face for iris detail.
    c = Vector(center)
    rows = []
    for j in range(rings+1):
        theta = .0001+(math.pi-.0002)*j/rings
        row = []
        for i in range(segments+1):
            a = math.tau*i/segments
            wobble = 1+distort*math.sin(7*a+theta*13)*math.sin(theta)**2
            row.append(c+Vector((radius[0]*math.sin(theta)*math.cos(a)*wobble,
                                  radius[1]*math.cos(theta)*wobble + (.045*math.exp(-(theta/.63)**4) if material=='Eye' else 0),
                                  radius[2]*math.sin(theta)*math.sin(a)*wobble)))
        rows.append(row)
    return grid(name, rows, material, bind, sac)


def image_material(name, size, work):
    v,u = np.mgrid[0:size,0:size].astype(np.float32)/(size-1)
    angle = u*math.tau
    fine = (np.sin(u*1531+np.sin(v*133))*np.sin(v*1291-u*71)+1)*.5
    broad = (np.sin(u*31+np.sin(v*17)*2)+np.sin(v*39-u*13)+2)*.25
    fibers = np.sin(u*617+np.sin(v*53)*3)*.5+.5
    height = broad*.2+fine*.05
    if name == 'Eye':
        theta = v*math.pi
        radial = np.sin(angle*191+np.sin(angle*43)*2+theta*41)*.5+.5
        rays = np.sin(angle*317+theta*119+np.sin(angle*37))* .5+.5
        iris = np.clip((.66-theta)*90,0,1)
        limbus = np.exp(-((theta-.64)/.024)**2)
        crypts = np.power(np.maximum(0,np.sin(angle*71+np.sin(theta*21)*1.8)),7)
        collarette = np.exp(-((theta-(.34+.018*np.sin(angle*29)))/.035)**2)
        gold = np.clip(.5+.4*np.sin(angle*7+theta*8)+.25*np.sin(angle*17-theta*19),0,1)
        pigment = np.stack((.09+.24*gold+.15*radial, .20+.19*radial+.08*rays, .035+.055*rays),-1)
        pigment *= (1-.60*crypts[...,None]*(.35+.65*collarette[...,None]))
        pigment += collarette[...,None]*np.array([.12,.08,.01])
        vessel = np.zeros_like(u)
        for k in range(17):
            branch = (k+.37*math.sin(k*7))*math.tau/17
            start = .68+.17*(.5+.5*math.sin(k*13))
            center = branch+.07*np.sin(theta*(7+k%4)+k)+.018*np.sin(theta*39+k)
            d = np.abs(np.arctan2(np.sin(angle-center),np.cos(angle-center)))
            width = (.0025+.0025*theta)*(.8+.3*math.sin(k*2))
            vessel = np.maximum(vessel,np.exp(-(d/width)**2)*np.clip((theta-start)*7,0,1))
            for twig in range(4):
                split = .82+twig*.27+.12*math.sin(k*5+twig)
                fork = center+(1 if twig%2 else -1)*.26*np.maximum(split+.35-theta,0)+.012*np.sin(theta*57+k+twig)
                d = np.abs(np.arctan2(np.sin(angle-fork),np.cos(angle-fork)))
                active = np.clip((theta-start-.04*twig)*10,0,1)*np.clip((split+.35-theta)*10,0,1)
                vessel = np.maximum(vessel,.60*np.exp(-(d/(width*.47))**2)*active)
        sclera = np.stack((.68+.13*broad,.62+.12*broad,.45+.12*broad),-1)
        sclera = sclera*(1-vessel[...,None]*.78)+np.array([.31,.016,.027])*vessel[...,None]*.8
        color = sclera*(1-iris[...,None])+pigment*iris[...,None]
        color *= (1-limbus[...,None]*.72)
        # No painted pupil: its actual moving aperture is a separate skinned disk.
        height = .5+radial*.018*iris+vessel*.012
        rough = .18+.065*fine
    elif name == 'Flesh':
        sinew = np.power(np.maximum(0,np.sin(u*125+np.sin(v*19)*6)),10)
        marbling = np.power(np.maximum(0,np.sin(u*47+np.sin(v*23)*3)),5)
        color = np.stack((.13+.21*broad+.12*sinew+.10*marbling,.026+.058*broad+.055*sinew+.035*marbling,.038+.042*broad+.04*sinew),-1)
        height = .3+fibers*.10+sinew*.16+fine*.04
        rough = .38+.20*fine
    elif name == 'Sac':
        web = np.maximum(np.power(np.maximum(0,np.sin(u*211+np.sin(v*35)*1.5)),16), np.power(np.maximum(0,np.sin(v*237+u*43)),18))
        eggs = np.sin(u*37+np.sin(v*19))*np.sin(v*43)
        color = np.stack((.68+.18*broad+.1*web,.69+.17*broad+.1*web,.57+.20*broad+.13*web),-1)
        color *= (1-.12*np.maximum(0,eggs)[...,None])
        height = .35+web*.3+eggs*.09
        rough = .42+.15*fine
    elif name == 'Goop':
        color = np.stack((.18+.13*broad,.28+.19*broad,.025+.025*broad),-1)
        rough = .09+.05*fine
        height = broad*.05
    elif name == 'Pupil':
        color = np.stack((.002+fine*.001,.004+fine*.001,.001+fine*.001),-1)
        rough = np.full_like(u,.075)
        height = np.full_like(u,.5)
    else:
        bands = np.power(np.maximum(0,np.sin(v*97+np.sin(u*27))),8)
        mottling = (np.sin(u*43+np.sin(v*21)*3)*np.sin(v*61-u*13)+1)*.5
        color = np.stack((.075+.12*broad+.055*mottling+.03*bands,.040+.065*broad+.024*mottling,.025+.035*broad+.015*mottling),-1)
        height = .2+fibers*.08+bands*.15+fine*.09
        rough = .56+.24*fine
    mat = bpy.data.materials.new('Ocular_'+name)
    mat.use_nodes = True
    nodes,links = mat.node_tree.nodes,mat.node_tree.links
    bsdf = nodes.get('Principled BSDF')
    for suffix,pixels,data in [('albedo',np.clip(color,0,1),False),('normal',forest_surface.normal_map(height,.35 if name=='Eye' else 1.2),True),('roughness',rough,True)]:
        image = meshlib.new_image('Ocular_'+name+'_'+suffix,size,pixels,data,work)
        tex = nodes.new('ShaderNodeTexImage'); tex.image=image
        if suffix=='normal':
            normal=nodes.new('ShaderNodeNormalMap'); links.new(tex.outputs['Color'],normal.inputs['Color']); links.new(normal.outputs['Normal'],bsdf.inputs['Normal'])
        else: links.new(tex.outputs['Color'],bsdf.inputs['Base Color' if suffix=='albedo' else 'Roughness'])
    bsdf.inputs['Metallic'].default_value=0
    bsdf.inputs['Specular IOR Level'].default_value=.28 if name=='Chitin' else .38
    if name in ('Eye','Pupil','Goop','Flesh'):
        bsdf.inputs['Coat Weight'].default_value=.20 if name=='Flesh' else .48
        bsdf.inputs['Coat Roughness'].default_value=.22 if name=='Flesh' else .10
    MATERIALS[name]=mat


def anatomy():
    bone('pelvis',(0,0,1.15),(0,0,1.40),'root')
    bone('head',(0,.08,1.30),(0,.40,1.30))
    bone('pupil',(0,.837,1.30),(0,.94,1.30),'head')
    bone('lid_upper',(0,.05,1.30),(0,.05,1.60),'head')
    bone('lid_lower',(0,.05,1.30),(0,.05,1.00),'head')
    bone('jaw',(0,.22,.83),(0,.53,.66),'head')
    bone('sac',(0,-.40,1.33),(0,-.95,1.50))
    # One connected open socket/thorax shell, not joined intersecting body spheres.
    rows=[]
    profile=[(.40,.625,.63,1.30),(.25,.73,.72,1.30),(.05,.77,.72,1.29),(-.20,.73,.64,1.26),(-.48,.62,.53,1.24),(-.76,.48,.40,1.22),(-.98,.28,.29,1.22),(-1.10,.03,.05,1.22)]
    sides=96 if not BABY else 24
    if not BABY:
        control=[np.array(p) for p in profile]
        profile=[]
        for k in range(len(control)-1):
            a,b,c,d=control[max(0,k-1)],control[k],control[k+1],control[min(k+2,len(control)-1)]
            for step in range(4):
                t=step/4
                profile.append(.5*((2*b)+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t*t*t))
        profile.append(control[-1])
    for j,(y,rx,rz,z) in enumerate(profile):
        rows.append([(rx*math.cos(a)*(1+.018*math.sin(a*7+j*.15)),y+.012*math.sin(a*9+j*.3),z+rz*math.sin(a)*(1+.025*math.sin(a*5+j*.17))) for a in [i*math.tau/sides for i in range(sides+1)]])
    smooth_support(grid('Continuous torn socket thorax',rows,'Flesh','pelvis'))
    sphere('Exposed veined eye',(0,.15,1.30),(.65,.65,.65),'Eye','head',96 if not BABY else 32,56 if not BABY else 20)
    # Convex aqueous corneal front is part of the globe; the aperture sits above it.
    rows=[]
    for j in range(9 if not BABY else 4):
        r=.0001+.135*j/(8 if not BABY else 3)
        rows.append([(r*math.cos(a),.15+math.sqrt(.65**2-r*r)+.045*math.exp(-(math.asin(r/.65)/.63)**4)+.006,1.30+r*math.sin(a)) for a in [i*math.tau/(64 if not BABY else 24) for i in range((64 if not BABY else 24)+1)]])
    grid('Contractile pupil',rows,'Pupil','pupil')
    # Rolled torn upper/lower tissues have their own peeling hinges.
    for upper in (True,False):
        rows=[]
        for j in range(9):
            row=[]
            for i in range(sides//2+1):
                a=(i/(sides//2)*math.pi)+(0 if upper else math.pi)
                r=.615+j*.018+.015*math.sin(a*7+j*.6)+.009*math.sin(a*13+j*.4)
                y=.40-j*.028+.024*math.sin(a*5)+.025*math.sin(j*1.5+a*11)
                row.append((r*math.cos(a),y,1.30+r*math.sin(a)))
            rows.append(row)
        smooth_support(grid('Peeling upper lid' if upper else 'Peeling lower lid',rows,'Flesh','lid_upper' if upper else 'lid_lower'))
        if not BABY:
            for k in range(7):
                a=(k+.35+.19*math.sin(k*8))*math.pi/7+(0 if upper else math.pi)
                radial=Vector((math.cos(a),0,math.sin(a)))
                tangent=Vector((-math.sin(a),0,math.cos(a)))
                anchor=Vector((.65*math.cos(a),.43,1.30+.65*math.sin(a)))
                width=.045+.025*(.5+.5*math.sin(k*3))
                length=.09+.09*(.5+.5*math.sin(k*7+2))
                flap=[]
                for j in range(7):
                    t=j/6
                    center=anchor+radial*length*t+Vector((0,.06*math.sin(t*math.pi)-.09*t,-.025*t*t))
                    flap.append([center+tangent*(i/4-.5)*width*(1-.80*t)+Vector((0,.018*math.cos(i*math.pi/2+t*4),0)) for i in range(5)])
                grid('Torn folded palpebral tissue',flap,'Flesh','lid_upper' if upper else 'lid_lower')
                if k%2:
                    tube('Socket sinew bridge',[anchor,anchor+radial*.08+Vector((.03,.035,-.035)),anchor+radial*.16+Vector((.045,-.055,-.025))],[.009,.003,.008],'Flesh','lid_upper' if upper else 'lid_lower',5)
    rng=random.Random(SEED)
    mouth=[]
    for j in range(7):
        r=.001+j/6
        mouth.append([(.27*r*math.cos(a),.46+.16*r*r,.56+.17*r*math.sin(a)) for a in [i*math.tau/32 for i in range(33)]])
    grid('Recessed cheliceral mouth cavity',mouth,'Pupil','jaw')
    rim=[(.28*math.cos(a),.63+.012*math.sin(a*7),.56+.18*math.sin(a)) for a in [i*math.tau/32 for i in range(33)]]
    tube('Wet mouth lip',rim,[.027+.008*math.sin(i*1.7) for i in range(33)],'Flesh','jaw',7)
    for sign in (-1,1):
        sphere('Cheliceral flexor',(sign*.255,.43,.79),(.13,.15,.18),'Flesh','jaw',20 if not BABY else 10,12 if not BABY else 6)
        fang=[]
        for j in range(11):
            t=j/10
            fang.append((sign*(.30+.075*math.sin(t*math.pi)-.19*t*t),.43+.43*t,.80-.42*math.sin(t*math.pi*.78)))
        tube('Curved fang mandible',fang,[.105*(1-j/10)**1.15+.002 for j in range(11)],'Chitin','jaw',14 if not BABY else 7)
        for k in range(4 if not BABY else 2):
            tube('Cheliceral tooth',[(sign*(.25+k*.025),.59,.69-k*.04),(sign*.11,.73,.65-k*.04)],[.026,.001],'Chitin','jaw',5)
    for side,sign in [('l',-1),('r',1)]:
        for index in range(4):
            y=.42-index*.34
            hip=Vector((sign*.57,y,1.22))
            knee=Vector((sign*(1.36+.10*math.sin(index)),y+(.60-index*.36),1.72+.13*math.sin(index*1.8)))
            foot=Vector((sign*(1.78-.08*index),y+(.90-index*.58),.065))
            tag=f'{index}_{side}'
            bone('coxa_'+tag,(sign*.42,y,1.19),hip)
            bone('femur_'+tag,hip,knee,'coxa_'+tag)
            bone('tibia_'+tag,knee,foot,'femur_'+tag)
            bone('tarsus_'+tag,foot,foot+Vector((0,.13,-.045)),'tibia_'+tag)
            LEGS.append((tag,hip,knee,foot,sign,index))
            for pivot,direction,bind,radius in [(hip,(knee-hip).normalized(),'coxa_'+tag,.125),(knee,(foot-knee).normalized(),'tibia_'+tag,.105)]:
                collar=[pivot+direction*t for t in (-.10,-.06,0,.06,.12)]
                tube('Articulated overlapping chitin collar',collar,[radius*.58,radius*.91,radius,radius*.83,radius*.55],'Chitin',bind,16 if not BABY else 7)
            for label,a,b,radius in [('coxa',Vector((sign*.42,y,1.19)),hip,.15),('femur',hip,knee,.105),('tibia',knee,foot,.078)]:
                name=label+'_'+tag
                direction=(b-a).normalized(); cross,other=meshlib.frame_vectors(direction)
                curve=Vector((sign*.055,.035*math.sin(index*3+sign),.035 if label=='femur' else 0))
                count_rows=17 if not BABY else 9
                path=[a.lerp(b,t)+curve*math.sin(t*math.pi) for t in [j/(count_rows-1) for j in range(count_rows)]]
                radii=[]
                for j in range(count_rows):
                    t=j/(count_rows-1)
                    swell=.85+.27*math.exp(-((t-.12)/.12)**2)-.48*t
                    plates=.08*max(0,math.sin(t*math.pi*6))**3
                    radii.append(radius*(swell+plates))
                tube(label+' curved imbricated carapace',path,radii,'Chitin',name,16 if not BABY else 7)
                if label!='coxa':
                    if not BABY:
                        for ridge in range(3):
                            angle=ridge*math.tau/3+.4
                            outward=cross*math.cos(angle)+other*math.sin(angle)
                            rail=[path[j]+outward*radii[j]*.92 for j in range(2,count_rows-2)]
                            tube('Raised longitudinal chitin ridge',rail,[.009]*len(rail),'Chitin',name,5)
                    count=(140 if label=='tibia' else 110) if not BABY else 3
                    for h in range(count):
                        cluster=h%13
                        t=.14+.69*cluster/12+rng.uniform(-.018,.018)
                        angle=cluster*2.399+sign*.4+rng.uniform(-.38,.38)
                        outward=cross*math.cos(angle)+other*math.sin(angle)
                        start=a.lerp(b,t)+curve*math.sin(t*math.pi)+outward*radius*(.90-.43*t)
                        spine=h%37==0
                        length=rng.uniform(.045,.12) if not spine else rng.uniform(.12,.18)
                        tube('Clumped exported fine seta',[start,start+outward*length*.65-direction*.022,start+outward*length-direction*.045],[.0023 if not spine else .010,.0015 if not spine else .004,.00035],'Chitin',name,3)
            tube('Hooked tarsal claw',[foot,foot+Vector((0,.09,-.018)),foot+Vector((0,.16,-.048))],[.038,.022,.001],'Chitin','tarsus_'+tag,7 if not BABY else 4)
    if not BABY:
        sphere('Dorsal egg envelope',(0,-.79,1.55),(.67,.83,.75),'Sac','sac',64,40,True,.035)
        # Real sparse web filaments across the silhouette, merged into the isolated sac.
        for k in range(23):
            a=k*math.tau/23
            path=[]
            for j in range(18):
                t=.12+(math.pi-.24)*j/17
                phase=a+.17*math.sin(t*3+k)
                path.append((.684*math.sin(t)*math.cos(phase),-.79+.846*math.cos(t),1.55+.765*math.sin(t)*math.sin(phase)))
            tube('Sac silk filament',path,[.004]*18,'Sac','sac',3,True)
        for k,(x,drop) in enumerate([(-.245,.31),(-.07,.18),(.13,.43),(.265,.24)]):
            tube('Uneven hanging mucous drop',[(x,.66,.67),(x+.018,.74,.67-drop*.35),(x-.014,.75,.67-drop*.85),(x+.005,.75,.67-drop)],[.012,.006,.003,.011],'Goop','jaw',7)
        for k in range(2):
            bridge=[(-.24+.48*t,.68+.035*math.sin(t*math.pi),.64-k*.07-.11*math.sin(t*math.pi)) for t in [j/12 for j in range(13)]]
            tube('Viscous cheliceral drool bridge',bridge,[.008-.004*math.sin(j/12*math.pi) for j in range(13)],'Goop','jaw',6)


def solve_leg(tag, hip, knee, foot, target, body_offset):
    a=hip+body_offset
    length1=(knee-hip).length; length2=(foot-knee).length
    delta=target-a; distance=min(delta.length,length1+length2-.0001)
    direction=delta.normalized()
    pole=knee-a; pole=(pole-direction*pole.dot(direction)).normalized()
    along=(length1*length1-length2*length2+distance*distance)/(2*distance)
    elbow=a+direction*along+pole*math.sqrt(max(0,length1*length1-along*along))
    q1=(knee-hip).rotation_difference(elbow-a)
    q2=(foot-knee).rotation_difference(target-elbow)
    for name,world,parent in [('femur_'+tag,q1,Quaternion()),('tibia_'+tag,q2,q1),('tarsus_'+tag,Quaternion(),q2)]:
        pb=RIG.pose.bones[name]; rest=pb.bone.matrix_local.to_quaternion()
        pb.rotation_quaternion=rest.inverted() @ parent.inverted() @ world @ rest


def pose(clip,t):
    meshlib.reset_pose(RIG)
    duration=DURATIONS[clip]; p=t/duration
    if clip in ('walk','run'): p=t/(round(duration*FPS)/FPS)
    key=meshlib.keyed
    offset=Vector((0,0,0))
    if clip=='idle': offset.z=.012*math.sin(p*math.tau)
    if clip in ('walk','run'): offset.z=.018*math.sin(p*math.tau*2)
    if clip=='jump': offset.z=key(t,[(0,0),(.23,-.22),(.35,.12)])
    if clip=='land': offset.z=key(t,[(0,-.20),(.12,-.28),(.55,0)])
    if clip=='skewer': offset.z=key(t,[(0,0),(.4,.18),(.6,-.12),(1.25,0)])
    if clip=='bite': offset.y=key(t,[(0,0),(.18,-.06),(.3,.20),(.8,0)])
    if clip=='hit': offset.y=-.1*math.sin(p*math.pi)
    if clip=='death': offset.z=-.69*meshlib.smoothstep(0,.85,t)
    meshlib.set_pelvis_offset(RIG,offset*SCALE)
    for tag,hip,knee,foot,sign,index in LEGS:
        target=foot.copy()
        if clip in ('walk','run'):
            stride=.85 if clip=='walk' else 1.35
            phase=(p+(.5 if (index+(sign==1))%2 else 0))%1
            y,z,_=meshlib.foot_target(phase,0,.58 if clip=='walk' else .45,stride,.15 if clip=='walk' else .28)
            target.y+=y; target.z+=z
        if clip=='skewer' and index==0:
            target.y+=key(t,[(0,0),(.40,-.15),(.60,.64),(.78,.56),(1.25,0)])
            target.z+=key(t,[(0,0),(.40,1.25),(.50,1.30),(.60,.65),(.80,.50),(1.25,0)])
            target.x+=sign*key(t,[(0,0),(.35,-.35),(.50,-.65),(.60,-1.48),(.80,-1.45),(1.25,0)])
        if clip=='jump':
            target.z+=key(t,[(0,0),(.25,0),(.35,.42)])
            target.x*=1-.15*meshlib.smoothstep(.24,.35,t)
        if clip=='death':
            w=meshlib.smoothstep(.1,1.2,t)
            target.x*=1-.55*w; target.y*=1-.32*w; target.z+=.22*w
        solve_leg(tag,hip*SCALE,knee*SCALE,foot*SCALE,target*SCALE,offset*SCALE)
    if clip in ('gaze','stare'):
        release=CONTACTS[clip]
        w=key(t,[(0,0),(release-.12,1),(duration-.18,1),(duration,0)])
        dilation=1+(.65 if clip=='gaze' else -.48)*w
        RIG.pose.bones['pupil'].scale=(dilation,1,dilation)
        meshlib.set_axis_rotation(RIG.pose.bones['lid_upper'],-.25*w,Vector((1,0,0)))
        meshlib.set_axis_rotation(RIG.pose.bones['lid_lower'],.24*w,Vector((1,0,0)))
    if clip=='bite':
        meshlib.set_axis_rotation(RIG.pose.bones['jaw'],key(t,[(0,0),(.16,.48),(.3,-.22),(.46,-.13),(.8,0)]),Vector((1,0,0)))
    if clip=='death':
        RIG.pose.bones['pupil'].scale=(1.28,1,1.28)
        meshlib.set_axis_rotation(RIG.pose.bones['jaw'],.35*meshlib.smoothstep(0,.5,t))
    bpy.context.view_layer.update()
    if clip=='death':
        # Ground the actual fangs/body, not merely the joint origin. This is
        # baked presentation; the physics root and stationary root bone stay put.
        minimum=meshlib.mesh_min_z(meshlib.MESH)
        if minimum < .008*SCALE:
            meshlib.set_pelvis_offset(RIG,offset*SCALE+Vector((0,0,.008*SCALE-minimum)))
            bpy.context.view_layer.update()


def actions():
    RIG.animation_data_create(); result=[]
    for clip,duration in DURATIONS.items():
        action=bpy.data.actions.new('Ocular_'+clip.capitalize()); action.use_fake_user=True
        RIG.animation_data.action=action
        frames=round(duration*FPS)
        for frame in range(frames+1):
            pose(clip,frame/FPS)
            for pb in RIG.pose.bones:
                pb.keyframe_insert('rotation_quaternion',frame=frame)
                if pb.name=='pelvis': pb.keyframe_insert('location',frame=frame)
                if pb.name=='pupil': pb.keyframe_insert('scale',frame=frame)
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        for point in curve.keyframe_points: point.interpolation='LINEAR'
        action.use_frame_range=True; action.frame_start=0; action.frame_end=frames
        result.append(action)
    RIG.animation_data.action=None; meshlib.reset_pose(RIG)
    return result


def metadata(output, meshes):
    doc,raw=meshlib.glb_document(output)
    accessors=doc['accessors']
    triangles=sum(accessors[p['indices']]['count']//3 for m in doc['meshes'] for p in m['primitives'])
    vertices=sum(accessors[p['attributes']['POSITION']]['count'] for m in doc['meshes'] for p in m['primitives'])
    positions=[v.co for obj in meshes for v in obj.data.vertices]
    low=[min(p[i] for p in positions) for i in range(3)]; high=[max(p[i] for p in positions) for i in range(3)]
    clips={}
    for a in doc['animations']:
        times=[accessors[s['input']] for s in a['samplers']]
        duration=max(x['max'][0] for x in times)-min(x['min'][0] for x in times)
        key=a['name'].removeprefix('Ocular_').lower()
        clips[key]={'name':a['name'],'duration':duration,'loop':key in ('idle','walk','run'),'samples':max(x['count'] for x in times)}
        if key in CONTACTS: clips[key]['contact']=CONTACTS[key]
    # Measure exported stationary-root tracks, rather than asserting drift.
    json_length=struct.unpack_from('<I',raw,12)[0]
    binary_start=20+json_length+8
    root_drift=0.0
    for animation in doc['animations']:
        for channel in animation['channels']:
            target=channel['target']
            if target['path']!='translation' or doc['nodes'][target['node']].get('name')!='root': continue
            accessor=accessors[animation['samplers'][channel['sampler']]['output']]
            view=doc['bufferViews'][accessor['bufferView']]
            values=np.frombuffer(raw,dtype='<f4',count=accessor['count']*3,offset=binary_start+view.get('byteOffset',0)+accessor.get('byteOffset',0)).reshape(-1,3)
            root_drift=max(root_drift,float(np.linalg.norm(values-values[0],axis=1).max()))
    gait_measurements={}
    for gait,stride,duty in [('walk',.85,.58),('run',1.35,.45)]:
        duration=round(DURATIONS[gait]*FPS)/FPS
        samples=[]
        for phase in (0,.1,.2,.3,.4):
            pose(gait,phase*duration)
            samples.append(RIG.pose.bones['tarsus_0_l'].head.copy())
        measured=abs(samples[-1].y-samples[0].y)/.4
        gait_measurements[gait]={'stride_metres':measured,'stance_height_spread':max(v.z for v in samples)-min(v.z for v in samples),'nominal_speed':measured/duration}
    pose('skewer',CONTACTS['skewer'])
    skewer_contacts={}
    for tag,hip,knee,foot,sign,index in LEGS:
        if index!=0: continue
        pb=RIG.pose.bones['tarsus_'+tag]
        rest_tip=(foot+Vector((0,.16,-.048)))*SCALE
        tip=pb.matrix @ (pb.bone.matrix_local.inverted() @ rest_tip)
        skewer_contacts['left' if sign<0 else 'right']=[float(tip.x),float(tip.z),float(-tip.y)]
    # F9 placement and culling use the deformed envelope, including all eight
    # leg sweeps and the optional sac. Read every baked 60 Hz sample in place.
    animated_low=np.full(3,np.inf); animated_high=np.full(3,-np.inf)
    scratch={obj.name:np.empty(len(obj.data.vertices)*3,dtype=np.float32) for obj in meshes}
    clip_bounds={}
    for key,clip in clips.items():
        action=bpy.data.actions[clip['name']]
        RIG.animation_data.action=action
        if action.slots: RIG.animation_data.action_slot=action.slots[0]
        cmin=np.full(3,np.inf); cmax=np.full(3,-np.inf)
        for frame in range(round(clip['duration']*FPS)+1):
            bpy.context.scene.frame_set(frame)
            graph=bpy.context.evaluated_depsgraph_get()
            for obj in meshes:
                evaluated=obj.evaluated_get(graph)
                values=scratch[obj.name]
                evaluated.data.vertices.foreach_get('co',values)
                points=values.reshape(-1,3)
                cmin=np.minimum(cmin,points.min(axis=0)); cmax=np.maximum(cmax,points.max(axis=0))
        animated_low=np.minimum(animated_low,cmin); animated_high=np.maximum(animated_high,cmax)
        clip_bounds[key]={'min':[float(cmin[0]),float(cmin[2]),float(-cmax[1])],'max':[float(cmax[0]),float(cmax[2]),float(-cmin[1])]}
    RIG.animation_data.action=None
    meshlib.reset_pose(RIG)
    data={'id':output.stem.removeprefix('ironwood_'),'authoring_tool':'Blender '+bpy.app.version_string,'seed':SEED,
          'license':'CC-BY-NC-SA-4.0','source':'Original repository geometry, pigment fields, rig and motion; reference image not distributed.',
          'sha256':hashlib.sha256(raw).hexdigest(),'triangles':triangles,'vertices':vertices,'bones':len(doc['skins'][0]['joints']),
          'materials':[m['name'] for m in doc['materials']],'embedded_images':len(doc.get('images',[])),
          'textures':{n:{'size':int(next(node.image.size[0] for node in m.node_tree.nodes if node.type=='TEX_IMAGE')),'maps':['albedo_srgb','normal_opengl','roughness_linear']} for n,m in MATERIALS.items()},
          'bounds':{'min':[low[0],low[2],-high[1]],'max':[high[0],high[2],-low[1]]},
          'animated_bounds_m':{'min':[float(animated_low[0]),float(animated_low[2]),float(-animated_high[1])],'max':[float(animated_high[0]),float(animated_high[2]),float(-animated_low[1])]},
          'clip_bounds_m':clip_bounds,
          'attack_contacts_m':{'skewer':{'time':CONTACTS['skewer'],**skewer_contacts}},
          'source_sha256':{str(path.relative_to(ROOT)):hashlib.sha256(path.read_bytes()).hexdigest() for path in (Path(__file__),TOOLS/'prepare_forest_mobs.py',TOOLS/'forest_surface.py')},
          'export':{'format':'GLB','animation_mode':'NLA_TRACKS','force_sampling':True,'fps':FPS,'embedded_images':True},
          'forward':'-Z','up':'+Y','units':'metres','visual_scale':SCALE,'root_translation_drift':root_drift,
          'eye_center':[0,1.3*SCALE,-.15*SCALE],'eye_radius':.65*SCALE,'clips':clips,
          'stride':{key:value['stride_metres'] for key,value in gait_measurements.items()},'gait_measurements':gait_measurements,'gait':{'walk_duty':.58,'run_duty':.45,'alternating_tetrapod':True},
          'sac_mesh':None if BABY else 'OcularEggSac','mesh_names':[o.name for o in meshes],
          'hair':'Tapered three-sided geometry, merged into body surface; no particles or alpha overdraw',
          'rig':'Eight coxa/femur/tibia/tarsus chains, analytic two-link IK baked to quaternion channels; head/jaw/pupil/lids/sac',
          'pupil':'Nonzero local X/Z scaling of convex aperture, baked in gaze/stare; lid peeling on independent hinges',
          'cornea':'Integrated anterior convex bulge with portable clearcoat wet surface; no renderer-dependent transmission extension'}
    output.with_suffix('.json').write_text(json.dumps(data,indent=2)+'\n')
    print('OCULAR_MEASUREMENTS',json.dumps(data))


def captures(work):
    scene=bpy.context.scene; scene.render.engine='CYCLES'; scene.cycles.samples=24
    scene.cycles.use_denoising=True; scene.cycles.max_bounces=5
    scene.render.resolution_x=960; scene.render.resolution_y=720; scene.render.resolution_percentage=100
    scene.world=bpy.data.worlds.new('Neutral studio'); scene.world.use_nodes=True
    scene.world.node_tree.nodes['Background'].inputs['Color'].default_value=(.14,.16,.19,1)
    scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value=.45
    bpy.ops.mesh.primitive_plane_add(size=200*SCALE,location=(0,0,-.003*SCALE))
    floor=bpy.context.object; floor.name='Review ground only'
    floor_material=bpy.data.materials.new('Review ground'); floor_material.use_nodes=True
    floor_material.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value=(.11,.13,.15,1)
    floor_material.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value=.85
    floor.data.materials.append(floor_material)
    target=Vector((0,0,1.15))*SCALE
    for name,loc,power,size in [('Key',(2,4,5),800,3),('Fill',(-3,2,2.8),500,3),('Rim',(0,-4,4),950,2)]:
        meshlib._add_area_light(name,Vector(loc)*SCALE,(1,.88,.75) if name=='Key' else (.75,.85,1),power*SCALE*SCALE,size*SCALE)
    camera_data=bpy.data.cameras.new('Ocular review'); camera_data.type='ORTHO'; camera_data.ortho_scale=5.1*SCALE
    camera=bpy.data.objects.new('Ocular review',camera_data); bpy.context.collection.objects.link(camera); scene.camera=camera
    views={'front':(0,6,2.1),'side':(6,0,2.1),'back':(0,-6,2.5),'threeq':(3.5,5,3.0)}
    review=[('idle',0,v) for v in views]
    if not BABY: review += [('gaze',.8,'front'),('stare',.7,'front'),('skewer',.4,'threeq'),('skewer',.6,'threeq'),('bite',.3,'threeq'),('death',1.2,'threeq')]+[('run',i*.06,'threeq') for i in range(8)]
    views['front_close']=(0,5,1.45)
    views['threeq_close']=(2.7,5,2.1)
    if not BABY: review += [('idle',0,'front_close'),('idle',0,'threeq_close'),('stare',.7,'front_close')]
    if not BABY:
        for view in ('front','side','threeq'):
            views['bare_'+view]=views[view]
            review.append(('idle',0,'bare_'+view))
    directory=work/'captures'; directory.mkdir(exist_ok=True)
    RIG.animation_data.action=None
    for clip,t,view in review:
        if not BABY: bpy.data.objects['OcularEggSac'].hide_render=view.startswith('bare_')
        pose(clip,t)
        camera.location=Vector(views[view])*SCALE
        close=view.endswith('_close')
        camera_data.ortho_scale=(1.85 if close else 5.1)*SCALE
        view_target=Vector((0,.18,1.30))*SCALE if close else target
        camera.rotation_euler=(view_target-camera.location).to_track_quat('-Z','Y').to_euler()
        scene.render.filepath=str(directory/f'{clip}_{t:.3f}_{view}.png')
        bpy.ops.render.render(write_still=True)


def main():
    global RIG,BABY,SCALE
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('species',choices=('ocular_spider','ocular_spiderling'))
    parser.add_argument('--no-captures',action='store_true')
    parser.add_argument('--captures-only',action='store_true')
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    BABY=args.species=='ocular_spiderling'; SCALE=.22 if BABY else 1.0
    work=ROOT/'.runtime'/'ocular-source'/args.species; work.mkdir(parents=True,exist_ok=True)
    if args.captures_only:
        bpy.ops.wm.open_mainfile(filepath=str(work/'authored.blend'))
        RIG=bpy.data.objects['OcularArmature']
        meshlib.MESH=bpy.data.objects['OcularBody']
        # Reconstruct rest-chain measurements without rebuilding meshes.
        for side,sign in [('l',-1),('r',1)]:
            for index in range(4):
                tag=f'{index}_{side}'
                a=RIG.data.bones['femur_'+tag]; b=RIG.data.bones['tibia_'+tag]
                LEGS.append((tag,a.head_local/SCALE,a.tail_local/SCALE,b.tail_local/SCALE,sign,index))
        captures(work); return
    meshlib.reset_scene(); bpy.context.scene.render.fps=FPS
    textures=work/'textures'; textures.mkdir(exist_ok=True)
    for name in ('Flesh','Chitin','Eye','Pupil')+(() if BABY else ('Sac','Goop')):
        image_material(name,(512 if BABY else (2048 if name=='Eye' else 1024)) if name!='Pupil' else 64,textures)
    anatomy()
    if BABY:
        for obj in PARTS:
            for v in obj.data.vertices: v.co*=SCALE
        for key,(a,b) in list(JOINTS.items()): JOINTS[key]=(tuple(Vector(a)*SCALE),tuple(Vector(b)*SCALE))
    meshlib.JOINTS=JOINTS; meshlib.PARENTS=PARENTS; meshlib.DEFORM=list(JOINTS)
    RIG=meshlib.build_armature(); RIG.name='OcularArmature'; RIG.data.name=RIG.name
    body=meshlib.join_parts(PARTS[0],PARTS[1:],'OcularBody')
    meshes=[body]
    if SAC: meshes.append(meshlib.join_parts(SAC[0],SAC[1:],'OcularEggSac'))
    for obj in meshes: meshlib.skin_to_rig(obj,RIG)
    meshlib.RIG=RIG; meshlib.MESH=body
    clips=actions()
    output=ROOT/'assets'/'characters'/'ocular'/('ironwood_'+args.species+'.glb'); output.parent.mkdir(parents=True,exist_ok=True)
    meshlib.setup_nla_and_export(clips,output)
    metadata(output,meshes)
    bpy.ops.wm.save_as_mainfile(filepath=str(work/'authored.blend'))
    if not args.no_captures: captures(work)


if __name__=='__main__': main()

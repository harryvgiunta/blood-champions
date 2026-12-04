"""Hearthstead's hide pell and sheaf man. Blender 5.1, no external sources.

blender -b --factory-startup --python-exit-code 1 -P tools/prepare_training_dummies.py
Sculpt in metres (Z up; the archers face the -Y side, +Z in Godot).
Named convex sections are also the cheap, corresponding physical surfaces;
thread, reeds and appliqué are batched as trim, never separate physics shapes.
"""
from bisect import bisect_right
from math import cos, pi, sin, sqrt, tau
from pathlib import Path
from random import Random

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets/props/training_dummies'
PIVOT = .46
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.unit_settings.system = 'METRIC'
bpy.context.scene.unit_settings.scale_length = 1.0


def material(name, rgb, roughness, texture=None, relief=False, metal=0.):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*rgb, 1.)
    mat.use_nodes = True
    tree = mat.node_tree
    bs = tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = (*rgb, 1.)
    bs.inputs['Roughness'].default_value = roughness
    bs.inputs['Metallic'].default_value = metal
    if texture:
        def tile(suffix):
            tex = tree.nodes.new('ShaderNodeTexImage')
            tex.image = bpy.data.images.load(str(ROOT / 'assets/world/textures' /
                                                (texture + suffix + '.png')), check_existing=True)
            return tex
        tree.links.new(tile('').outputs['Color'], bs.inputs['Base Color'])
        if relief:
            n = tree.nodes.new('ShaderNodeNormalMap')
            n.inputs['Strength'].default_value = .5
            tex = tile('_n')
            tex.image.colorspace_settings.name = 'Non-Color'
            tree.links.new(tex.outputs['Color'], n.inputs['Color'])
            tree.links.new(n.outputs['Normal'], bs.inputs['Normal'])
    return mat


wood = material('Adzed oak', (.14,.08,.03), .82, 'timber')
hide = material('Hair side hide', (.36,.21,.12), .84, 'hide', True)
sheaf = material('Winter rye', (.65,.46,.20), .96, 'thatch', True)
cord = material('Waxed flax', (.48,.31,.14), .93)
reed = material('Broken reed ends', (.60,.40,.16), .95)
brass = material('Pin heads', (.31,.20,.095), .43, metal=.55)
iron = material('Blued socket', (.080,.084,.079), .54, metal=.67)
oil = material('Oiled welt', (.13,.048,.024), .78)
raddle = material('Raddle red', (.35,.073,.034), .92)
chalk = material('Lime wash', (.72,.63,.42), .95)


class Section:
    """Mesh in world coordinates, with seams split in UV space, not in the normals."""
    def __init__(self, name):
        self.name = name
        self.pts, self.faces, self.uv, self.face_mats = [], [], [], []
        self.smooth, self.mats = [], []

    def face(self, indices, uv, mat, smooth):
        if mat not in self.mats:
            self.mats.append(mat)
        slot = self.mats.index(mat)
        # These are convex loft caps and ring quads. Freeze their triangulation
        # with the original corner UVs before Blender computes tangent space.
        for j in range(1, len(indices)-1):
            self.faces.append((indices[0], indices[j], indices[j+1]))
            self.uv.extend((uv[0], uv[j], uv[j+1]))
            self.face_mats.append(slot)
            self.smooth.append(smooth)

    def skin(self, rings, mat, smooth=True, sideways=False):
        n = len(rings[0]); base = len(self.pts)
        for row in rings:
            self.pts.extend(row)
        def tex(u,v):
            return (v,u) if sideways else (u,v)
        for k in range(len(rings)-1):
            for i in range(n):
                a = base+k*n+i; b = base+k*n+(i+1)%n
                v, w = k/(len(rings)-1), (k+1)/(len(rings)-1)
                self.face((a,b,b+n,a+n), [tex(i/n,v),tex((i+1)/n,v),
                          tex((i+1)/n,w),tex(i/n,w)], mat, smooth)
        for k in [0,len(rings)-1]:
            ids = list(range(n)) if k else list(reversed(range(n)))
            self.face([base+k*n+i for i in ids],[(.5+.5*cos(tau*i/n),.5+.5*sin(tau*i/n))
                      for i in ids],mat,False)

    def loft(self, profile, mat, fn=lambda x,y,z:(x,y,z), n=24, rumple=0., phase=0., smooth=True):
        rings = []
        for z, rx, ry in profile:
            row = []
            for i in range(n):
                a = tau*i/n
                r = 1.+rumple*(.55*sin(7*a+.9*z+phase)+.45*sin(11*a-2*z+phase))
                row.append(fn(r*rx*cos(a),r*ry*sin(a),z))
            rings.append(row)
        self.skin(rings,mat,smooth,mat == sheaf)

    def thread(self, path, width, mat, sides=6, end_width=None):
        points = [Vector(p) for p in path]
        rings=[]; axis=None
        for k,p in enumerate(points):
            tangent=(points[min(k+1,len(points)-1)]-points[max(k-1,0)]).normalized()
            if axis is None:
                axis=Vector((0,0,1)) if abs(tangent.z)<.85 else Vector((0,1,0))
            axis=(axis-tangent*axis.dot(tangent)).normalized()
            other=tangent.cross(axis)
            r = width if end_width is None else width+(end_width-width)*k/(len(points)-1)
            rings.append([p+r*(axis*cos(tau*j/sides)+other*sin(tau*j/sides)) for j in range(sides)])
        self.skin(rings,mat)

    def finish(self):
        mesh=bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.pts, [], self.faces)
        mesh.update()
        for m in self.mats: mesh.materials.append(m)
        uv=mesh.uv_layers.new(name='UVMap')
        for loop, value in zip(uv.data,self.uv): loop.uv=value
        for poly,idx,sm in zip(mesh.polygons,self.face_mats,self.smooth):
            poly.material_index=idx; poly.use_smooth=sm
        obj=bpy.data.objects.new(self.name,mesh)
        bpy.context.collection.objects.link(obj)


def radii(profile,z):
    i=max(0,min(len(profile)-2,bisect_right([p[0] for p in profile],z)-1))
    lo,hi=profile[i:i+2]; t=(z-lo[0])/(hi[0]-lo[0])
    return tuple(lo[k]+t*(hi[k]-lo[k]) for k in (1,2))


def waist(trim,p,z,turns):
    # Helical wraps, with the cord slightly biting into the pad, not free rings.
    path=[]
    for i in range(28*turns+1):
        a=tau*i/28; h=z+.014*i/28+.005*sin(a)
        rx,ry=radii(p,h)
        path.append(((rx+.004)*cos(a),(ry+.004)*sin(a),h))
    trim.thread(path,.009,cord)


def figure(label, straw):
    rng=Random(8326+int(straw)); sections={}
    def section(id):
        sec=Section(label+'_'+id); sections[id]=sec; return sec
    trim=section('Trim'); bolts=section('Bolts')
    foot=section('Foot'); socket=section('Socket')
    foot.loft([(0,.42,.38),(.024,.47,.42),(.12,.47,.42),(.155,.44,.39),
               (.171,.38,.34)],wood,n=10,smooth=False)
    bolts.loft([(.039,.467,.417),(.045,.476,.427),(.080,.476,.427),(.087,.466,.417)],iron,n=10,smooth=False)
    for j in range(6):
        a=tau*j/6; x=.32*cos(a); y=.29*sin(a)
        bolts.loft([(.161,.030,.030),(.178,.030,.030),(.185,.021,.021)],brass,
                   lambda u,v,h:(x+u,y+v,h),n=6,smooth=False)
    socket.loft([(.16,.19,.17),(.20,.19,.17),(.25,.125,.11),(.405,.105,.093),
                 (.445,.139,.121),(.49,.139,.121),(.512,.121,.105)],iron,n=12)
    pin=section('Spindle')
    pin.loft([(.447,.084,.080),(.57,.087,.086),(.81,.078,.076),(1.09,.081,.081)],wood,n=12,smooth=False)
    h=1.61 if straw else 1.56
    # Changes of section describe a cinched sheaf vs a broad, heavy sewn gambeson.
    torso=([( .78,.17,.115),(.83,.245,.161),(.94,.244,.181),(1.00,.19,.158),
            (1.08,.205,.16),(1.26,.286,.198),(1.43,.31,.215),(1.52,.276,.19),
            (1.585,.15,.128),(1.63,.092,.085)] if straw else
           [(.82,.16,.13),(.855,.223,.162),(.97,.247,.175),(1.044,.207,.165),
            (1.19,.263,.204),(1.36,.334,.228),(1.45,.337,.218),(1.518,.275,.179),
            (1.557,.142,.111),(1.59,.096,.087)])
    section('Cuirass').loft(torso,sheaf if straw else hide,rumple=.021 if straw else .011)
    waist(trim,torso,.98 if straw else 1.018,3)
    head=[(h-.018,.079,.079),(h+.052,.088,.084),(h+.076,.14,.12),
          (h+.151,.175,.155),(h+.274,.164,.151),(h+.332,.124,.113),
          (h+.356,.070,.072)]
    section('Hood').loft(head,sheaf if straw else hide,rumple=.03,phase=2.9)
    waist(trim,head,h+.016,2)
    for sign in [-1,1]:
        length=.61 if straw else .52
        angle=(-.16 if straw else -.35)*sign
        # Right-handed local frame, loft +Z along the slightly slumped shoulder.
        def sleeve(u,v,t):
            return (sign*(.22+t)*cos(angle)-sin(angle)*u,
                    v*sign,1.448+(.22+t)*sin(angle)*sign+cos(angle)*u)
        # The above frame (U up, V lateral, W toward the arm tip) is left-handed.
        def arm(u,v,t): return sleeve(-u,v,t)
        roll=[(0,.108,.109),(.05,.143,.141),(.13,.157,.152),
              (length-.30,.141,.135),(length-.253,.106,.111),(length-.22,.095,.095)]
        section('SleeveL' if sign<0 else 'SleeveR').loft(roll,hide,fn=arm,n=20,rumple=.018)
        t=length-.28
        trim.loft([(t,.124,.127),(t+.010,.127,.13),(t+.031,.118,.123),
                   (t+.039,.111,.118)],oil,fn=arm,n=20)
        for j in range(14 if straw else 8):
            a=tau*j/(14 if straw else 8); l=length-.229; r=rng.uniform(.036,.092)
            trim.thread([arm(r*cos(a),r*sin(a),l),arm(r*1.06*cos(a),r*1.06*sin(a),l+.033),
                         arm(r*1.22*cos(a),r*1.22*sin(a),l+rng.uniform(.045,.09))],
                        rng.uniform(.0035,.006),reed,sides=4,end_width=.0015)
    # Patched scoring roundel follows the actual bulge of the front hide.
    def front(x,z,d=0.):
        rx,ry=radii(torso,z)
        return (x,-ry*sqrt(max(.015,1-(x/rx)**2))-d,z)
    rad=.143 if straw else .16; cz=1.312 if straw else 1.302
    for a,b,mat in [(1.,.91,oil),(.91,.64,chalk),(.64,.45,raddle),(.45,.26,chalk),(.26,.005,raddle)]:
        rows=[[front(rad*s*cos(tau*i/32),cz+rad*s*sin(tau*i/32),.011+.003*(1-s))
               for i in range(32)] for s in (a,b)]
        # A single-sided annulus, with the front normal pointing toward -Y.
        base=len(trim.pts);trim.pts.extend(rows[0]+rows[1]);n=32
        for i in range(n):
            j=(i+1)%n;trim.face([base+i,base+j,base+n+j,base+n+i],[(0,0),(1,0),(1,1),(0,1)],mat,True)
    # Proud, crossing stitches along a torn panel seam. Broad enough for the gameplay eye.
    for k in range(7):
        z=1.10+k*.057
        x=-radii(torso,z)[0]*.67
        for d in [-1,1]:
            trim.thread([front(x-.019,z-.014*d,.004),front(x,z,.014),front(x+.019,z+.014*d,.004)],.005,cord,sides=5)
    if straw:
        # Splayed cut ends sticking out of the skirt and domed head; no alpha cards.
        for count,z,rx,ry,sgn in [(36,.829,.211,.144,-1),(28,h+.318,.126,.105,1)]:
            for i in range(count):
                a=tau*i/count+rng.uniform(-.05,.05);x=cos(a)*rx;y=sin(a)*ry
                extra=rng.uniform(.064,.116)
                trim.thread([(x*.92,y*.92,z),(x*1.04,y*1.04,z+sgn*.037),
                             (x*1.16,y*1.16,z+sgn*extra)],rng.uniform(.005,.008),reed,4,.002)
    for sec in sections.values(): sec.finish()


figure('Hide',False)
figure('Straw',True)
OUT.mkdir(parents=True,exist_ok=True)
bpy.ops.export_scene.gltf(filepath=str(OUT/'training_dummies.glb'),export_format='GLB',
    export_yup=True,export_animations=False,export_tangents=True,export_image_format='AUTO',
    export_copyright='Copyright 2026 Harry Giunta — CC BY-NC-SA 4.0')

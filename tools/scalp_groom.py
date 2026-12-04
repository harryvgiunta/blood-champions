"""Offline scalp groom. Metres in the Ranger's Y-up, +Z-facing bind space.

U follows the comb, not longitude: a narrow, off-centre part opens into
curved sections ending at the temples, ear arches and nape. Both the undercoat
and its shingled top locks sample the same warped head and guide field.
"""
from __future__ import annotations

import numpy as np

TAU = 2 * np.pi
# Identity order is shared with WarbandLooks. Lengths/lifts are metres;
# sweep is the arc a lock travels round the crown, in radians.
HAIR_STYLES = [
    {"name": "Bare", "bare": True},
    {"name": "Buzz",   "front": .042, "side": -.012, "back": -.059, "lift": .0021, "part": -.08, "sweep": .27, "locks": 0, "seed": 17},
    {"name": "Crop",   "front": .046, "side": -.017, "back": -.061, "lift": .010,  "part": -.24, "sweep": -.44, "locks": 59, "seed": 19},
    {"name": "Fringe", "front": .030, "side": -.015, "back": -.057, "lift": .017,  "part": .37, "sweep": -.81, "locks": 64, "seed": 23},
    {"name": "Widow",  "front": .056, "side": -.011, "back": -.051, "lift": .011,  "part": .18, "sweep": .38, "locks": 53, "seed": 31},
    {"name": "Afro",   "front": .035, "side": -.017, "back": -.059, "lift": .036,  "part": .02, "sweep": .15, "locks": 0, "seed": 53},
    {"name": "Mop",    "front": .027, "side": -.023, "back": -.068, "lift": .022,  "part": -.20, "sweep": .61, "locks": 82, "seed": 47},
    {"name": "Bob",    "front": .044, "side": -.038, "back": -.071, "lift": .015,  "part": -.31, "sweep": -.27, "locks": 66, "seed": 71},
]
# Three vertically separated, padded swatches of the same atlas.
SWATCH = {"Buzz": (.77, .985), "Afro": (.515, .735), "locks": (.015, .486)}


def ease(a, b, x):
    t = np.clip((x - a) / (b - a), 0., 1.)
    return t * t * (3. - 2. * t)


def unit(a):
    return a / np.maximum(1.e-12, np.linalg.norm(a, axis=-1, keepdims=True))


def bundle(a, v):
    """Aperiodic-looking but seamless around the skull. Unequal lock spacing."""
    return (a + .045 * np.sin(4*a + .9*v) + .021 * np.sin(11*a - 1.7*v)
            + .012 * np.cos(16*a + 3*v))


def puffs(points):
    """Soft clustered coil tips, in 3D so there is no pole or seam in the afro."""
    q = points * 134.
    cell = np.floor(q)
    frac = q - cell
    near = np.full(q.shape[:-1], 5.)
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            for k in (-1, 0, 1):
                delta = np.array([i, j, k]); n = (cell + delta) @ np.array([19.91, 57.1, 43.73])
                offset = np.mod(np.sin(n[..., None] + [4.2, 63.7, 22.3])*3817.43, 1.)
                dist = frac - delta - .2 - .6 * offset
                near = np.minimum(near, (dist * dist).sum(axis=-1))
    return np.exp(-3.2 * near)


class Scalp:
    def __init__(self, head, points, style):
        self.eye = head.eye_centre[1]
        self.origin = np.array([0., self.eye + .014, -.019])
        self.style = style
        # Each inverse gives the three unnormalised barycentric coordinates of
        # an arbitrary ray on that triangle. The outermost positive hit is the
        # visible scalp. No fitted sphere, nearest-vertex steps or hidden ears.
        tri = (points - self.origin)[head.part['head']['indices'].reshape(-1, 3)]
        tri = tri[tri[:, :, 1].max(axis=1) > -.096]
        self.tri = tri[np.abs(np.linalg.det(tri)) > 1.e-11]
        self.inverse = np.linalg.inv(self.tri).transpose(2, 0, 1).copy()
        self.cones = {}

    def cone(self, axis, sign, u, v):
        # Cull with the side planes of a cube-map cell, not triangle centres:
        # single broad forehead triangles can span several cells.
        key = (axis, sign, u, v)
        if key not in self.cones:
            z = self.tri[:,:,axis]*sign
            keep = z.max(axis=1)>0
            for dim, slot in (((axis+1)%3, u), ((axis+2)%3,v)):
                lower = slot/4.-1.; upper = lower+.25
                x = self.tri[:,:,dim]
                keep &= ((x-lower*z).max(axis=1)>=-1.e-8) & ((upper*z-x).max(axis=1)>=-1.e-8)
            self.cones[key] = self.inverse[:,keep,:]
        return self.cones[key]

    def radius(self, direction, require_skin=True):
        shape = direction.shape[:-1]
        dirs = direction.reshape(-1, 3)
        result = np.empty(len(dirs))
        idx = np.arange(len(dirs))
        axis = np.argmax(abs(dirs),axis=1)
        z = dirs[idx,axis]; sign = (z>=0).astype(int)
        u = np.clip(((dirs[idx,(axis+1)%3]/abs(z)+1.)*4).astype(int),0,7)
        v = np.clip(((dirs[idx,(axis+2)%3]/abs(z)+1.)*4).astype(int),0,7)
        cells = ((axis*2+sign)*8+u)*8+v
        for cell in np.unique(cells):
            indices = idx[cells==cell]; first = indices[0]
            planes = self.cone(axis[first], 2*sign[first]-1, u[first], v[first])
            b = np.einsum('di,cti->cdt', dirs[indices], planes, optimize=False)
            hit = b.min(axis=0) >= -1.e-6
            distance = np.where(hit, 1./np.maximum(b.sum(axis=0), 1.e-8), 0.)
            result[indices] = distance.max(axis=1, initial=0.)
        if (require_skin and np.any(result <= 0.)) or np.any(result > .22):
            raise ValueError(f"{self.style['name']}: guide missed the worn head")
        return result.reshape(shape)

    def surface(self, a, v):
        """Projected guide sheet in unwrapped (section, root-to-tip) space."""
        a, v = np.broadcast_arrays(a, v)
        overhang = np.maximum(v-1., 0.)
        # The basal skull is open. No strand gets fitted by throwing a ray
        # through the throat: tips continue from their last seated guide.
        v = np.minimum(v, 1.)
        s = self.style; name = s['name']; lift = s['lift']
        # Sweep and wave are strongest in the body of a lock. The endpoints
        # still meet the designed part and the measured hairline.
        walk = np.sin(np.pi*np.clip(v, 0., 1.))
        angle = a + s['sweep']*walk*(.66 + .26*np.cos(a))
        if name == 'Mop':
            angle += .092*np.sin(6*a + 5*v)*walk
        f = np.cos(angle); side = np.arccos(np.clip(f, -1., 1.))
        ear = np.exp(-((side-1.62)/.35)**4)
        hem = s['side'] + (s['front']-s['side'])*ease(.13,.78,f) + (s['back']-s['side'])*ease(.08,.81,-f)
        if name != 'Bob':
            hem += (.027-s['side'])*ear - .009*np.exp(-((side-1.13)/.14)**2)
        else:
            # Seat the bob above the occiput; let the hanging skirt reach
            # the nape. On Face6 the rear skull disappears below 55 degrees
            # of depression, so extrapolating a spherical guide is not a bob.
            hem += .008*ear + .018*ease(.10,.80,-f)
        if name == 'Widow':
            hem -= .020*np.exp(-(side/.29)**2)
        if name in ('Fringe', 'Mop', 'Bob'):
            hem -= (.019 if name == 'Fringe' else .012)*np.exp(-((np.sin(angle)+.46)/.38)**2)*ease(.2,.8,f)
        phase = bundle(a, v)
        hem += (.0018 if name == 'Buzz' else .0033)*(np.cos(4*phase+.6) + .5*np.sin(9*phase))
        bound = unit(np.stack([.070*np.sin(angle), self.eye + hem - self.origin[1], .089*f], axis=-1))
        root = unit(np.stack([s['part'] + .05*np.cos(a), np.ones_like(a), .48*np.cos(a)-.13], axis=-1))
        theta = np.arccos(np.clip(np.sum(root*bound, axis=-1), -.999999, .999999))
        d = unit(root*np.sin((1.-v)*theta)[...,None] + bound*np.sin(v*theta)[...,None])
        skin = self.origin + self.radius(d)[...,None]*d
        crown = np.clip(d[...,1], 0., 1.)
        if name == 'Afro':
            coil = puffs(skin)
            depth = lift*(.70+.31*crown + .14*np.cos(3*a)*np.sin(np.pi*v)) + .009*coil
            depth *= 1.-.87*ease(.83,1.015,v)
        elif name == 'Buzz':
            depth = lift*(.50+.55*crown) + .00050
        else:
            ridges = .47 + .30*np.cos(21*phase+.38*np.sin(7*v)) + .20*np.sin(33*phase+v)
            part = .10 + .90*ease(0., .14,v)
            depth = lift*(.43+.51*crown+.24*ridges)*part
            depth *= 1.-.88*ease(.79,1.018,v)
            if name == 'Bob':
                depth += .018*ease(.43,.83,v)*(1.-ease(.88,1.13,v))*(1.-ease(.0,.7,f))
                skin[...,1] -= .030*ease(.58,1.,v)*(1.-ease(.0,.75,f))
        skin[...,1] -= .158*overhang
        return skin + (depth+.0009)[...,None]*d, d


def clear_sheet(scalp, pos):
    """Repair chord intrusion at each output triangle centre and shared edge.

    Fitting only the vertices is insufficient where a grid chord crosses a
    faceted temple. Measure the finished planes against the same FaceN_Skin.
    """
    rows, cols = pos.shape[:2]
    idx = np.arange(rows*cols).reshape(rows,cols)
    p,r,b,br = (q.ravel() for q in (idx[:-1,:-1],idx[:-1,1:],idx[1:,:-1],idx[1:,1:]))
    tris = np.concatenate([np.stack([p,b,r],1),np.stack([b,br,r],1)])
    edges = np.unique(np.sort(np.concatenate([tris[:,[0,1]],tris[:,[1,2]],tris[:,[2,0]]]),axis=1),axis=0)
    x = pos.reshape(-1,3)
    for _ in range(6):
        lift = np.zeros(len(x)); minimum = np.inf
        for corners in (tris, edges):
            probe = x[corners].mean(axis=1)-scalp.origin
            # A hanging nape may lie over empty space below the open skull.
            # It has no opposing face there; seated guide rays remain strict.
            gap = np.linalg.norm(probe,axis=1)-scalp.radius(unit(probe),require_skin=False)
            minimum = min(minimum, gap.min())
            for i in corners.T:
                np.maximum.at(lift,i,.00055-gap)
        if minimum >= .00018:
            return round(1000*float(minimum),3)
        correction = lift.reshape(rows,cols)
        correction[:,0] = correction[:,-1] = np.maximum(correction[:,0],correction[:,-1])
        correction[0] = np.maximum(correction[0],correction[0,::-1])
        x += unit(x-scalp.origin)*lift[:,None]*1.1
    raise ValueError(f"{scalp.style['name']}: support sheet crosses the face at {minimum*1000:.2f} mm")


def add_patch(builder, pos, guide, uv, smooth=.78):
    # Surface derivatives give the rounded lock its own highlight; blending
    # toward the scalp normal prevents hard shadow bands on fibre-thin edges.
    du = np.gradient(pos, axis=1); dv = np.gradient(pos, axis=0)
    n = unit(np.cross(dv, du)); n *= np.where(np.sum(n*guide, axis=-1, keepdims=True)<0, -1., 1.)
    n = unit(n*smooth + guide*(1.-smooth))
    base = builder.add(pos.reshape(-1,3), n.reshape(-1,3), uv.reshape(-1,2))
    idx = np.arange(pos.shape[0]*pos.shape[1]).reshape(pos.shape[:2])
    p, r, b, br = (x.ravel() for x in (idx[:-1,:-1], idx[:-1,1:], idx[1:,:-1], idx[1:,1:]))
    tris = np.concatenate([np.stack([p,b,r],axis=1),np.stack([b,br,r],axis=1)])
    tri_pos = pos.reshape(-1,3)[tris]
    cross = np.cross(tri_pos[:,1]-tri_pos[:,0],tri_pos[:,2]-tri_pos[:,0])
    outward = (cross*guide.reshape(-1,3)[tris[:,0]]).sum(axis=1)
    tris[outward<0] = tris[outward<0,::-1]
    builder.tri.append(base + tris[np.linalg.norm(cross,axis=1)>1.e-13])


def build_hair(head, style, points, builder_type):
    b = builder_type(); s = Scalp(head, points, style)
    name = style['name']; low, high = SWATCH.get(name, SWATCH['locks'])
    columns = 160 if name == 'Afro' else 112
    rows = 36 if name == 'Afro' else 23
    a,v = np.meshgrid(np.linspace(-np.pi,np.pi,columns+1),np.linspace(0,1,rows+1))
    pos, outward = s.surface(a,v)
    b.support_clearance_mm = clear_sheet(s,pos)
    uv = np.stack([3*bundle(a,v)/TAU, low + (high-low)*v],axis=-1)
    add_patch(b, pos, outward, uv, .70 if name == 'Afro' else .48)

    # Shingled, lenticular locks. Roots emerge from within the undercoat;
    # upper locks lie on it, perimeter wisps continue down beyond its edge.
    rng = np.random.default_rng(style['seed'])
    t,w = np.meshgrid(np.linspace(0.,1.,9),np.linspace(-1.,1.,5), indexing='ij')
    for i in range(style['locks']):
        mid = TAU*((i + rng.uniform(-.25,.25))*.61803398875 % 1.-.5)
        perimeter = i % 2 == 0
        end = rng.uniform(.99,1.065) if perimeter else rng.uniform(.36,.93)
        if name == 'Fringe' and np.cos(mid)>.4 and perimeter:
            end += .05*rng.random()
        length = rng.uniform(.28,.64) * (.72 if name in ('Crop','Widow') else 1.)
        route = end-length*(1.-t)
        width = rng.uniform(.038,.107) * (.90 if name=='Crop' else 1.08)
        taper = (.24 + .76*ease(0.,.21,t))*(1.-.98*ease(.36,1.,t))
        drift = rng.uniform(-.10,.10)*t*t + rng.uniform(-.053,.053)*np.sin(np.pi*t)
        phi = mid + drift + w*width*taper
        point, norm = s.surface(phi,route)
        fullness = np.sin(np.pi*t)**.72
        offset = style['lift']*(.10+.22*(1.-w*w))*fullness - .0006*(1.-t)**4
        # Tips that escape into silhouette turn toward the cheek/nape rather
        # than forming stiff radial spikes.
        point += norm*offset[...,None]
        tex_u = rng.random() + (.052*w*taper + .011*t)
        tex_v = low+(high-low)*(.23+.75*t)
        add_patch(b, point, norm, np.stack([tex_u,tex_v],axis=-1), .76)
    return b


def hair_maps(width=1024, height=512):
    """Shared tint-neutral pigment, glTF tangent normal and linear ORM.

    Each bank has periodic U. Near the hem, unequal groups reach the cut at
    different lengths and fine split ends scissor out against the actual skin.
    """
    v,u = np.indices((height,width),dtype=float)
    u=(u+.5)/width; v=(v+.5)/height
    rgb=np.empty((height,width,4)); normal=np.empty((height,width,3)); orm=np.empty_like(normal)
    rng=np.random.default_rng(44219)
    for key,(lo,hi) in SWATCH.items():
        mask = (v>=.751) if key=='Buzz' else ((v>=.5)&(v<.751) if key=='Afro' else v<.5)
        y = np.clip((v-lo)/(hi-lo),0.,1.)
        def random_stripe(x, frequency):
            keys=rng.uniform(-1.,1.,frequency); q=x*frequency
            k=np.floor(q).astype(int); f=ease(0,1,q-k)
            return keys[k%frequency]*(1-f)+keys[(k+1)%frequency]*f
        if key=='Afro':
            # Broken, interlocking arcs instead of straight stripes on a cloud.
            x=u+.006*np.sin(TAU*(13*u+4*y))+.004*np.sin(TAU*(23*u-8*y))
            loops=np.sin(TAU*(48*x + .45*np.sin(TAU*(5*y+14*u))))*.65 + .35*np.cos(TAU*(37*u-8*y))
            h=.42*loops+.23*np.cos(TAU*(104*x+7*y))+.33*random_stripe(x,67)
            pigment=.74+.12*h+.025*np.cos(TAU*(135*x+11*y)); rough=.79-.07*h
        elif key=='Buzz':
            x=u+.003*np.sin(TAU*(11*u+4*y)); h=random_stripe(x,183)*np.cos(TAU*(23*y+random_stripe(x,87)))
            pigment=.80+.10*h+.025*random_stripe(x,43); rough=.83-.055*h
        else:
            x = u+.0030*np.sin(TAU*(4*u+.82*y))+.0015*np.sin(TAU*(11*u-1.08*y))
            groups=random_stripe(x,17); fine=random_stripe(x+.0014*np.cos(TAU*(5*u+y)),147)
            h=.52*groups+.20*random_stripe(x,53)+.28*fine
            pigment=(.81+.15*groups+.075*fine+.027*np.cos(TAU*(119*x+.28*y))
                     -.07*(1.-ease(.015,.14,y)))
            rough=.69-.10*h+.035*np.sin(TAU*(x*13-y))
        tip=.976+.014*random_stripe(u,39)+.013*random_stripe(u,167)
        alpha=1.-ease(tip-.008,tip+.008,y)
        if key=='Buzz':
            alpha*=1.-ease(.91,.993,y)*(.55+.44*h)
        slope_u=(np.roll(h,-1,1)-np.roll(h,1,1))*.34
        slope_v=(np.roll(h,-1,0)-np.roll(h,1,0))*.23
        normal[mask]=.5+.5*unit(np.stack([-slope_u,slope_v,np.ones_like(u)],axis=-1))[mask]
        rgb[mask,:3]=np.clip(pigment[mask,None]*[1.,.986,.969],0.,1.)
        rgb[mask,3]=alpha[mask]
        orm[mask]=np.stack([np.ones_like(u),rough,np.zeros_like(u)],axis=-1)[mask]
    return rgb, normal, orm

"""Watcher-only facial shells, drawn in the forest sculpt's metre / +Y-forward frame.

The opaque mask and its dark recesses share the old head-only Forest_Void
surface, using the paint and tangent-normal sheet below. Only the ember
insets still need a swatch of the forest atlas. The costume's UVs and all
surface indices survive intact; the four Watcher families share two maps.
"""
import bmesh
import OpenImageIO as oiio
import numpy as np


# Centres and half-spans, Blender UV (V up). The three face panels and the
# socket panel each get a full quadrant with a generous mip gutter. The
# embers retain the source species' emissive atlas at its old surface index.
SWATCHES = {
    'hollow_warden': {'Antler': (.25,.75,.224,.206), 'Ember': (.31,.74,.035,.030)},
    'ossuary_stalker': {'Bone': (.75,.75,.224,.206)},
    'gallowsroot': {'Bark': (.25,.25,.224,.206), 'Ember': (.32,.76,.032,.026)},
}
FACE_PAINT = 'watcher_masks_albedo.png'
FACE_NORMAL = 'watcher_masks_normal.png'


def bake_face_atlas(folder):
    """Original pigment and microrelief in 256px panels; no baked lighting.

    Rows run down the image. The wood's grain runs up the mask, horn lamellae
    cup around the brow, and the bone gets branching old fractures rather
    than the same comb of scratches. The cavity is nearly lightless.
    """
    n = 256
    rng = np.random.default_rng(65311)
    y,x = np.mgrid[:n,:n] / float(n)

    def noise(nx, ny):
        field = rng.uniform(-1,1,(ny+1,nx+1))
        u,v = x*nx, y*ny
        i,j = u.astype(int),v.astype(int)
        u,v = u-i,v-j
        u,v = u*u*(3-2*u), v*v*(3-2*v)
        return ((1-u)*field[j,i]+u*field[j,i+1])*(1-v) + ((1-u)*field[j+1,i]+u*field[j+1,i+1])*v

    def colour(low, high, t):
        return np.asarray(low) + np.clip(t,0,1)[:,:,None]*(np.asarray(high)-low)

    def groove(phase, width):
        return np.exp(-((phase-np.rint(phase))/width)**2)

    cloud = noise(7,9); flecks = noise(61,57); pores = np.maximum(0,noise(98,110)-.25)
    # Waxy, smoke-dark horn: mottled marbling beneath interrupted keratin lines.
    arc = y + .48*(x-.51)**2 + .055*noise(5,7) + .008*noise(26,13)
    bands = groove(11*arc,.16)*np.clip(.70+noise(8,12),0,1)
    fibres = groove(46*(x+.16*y+.014*noise(8,4)),.13)
    worn = .48+.45*cloud+.14*flecks-.42*bands-.14*fibres
    horn = colour([24,19,18],[99,84,65],worn)
    horn_h = .38*cloud-.64*bands-.19*fibres-.18*pores

    # Aged bone: islands of smoke / ochre in the pores, flaked edges along a
    # few forked fractures. Avoid whitening the entire frontal plane.
    stain = noise(9,9)*.6 + noise(22,23)*.26
    cracks = np.zeros_like(x)
    for bx,by,reach,slope in ((.33,.16,.36,.38),(.58,.53,.32,-.45),(.74,.21,.23,-.27),
                              (.35,.64,.22,.49),(.39,.32,.16,-.32),(.53,.68,.16,.62)):
        line = bx+slope*(y-by)+.012*noise(2,16)+.004*noise(4,44)
        taper = np.clip(8*(y-by)/reach,0,1)*np.clip(6*(by+reach-y)/reach,0,1)
        cracks = np.maximum(cracks,np.exp(-((x-line)/.0048)**2)*taper)
    pocks = np.clip((noise(45,53)-.49)*3,0,1)
    bone = colour([57,43,35],[171,154,125], .63+.41*stain+.13*flecks-.48*cracks-.38*pocks-.17*pores)
    bone_h = .4*stain-.87*cracks-.65*pocks-.28*pores

    # Split oak: grain takes a detour around a knot, and weathered earlywood
    # parts in long uneven channels with a cooler, splintered lip.
    knot = np.exp(-((x-.63)/.13)**2-((y-.46)/.19)**2)
    grain = x+.105*knot+.028*np.sin(y*8+2*x)+.022*noise(7,6)+.004*noise(17,24)
    check = groove(14*grain,.14) * np.clip(.92+noise(16,5),.24,1)
    threads = groove(51*grain+.16*noise(9,15),.18)
    splinter = groove(14*grain+.21,.14)
    wood = colour([30,24,22],[146,122,93], .53+.26*noise(18,6)+.18*cloud+.10*flecks
                  -.53*check-.15*threads+.15*splinter)
    wood_h = .28*cloud-1.1*check-.23*threads+.22*splinter
    dark = colour([11,9,10],[24,18,18], .44+.32*cloud)
    paint = np.vstack((np.hstack((horn,bone)),np.hstack((wood,dark))))
    def normal(h):
        dy,dx = np.gradient(h)
        v = np.stack((-dx,dy,np.ones_like(dx)),axis=-1)
        return 127.5*(1 + v / np.linalg.norm(v,axis=-1,keepdims=True))
    bump = np.vstack((np.hstack((normal(horn_h),normal(bone_h))),
                      np.hstack((normal(wood_h),normal(.08*cloud)))))
    for filename, pixels in ((FACE_PAINT,paint),(FACE_NORMAL,bump)):
        image = oiio.ImageOutput.create(str(folder / filename))
        image.open(str(folder / filename),oiio.ImageSpec(n*2,n*2,3,oiio.UINT8))
        if not image.write_image(np.rint(pixels).astype(np.uint8)):
            raise OSError(image.geterror())
        image.close()


class Shell:
    """Half-face drafting coordinates: temple, projection, elevation (eye line = 0)."""
    def __init__(self, width, depth, eye_z, height):
        self.frame = np.array([width, width, height])
        self.origin = np.array([0, depth, eye_z])
        self.points = []
        self.faces = []
        self.index = {}
        self.side = 1

    def vertex(self, p):
        x, y, z = p
        key = (round(self.side * x, 6), round(y, 6), round(z, 6))
        if key not in self.index:
            self.index[key] = len(self.points)
            self.points.append(key)
        return self.index[key]

    def panel(self, points, material, smooth=False):
        indices = tuple(self.vertex(p) for p in points[::self.side])
        self.faces.append((indices, material, smooth))

    def strip(self, outer, inner, material, smooth=False, closed=True):
        for i in range(len(outer) if closed else len(outer)-1):
            j = (i+1) % len(outer)
            self.panel((outer[i], outer[j], inner[j], inner[i]), material, smooth)

    def well(self, rim, floor, material, glow):
        """Stepped socket reveal; light is a tiny part of the *floor*, not an eyeball."""
        lip = .82 * rim + .18 * floor
        lip[:, 1] += .016
        self.strip(rim, lip, material)
        self.strip(lip, floor, 'Void')
        if glow:
            centre = floor.mean(axis=0)
            ember = centre + (floor-centre) * (.48, .24, .36)
            self.strip(floor, ember, 'Void')
            self.panel(ember, 'Ember')
        else:
            self.panel(floor, 'Void')


def orbit_mask(warden):
    # The stalker's face is a thin bone visor: wide zygoma over a pinched
    # maxilla, open nasal notch and separate mandible. The warden has a longer,
    # sunken death mask that also veils the top of the cloth neck stump.
    s = Shell(.137, .052, 2.025, .091) if warden else Shell(.093, .081, 1.805, .078)
    mat = 'Antler' if warden else 'Bone'
    for s.side in (1, -1):
        # Clockwise from the midline forehead to the cheek arch, canine shelf,
        # nasal notch and bridge. Shared centreline points weld the two sides.
        border = np.array([(0,.48,.91), (.47,.40,.96), (.82,.16,.75), (1,-.11,.44),
                           (.99,-.19,.08), (.92,.07,-.24), (.77,.37,-.42), (.56,.44,-.36),
                           (.42,.66,-.76), (.14,.79,-.78), (0,1.02,-.24), (0,.85,.25)])
        rim = np.array([(.26,.74,.21), (.44,.76,.275), (.64,.65,.27), (.80,.49,.18),
                        (.81,.40,.07), (.74,.45,-.045), (.62,.60,-.14), (.46,.70,-.19),
                        (.32,.73,-.18), (.22,.77,-.09), (.19,.77,.015), (.19,.79,.13)])
        if warden:
            # Narrow, deep-set still eyes, not a painted frown: most of the
            # socket is the overhang above a faint, broken horizontal coal.
            rim[:,2] = rim[:,2]*.67 + .075*(rim[:,0]-.48)
            border[:3,2] *= .72
            border[7:10,2] -= .13
            border[8:10,0] *= .86
            border[10,1] = .86
        else:
            # A small chip in just one orbital margin; no mirrored dot eyes.
            if s.side < 0:
                rim[5:7,2] -= (.06,.035)
        # Extra change of section between lid and temple makes the brow turn
        # out to catch light, with a distinct hollow *under* the cheekbone.
        ridge = rim*.58 + border*.42
        ridge[:,1] += np.array([.09,.11,.095,.04,-.04,.04,.13,.09,-.08,-.04,.04,.07])
        s.strip(border, ridge, mat, True)
        s.strip(ridge, rim, mat, True)
        floor = rim.mean(axis=0) + (rim-rim.mean(axis=0))*(.70,.52,.67)
        floor[:,1] -= .21 if warden else .19
        s.well(rim, floor, mat, warden)
        # Return the temple around the head, rather than ending the face at a
        # paper edge in profile. The gap below the bridge has a dark interior.
        turned = border.copy()
        turned[:,0] *= .91
        turned[:,1] -= .25
        turned[:,2] *= .97
        for i in range(10):  # last two edges meet the other half at the midline
            j = i+1
            s.panel((border[j],border[i],turned[i],turned[j]), mat)
        # Mandible follows the hinge (back/up) to a lean chin, with a narrow
        # exposed mouth seam rather than stacking a sphere under the maxilla.
        top = np.array([(0,.76,-.85), (.24,.73,-.83), (.48,.55,-.77),
                        (.65,.20,-.63), (.85,-.12,-.39)])
        if warden:
            top[:3,2] -= .13
        lower = np.array([(0,.64,-1.40), (.25,.56,-1.33), (.51,.26,-1.13),
                          (.65,-.04,-.91), (.84,-.24,-.45)])
        ledge = .58*top + .42*lower
        ledge[:,1] += .065
        s.strip(top, ledge, mat, True, False)
        s.strip(ledge, lower, mat, True, False)
        # The undercut returns to the throat; the void is *behind* teeth and
        # nasal rim, but in front of the lighter neck even on a head turn.
        throat = lower.copy(); throat[:,1] -= .36; throat[:,2] += .07
        s.strip(lower, throat, mat, False, False)
        back = np.array([(0,.51,-.32), (.23,.49,-.46), (.45,.40,-.50),
                         (.65,.12,-.40), (.83,-.17,-.30)])
        s.strip(back, top, 'Void', False, False)
    return s


def hewn_visage():
    # Two staves of storm-split wood with a jaw following the grain. The broken
    # edge of each stave exposes a thin coal cleft; there is no round eye or
    # projecting muzzle. Rows run around the face from pith to the hood seam.
    s = Shell(.121, .095, 1.967, .104)
    for s.side in (1, -1):
        row_x = np.array([.045, .22, .43, .67, .87, 1.0])
        relief = np.array([.50,.78,.66,.49,.24,-.22])
        def row(z, y, xscale=1.):
            return np.column_stack((row_x*xscale, relief+np.array(y), np.array(z)))
        crown = row([.98,1.02,1.04,.94,.78,.48], [-.12,-.29,-.27,-.25,-.22,-.18], .81)
        brow = row([.37,.39,.45,.42,.36,.24], [.25,.24,.21,.22,.17,.07])
        top = row([.08,.14,.17,.21,.18,.13], [.27,.22,.17,.10,.02,0])
        bottom = row([-.19,-.07,.055,.105,.16,.12], [.12,.05,.045,-.02,-.02,-.03])
        if s.side < 0:
            top[1:4,2] += [.045,.05,.01]; bottom[:2,0] += [.05,.04]
        cheek = row([-.39,-.27,-.18,-.09,-.11,-.20], [.27,.19,.19,.20,.13,-.03])
        cheek[0,0] += .09
        root = row([-.95,-1.10,-.87,-.71,-.66,-.43], [.14,.09,.08,-.02,-.05,-.13], .83)
        root[0,0] += .08
        tip = row([-1.07,-1.17,-.96,-.76,-.68,-.46], [-.09,-.11,-.10,-.16,-.17,-.18], .79)
        # Going from inner to outer and then down each stave winds toward +Y.
        for a,b in ((crown,brow),(brow,top),(bottom,cheek),(cheek,root),(root,tip)):
            s.strip(a,b,'Bark',False,False)
        # A splintered lip above and below a cut. Only the narrow central span
        # is hot. Both end caps vanish into the wood; no lights glued to it.
        seat1 = .72*top + .28*bottom; seat2 = .25*top + .75*bottom
        seat1[:,1] -= .22; seat2[:,1] -= .22
        s.strip(top,seat1,'Bark',False,False)
        s.strip(seat2,bottom,'Bark',False,False)
        for i in range(5):
            s.panel((seat1[i],seat1[i+1],seat2[i+1],seat2[i]), 'Ember' if i in (1,2) else 'Void')
        # Return inner edges into a narrow central split; its width changes
        # with the knot at the nose and the splinter missing from the jaw.
        inner = np.array([r[0] for r in (crown,brow,top,seat1,seat2,bottom,cheek,root,tip)])
        pith = inner.copy(); pith[:,0] = 0; pith[:,1] -= .25
        s.strip(inner,pith,'Void',False,False)
        outer = np.array([r[-1] for r in (crown,brow,top,seat1,seat2,bottom,cheek,root,tip)])
        side = outer.copy(); side[:,0] *= .92; side[:,1] -= .35
        s.strip(side,outer,'Bark',False,False)
        under = tip.copy(); under[:,1] -= .33; under[:,2] += .08
        s.strip(tip,under,'Bark',False,False)
    return s


def replace_face(species, skin, creature, head_fit, original_normals):
    """Excise only source head/jaw pieces; splice the new shell into their skin."""
    s = hewn_visage() if species == 'gallowsroot' else orbit_mask(species == 'hollow_warden')
    swatches = SWATCHES[species]
    source = creature.mesh
    owned_groups = {source.vertex_groups[n].index for n in ('head','jaw')}
    discard = {'Void', 'Ember', {'ossuary_stalker':'Bone','gallowsroot':'Bark',
                                 'hollow_warden':'Void'}[species]}
    mesh = skin.data
    slots = {m.name.removeprefix('Forest_'):i for i,m in enumerate(mesh.materials)}
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.faces.ensure_lookup_table()
    # Preserve the fitted corner normals exactly across topology surgery,
    # including all UV-seam splits on the robe and cuffs.
    corner_id = bm.loops.layers.int.new('source_corner')
    removed = set()
    for f in bm.faces:
        poly = mesh.polygons[f.index]
        for loop, index in zip(f.loops, poly.loop_indices):
            loop[corner_id] = index + 1
        if mesh.materials[f.material_index].name.removeprefix('Forest_') not in discard:
            continue
        if all(sum(g.weight for g in source.data.vertices[v.index].groups
                   if g.group in owned_groups) > .999 for v in f.verts):
            removed.update(f.verts)
    if not removed:
        raise ValueError(f'{species}: no rigid source face to replace')
    bmesh.ops.delete(bm, geom=list(removed), context='VERTS')
    if any(f.material_index == slots['Void'] for f in bm.faces):
        raise ValueError(f'{species}: Forest_Void no longer exclusive to replaced face')
    layer = bm.verts.layers.deform.verify()
    uv = bm.loops.layers.uv.active
    head = skin.vertex_groups['Head'].index
    world = np.asarray(s.points)*s.frame+s.origin
    turn = np.array(creature.turn)
    points = head_fit.apply(world@turn[:3,:3].T + turn[:3,3])
    verts = [bm.verts.new(p) for p in points]
    for v in verts:
        v[layer][head] = 1.
    for indices, mat, smooth in s.faces:
        f = bm.faces.new([verts[i] for i in indices])
        f.material_index = slots['Ember' if mat == 'Ember' else 'Void']
        f.smooth = smooth
        uc,vc,du,dv = (.75,.25,.18,.17) if mat == 'Void' else swatches[mat]
        for loop,i in zip(f.loops,indices):
            x,y,z = s.points[i]
            # Wrap a single uninterrupted grain direction over brow, cheek and
            # jaw. Fan the coordinates out around the deep temple returns.
            loop[uv].uv = (uc+du*x*(.80-.20*y), vc+dv*(z+.12+.10*y)/1.35)
    # MikkTSpace requires triangles or quads; the two many-sided recess
    # floors would otherwise disable tangent export for the entire costume.
    floors = [f for f in bm.faces if len(f.verts) > 4]
    if floors:
        bmesh.ops.triangulate(bm, faces=floors)
    bm.to_mesh(mesh)
    bm.free()
    ids = np.empty(len(mesh.loops),dtype=np.int32)
    mesh.attributes['source_corner'].data.foreach_get('value',ids)
    mesh.attributes.remove(mesh.attributes['source_corner'])
    normals = np.zeros((len(ids),3), dtype=np.float32)  # zero = new polygon's authored normal
    old = ids > 0
    normals[old] = original_normals[ids[old]-1]
    mesh.normals_split_custom_set(normals.tolist())
    mesh.update()
    gltf = points[:,[0,2,1]].copy(); gltf[:,2] *= -1
    return {'bone':'Head', 'bounds_min':gltf.min(axis=0).round(4).tolist(),
            'bounds_max':gltf.max(axis=0).round(4).tolist(),
            'triangles':sum(len(f)-2 for f,_,_ in s.faces)}

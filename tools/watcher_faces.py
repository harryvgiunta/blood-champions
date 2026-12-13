"""Watcher reliefs. Forest rest space, +Y out of the face, Z up.

The sculpt and the painter share a cutting pattern. Coordinates on the pattern
are *not* a projection: the cloth-side returns, rolled rims and undercuts still
have area on it. The three outer skins and the charcoal lining occupy four
full-bleed tiles; only the two hot inlays sample the forest's Ember surface.
"""
import bmesh
import OpenImageIO as oiio
import numpy as np


FACE_PAINT = 'watcher_masks_albedo.png'
FACE_NORMAL = 'watcher_masks_normal.png'
FACE_ORM = 'watcher_masks_orm.png'
_TILE = 512
_TILES = {'hollow_warden': (0, 0), 'ossuary_stalker': (1, 0),
          'gallowsroot': (0, 1), 'lining': (1, 1)}


def _sat(x):
    return np.clip(x, 0., 1.)


def _bell(x):
    return np.exp(-x*x)


def _dye(low, high, amount):
    a = np.asarray(low, dtype=np.float32)
    return a + _sat(amount)[..., None] * (np.asarray(high, dtype=np.float32) - a)


def _field(kind):
    """One tile at a time. Pigment in sRGB, relief in texels, linear AO and gloss loss."""
    rng = np.random.default_rng(65311 + list(_TILES).index(kind))
    axis = np.arange(_TILE, dtype=np.float32) + .5
    x, t = axis[None, :] - 256, axis[:, None]
    u = np.abs(x)

    def noise(nx, ny):
        # Separable Hermite interpolation. Keep long-grain fields inexpensive.
        def weights(count):
            q = axis * (count / _TILE)
            i = q.astype(np.int32)
            f = q - i.astype(np.float32)
            return i, f*f*(3 - 2*f)
        i, a = weights(nx)
        j, b = weights(ny)
        grid = 2*rng.random((ny+1, nx+1), dtype=np.float32) - 1
        row = grid[:, i]*(1-a) + grid[:, i+1]*a
        return row[j]*(1-b[:, None]) + row[j+1]*b[:, None]

    cloud = noise(7, 8)
    if kind == 'lining':
        # A matte, opaque light trap, not a glossy black eyeball.
        return (_dye([6, 5, 7], [16, 12, 12], .4+.32*cloud), .06*cloud,
                .28+.04*cloud, .96+.025*cloud)

    scale = noise(24, 29)
    grit = noise(115, 136)
    dust = noise(314, 335)
    pores = _sat(3.8*(dust+.33*grit-.66))
    broken = .54*scale + .33*grit + .27*dust
    # Signed distances on the developed pattern, not light painted onto a
    # planar photograph. Worn rim -> iron-stained bevel -> occluded reveal.
    socket = np.hypot((u-90)/59, (t-169)/45)
    edge = (socket-1)*48
    if kind == 'ossuary_stalker':
        edge = np.minimum(edge, (np.hypot(x/26, (t-291)/38)-1)*48)
    edge += 1.7*broken
    reveal = _sat((2-edge)/17)
    wear = _bell((edge-4)/5)
    # Recess beneath malar arch and narrow closed mouth. The line trails off
    # into the hollow; there is no painted tooth row.
    hollow = _bell((u-125)/34)*_bell((t-306-.32*(u-125))/41)
    lip = _bell((t-374+broken)/5.5)*_sat((100-u)/31)
    ao = 1-.72*reveal-.24*hollow-.47*lip
    patina = _sat(.47+.35*cloud+.34*scale+.19*grit+.13*dust)
    polish = _sat(wear+.55*_bell((t-99)/12)*_bell((u-72)/53)
                  + .64*_bell((t-246+.21*(u-99))/16)*_bell((u-127)/45))

    def vein(phase, width):
        return _bell((phase-np.rint(phase))/width)

    def cut(points, width, wander):
        # A tapered, interrupted incision along a hand-drawn centreline.
        yy, xx = zip(*points)
        path = np.interp(t, yy, xx).astype(np.float32)
        f = _sat((t-yy[0])/(yy[-1]-yy[0]))
        spread = np.sqrt(f*(1-f))*2
        return spread*_bell((x-path+wander)/(.53+width*spread))

    if kind == 'hollow_warden':
        # Smoked horn: nested growth fronts, flakes of translucent honey on
        # the exposed lamellae, and finer longitudinal keratin striae.
        sweep = t + .0023*(u-68)**2 + 13*cloud + 2.2*scale + .54*grit
        phase = sweep/23 + .52*noise(5, 11)
        band = vein(phase, .115)*_sat(.58+.86*scale+.28*grit)
        flake = vein(phase-.14, .085)*_sat(1.2*patina+.36*dust-.30)
        flow = x + 16*noise(9, 3) + .00067*x*(t-235) + 1.3*noise(36, 14)
        fibre = vein(flow/5.8+.12*grit, .18)*_sat(.55+noise(35, 10))
        bloom = _sat(1.5*noise(14, 6)+.75*scale+.45*grit-.48)
        # Two old scrapes off the left temple, and a delamination down the keel.
        drift = 1.5*scale+.7*grit
        scars = (cut([(68,-174), (100,-135), (128,-116)], 1.1, drift)
                 + cut([(75,-184), (119,-130)], .6, drift)
                 + cut([(212,12), (267,19), (284,14), (315,25)], .8, drift))
        honey = _sat(.19+.41*patina+.22*polish+.16*flake+.14*bloom-.22*band
                     -.09*fibre-.32*scars-.18*pores-.22*hollow)
        rgb = _dye([22, 19, 22], [134, 104, 70], honey)
        rgb += _sat(bloom-.35*band)[..., None]*[0., 7., 12.]
        h = .41*cloud+.27*scale+.14*grit-.96*band+.39*flake-.25*fibre-.97*scars
        ao -= .20*band+.23*scars
        rough = .50+.12*cloud+.07*grit+.17*band+.12*bloom-.15*polish+.13*scars
    elif kind == 'ossuary_stalker':
        # Cortex, iron salts, islands of exposed trabeculae. Forks meet the
        # same displaced centreline; long cracks die into the orbital cuts.
        drift = 3.1*noise(7, 34)+1.8*noise(22, 74)+.96*grit+.51*dust
        fissure = np.zeros_like(cloud)
        for path, width in (
            ([(29,-37), (55,-52), (69,-48), (94,-69), (121,-64), (142,-82)], 1.05),
            ([(66,-49), (78,-32), (98,-26)], .48),
            ([(87,-64), (105,-96), (114,-100)], .57),
            ([(41,135), (64,120), (92,127), (139,111)], .78),
            ([(187,145), (205,156), (224,149), (262,181)], 1.20),
            ([(222,150), (238,133), (257,125)], .60),
            ([(233,-106), (266,-81), (286,-88), (324,-67), (358,-62)], .86),
            ([(284,-88), (303,-114), (323,-122)], .55),
            ([(304,24), (316,42), (349,48)], .72),
            ([(409,98), (436,88), (453,54), (479,49)], 1.0)):
            np.maximum(fissure, cut(path, width, drift), out=fissure)
        chips = _sat(1.65*grit+.95*dust+.76*scale+.8*wear+.72*fissure-1.12)
        mineral = _sat(1.6*cloud+scale+.48*grit+.25*dust+.7*hollow-.38)
        # Subtle fluting over buried roots and an infraorbital foramen.
        root = vein((u+.048*(t-350)+1.1*scale)/17, .19)*_bell((t-356)/19)*_sat((87-u)/24)
        pore = _bell((u-81+.07*(t-245)+.9*grit)/4.6)*_bell((t-247+2*np.sign(x))/3.2)
        ivory = .70+.24*patina-.22*mineral-.15*hollow-.47*chips-.70*fissure-.13*root
        rgb = _dye([65, 46, 34], [202, 188, 154], ivory+.08*polish-.14*pores-.58*pore)
        rgb -= mineral[..., None]*[0., 8., 13.]
        h = .26*cloud+.28*scale+.16*grit-.84*chips-1.31*fissure-.48*root-1.76*pore
        ao -= .29*chips+.54*fissure+.27*pore+.06*root
        rough = .65+.08*scale+.07*grit+.17*chips+.12*mineral-.14*polish+.13*fissure
    else:
        # Riven oak, the grain sweeping around two pin knots. Earlywood has
        # rotted out; latewood stands proud in interrupted silver ribbons.
        grain = x + 12*noise(8, 4)+3*noise(21, 8)+.8*noise(45, 25)
        whorl = np.zeros_like(cloud)
        for cx, cy, radius in ((-128, 287, 24), (143, 99, 14)):
            dx = x-cx
            r = np.hypot(dx, .56*(t-cy)) + 1.6*scale+.54*grit
            knot = _bell(r/radius)
            grain -= 1.48*dx*knot
            whorl += knot*(.36+.64*vein(r/5, .21))
        growth = grain/17+.47*noise(14, 6)
        check = vein(growth, .122)*_sat(.62+.56*noise(23, 9)+.31*grit)
        sap = vein(growth+.17, .14)*_sat(.61+.69*noise(11, 8)+.25*dust)
        thread = vein(grain/4.5+.12*grit, .21)*_sat(.64+.60*noise(53, 18))
        drift = 2.3*noise(8, 12)+.7*grit+.36*dust
        tear = (cut([(14,46), (75,51), (99,46), (136,49)], 2.1, drift)
                + cut([(185,-47), (271,-59), (300,-55), (397,-70)], 1.8, drift)
                + cut([(290,-56), (316,-76), (341,-83)], .8, drift)
                + cut([(254,119), (342,103), (362,108), (459,88)], 2.4, drift)
                + cut([(374,-129), (421,-134), (501,-150)], 1.45, drift))
        pith = _sat((13-u+2.6*broken)/9)
        ash = _sat(.26+.87*noise(13, 7)+.37*scale+.18*grit+.25*sap)
        tannin = .32+.45*patina+.12*polish-.37*check+.16*sap-.12*thread-.41*whorl
        rgb = _dye([38, 23, 17], [166, 116, 73], tannin-.57*tear-.11*pores-.14*hollow)
        rgb += ash[..., None]*[2., 17., 26.]
        h = .45*scale+.18*grit-1.42*check+.38*sap-.38*thread-1.13*whorl-1.68*tear
        ao -= .26*check+.45*tear+.12*whorl
        reveal = np.maximum(reveal, pith)
        ao *= 1-.78*pith
        rough = .74+.08*cloud+.07*grit+.11*ash+.13*check-.12*sap-.07*polish

    h += .095*dust-.31*pores-.41*lip
    rgb *= (1-.38*lip)[..., None]
    rgb += (np.array([10, 8, 9], dtype=np.float32)-rgb)*reveal[..., None]
    rough += .07*pores+.14*lip
    rough += (.96-rough)*reveal
    return rgb, h*(1-.92*reveal), _sat(ao-.085*pores), np.clip(rough, .28, .99)


def bake_face_atlas(folder):
    """Three RGB8 sheets. V rises in Blender; image rows and dH/drow run down."""
    size = _TILE*2
    paint, normal, orm = np.empty((3, size, size, 3), dtype=np.uint8)
    for kind, (col, row) in _TILES.items():
        tile = np.s_[row*_TILE:(row+1)*_TILE, col*_TILE:(col+1)*_TILE]
        rgb, height, ao, rough = _field(kind)
        paint[tile] = np.rint(np.clip(rgb, 0, 255))
        dy, dx = np.gradient(height)
        # Tangent space +Y (OpenGL). Differentiate *before* packing so even
        # the outermost mip gutter samples the same continuous material.
        length = np.sqrt(1+dx*dx+dy*dy)
        normal[tile] = np.rint(127.5*(1+np.stack((-dx/length, dy/length, 1/length), axis=-1)))
        orm[tile][..., 0] = np.rint(255*ao)
        orm[tile][..., 1] = np.rint(255*rough)
        orm[tile][..., 2] = 0
    for filename, pixels in ((FACE_PAINT, paint), (FACE_NORMAL, normal), (FACE_ORM, orm)):
        path = str(folder / filename)
        image = oiio.ImageOutput.create(path)
        if not image.open(path, oiio.ImageSpec(size, size, 3, oiio.UINT8)):
            raise OSError(image.geterror())
        try:
            if not image.write_image(pixels):
                raise OSError(image.geterror())
        finally:
            image.close()


# A loft in millimetres. Columns run from the sagittal plane, across the
# nasofrontal suture, around the orbit (3..11) and back to the ear. Rows run
# crown -> superciliary ridge -> orbit -> suborbital shelf -> arch -> canine
# fossa -> alveolar process -> mouth -> mental groove -> symphysis -> throat.
# X and Z are section outlines, Y the actual depth of each plane. In particular
# the stalker's leather head underneath reaches Y=130 at the philtrum; keep
# the socket backs clear of that head, not just of the scooped cloth.
_X = (0, 4, 9, 14, 18, 24, 31, 39, 47, 54, 60, 65, 74, 82, 88)
_U = (0, 10, 22, 34, 46, 59, 74, 90, 106, 121, 134, 146, 167, 192, 220)
_T = (24, 54, 82, 104, 124, 169, 214, 234, 253, 277, 297, 312, 329, 345,
      363, 374, 386, 400, 422, 445, 464, 481)
_DEPTH = (
    (100,100,100,100, 99, 98, 96, 93, 89, 84, 78, 71, 61, 45, 25),
    (137,137,137,136,136,135,133,131,128,123,117,110, 98, 73, 41),
    (155,156,157,157,156,155,154,152,149,144,139,132,116, 92, 52),
    (163,165,166,167,167,168,167,163,160,155,149,141,125, 97, 54),
    (164,164,162,161,162,163,162,159,155,151,145,138,119, 93, 57),
    (169,166,160,157,  0,  0,  0,  0,  0,  0,  0,134,115, 87, 53),
    (177,174,166,161,160,158,156,154,152,149,144,138,126, 99, 59),
    (182,179,170,164,162,161,160,157,156,154,150,145,137,113, 69),
    (183,180,172,165,162,157,154,151,154,156,154,150,141,118, 72),
    (  0,  0,168,166,161,155,151,146,145,150,152,148,139,115, 65),
    (  0,  0,164,165,161,154,150,142,137,135,134,132,123,100, 52),
    (  0,  0,161,165,163,157,152,142,135,127,120,114,107, 87, 48),
    (166,162,161,164,164,160,155,145,135,125,114,103, 97, 80, 45),
    (164,165,164,162,165,162,157,150,139,126,113,102, 92, 75, 42),
    (166,167,166,166,165,163,158,151,141,130,117,106, 94, 75, 43),
    (155,155,155,154,153,151,148,144,139,130,120,110, 98, 77, 46),
    (161,162,162,161,159,157,153,148,142,132,123,113,101, 79, 49),
    (156,156,155,155,154,153,150,146,139,131,122,112, 98, 76, 48),
    (160,162,163,162,160,155,151,144,136,127,117,107, 93, 72, 46),
    (156,157,157,156,155,152,146,138,128,118,108, 97, 84, 66, 44),
    (143,144,144,143,142,138,131,122,112,103, 95, 86, 76, 60, 40),
    (100,100,100, 99, 98, 96, 93, 89, 84, 78, 71, 65, 58, 48, 32),
)


def _sections(kind, side):
    """One continuous half skin, including rolled edges. Last two channels are UV draft."""
    grid = np.empty((len(_T), len(_X), 5))
    x, y, z, u, t = grid.transpose(2, 0, 1)
    x[:] = _X
    y[:] = _DEPTH
    u[:] = _U
    t[:] = np.array(_T)[:, None]
    # Preserve width at the zygoma but take the temple in, scoop away below
    # the arch, then swing out to the mandibular angle and back under the jaw.
    spread = np.array([.87,.96,1,.99,.96,.94,.99,1.02,1.035,1.03,.99,.925,
                       .90,.89,.895,.90,.91,.92,.91,.86,.79,.70])
    x += (spread[:, None]-1)*np.maximum(x-35, 0)*1.55
    x[4, 3:12] = (15,19,24,31,39,47,54,60,64)
    x[5, [3,11]] = (13,66)
    x[6, 3:12] = (15,18,24,31,39,47,54,60,64)
    z[:] = np.array([72,47,34,26,9,0,-7,-11,-16,-25,-34,-41,-47,-55,
                     -63,-67,-71,-78,-88,-98,-103,-94])[:, None]
    z[:4] += np.array([[-18],[-13],[-10],[-9]])*(x[:4]/85)**3
    z[3, 2:12] += (0,0,1,2,3,3,3,2,1,0)
    z[4, 3:12] = (8,14,18,20,21,20,18,15,9)
    z[6, 3:12] = (-9,-16,-20,-22,-23,-23,-21,-17,-10)
    z[7] = (-11,-12,-14,-16,-21,-25,-28,-29,-29,-28,-25,-22,-19,-16,-13)
    z[8] = (-16,-17,-21,-23,-27,-31,-34,-35,-35,-34,-32,-29,-26,-23,-19)
    z[9] = (-25,-26,-27,-30,-33,-37,-39,-42,-43,-41,-39,-37,-34,-30,-25)
    z[10] = (-34,-34,-35,-37,-39,-43,-46,-48,-50,-49,-47,-45,-42,-37,-31)
    z[11] = (-41,-41,-42,-43,-45,-48,-51,-54,-56,-55,-53,-51,-48,-43,-36)
    z[12] = (-46,-48,-48,-49,-51,-53,-56,-59,-61,-60,-58,-56,-53,-48,-40)
    z[13:18] -= (0,0,0,1,2,3,4,5,6,5,3,0,-3,-7,-11)
    z[18:] += np.array([[.70],[1.],[1.12],[1.]])*(np.array(_U)/220)**2*28
    x[8:13, 1:6] = ((4,8,14,18,24), (5,11,16,20,25), (6,13,18,22,26),
                    (6,13,18,22,26), (5,10,16,20,25))
    # Developed orbital margin. The reveal itself will occupy the unused
    # centre of this oval rather than sharing texels with the upper lid.
    u[5, [3,11]] = (31,149)
    arc = np.array([17,30,38,43,45,43,38,30,17])
    t[4, 3:12], t[6, 3:12] = 169-arc, 169+arc

    if kind == 'ossuary_stalker':
        # Thin irregular nasal bones above a pear-shaped aperture, with the
        # nasal spine standing up into its foot. One torn infraorbital rim.
        u[8:13, 2] = (18,24,26,23,18)
        t[8, :3], t[12, :3] = (253,256,264), (329,326,318)
        if side < 0:
            z[6, 8:11] -= (1,4.1,1.2)
            y[6, 9] -= 4.5
            y[7, 9] -= 2.8
            z[8, 1] -= 3.6
            y[8, 1] -= 4
        else:
            x[8:10, 14] -= (4,2)
            y[14, 5:7] -= (5,1)
            z[19:21, 7] += 3.1
    elif kind == 'hollow_warden':
        # Heavy vaulted horn over a long, mostly veiled face. Pinched central
        # keel with paired cut-back alae, not the stalker's open nasal notch.
        y[2:5, :12] += (1,4,6,4,2,1,0,1,3,4,4,1)
        y[7:13, :6] = ((178,174,167,160,157,156), (182,176,166,158,156,154),
                       (185,179,168,159,155,152), (186,181,170,165,160,153),
                       (179,174,154,152,158,155), (164,163,158,157,158,157))
        y[13:20, :8] += (1,4,-2,1,3,-3,-6,-7)
        y[15, :7] += 4
        z[4, 3:12] = (4,7,9,10,11,12,13,12,7)
        z[6, 3:12] = (-5,-9,-12,-13,-13,-11,-9,-6,-4)
        z[5, 11] = 2
        z[3] -= (7,8,10,11,11,10,9,8,6,5,4,3,3,3,2)
        z[7:10, 3:12] += (3,4,6,7,7,8,9,9,8)
        z[17:21, :7] -= (4,5,5,4,3,2,1)
        if side > 0:
            z[4, 5] += 3.4
            y[4, 5] -= 4.2
            x[10:13, 14] -= (2,5,1)
            z[20, 4] += 3.5
        else:
            z[6, 8:10] -= (3,2)
            y[8, 11] -= 5
        x *= 1.31
        y[:] = 133 + (y-164)*1.24
        z *= 1.24
    else:
        # Two hewn staves. The split tracks across the pith, opening at the
        # brow, pinching over the bridge, then tearing a V out of the chin.
        # A short stave on one side breaks away below the masseter.
        y[2:5, :12] += (0,7,4,2,5,4,1,2,6,6,2,1)
        y[7:13, :6] = ((181,180,172,164,157,155), (184,185,172,163,157,152),
                       (187,186,174,164,161,152), (181,182,170,165,164,153),
                       (169,170,158,160,156,152), (166,164,157,162,160,154))
        z[4, 3:12] = (5,9,10,9,11,12,12,13,8)
        z[6, 3:12] = (-6,-11,-10,-9,-8,-5,-5,-3,-2)
        z[5, 11] = 3
        z[3, 1:12] -= (4,8,9,9,9,8,7,5,4,3,1)
        z[7:10, 3:12] += (1,2,5,5,7,8,8,9,5)
        y[6:21, 2:13] += (-2,3,4,-2,2,-3,0,4,-2,1,0)
        y[15, :9] -= (0,6,4,3,2,1,2,3,1)
        x[:, 1] = (4,2,3,5,4,3,2,2,3,5,4,6,4,3,2,5,4,4,6,9,11,9)
        x[18:, 2:7] += np.array([[1],[4],[6],[7]])*(1., 1., .86, .66, .35)
        y[:, 0] = y[:, 1] - (12,22,20,26,24,20,24,27,28,30,29,20,21,16,17,11,19,23,30,32,32,24)
        z[18:21, 0] += (3,9,13)
        z[18:21, 1] += (1,4,5)
        if side > 0:
            z[4, 6:9] += (1,4,1)
            y[4, 7] -= 6
            z[15:21, 7:12] += np.array([[1],[3],[6],[8],[11],[14]])
            z[19:21, 4] -= 5
            x[9, 14] -= 6
        else:
            z[6, 5:8] -= (1,4,2)
            z[18:21, 3] += (4,8,11)
            y[7:13, 11] -= (3,6,5,2,1,1)
        x *= 1.22
        y[:] = 194 + (y-164)*1.10
        z[:] = 1.15*z-6

    # A slight twist across the whole piece, plus non-repeating small tool
    # chatter. The shared midline is displaced identically on both halves.
    x *= side
    u *= side
    if kind == 'gallowsroot':
        x += (3.3*np.sin(.043*t)+1.6*np.sin(.16*t))*_bell(u/39)
    x += 1.2*np.sin(.036*z) + .52*np.sin(.13*u+.052*t)
    y += .67*np.sin(.29*x+.13*z)+.46*np.cos(.11*x-.31*z)
    z += .016*x+.42*np.sin(.31*x+.16*z)
    return grid


class _Shell:
    """Five-channel control points; weld in XYZ only, keep UV per corner."""
    def __init__(self, kind):
        self.kind = kind
        self.eye_z = {'hollow_warden': 2.025, 'ossuary_stalker': 1.805, 'gallowsroot': 1.967}[kind]
        self.points = []
        self.faces = []
        self.index = {}
        self.side = 1

    def panel(self, corners, surface=None, smooth=True):
        surface = surface or self.kind
        indices, uv = [], []
        for p in corners[::self.side]:
            key = tuple(p[:3])
            if key not in self.index:
                self.index[key] = len(self.points)
                self.points.append(key)
            indices.append(self.index[key])
            a, b = p[3:]
            if surface == 'Ember':
                # Hot orange, off the white core of the existing iris atlas.
                uv.append((.32-a*.055, .74-b*.032))
            else:
                col, row = _TILES[surface]
                uv.append(((col+.5-a/_TILE)*.5, 1-(row+b/_TILE)*.5))
        self.faces.append((indices, uv, surface, smooth))

    def strip(self, outer, inner, surface=None, closed=True, smooth=True):
        for i in range(len(outer) if closed else len(outer)-1):
            j = (i+1) % len(outer)
            self.panel((outer[i], outer[j], inner[j], inner[i]), surface, smooth)

    def fan(self, ring, centre, surface, closed=True):
        for i in range(len(ring) if closed else len(ring)-1):
            self.panel((ring[i], ring[(i+1) % len(ring)], centre), surface)

    def recess(self, rim, nasal=False):
        """Roll the cut edge, then tunnel behind it. No cards or intersecting eyes."""
        side = self.side
        bone = self.kind == 'ossuary_stalker'
        if nasal:
            # Open half-loop. Its two endpoints and every return meet the
            # opposite cut exactly, including the little anterior nasal spine.
            centre = np.array([0., 140., -34., 0., 291.])
        else:
            centre = np.array({'ossuary_stalker': (39., 137., -1.),
                               'hollow_warden': (51., 105., 0.),
                               'gallowsroot': (47., 165., -5.)}[self.kind] + (90., 169.))
            centre[[0, 3]] *= side
        # Small chamfer catches the key, a second plane turns under it. The
        # rear wall follows the head's curvature, not the mask's front plane.
        prev = rim
        for scale, depth, uv_scale in ((.955, 1.1, .91), (.88, 6., .77), (.78, None, .61)):
            ring = centre + (rim-centre)*(scale, 1., scale, uv_scale, uv_scale)
            if depth is None:
                ring[:, 1] = centre[1] - .0045*ring[:, 0]**2
            else:
                ring[:, 1] = rim[:, 1]-depth
            self.strip(prev, ring, closed=not nasal)
            prev = ring
        # UV seam is deep inside the black reveal. Reparameterise the lining
        # away from any tile edge; the sockets stay opaque even in profile.
        local = (ring[:, 3:]-centre[3:]) / ((26, 38) if nasal else (59, 45)) / .61
        ring[:, 3:] = 256+154*local
        centre[3:] = 256
        if bone:
            centre[1] -= 5
            self.fan(ring, centre, 'lining', closed=not nasal)
            return
        # The inlay is part of the concave floor, not a ball seen through a
        # hole. A clinker breaks its upper edge; both ends taper into charcoal.
        a, b = local.T
        coal = ring.copy()
        coal[:, 0] = centre[0]+14*a
        coal[:, 1] = centre[1]-.0045*coal[:, 0]**2-1.5
        coal[:, 2] = centre[2]+1.65*side*a-3.1*b*(1-.56*a*a)
        coal[3 if side > 0 else 5, 2] -= 1.4
        coal[:, 3:] = 256+local*(81, 48)
        self.strip(ring, coal, 'lining')
        coal[:, 3:] = local
        centre[1] -= .0045*centre[0]**2+1.9
        centre[3:] = 0
        self.fan(coal, centre, 'Ember')

    def half(self):
        g = _sections(self.kind, self.side)
        bone = self.kind == 'ossuary_stalker'
        wood = self.kind == 'gallowsroot'
        for row in range(len(g)-1):
            for col in range(len(_X)-1):
                if 4 <= row < 6 and 3 <= col < 11:
                    continue
                if bone and 8 <= row < 12 and col < 2:
                    continue
                # The split has knife edges; the cheek and nasal planes flow
                # into one another. Preserve the cut beneath the mouth shelf.
                smooth = not ((wood and col == 0) or (row == 14 and col < 7))
                self.panel((g[row,col], g[row,col+1], g[row+1,col+1], g[row+1,col]),
                           smooth=smooth)
        orbit = np.vstack((g[4,3:12], g[5,11], g[6,11:2:-1], g[5,3]))
        self.recess(orbit)
        if bone:
            nasal = np.vstack((g[8,:3], g[9:12,2], g[12,2::-1]))
            self.recess(nasal, nasal=True)
        # Return the perimeter to a dark inner hood. Reverse the boundary for
        # the back, including its UV handedness. No exposed paper-thin cuts.
        boundary = np.vstack((g[0], g[1:-1,-1], g[-1,::-1]))[::-1].copy()
        boundary[:, 3] *= -1
        rear = np.array([0., -134. if self.kind == 'hollow_warden' else -38., -9., 0., 250.])
        turn = rear + (boundary-rear)*(.91, .57, .91, .73, .73)
        self.strip(boundary, turn, 'lining', closed=False, smooth=False)
        self.fan(turn, rear, 'lining', closed=False)


def replace_face(species, skin, creature, head_fit, original_normals):
    """Excise only source head/jaw pieces; splice the new shell into their skin."""
    s = _Shell(species)
    for s.side in (1, -1):
        s.half()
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
    world = np.asarray(s.points)*.001 + (0., 0., s.eye_z)
    turn = np.array(creature.turn)
    points = head_fit.apply(world@turn[:3,:3].T + turn[:3,3])
    verts = [bm.verts.new(p) for p in points]
    for v in verts:
        v[layer][head] = 1.
    for indices, coords, mat, smooth in s.faces:
        f = bm.faces.new([verts[i] for i in indices])
        f.material_index = slots['Ember' if mat == 'Ember' else 'Void']
        f.smooth = smooth
        for loop, coord in zip(f.loops, coords):
            loop[uv].uv = coord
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
            'triangles':sum(len(f)-2 for f,_,_,_ in s.faces)}

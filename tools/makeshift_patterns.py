"""Pattern cutting and rigging for the five Makeshift slots (Blender bind metres)."""
from __future__ import annotations

from math import cos, pi, sin, tau

import bmesh
import bpy
from mathutils import Vector

from makeshift_surface import ROLE, bounds
from prepare_forest_mobs import smoothstep

SIDES = ((1, 'l'), (-1, 'r'))


def point(x, y, z):
    return Vector((x, y, z))


def interpolate(rows, value):
    if value <= rows[0][0]:
        return rows[0][1:]
    for a, b in zip(rows, rows[1:]):
        if value <= b[0]:
            f = (value - a[0]) / (b[0] - a[0])
            return tuple(i + f * (j-i) for i, j in zip(a[1:], b[1:]))
    return rows[-1][1:]


def rigid(bone):
    return lambda p: {bone: 1.}


def transition(a, b, f):
    return {a: 1-f, b: f}


class Pattern:
    """One mesh with continuous base garments and separately cut overlays.

    Every panel is sampled from its garment frame, including its cut edges,
    back and lashings. d is stand-off in metres, u and v are cutting coordinates.
    """
    def __init__(self, weight):
        self.weight = weight
        self.verts = []
        self.weights = []
        self.faces = []
        self.uvs = []
        self.roles = []
        self.smooth = []

    def vertex(self, p):
        self.verts.append(p)
        self.weights.append(self.weight(p))
        return len(self.verts)-1

    def face(self, card, ids, coords, smooth=True):
        self.roles.append(ROLE[card])
        self.faces.append(ids)
        self.smooth.append(smooth)
        a, b, c, d = bounds(card)
        self.uvs.extend((a + u*(b-a), c + v*(d-c)) for u, v in coords)

    def strip(self, card, lower, upper, start, end, loop=True, smooth=True):
        n = len(lower) if loop else len(lower)-1
        for i in range(n):
            j = (i+1) % len(lower)
            self.face(card, (lower[i], lower[j], upper[j], upper[i]),
                      ((i/n, start), ((i+1)/n, start), ((i+1)/n, end), (i/n, end)), smooth)

    def cap(self, card, ring):
        n = len(ring)
        centre = self.vertex(sum((self.verts[i] for i in ring), Vector())/n)
        uv = [(.5+.29*cos(tau*i/n), .5+.29*sin(tau*i/n)) for i in range(n)]
        for i in range(n):
            self.face(card, (ring[i-1], ring[i], centre), (uv[i-1], uv[i], (.5,.5)), False)

    def loft(self, card, cols, stations, sample, caps=(True, True)):
        rings = [[self.vertex(sample(tau*i/cols, s)) for i in range(cols)] for s in stations]
        v = [(s-stations[0])/(stations[-1]-stations[0]) for s in stations]
        for i in range(1, len(rings)):
            self.strip(card, rings[i-1], rings[i], v[i-1], v[i])
        if caps[0]:
            self.cap(card, rings[0])
        if caps[1]:
            self.cap(card, rings[-1])
        return rings

    def panel(self, card, cols, rows, sample, depth=.008, loop=False):
        # Closed laths have a riven dark return and crisp edges, not the
        # rounded-over highlights of a smoothed solidify modifier.
        width = cols if loop else cols+1
        layers = []
        for d in (0., -depth):
            grid = [[self.vertex(sample(i/cols, j/rows, d)) for i in range(width)]
                    for j in range(rows+1)]
            for j in range(rows):
                self.strip(card, grid[j], grid[j+1], j/rows, (j+1)/rows, loop)
            layers.append(grid)
        a, b = layers
        edge = 'glove' if ROLE[card] == 'leather' else 'ivory'
        for i in (0, -1):
            self.strip(edge, a[i], b[i], .1, .16, loop, False)
            if not loop:
                self.strip(edge, [r[i] for r in a], [r[i] for r in b], .2, .26, False, False)

    def cord(self, card, path, radius, sides=5):
        # Parallel-transport the cross-section round bends in tines and roots.
        frames = []
        for i, p in enumerate(path):
            axis = (path[min(i+1,len(path)-1)] - path[max(i-1,0)]).normalized()
            a = frames[-1][0] if frames else axis.orthogonal()
            a = (a - axis * axis.dot(a)).normalized()
            frames.append((a, axis.cross(a)))

        def sample(angle, i):
            a, b = frames[i]
            r = radius[i] if isinstance(radius, tuple) else radius
            return path[i] + (cos(angle)*a + sin(angle)*b)*r
        self.loft(card, sides, range(len(path)), sample)

    def tack(self, p, direction, r=.009):
        self.cord('ivory', [p-direction*.012, p+direction*.007], (r, r*.64), 5)

    def finish(self, name, materials):
        mesh = bpy.data.meshes.new(name)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        mesh.from_pydata(self.verts, [], self.faces)
        uv = mesh.uv_layers.new(name='UVMap')
        for loop, coords in zip(uv.data, self.uvs):
            loop.uv = coords
        slots = list(dict.fromkeys(self.roles))
        for role in slots:
            mesh.materials.append(materials[role])
        for face, role, smooth in zip(mesh.polygons, self.roles, self.smooth):
            face.material_index = slots.index(role)
            face.use_smooth = smooth
        groups = {}
        for i, weights in enumerate(self.weights):
            for bone, value in weights.items():
                if value < 1e-6:
                    continue
                if bone not in groups:
                    groups[bone] = obj.vertex_groups.new(name=bone)
                groups[bone].add([i], value, 'REPLACE')
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.triangulate(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        return obj


def build_head():
    kit = Pattern(rigid('Head'))

    def cap(a, h, d=0.):
        # The ears need the full width, the forehead needs depth. Sloping
        # the band at the nape leaves the eyes and eyebrows uncovered.
        z = 1.683 + .033*cos(a) + h*(.128-.033*cos(a))
        rx, ry = interpolate(((1.62,.101,.104), (1.718,.096,.111), (1.75,.086,.099),
                              (1.776,.070,.082), (1.800,.044,.052), (1.811,.014,.018)), z)
        return point((rx+d)*sin(a), .006-(ry+d)*cos(a), z)

    rings = kit.loft('hide', 28, (0., .23, .48, .68, .84, .95, 1.), cap, (False, True))
    kit.strip('glove', rings[0], [kit.vertex(cap(tau*i/28,0,-.006)) for i in range(28)], .1,.16)
    kit.panel('binding', 28, 2, lambda u,v,d: cap(u*tau, .23*v-.025, d+.006), .009, True)
    # Crown staves taper over the dome. The projecting lower ends bite into
    # the backing band, leaving the red stitched hem visible beneath.
    for i in range(10):
        def stave(u,v,d):
            a = (i + (u-.5)*.97)*tau/10
            t = .063+.90*v+.07*abs(u-.5)*(1-v)
            return cap(a, t, d+.013+.006*(1-v)+.002*sin(pi*u))
        kit.panel('yoke' if i % 5 else 'sigil', 3, 4, stave, .010)
    for side, tag in SIDES:
        def cheek(u,v,d):
            a = side*(.69 + u*.83 + .23*v)
            z = 1.617 + .048*abs(u-.30) + v*(.138-.064*u)
            return point((.099+d)*sin(a), .005-(.114+d)*cos(a), z)
        kit.panel('redwood', 5, 3, cheek, .011)
        kit.panel('inlay', 4, 3, lambda u,v,d: cheek(.04+.54*u, .045+.76*v, .009+d))
        kit.tack(cheek(.32,.68,.008), point(side*.9,-.4,0))
        # A palmate fork, a high crown and a short forward-hooking brow tine.
        # The outer silhouette stays within Archer's Head-local sweep envelope.
        def rack(coords, radii, n=7):
            kit.cord('horn', [point(side*x,y,z) for x,y,z in coords], radii, n)
        rack(((.082,.016,1.765),(.098,.017,1.793),(.127,.039,1.822),(.152,.057,1.861),
              (.156,.066,1.908),(.142,.073,1.945),(.117,.066,1.968)),
             (.024,.024,.020,.018,.012,.007,.0018), 9)
        rack(((.109,.028,1.805),(.136,-.002,1.835),(.150,-.023,1.870),(.145,-.037,1.904)),
             (.014,.012,.007,.0015))
        rack(((.146,.055,1.855),(.122,.058,1.880),(.097,.047,1.915),(.093,.023,1.944)),
             (.014,.011,.007,.0016))
        rack(((.155,.066,1.899),(.172,.062,1.918),(.181,.049,1.949)), (.009,.007,.0014))
        rack(((.097,.017,1.791),(.072,-.009,1.833),(.058,-.041,1.858)), (.013,.008,.0016))
        for i in range(3):
            p = point(side*.085,.018,1.776) + point(side*.006,.001,.007)*i
            kit.cord('binding' if i == 1 else 'sinew', [p,p+point(side*.005,.001,.006)], .029-i*.0008, 9)
    kit.panel('carved', 6, 4, lambda u,v,d: cap((u-.5)*(.31+.59*v), -.087+.86*v+.067*abs(u-.5), d+.027), .012)
    return kit


# z, half-width, front-to-back radius, y centre. Cut in the narrow idle
# underarm clearance; above the armhole the yoke joins the sleeve heads.
VEST = ((.927,.194,.151,.028),(.97,.192,.149,.025),(1.035,.167,.136,.016),
        (1.098,.147,.128,.006),(1.16,.141,.116,-.002),(1.22,.147,.122,-.001),
        (1.29,.155,.136,.004),(1.36,.176,.142,.016),(1.43,.181,.132,.025),
        (1.48,.164,.109,.044),(1.52,.125,.088,.046),(1.55,.090,.070,.044),
        (1.584,.078,.065,.039))


def vest(a,z,d=0.):
    rx, ry, y = interpolate(VEST, z)
    return point((rx+d)*sin(a), y-(ry+d)*cos(a), z)


def torso_weights(p):
    for z, lo, hi in ((1.058,'pelvis','spine_01'), (1.179,'spine_01','spine_02'),
                      (1.306,'spine_02','spine_03'), (1.537,'spine_03','neck_01')):
        if p.z < z+.060:
            return transition(lo, hi, smoothstep(z-.06, z+.06, p.z))
    return {'neck_01': 1.}


# Station along the T-pose, centre y/z, radii y/z. Both sleeves and vambraces
# share the elbow blend and the cuff's actual cross-section, not bone radii.
ARM = ((.113,.059,1.459,.070,.067),(.170,.066,1.457,.092,.089),
       (.222,.075,1.454,.087,.094),(.269,.075,1.445,.086,.090),
       (.31,.070,1.434,.080,.081),(.351,.067,1.428,.075,.074),
       (.395,.068,1.428,.069,.066),(.425,.073,1.439,.069,.066),
       (.448,.078,1.439,.066,.071),(.475,.081,1.442,.060,.079),
       (.50,.081,1.444,.058,.077),(.532,.080,1.444,.057,.071),
       (.56,.077,1.444,.055,.062),(.60,.072,1.447,.051,.055),
       (.635,.067,1.448,.044,.045),(.675,.064,1.448,.045,.041),
       (.699,.062,1.448,.045,.039))


def arm(side,a,x,d=0.):
    y,z,ry,rz = interpolate(ARM, x)
    return point(side*x, y+(ry+d)*sin(a), z+(rz+d)*cos(a))


def sleeve_weights(tag):
    def weights(p):
        x = abs(p.x)
        if x < .245:
            return transition('spine_03', 'upperarm_'+tag, smoothstep(.118,.245,x))
        return transition('upperarm_'+tag, 'lowerarm_'+tag, smoothstep(.384,.495,x))
    return weights


def build_chest():
    kit = Pattern(torso_weights)
    kit.loft('hide', 28, [s[0] for s in VEST], vest)
    # Five overlapping chevrons per face, tied at the breast and spine.
    # The outer ends stop short of the idle arm channel. Keep the painted
    # central work in the hide role for the live surpaint and dye shader.
    for back in (False, True):
        centre = pi if back else 0.
        for i, style in enumerate(('split','bark','redwood','split','yoke')):
            for side, tag in SIDES:
                def lamella(u,v,d):
                    a = centre + side*(.058+u*(1.06-.043*i))
                    z = 1.046+.067*i + .089*v + .062*u - .017*sin(pi*u)
                    z += .011*sin(4*pi*u+i)*(1-v)**3
                    return vest(a,z,.008+.020*(1-v)+.005*sin(pi*u)+d)
                kit.panel(style, 5, 2, lamella, .011)
                kit.tack(lamella(.76,.31,0.), point(side*.72, .68 if back else -.68, 0), .007)
        # Split-sprig pendant over the central split; cross ties thread the
        # lower rows and disappear into the breast, rather than hovering.
        def centrepiece(u,v,d):
            a = centre + (u-.5)*(.25+.78*v)
            z = 1.194+.235*v+.055*abs(u-.5)
            return vest(a,z,.039-.017*v**5+d)
        kit.panel('sigil', 4, 5, centrepiece, .016)
        for direction in (1,-1):
            for i in range(3):
                kit.cord('sinew', [vest(centre+direction*(.21-.42*t),1.070+.054*(i+t),
                                         (.012 if t in (0.,1.) else .033)+direction*.003)
                                    for t in (0.,.23,.5,.77,1.)], .004, 4)
        # A ragged fan of short tassets below the sash.
        for i in range(-2,3):
            def hem(u,v,d):
                a = centre + .454*i + .46*(u-.5) + .083*(1-v)
                z = .890+.119*v+.024*abs(i)*.5+.038*abs(u-.35)*(1-v)
                return vest(a,z,.012+.013*(1-v)+d)
            kit.panel('pelt' if i else 'banner', 3, 1, hem, .007)
    for card,z,w,d in (('binding',.975,.090,.014),('girdle',.986,.054,.020),
                       ('binding',1.477,.073,.013),('welt',1.535,.045,.014)):
        kit.panel(card, 22, 1, lambda u,v,t: vest(tau*u,z+w*v,d+t), .009, True)
    kit.panel('inlay', 6, 3, lambda u,v,d: vest((u-.5)*.53,.978+.074*v,d+.029))
    for side,tag in SIDES:
        kit.weight = sleeve_weights(tag)
        kit.loft('hide', 14, [s[0] for s in ARM if s[0] <= .532],
                 lambda a,x: arm(side,a,x, .003*sin(3*a+81*x)))
        for x in (.347,.393):
            kit.panel('binding' if x < .39 else 'welt', 12, 1,
                      lambda u,v,d: arm(side,tau*u,x+.033*v+.012*sin(tau*u),.008+d), .007, True)
        # Asymmetric layers: one deep mantle of shingles, a shorter cap and
        # bared wrapped bicep opposite. Long direction points towards elbow.
        for i in reversed(range(3 if side < 0 else 2)):
            def shingle(u,v,d):
                a = (u-.5)*(3.55-.33*i)
                x = .131+.053*i+.086*(1-v)+.021*cos(a*2.4)
                x += .010*sin(17*u+i)*(1-v)
                return arm(side,a,x,.028-.007*i+.016*(1-v)+d)
            kit.panel(('inlay','redwood','split')[i], 8, 2, shingle, .013)
            for u in (.16,.84):
                kit.tack(shingle(u,.33,0.),point(0,sin((u-.5)*3.4),cos((u-.5)*3.4)))
                # Sinew through both punched ends and buried into the sleeve.
                kit.cord('sinew', [shingle(u+.04*t,v,d) for t,v,d in
                        ((-1,.82,-.029),(-.7,.71,.004),(0,.49,.006),(.6,.21,.004),(1,.10,-.037))],
                         .0036, 4)
    return kit


def build_hands():
    kit = Pattern(None)
    for side, tag in SIDES:
        elbow = sleeve_weights(tag)
        def wrist(p):
            if abs(p.x) < .63:
                return elbow(p)
            return transition('lowerarm_'+tag,'hand_'+tag,smoothstep(.645,.713,abs(p.x)))
        kit.weight = wrist
        kit.loft('glove', 12, (.476,.50,.532,.56,.60,.635,.666,.689),
                 lambda a,x: arm(side,a,x,.004+.010*(1-smoothstep(.54,.61,x))))
        for i in (-1,0,1):
            def stave(u,v,d):
                a = .79*(i+u-.5)
                x = .674-.163*v-.013*abs(i)+.024*abs(u-.5)*(2*v-1)
                return arm(side,a,x,.011+.017*v+d+.006*sin(pi*u))
            kit.panel('redwood' if i else 'sigil', 3, 3, stave, .012)
        for x, w, card in ((.485,.037,'binding'),(.533,.016,'sinew'),(.617,.014,'sinew'),(.649,.031,'binding')):
            def wrap(u,v,d):
                a = tau*u
                high = smoothstep(-.01,.51,cos(a))
                base = .012*(1-smoothstep(.54,.61,x))+.009
                return arm(side,a,x+w*v,base+.015*high+d)
            kit.panel(card, 12, 1, wrap, .008, True)
        for i, x in enumerate((.53,.584,.635)):
            a = -.43 if i == 1 else .18
            p = arm(side,a,x,.024-.004*i)
            n = point(0,sin(a),cos(a))
            kit.cord('fang', [p,p+n*.022,p+n*.041-point(side*.015,0,0),
                              p+n*(.060-.007*i)-point(side*.041,0,0)], (.016,.013,.008,.0014), 7)
        def knuckles(u,v,d):
            a = (u-.5)*2.0
            return point(side*(.679+.114*v-.014*sin(a)*v), .060+.055*sin(a),
                         1.477-.017*(1-cos(a))*2+d+.006*sin(pi*v)+.022*(1-v)**4)
        kit.panel('split', 6, 3, knuckles, .014)
        for i in range(4):
            p = knuckles(.20+.20*i,.84,-.006)
            kit.cord('fang', [p,p+point(0,0,.014),p+point(-side*.014,0,.029)], (.011,.009,.001), 6)
    return kit


# Height, lateral centre, depth centre, radii. The ankle tapers down inside
# the root boot but reaches the bare foot joint when that boot is removed.
LEG = ((.070,.116,.083,.041,.046),(.107,.118,.082,.048,.057),
       (.18,.121,.083,.049,.061),(.26,.124,.084,.052,.066),(.35,.124,.082,.070,.085),
       (.404,.123,.075,.073,.085),(.468,.121,.065,.065,.077),(.502,.121,.054,.062,.074),
       (.542,.119,.043,.065,.081),(.588,.117,.041,.065,.081),(.626,.114,.038,.077,.088),
       (.69,.111,.035,.085,.098),(.77,.104,.034,.095,.110),(.830,.099,.033,.100,.121),
       (.88,.096,.032,.100,.131),(.952,.089,.024,.096,.139),(1.034,.082,.018,.088,.129))


def leg(side,a,z,d=0.):
    x,y,rx,ry = interpolate(LEG,z)
    return point(side*(x+(rx+d)*sin(a)), y-(ry+d)*cos(a),z)


def trouser_weights(tag):
    def weights(p):
        if p.z > .70:
            return transition('thigh_'+tag, 'pelvis', smoothstep(.807,.993,p.z))
        return transition('calf_'+tag,'thigh_'+tag,smoothstep(.462,.608,p.z))
    return weights


def build_legs():
    kit = Pattern(None)
    for side,tag in SIDES:
        kit.weight = trouser_weights(tag)
        kit.loft('trouser', 14, [s[0] for s in LEG],
                 lambda a,z: leg(side,a,z,.003*sin(4*a+sin(95*z))))
        for i,(z,w) in enumerate(((.385,.045),(.578,.033),(.686,.050),(.787,.038))):
            kit.panel('welt' if i%2 else 'binding', 12, 1,
                      lambda u,v,d: leg(side,tau*u,z+w*v+.018*sin(tau*u),d+.009), .007, True)
        # A tucked cuisse, sewn and edged in deerskin, with a split overskirt
        # riding the thigh instead of being dragged through it by the pelvis.
        def tab(u,v,d):
            a = .99+(u-.5)*1.81-.38*(1-v)
            z = .610+.331*v+.097*abs(u-.35)*(1-v)
            return leg(side,a,z,d+.016+.009*(1-v)+.004*sin(13*u)-.016*v**4)
        kit.panel('pelt', 5, 4, tab, .009)
        kit.panel('banner' if side == 1 else 'split', 4, 4,
                  lambda u,v,d: tab(.055+.57*u,.045+.86*v,d+.009), .007)
        for i in range(3):
            kit.cord('sinew', [tab(.73+.15*t, .46+.123*i+.084*t,
                                   .004 if t == .5 else -.014) for t in (0.,.5,1.)], .004)
        for u in (.23,.82):
            kit.tack(tab(u,.86,.005),point(side*sin(u),-cos(u),0),.009)
        for i in range(2):
            def guard(u,v,d):
                a = (u-.5)*(1.96-.31*i)
                z = .446+.072*i+.104*v+.036*abs(u-.46)
                return leg(side,a,z,d+.022+.010*i+.011*(1-v)-.014*a*a)
            kit.panel('split' if not i else 'carved', 5, 2, guard, .012)
        for angle in (-.59,.59):
            kit.tack(leg(side,angle,.559,.034), point(side*sin(angle),-cos(angle),0))
        kit.panel('root', 5, 3, lambda u,v,d: leg(side,(u-.5)*1.55,
                  .312+.16*v+.017*abs(u-.5),.012+.008*v+d), .009)
    # The shared seat joins the tops of both legs and closes the groin and
    # waistband independently of whether a chest piece is equipped.
    kit.weight = rigid('pelvis')
    kit.loft('trouser', 24, (.810,.868,.927,.984,1.038), lambda a,z: point(
        (.180-.011*cos((z-.81)*tau*4))*sin(a), .031-(.094+.043*sin((z-.81)*pi*3))*cos(a),
        z+.042*abs(sin(a))*(1-smoothstep(.81,.868,z))))
    return kit


# The toe box has its own toe roll, broad welt and tight instep. Values enclose
# the actual planted, splayed toes of the naked template, not another boot.
BOOT = ((-.013,.127,.005,.068,.149),(.000,.127,.005,.071,.151),
        (.022,.127,.005,.071,.151),(.032,.127,.005,.069,.149),
        (.052,.126,.009,.067,.145),(.071,.124,.032,.063,.119),
        (.091,.122,.055,.062,.099),(.120,.119,.074,.059,.079),
        (.165,.120,.085,.058,.070),(.208,.121,.085,.060,.071),
        (.257,.123,.083,.065,.079),(.305,.124,.083,.076,.091),
        (.326,.124,.082,.078,.093))


def boot(side,a,z,d=0.):
    x,y,rx,ry = interpolate(BOOT,z)
    power = .56+.44*smoothstep(.032,.136,z)
    def rounded(f):
        return abs(f)**power if f >= 0 else -abs(f)**power
    heel = max(0.,-cos(a)) * (1-smoothstep(.052,.13,z))
    return point(side*(x+(rx+d-.018*heel)*rounded(sin(a))), y-(ry+d)*rounded(cos(a)),z)


def boot_weights(tag):
    def weights(p):
        if p.z > .074:
            return transition('foot_'+tag,'calf_'+tag,smoothstep(.074,.185,p.z))
        return transition('ball_'+tag,'foot_'+tag,smoothstep(-.093,-.013,p.y))
    return weights


def build_feet():
    kit = Pattern(None)
    for side,tag in SIDES:
        kit.weight = boot_weights(tag)
        rings = kit.loft('glove', 16, [s[0] for s in BOOT], lambda a,z: boot(side,a,z), (True,False))
        lip = [kit.vertex(boot(side,tau*i/16,.318,-.015)) for i in range(16)]
        kit.strip('welt', rings[-1], lip, .02,.42)
        for z,w,card in ((-.012,.033,'sole'),(.021,.018,'welt'),(.131,.032,'binding'),(.276,.047,'girdle')):
            kit.panel(card, 16, 1, lambda u,v,d: boot(side,tau*u,z+w*v,d+.007), .009, True)
        # Three staggered wooden toe shells, stepped back into the tongue.
        for i in range(3):
            def toe(u,v,d):
                a = (u-.5)*(2.45-.23*i)
                z = .022+.022*i+.034*v+.009*cos(3*a)
                return boot(side,a,z,.011+d+.005*(1-v))
            kit.panel(('split','root','redwood')[i], 6, 2, toe, .010)
        for direction in (-1,1):
            # Buttress roots fork into the toe welt and clasp the heel.
            def root(coords, radii):
                kit.cord('root', [boot(side,a*direction,z,d) for a,z,d in coords], radii, 6)
            root(((.15,.308,.003),(.38,.263,.009),(.77,.203,.007),(1.23,.160,.011),
                  (1.51,.105,.009),(1.39,.068,.007),(1.01,.028,.007)),
                 (.013,.016,.014,.017,.012,.011,.003))
            root(((1.26,.156,.009),(1.93,.113,.007),(2.25,.078,.009),(2.80,.035,.004)),
                 (.013,.011,.008,.002))
            root(((.77,.203,.007),(.68,.165,.013),(.37,.126,.008),(.14,.104,.008)),
                 (.011,.010,.007,.002))
        kit.panel('inlay', 5, 3, lambda u,v,d: boot(side,(u-.5)*1.09,
                  .188+.12*v+.035*abs(u-.5),.019+d), .010)
        kit.tack(boot(side,0,.279,.018), point(0,-1,0))
    return kit

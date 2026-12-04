"""Warded specimen trays. Original Y-up meshes and pigment fields, no downloads.

    python tools/prepare_armory_goods.py  (Python 3, NumPy, Pillow)

The arrow rack receives the game's actual flight mesh. No copy of any body's
skin, animation, equipment texture, or skeleton is written into this library.
"""
from hashlib import sha256
from io import BytesIO
import json
from math import cos, pi, sin, tau
from pathlib import Path

import numpy as np
from PIL import Image

from prepare_field_relics import GLB

OUT = Path(__file__).resolve().parents[1] / 'assets/props/armory_goods'
# A common case maker, a different specimen in every tray. Values are pigment,
# roughness and metallic, not baked light or painted specular reflections.
FIELDS = {
    'oak': ('432e26', 'a27951', .73, 0), 'velvet': ('392431', '754458', .93, 0),
    'brass': ('795638', 'caa875', .39, .70), 'cord': ('604531', 'c39e6a', .86, 0),
    'fur': ('453c36', 'c4b7a4', .95, 0), 'skin': ('82654e', 'b99b74', .85, 0),
    'pad': ('353031', '75645d', .78, 0), 'horn': ('49382c', 'a18769', .48, 0),
    'bone': ('ae9875', 'edddbf', .67, 0), 'marrow': ('695347', 'b99576', .92, 0),
    'enamel': ('c6b694', 'fff0ce', .33, 0), 'wax': ('827c76', 'd6cfc2', .61, 0),
    'blood': ('651b2a', 'b94149', .20, 0), 'ink': ('27212d', '514856', .17, 0),
    'linen': ('b9ab91', 'f1e6cc', .94, 0), 'seal': ('732f31', 'bb5346', .54, 0),
}
TILE, PAD = 128, 6


def maps():
    rng = np.random.default_rng(12062)
    n = TILE - 2 * PAD
    y, x = (np.indices((n, n)) + .5) / n
    images = [np.empty((4*TILE, 4*TILE, 3), np.uint8) for _ in range(3)]
    for i, (name, (a, b, rough, metal)) in enumerate(FIELDS.items()):
        def cloud(k):
            small = Image.fromarray(rng.random((k, k)).astype('float32'))
            return np.asarray(small.resize((n, n), Image.Resampling.BICUBIC)) - .5
        low, high, dust = cloud(5), cloud(28), rng.random((n, n)) - .5
        p = .51 + .25 * low + .19 * high
        h = .24 * high
        if name == 'fur':
            # Warm flanks, a cool guard-hair saddle and streaks combed down
            # from the nape. Slow changes in strand phase prevent zebra bands.
            flow = x + .027 * np.sin(y*9 + x*8) + .035 * low + .010 * high
            locks = np.maximum(0, np.sin(tau*(29*flow + .38*np.sin(flow*52))))**2
            p += .34*locks - .24*np.exp(-((x-.50)/.18)**2) + .10*abs(x-.5)*2
            h += .53*locks
        elif name in ('bone', 'marrow', 'skin', 'wax', 'seal'):
            fleck = np.maximum(0, -high*2.2-.41)
            p += .30*low - (.66 if name == 'marrow' else .19)*fleck
            h += .24*low - .39*fleck
        elif name in ('cord', 'linen', 'velvet'):
            warp = np.cos(tau*(x*27 + .14*low))
            weft = np.cos(tau*(y*36 + .18*low))
            top = np.where(np.sin(pi*27*x)*np.sin(pi*36*y) > 0, warp, weft)
            p += .14 * top + .13*low
            h += .56 * top
        elif name in ('oak', 'enamel', 'horn'):
            fibres = np.sin(tau*(x*13 + .41*low + .16*np.sin(y*6)))
            p += (.15 if name != 'enamel' else .055) * fibres
            h += .15 * fibres
        elif name in ('blood', 'ink'):
            p += .16*np.sin(tau*(y*2.3+.35*low+x*.31)) + .13*low
            h *= .13
        rgb = lambda c: np.array(list(bytes.fromhex(c)))
        color = rgb(a) + (rgb(b)-rgb(a))*np.clip(p+.026*dust, 0, 1)[...,None]
        dy, dx = np.gradient(h)
        normal = np.stack((-dx*.95, -dy*.95, np.ones_like(x)), axis=-1)
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        orm = 255*np.stack((np.ones_like(x), np.clip(rough+.1*high, 0, 1), np.full_like(x,metal)), axis=-1)
        for image, block in zip(images, (color, orm, (normal*.5+.5)*255)):
            j, k = (i//4)*TILE, (i%4)*TILE
            image[j:j+TILE,k:k+TILE] = np.pad(np.uint8(np.clip(block,0,255)),
                ((PAD,PAD),(PAD,PAD),(0,0)), mode='edge')
    out = []
    for im in images:
        buf = BytesIO(); Image.fromarray(im).save(buf, 'PNG'); out.append(buf.getvalue())
    return out


class Sculpt:
    def __init__(self):
        self.vertices, self.indices = [], []

    def patch(self, rings, field, uv=None, reverse=False, smooth=True):
        """Indexed quad lattice with a duplicated UV seam, normals across it.
        Rows run bottom to top, columns anticlockwise viewed from above.
        Degenerate triangles at tips/poles are not exported.
        """
        p = np.asarray(rings, dtype=float)
        nr, nc = p.shape[:2]
        ns = np.zeros_like(p)
        faces = []
        for r in range(nr-1):
            for s in range(nc-1):
                for a,b,c in (((r,s),(r,s+1),(r+1,s+1)), ((r,s),(r+1,s+1),(r+1,s))):
                    if reverse: b,c = c,b
                    normal = np.cross(p[b]-p[a],p[c]-p[a]); length = np.linalg.norm(normal)
                    if length < 1.e-10: continue
                    faces.append((a,b,c,normal/length))
                    for key in (a,b,c): ns[key] += normal
        if np.allclose(p[:,0],p[:,-1]):
            ns[:,0] += ns[:,-1]; ns[:,-1] = ns[:,0]
        nf = list(FIELDS).index(field)
        tile = np.array([nf%4,nf//4],dtype=float)*TILE + PAD+.5
        def vertex(rc,normal):
            r,s=rc
            tex = uv[r][s] if uv is not None else (s/(nc-1),1-r/(nr-1))
            coord = (tile + np.clip(tex,0,1)*(TILE-2*PAD-1))/(TILE*4)
            return (*p[rc], *normal, *coord, 1.)
        if smooth:
            base = len(self.vertices)
            lengths = np.linalg.norm(ns, axis=-1)
            ns /= np.maximum(lengths,1.e-15)[...,None]
            ns[lengths < 1.e-15] = (0,1,0)
            self.vertices.extend(vertex((r,s),ns[r,s]) for r in range(nr) for s in range(nc))
            self.indices.extend(base+r*nc+s for a,b,c,_ in faces for r,s in (a,b,c))
        else:
            for a,b,c,normal in faces:
                for rc in (a,b,c):
                    self.indices.append(len(self.vertices)); self.vertices.append(vertex(rc,normal))

    def turned(self, profile, field, n=28, center=(0,0,0), scale=(1,1), transform=None):
        xyz = [[(center[0]+r*sin(tau*i/n)*scale[0],center[1]+y,
                 center[2]+r*cos(tau*i/n)*scale[1]) for i in range(n+1)] for r,y in profile]
        if transform: xyz = [[transform(*v) for v in row] for row in xyz]
        self.patch(xyz, field)

    def ellipsoid(self, center, radii, field, n=20, rings=10):
        self.turned([(max(0., cos(a)), sin(a)*radii[1]) for a in np.linspace(-pi/2,pi/2,rings+1)],
                    field,n,center,(radii[0],radii[2]))

    def tube(self, points, radii, field, n=10):
        pts = np.asarray(points,dtype=float)
        rings=[]; side=None
        for i, (p,r) in enumerate(zip(pts,radii)):
            axis = pts[min(i+1,len(pts)-1)]-pts[max(0,i-1)]; axis /= np.linalg.norm(axis)
            if side is None or abs(side@axis)>.98: side=np.eye(3)[np.argmin(abs(axis))]
            side=side-(side@axis)*axis; side/=np.linalg.norm(side)
            toward = np.cross(axis,side)
            rings.append([p+r*(side*cos(a)+toward*sin(a)) for a in np.linspace(0,tau,n+1)])
        self.patch(rings,field)


def tray(m,w=.56,d=.36):
    # An octagonal mitred specimen case with a flush felt well. Top/bottom
    # have their own rings, so broad flat areas do not round over the rim.
    def rect(s,y):
        a,b = w*s/2,d*s/2
        dx,dz=.06*s,.046*s
        return [(x,y,z) for x,z in ((-a+dx,b),(a-dx,b),(a,b-dz),(a,-b+dz),
                  (a-dx,-b),(-a+dx,-b),(-a,-b+dz),(-a,b-dz),(-a+dx,b))]
    def band(s0,y0,s1,y1,field): m.patch([rect(s0,y0),rect(s1,y1)],field,smooth=False)
    for row in ((.92,0,1,.014,'oak'),(1,.014,1,.027,'oak'),(1,.027,.985,.031,'brass'),
                (.985,.031,.985,.040,'oak'),(.985,.040,.946,.046,'oak'),
                (.946,.046,.906,.046,'brass'),(.906,.046,.89,.039,'oak')): band(*row)
    # Cartouche maker's studs at the corners, not floating lettering.
    band(.89,.039,0,.039,'velvet')
    for x in (-1,1):
        for z in (-1,1): m.ellipsoid((x*w*.427,.044,z*d*.423),(.008,.003,.008),'brass',8,4)


def cord_loop(m,center,rx,ry,field='cord',thick=.011,depth=.012):
    x,y,z=center
    p=[(x+rx*sin(a),y+ry*cos(a),z+depth*sin(a)*cos(a)) for a in np.linspace(0,tau,39)]
    m.tube(p,[thick]*len(p),field,8)


def wolf_pelt(m):
    # The hide is cut open and tensioned across two pins. Polar rings run to a
    # skinning silhouette: neck, ears, clipped forelegs, waist, haunches, tail.
    # Each outline vertex is in (x, y); directed fur UV follows nape to haunch.
    tray(m,.68,.30)
    for x in (-.24,.24): m.tube([(x,.039,-.056),(x,.73,-.058)], [.017,.011],'oak')
    m.tube([(-.31,.715,-.057),(.31,.715,-.057)], [.017,.017],'oak')
    side=[(0,.843),(.043,.839),(.088,.874),(.075,.799),(.092,.749),(.148,.724),
          (.238,.755),(.279,.774),(.292,.756),(.242,.679),(.179,.624),(.153,.561),
          (.137,.471),(.148,.398),(.183,.357),(.230,.319),(.268,.245),(.246,.226),
          (.185,.264),(.147,.288),(.101,.277),(.060,.288),(.035,.241),(.029,.156),(.012,.102),(0,.090)]
    outline=np.array(side+[(-x,y) for x,y in side[-2:0:-1]])
    boundary=[]
    for i,v in enumerate(outline):
        w=outline[(i+1)%len(outline)]
        for j in range(3):
            t=j/3; x,y=(1-t)*v+t*w
            x += np.sign(x)*(.006 if j==1 else -.001)*sin(2.7*i)**2
            y -= .010 if j==1 else 0
            boundary.append((x,y))
    boundary.append(boundary[0]); br=np.array(boundary)
    def skin(u):
        a=np.array([0.,.493])+(br-[0.,.493])*u
        x,y=a[:,0],a[:,1]
        z=.017+.057*(1-u*u)+.013*np.sin(32*x+9*y)*u+.012*np.cos(25*x-18*y)*u*u-.043*y
        return np.column_stack((x,y,z))
    front=[skin(u) for u in np.linspace(0,1,12)]
    uv=[np.column_stack((p[:,0]/.60+.5,(.89-p[:,1])/.82)) for p in front]
    m.patch(front,'fur',uv,reverse=False)
    back=[p-[0,0,.009] for p in front]
    m.patch(back,'skin',uv,reverse=True); m.patch([front[-1],back[-1]],'skin',reverse=False)
    for side in (-1,1):
        m.tube([(side*.27,.751,-.010),(side*.284,.743,-.03),(side*.278,.72,-.061)],
               [.007,.006,.006],'cord',7)


def wolf_bone(m):
    tray(m,.69,.32)
    # Split tibia, curved along X. The near lip is broken at an angle, with a
    # smaller porous endosteal bore running back into the ivory cortical wall.
    def ring(x,y,r,angle=0,inside=False):
        pts=[]
        for a in np.linspace(0,tau,37):
            ridge=1+.11*cos(3*a+.6)+.055*sin(5*a+2*x)
            pts.append((x+angle*(.5+.5*cos(a))+.006*sin(5*a)*angle/.05,
                        y+r*cos(a)*ridge, .035*sin(9*x)+r*sin(a)*ridge*(.70 if inside else .89)))
        return pts
    sections=[(-.29,.11,.008),(-.277,.11,.056),(-.25,.118,.078),(-.207,.12,.071),
              (-.158,.12,.048),(-.096,.13,.036),(.015,.143,.030),(.139,.156,.037),(.224,.163,.051)]
    rings=[ring(x,y,r) for x,y,r in sections]+[ring(.244,.162,.057,.038)]
    m.patch(rings,'bone')
    inner=ring(.244,.162,.034,.038,True)
    m.patch([rings[-1],inner],'bone')
    m.patch([inner,ring(.216,.157,.024,.006,True),ring(.204,.157,.001,0,True)],'marrow')
    for z in (-.042,.040): m.ellipsoid((-.241,.118,z),(.046,.052,.045),'bone')
    # Bespoke small case saddles hold the shank off the velvet.
    for x,y in ((-.158,.081),(.139,.124)):
        m.turned([(0,0),(.045,0),(.044,.009),(.028,.015),(.025,y-.039),(0,y-.039)],
                 'brass',16,(x,.039,.035*sin(9*x)))


def wolf_tooth(m):
    tray(m,.46,.34)
    # Broad porous yellow root and bent canid crown; the cervix slopes rather
    # than cutting the tooth square across like two decorated cones.
    profile=[(.070,.039,.002),(.082,.057,.018),(.091,.086,.031),(.095,.130,.048),
             (.084,.171,.060),(.059,.209,.066),(.023,.244,.066),(-.011,.275,.058),
             (-.039,.299,.057),(-.062,.339,.050),(-.086,.362,.037),(-.107,.358,.019),(-.113,.350,.003)]
    rows=[]
    for j,(x,y,r) in enumerate(profile):
        rows.append([(x+r*sin(a)*(1+.06*cos(3*a)),y+.012*cos(a)*(r/.066),
                      -.02+r*.72*cos(a)) for a in np.linspace(0,tau,31)])
    m.patch(rows[:8],'enamel'); m.patch(rows[7:],'bone')
    # Hunter's thong passes over the root instead of covering the enamel tip.
    cord_loop(m,(-.105,.30,-.035),.082,.070,thick=.008)
    m.tube([(-.145,.249,-.036),(-.147,.171,-.055),(-.135,.043,-.065)], [.008,.008,.007],'cord')
    m.tube([(-.141,.039,-.07),(-.135,.266,-.086),(-.031,.306,-.045)], [.018,.011,.008],'brass')


def wolf_paw(m):
    tray(m,.53,.34)
    # Underside toward the aisle. Four toe pads and the notched metacarpal pad
    # grow out of separate forward digits, with horn tips curving past the pad.
    m.ellipsoid((0,.246,-.013),(.124,.153,.074),'fur',30,16)
    m.ellipsoid((-.014,.371,-.032),(.073,.107,.062),'fur',24,12)
    pad=[(0,.075),(-.035,.103),(-.079,.107),(-.087,.084),(-.062,.034),(-.021,.018),
         (0,.030),(.028,.016),(.068,.032),(.085,.070),(.077,.099),(.046,.106)]
    rings=[]
    for f,z in ((0,.087),(.62,.083),(1,.071),(1.025,.060),(.84,.048)):
        rings.append([(x*f,.180+(y-.058)*f,z) for x,y in pad+[pad[0]]])
    m.patch(rings,'pad',reverse=True)
    for i,(x,y) in enumerate(((-.106,.153),(-.039,.115),(.041,.118),(.109,.159))):
        m.ellipsoid((x,y,.009),(.045,.065,.047),'fur',20,10)
        m.ellipsoid((x,y-.004,.048),(.030,.038,.017),'pad',18,9)
        m.tube([(x,y-.034,.017),(x*1.03,y-.047,.043),(x*1.04,y-.066,.051),
                (x*1.04,y-.080,.047)], [.018,.015,.009,.001],'horn',12)
    for i in range(3):
        m.turned([(.066,0),(.075,.004),(.075,.011),(.069,.015)],'cord',24,(-.014,.396+i*.011,-.031), (1,.76))
    cord_loop(m,(-.020,.493,-.031),.043,.071,thick=.009)
    m.tube([(-.05,.04,-.066),(-.038,.326,-.064),(0,.412,-.051)], [.023,.016,.009],'brass')


def vessel(m, dark):
    tray(m,.45,.34)
    if dark:
        # A long narrow warden's phial, almost black, overwrapped with a
        # chased three-rib copper cage. Deliberately not a red medicine flask.
        pts=[(0,.039),(.064,.039),(.074,.051),(.083,.086),(.080,.284),(.074,.316),
             (.046,.346),(.036,.365),(.036,.405),(.045,.411),(.045,.433),(.032,.437)]
        m.turned(pts,'ink',32)
        for k in range(3):
            path=[((.083-.004*t)*sin(k*tau/3+.57*t),.071+.239*t,
                   (.083-.004*t)*cos(k*tau/3+.57*t)) for t in np.linspace(0,1,18)]
            m.tube(path,[.005]*len(path),'brass',7)
        for y,r in ((.060,.078),(.298,.078),(.404,.041)):
            m.turned([(r*.99,0),(r+.003,.003),(r+.003,.010),(r*.99,.013)],'brass',30,(0,y,0))
        m.turned([(.033,0),(.036,.026),(.034,.035),(0,.035)],'oak',23,(0,.431,0))
        m.ellipsoid((.042,.336,.060),(.025,.038,.013),'seal',16,9)
    else:
        pts=[(0,.039),(.073,.039),(.089,.050),(.109,.085),(.126,.142),(.125,.190),
             (.108,.230),(.075,.258),(.042,.280),(.039,.302),(.040,.322),(.050,.328),(.050,.348),(.035,.350)]
        m.turned(pts,'blood',40)
        for i in range(3): m.turned([(.039,0),(.044,.003),(.044,.009),(.039,.012)],'cord',28,(0,.288+i*.009,0))
        m.turned([(.034,0),(.040,.034),(.038,.043),(0,.043)],'oak',26,(0,.347,0))
        m.tube([(-.012,.31,.039),(-.035,.265,.072),(-.047,.221,.106)], [.005,.005,.005],'cord')
        m.ellipsoid((-.046,.208,.107),(.035,.037,.012),'seal',23,12)
        for pts in ([(-.046,.189,.118),(-.046,.225,.118)],[(-.062,.208,.120),(-.030,.208,.120)]):
            m.tube(pts,[.004,.004],'brass',6)


def cruor_t1(m):
    tray(m,.55,.37)
    # Two lozenges of poured fat with uneven skirts, a shallow moulding and
    # wax runs on their sides. A dark wick is folded across the top cake.
    for k,(cx,y,z,r,h) in enumerate(((-.064,.039,-.02,.128,.107),(.071,.039,.035,.104,.065),
                                      (-.069,.143,-.024,.097,.074))):
        rings=[]
        for rad,lev in ((0,0),(.89,0),(1,.12),(.98,.47),(.96,.87),(.91,1),(.70,.98),(0,.94)):
            rings.append([(cx+rad*r*(1+.034*cos(3*a+.7*k))*sin(a), y+h*lev+.002*rad*sin(4*a),
                           z+.79*rad*r*(1+.033*sin(5*a))*cos(a)) for a in np.linspace(0,tau,33)])
        m.patch(rings,'wax')
        for j in range(3):
            a=.29+.41*j+.09*k; x=cx+r*.92*sin(a); zz=z+r*.79*.93*cos(a)
            m.tube([(x,y+h*.99,zz),(x+.003,y+h*.72,zz+.004),(x+.004,y+h*(.36+j*.10),zz+.005)],
                   [.009,.005,.004],'wax',8)
    m.tube([(-.076,.215,-.022),(-.078,.230,-.012),(-.056,.233,-.003),(-.037,.218,.006)],
           [.006,.005,.005,.004],'cord',8)


def bandage_linen(m):
    tray(m,.57,.36)
    # A continuous rolled selvage viewed end-on, not a white cylinder: the
    # cuff has a hollow core, spiral folds and a loose frayed tongue on velvet.
    def pose(x,y,z):
        # Map roll axis (+Y) to the oblique cylinder axis in the XZ plane.
        return (-.055 + .81*y-.586*x, .130+z, -.006+.586*y+.81*x)
    # Right-handed map has z up, model y axial. Round the two rolled hems.
    m.turned([(.027,-.125),(.083,-.125),(.089,-.117),(.088,.119),(.084,.127),
              (.027,.127),(.025,.120),(.025,-.120),(.027,-.125)],'linen',40,transform=pose)
    for s in (-1,1):
        path=[pose((.027+.055*t)*sin(t*tau*4),s*.127,(.027+.055*t)*cos(t*tau*4)) for t in np.linspace(0,1,111)]
        m.tube(path,[.0022]*len(path),'linen',5)
    for i in range(3):
        path=[pose(.089*sin(a),-.037+i*.009+.008*sin(a),.089*cos(a)) for a in np.linspace(0,tau,48)]
        m.tube(path,[.0043]*len(path),'cord',7)
    coords=[(.020,.083,-.060),(.072,.052,-.030),(.120,.042,.004),(.171,.045,.040),(.192,.043,.073)]
    strips=[]
    for j,(x,y,z) in enumerate(coords):
        strips.append([(x+.033*(2*t-1),y+.004*cos(5*t+j),z-.074*(2*t-1)+.003*sin(13*t+j)) for t in np.linspace(0,1,15)])
    m.patch(strips,'linen'); m.patch(strips,'linen',reverse=True)
    for i in range(0,15,2):
        x,y,z=strips[-1][i]; m.tube([(x,y,z),(x+.009,y-.001,z+.006)], [.0015,.0007],'linen',5)


def arrow(m):
    # Stepped pair of dark timber combs with brass pins. Exact shaft positions
    # match armory_goods.gd; no duplicate projectile geometry in the library.
    tray(m,.93,.42)
    for x in (-.269,.269):
        for j in range(3):
            y,z=.118+j*.09,.125-j*.12
            m.turned([(0,.039),(.031,.039),(.033,.047),(.025,.055),(.020,y-.005),(0,y-.005)],
                     'oak',12,(x,0,z),(1,1.14))
            for side in (-1,1):
                m.tube([(x,y-.012,z+side*.011),(x,y+.006,z+side*.012),(x,y+.017,z+side*.016)],
                       [.007,.005,.003],'brass',8)


RECIPES={'arrow':arrow,'bandage_linen':bandage_linen,'healing_potion':lambda m:vessel(m,False),
         'wolf_pelt':wolf_pelt,'wolf_bone':wolf_bone,'wolf_paw':wolf_paw,'wolf_tooth':wolf_tooth,
         'ichor_vial':lambda m:vessel(m,True),'cruor_t1':cruor_t1}


def main():
    glb=GLB(); glb.doc['asset']['generator']='Ironwood armory specimen forge 1'
    glb.doc['scenes'][0]['name']='ArmoryGoods'
    manifest={'units':'metres','axes':'+Y up, +Z display front','atlas_pixels':512,
              'source':'tools/prepare_armory_goods.py', 'license':'CC BY-NC-SA 4.0','samples':{}}
    for i,(name,make) in enumerate(RECIPES.items()):
        mesh=Sculpt(); make(mesh)
        row=glb.add(name,mesh,[(i%3)*1.2,0,(i//3)*1.1]); manifest['samples'][name]=row
        if row['triangles']>9000 or abs(row['bounds_min_m'][1])>.001:
            raise ValueError(f'{name}: failed budget or ground frame {row}')
    blob=glb.finish(maps()); OUT.mkdir(parents=True,exist_ok=True)
    (OUT/'armory_goods.glb').write_bytes(blob)
    manifest['sha256']=sha256(blob).hexdigest()
    (OUT/'armory_goods.json').write_text(json.dumps(manifest,indent=2)+'\n',encoding='utf-8')
    print('Armory samples:',[(k,r['triangles']) for k,r in manifest['samples'].items()],manifest['sha256'])


if __name__=='__main__': main()

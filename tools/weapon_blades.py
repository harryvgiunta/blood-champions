"""The hand-weapon catalogue, in the ranger's existing grip frame (+X across the guard)."""
from math import cos, pi, sin, tau

import numpy as np


def fluted(m, stations, bevel, finishes):
    """Sweep a cut cross section down the changing outline. Keep the hollow,
    flats and bevels separate so each catches its own line of light in motion.
    Each station is (distance, centre x, half-width, half-thickness).
    """
    distance = np.array([s[0] for s in stations])
    for side in (1, -1):
        lines = [[(center + x*w, h*y*side, -z) for x, y in bevel] for z, center, w, h in stations]
        # Run the polishing grain the whole way down, including over changes
        # of width. Stagger adjacent faces within the same patch of metal.
        for j, (a, b) in enumerate(zip(lines, lines[1:])):
            v0, v1 = (distance[j:j+2]-distance[0])/(distance[-1]-distance[0])
            for k, finish in enumerate(finishes):
                u = k/len(finishes)*.63
                quad = [a[k], a[k+1], b[k+1], b[k]]
                uv = [(u,v0), (u+.35,v0), (u+.35,v1), (u,v1)]
                m.face(finish, quad[::side], uv[::side])
            m.face(finishes[0], [a[0], b[0], (b[0][0], 0, b[0][2]), (a[0][0], 0, a[0][2])][::side])
            m.face(finishes[-1], [b[-1], a[-1], (a[-1][0], 0, a[-1][2]), (b[-1][0], 0, b[-1][2])][::side])
        for index, orientation in [(0, 1), (-1, -1)]:
            middle = (stations[index][1], 0, -stations[index][0])
            edge = lines[index]
            for a, b in zip(edge, edge[1:]):
                m.face(finishes[0], [a, b, middle][::-side*orientation])
            for k in (0,-1):
                a = edge[k]
                sign = -1 if k == 0 else 1
                m.face(finishes[k], [a, (a[0], 0, a[2]), middle][::-side*orientation*sign])


FULLER = [(-1,.075), (-.72,.87), (-.31,1.), (-.19,.64), (.19,.64), (.31,1.), (.72,.87), (1,.075)]
BRIGHT = ['edge', 'steel', ('steel',.75), ('steel',.52), ('steel',.75), 'steel', 'edge']
RIDGE = [(-1,.07), (-.74,.63), (0.,1.), (.74,.63), (1,.07)]


def binding(m, y0, y1, radius, hide, trim, turns):
    m.tube(hide, [(0,0,z) for z in (y0, y0+.015, (y0+y1)*.5, y1-.015, y1)],
           [radius*.96, radius, radius*1.02, radius, radius*.96], 16)
    # Raised seam in the wrap, bracketed by two turned collars.
    m.wrap((hide,.64), y0+.009, y1-.009, radius*1.005, turns, radius*.064)
    for z, direction in [(y0,1), (y1,-1)]:
        m.band(trim, z-.002*direction, z+.009*direction, radius*1.095)
        m.band(trim, z+.0115*direction, z+.014*direction, radius*1.04)


def coin(m, x, z, r, depth, metal, inlay):
    """Raised rosette and stud, including the reverse visible on the rack."""
    for sign in (-1, 1):
        m.tube(metal, [(x, sign*y, z) for y in (depth*.78,depth,depth+r*.13)],
               [r,r,r*.84], 16)
        m.tube(inlay, [(x, sign*y, z) for y in (depth+r*.1,depth+r*.16)], r*.71, 12)
        for i in range(4):
            a = pi*.5*i
            points = []
            for d, w in ((.67,0), (.24,-.15), (.09,0), (.24,.15)):
                points.append((x+r*(d*cos(a)-w*sin(a)), sign*(depth+.17*r), z+r*(w*cos(a)+d*sin(a))))
            m.face(metal, points[::sign])
        m.ball('edge', (x,sign*(depth+r*.19),z), (r*.19,r*.09,r*.19), 8, 4)


def sword(m, kind):
    # Camp leaf, straight double-edged soldier's sidearm and long-ricasso
    # greatsword: different outlines, guard sweeps, ferrules and pommel forms.
    profiles = [
        [(.081,0,.042,.009), (.15,0,.043,.009), (.235,0,.034,.008), (.48,0,.033,.007),
         (.65,0,.037,.006), (.73,0,.035,.0055), (.80,0,.025,.004), (.89,0,.0006,.0005)],
        [(.082,0,.047,.010), (.17,0,.045,.009), (.56,0,.036,.008), (.86,0,.029,.006),
         (1.012,0,.022,.005), (1.14,0,.0005,.0004)],
        [(.084,0,.047,.012), (.162,0,.046,.012), (.185,0,.032,.012), (.35,0,.031,.011),
         (.395,0,.056,.011), (.50,0,.049,.010), (1.12,0,.036,.0075), (1.31,0,.028,.006),
         (1.49,0,.0006,.0005)],
    ]
    fluted(m, profiles[kind], FULLER, BRIGHT)
    guard = ('brass','steel','iron')[kind]
    trim = ('iron','brass','brass')[kind]
    hide = ('red','teal','leather')[kind]
    # Keep the long guard inside the fitted off-shoulder chamber. Deep
    # forward hooks cross the helmet as the two fists trade shoulders.
    reach = (.148,.179,.188)[kind]
    sweep = (.043,-.029,.007)[kind]
    end = (.119,.133,.258)[kind]
    binding(m, -.053, end, .026, hide, trim, (7,8,13)[kind])
    rail = []
    for t in (-1.,-.95,-.91,-.84,-.73,-.55,-.32,-.21,0,.21,.32,.55,.73,.84,.91,.95,1.):
        u = abs(t)
        z = -.078 - sweep*u*u + (.011*sin(u*pi*2) if kind == 2 else 0)
        d = .015 + .012*(1-u)**3 + .005*max(0, 1-abs(.94-u)*16)
        rail.append([(reach*t, d*x, z+d*y) for x,y in
                     ((.97,.58),(.6,1.),(-.6,1.),(-.97,.58),(-.97,-.58),(-.6,-1.),(.6,-1.),(.97,-.58))])
    m.loft(guard, rail, False)
    for sign in (-1,1):
        m.tube(trim, [(sign*reach*t,0,-.078-sweep*t*t) for t in (.912,.958,1.,1.026)],
               [.019,.023,.021,.010], n=8, smooth=False)
    m.band(guard,-.114,-.049,.035)
    coin(m,0,-.085,.032,.035,trim,hide)
    # Pierced-looking maker's mark on the ricasso and a fine gilt spine.
    point = (.197,.304,.303)[kind]
    for sign in (-1, 1):
        y = .0063 if kind == 2 else .0048
        m.face('brass', [(0,y*sign,-.108),(.005,y*sign,-.133),(0,y*sign,-point),
                         (-.005,y*sign,-.133)][::sign])
    if kind == 1:
        m.ball('iron', (0,0,end+.031), (.041,.020,.039), 16)
        coin(m,0,end+.031,.037,.020,'brass','teal')
    else:
        scale = 1. if kind == 0 else 1.12
        m.tube(guard, [(0,0,end+t*scale) for t in (-.002,.010,.020,.042,.053,.058)],
               [.024,.029,.041,.038,.021,.014], n=10, smooth=False)
        m.band(trim, end+.020*scale,end+.027*scale,.042*scale**.25)
        m.band(trim, end+.054*scale,end+.063*scale,.016)
    if kind == 2:
        # Leather ricasso and a pair of small swept shoulders.
        binding(m, -.349,-.168,.033,'red','iron',9)
        for side in (-1,1):
            m.tube('steel', [(side*x,0,-z) for x,z in ((.025,.339),(.052,.363),(.083,.383),(.104,.415))],
                   [(.012,.021),(.012,.018),(.009,.012),(.001,.001)], 8, False, ref=(0,1,0))


def knives(make):
    m = make('dagger_iron')
    fluted(m, [(.072,0,.022,.007), (.113,0,.027,.0065), (.289,0,.019,.005),
               (.357,0,.013,.003), (.43,0,.0005,.0004)], FULLER, BRIGHT)
    m.tube('steel', [(x,0,-.073-.023*(x/.074)**2) for x in (-.074,-.06,-.023,0,.023,.06,.074)],
           [.011,.009,.013,.016,.013,.009,.011], 8, False)
    for x in [-.074,.074]:
        m.ball('brass',(x,0,-.096),.013,8,5)
    coin(m,0,-.074,.018,.016,'brass','iron')
    binding(m,-.057,.07,.018,'leather','brass',6)
    m.tube('iron', [(0,0,z) for z in (.062,.084,.101,.11)], [.017,.027,.021,.008], 10, False)
    m.band('brass', .099,.106,.019)

    m = make('dagger_throwing')
    fluted(m, [(.028,0,.013,.007), (.075,0,.017,.007), (.095,0,.032,.006),
               (.130,0,.029,.006), (.203,0,.024,.005), (.324,0,.0004,.0004)],
           RIDGE, ['edge','iron',('steel',.75),'edge'])
    binding(m, -.051,.068,.0175,'red','iron',7)
    m.band('steel', .064,.077,.019)
    # Ring silhouette rather than the pommel and quillons of the iron dagger.
    a = np.linspace(0,tau,19)
    m.tube('steel', np.column_stack([.020*np.cos(a),a*0,.094+.020*np.sin(a)]), .005,8,caps=False)
    for x in (-.012,.012):
        m.ball('brass',(x,0,-.108),(.003,.006,.003),8,4)

    m = make('dagger_ironwood')
    fluted(m, [(-.062,0,.016,.015), (.072,0,.018,.014), (.106,.002,.020,.013),
               (.173,.004,.016,.011), (.247,-.003,.010,.008), (.304,0,.0005,.0005)],
           [(-1,.14),(-.63,.81),(-.29,1.),(.37,.92),(1,.09)],
           ['ash','oak','char',('ash',.64)])
    binding(m,-.052,.064,.019,'leather','cord',5)
    m.band('bark',.062,.084,.021)
    m.wrap('cord', -.052,-.087,.019,-3,.0027)


def stave(m, knots, seed):
    # Split ridges, knots and strips of missing bark follow the shaft's bend.
    rng = np.random.default_rng(seed)
    count = 14
    angles = np.linspace(0,tau,count,endpoint=False)
    ridges = rng.uniform(.88,1.09,count)
    rings = []
    for z,x,y,r in knots:
        growth = r*ridges*rng.uniform(.94,1.06,count)
        rings.append([(x+a*cos(t+z*.36),y+a*sin(t+z*.36),-z) for a,t in zip(growth,angles)])
    m.loft('bark', rings)
    for k in range(2,len(knots)-2):
        z,x,y,r = knots[k]
        angle = k*2.4
        p = np.array((x,y,-z))
        d = np.array((cos(angle),sin(angle),0))
        back = np.array((0,0,r))
        size = r*rng.uniform(.31,.46)
        m.tube('bark', [p+d*.42*r,p+d*r-back*.22,p+d*r*1.29-back*.39],
               [size*1.5,size,size*.79], 9, False)
        m.tube('ash', [p+d*r*1.27-back*.39,p+d*r*1.32-back*.405], size*.65, 9)
        for j in range(2):
            start = (k*7+j*5)%count
            a,b = rings[k][start],rings[k+1][start]
            m.tube(('ash',.52) if j == 0 else 'char', [a, np.add(a,b)*.5, b],
                   [.0006,.004,.0008], n=5, smooth=False)


def salvage(make):
    m = make('club_makeshift')
    stave(m, [(-.132,0,0,.025),(-.073,0,0,.026),(.126,0,0,.029),(.24,-.01,0,.034),
              (.37,-.014,.008,.037),(.48,.007,.008,.048),(.57,.012,.006,.059),
              (.635,.014,.003,.074),(.702,.005,0,.075),(.743,0,0,.055),(.762,0,0,.036)], 73)
    binding(m,-.09,.11,.030,'leather','cord',7)
    m.tube('cord', [(.009,.008,-.492),(.011,.007,-.52)], [.050,.054], 14)
    m.tube('ash', [(0,0,-.754),(0,0,-.7625)], [.032,.029], n=10)

    m = make('branch_heavy')
    stave(m, [(-.22,0,0,.029),(-.15,0,0,.031),(.10,0,0,.033),(.22,-.006,0,.044),
              (.36,-.022,.003,.041),(.46,.009,.015,.039),(.59,.038,.021,.048),
              (.76,.026,.014,.050),(.85,.048,.019,.054),(.912,.045,.02,.052)], 69)
    binding(m,-.197,.081,.033,'leather','cord',10)
    for side, length in ((-1,.12),(1,.080)):
        m.tube('bark', [(.036,.018,-.62),(.043+side*.068,.015,-.668),
                        (.039+side*length,.014,-.72)], [.037,.027,.019],9,False)
        m.ball('ash',(.039+side*length,.014,-.72),(.017,.016,.008),9,4)
    for i in range(7):
        phi = tau*i/7
        x,y = .045+.031*cos(phi), .02+.031*sin(phi)
        m.tube('ash' if i%3 == 0 else 'oak', [(x,y,-.894),(x,y,-.917),(x-.005,y,-.961+.013*(i%4))],
               [.021,.016,.003], n=6, smooth=False)

    # Makeshift Sword: hammered scrap-iron short blade lashed to a rough oak grip
    # with a crude iron cross-pin bar and hemp cord bindings.
    m = make('sword_makeshift')
    binding(m, -.058, .126, .025, 'leather', 'cord', 8)
    m.tube('oak', [(0, 0, .162), (0, 0, .126), (0, 0, -.068)], [.021, .028, .026], 9, False)
    m.band('iron', .126, .154, .029)
    # Crude hammered iron cross-pin bar lashed across the shoulder.
    m.tube('iron', [(x, 0, -.074 - .008 * (x / .105) ** 2) for x in (-.105, -.06, 0, .06, .105)],
           [.009, .012, .017, .012, .009], 8, False)
    m.wrap('cord', -.054, -.092, .027, 5, .0036)
    # Rough pitted scrap-iron blade with notched bevels and dull edge.
    fluted(m, [(.080, 0, .034, .0085), (.165, .002, .037, .008), (.270, -.001, .033, .0075),
               (.340, .003, .030, .007), (.365, -.001, .027, .0068), (.455, .002, .031, .0065),
               (.585, .001, .026, .0055), (.685, 0, .017, .004), (.765, 0, .0006, .0005)],
           RIDGE, [('edge', .72), 'iron', ('iron', .68), ('edge', .78)])
    for sign in (-1, 1):
        for z in (-.078, -.088):
            m.tube('cord', [(-.036, 0, z + .026), (-.018, .019 * sign, z + .012),
                            (.018, .019 * sign, z - .012), (.036, 0, z - .026)], .0032, 6)


def axe(m, kind):
    # A salvaged iron head, a sinew-bound flint hatchet and a lightly swept
    # parade axe. Shared motion index, not interchangeable models.
    haft = ('oak','bark','ash')[kind]
    metal = ('iron','flint','steel')[kind]
    trim = ('cord','cord','brass')[kind]
    m.tube(haft, [(0,0,.145),(0,0,.118),(0,0,-.098),(-.009,.003,-.215),
                  (-.007,0,-.36),(.005,0,-.5),(.003,0,-.66),(0,0,-.678)],
           [.023,.030,.024,.023,.021,.026,.025,.018], 12)
    binding(m,-.075,.126,.028,('leather','red','teal')[kind],trim,8)
    m.band(metal,-.651,-.543,.036)
    # Cross sections of the curved cheek turn continuously into the bright
    # bevel. The wake runs from heel to toe on the +X edge of these outlines.
    profiles = [
        [(-.073,.640,.562,.020),(-.062,.648,.556,.024),(-.006,.645,.559,.031),
         (.042,.648,.554,.024),(.077,.665,.529,.016),(.100,.683,.51,.010),(.121,.6898,.502,.002)],
        [(-.044,.623,.586,.013),(-.024,.65,.558,.023),(.014,.659,.547,.032),
         (.060,.669,.542,.023),(.089,.679,.537,.014),(.106,.6898,.529,.005)],
        [(-.076,.642,.597,.005),(-.035,.651,.582,.021),(0,.647,.568,.032),
         (.049,.644,.568,.018),(.085,.654,.542,.014),(.114,.679,.48,.009),(.137,.6898,.469,.002)],
    ]
    for sign in (1,-1):
        rows = []
        for i,(x,top,heel,h) in enumerate(profiles[kind]):
            curve = .016 if i == len(profiles[kind])-1 else .004
            rows.append([(x+curve*sin(pi*t),sign*h*(-.21 if t in (0,1) else 0.)+sign*h,
                          -top+(top-heel)*t) for t in (0,.10,.37,.67,.90,1)])
        for i,(a,b) in enumerate(zip(rows,rows[1:])):
            for j in range(5):
                finish = ('edge' if kind != 1 else ('linen',.44)) if i == len(rows)-2 else metal
                if j in (0,4) and i < len(rows)-2:
                    finish = (metal,.74)
                m.face(finish,[a[j],a[j+1],b[j+1],b[j]][::sign],
                       [(j/5,i/7),((j+1)/5,i/7),((j+1)/5,(i+1)/7),(j/5,(i+1)/7)][::sign])
        if sign == 1:
            for row, direction in ((rows[0], -1), (rows[-1], 1)):
                for a,b in zip(row,row[1:]):
                    m.face(metal,[a,b,(b[0],-b[1],b[2]),(a[0],-a[1],a[2])][::direction])
            for j, direction in ((0, 1), (-1, -1)):
                for first,second in zip(rows,rows[1:]):
                    a,b = first[j],second[j]
                    m.face(metal,[a,b,(b[0],-b[1],b[2]),(a[0],-a[1],a[2])][::direction])
    m.wrap(trim,-.469,-.55,.028,7,.0035)
    if kind == 2:
        coin(m,0,-.604,.022,.036,'brass','teal')
        for z in (-.462,-.438):
            m.band('iron',z,z+.012,.031)
    else:
        for x in (-.016,0,.016):
            # The bindings climb over both cheeks and return behind the poll.
            m.tube(trim, [(x,0,-.528),(x-.013,.038,-.579),(x,.037,-.657),(x,0,-.682),
                          (x,-.037,-.657),(x-.013,-.038,-.579),(x,0,-.528)],.004,7,caps=False)


def build(make):
    for index, name in enumerate(('sword_short','sword_arming','sword_great')):
        sword(make(name), index)
    knives(make)
    salvage(make)
    for index, name in enumerate(('axe_makeshift','hatchet_makeshift','throwing_axe')):
        axe(make(name), index)
    m = make('javelin_iron')
    m.tube('ash', [(0,0,z) for z in (.161,.137,-.115,-.47,-.987,-1.071)],
           [.018,.025,.021,.022,.018,.019], 14)
    binding(m,-.107,.15,.029,'leather','brass',10)
    m.band('iron',.149,.178,.027)
    m.tube('iron', [(0,0,-z) for z in (.924,.946,1.031,1.089)], [.023,.026,.022,.013],14)
    m.wrap('red',-.866,-.933,.023,5,.0036)
    for z in (-.948,-.976,-1.034):
        m.band('brass',z,z+.009,.027)
    fluted(m, [(1.047,0,.016,.015),(1.092,0,.043,.013),(1.136,0,.050,.011),
               (1.222,0,.037,.01),(1.347,0,.014,.005),(1.39,0,.0005,.0004)],
           RIDGE, ['edge', 'steel', 'steel','edge'])

"""Original Hearthstead frontispiece. From project root: python tools/ui_theme/hearthstead_plate.py

Python 3 + Pillow. No fonts, scene captures or external image inputs. The clipped
landscape and the outer engraved dial are separate impressions of the same plate.
"""
from math import cos, sin, pi, tau
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[2] / 'assets/ui/hearthstead_plate.png'
SIZE, SS = 720, 2
rng = Random(0xBE11)
image = Image.new('RGBA', (SIZE * SS, SIZE * SS))
d = ImageDraw.Draw(image)
ink, blue, jade = '#18292e', '#314951', '#76bca7'
copper, gilt, straw = '#ae6951', '#dbac71', '#f6d6a0'


def coords(points):
    return [(round(x * SS), round(y * SS)) for x, y in points]


def cut(points, colour, width=1):
    d.line(coords(points), fill=colour, width=max(1, round(width * SS)))


def shape(points, colour, edge=None):
    d.polygon(coords(points), fill=colour)
    if edge:
        cut(points + [points[0]], edge, 1.5)


def disc(x, y, radius, fill=None, edge=None, width=1):
    d.ellipse(coords([(x-radius, y-radius), (x+radius, y+radius)]), fill=fill,
              outline=edge, width=max(1, round(width * SS)))


def orbit(x, y, r, a):
    return x + r*cos(a), y + r*sin(a)


def diamond(x, y, w, h, fill):
    shape([(x, y-h), (x+w, y), (x, y+h), (x-w, y)], fill)


def pine(x, base, h, colour, light):
    """Tiered, asymmetric gouge cuts; let the trunks show between boughs."""
    cut([(x, base), (x-1, base-h)], colour, max(1, h*.023))
    for i in range(5):
        y = base-h + i*h*.146
        w = h*(.053 + i*.025)
        shape([(x, y), (x+w*.57, y+h*.16), (x+w*.51, y+h*.145),
               (x+w, y+h*.25), (x+2, y+h*.204), (x-w*.81, y+h*.263),
               (x-w*.52, y+h*.211), (x-w, y+h*.235)], colour)
        cut([(x-w*.76, y+h*.222), (x-1, y+h*.118)], light)


def cottage(x, y, s):
    """Split gable, wattle, pegged timbers and individual thatching strokes."""
    def p(points):
        return [(x+a*s, y+b*s) for a,b in points]
    shape(p([(-76,0),(-73,-64),(-9,-109),(79,-61),(74,-8),(-7,9)]), '#966244', ink)
    shape(p([(-73,-63),(-12,-101),(-8,7),(-74,0)]), '#6e4837')
    shape(p([(-89,-54),(-40,-121),(32,-132),(93,-66),(2,-50),(-38,-107)]), '#ca935b', ink)
    shape(p([(-89,-54),(-40,-121),(2,-50),(-39,-96)]), '#e8b878', ink)
    for a in range(0, 68, 3):
        b = rng.randint(8, 39)
        cut(p([(-36+a+b*.65,-120-a*.15+b), (1+a+rng.randint(-3,3),-53-a*.18)]), '#83573d', 1.1)
    for offs in range(0, 50, 7):
        cut(p([(6,-48+offs), (70,-60+offs)]), '#714635', 1.5)
    for a in (-72,-40,-10,7,40,73):
        cut(p([(a,-60 if a != -40 else -96),(a, min(6, 7-abs(a+8)*.16))]), ink, 4*s)
    for a in (13,50):
        shape(p([(a,-38),(a+11,-40),(a+11,-24),(a,-22)]), '#f7c579', ink)
        cut(p([(a+5,-39),(a+5,-23)]), ink, 1.6)
    cut(p([(-71,-42),(-40,-17),(-12,-50)]), ink, 3)
    shape(p([(-55,1),(-55,-37),(-39,-39),(-38,4)]), ink)
    cut(p([(-87,-52),(-40,-112),(1,-48),(92,-63)]), ink, 3)


# A vermilion eclipse sky with horizontal burin cuts and a flaring gold corona.
for y in range(SIZE):
    t = min(1, max(0, (y-50)/360))
    rgb = tuple(round(a+(b-a)*t) for a,b in zip((116,57,51),(234,170,110)))
    cut([(0,y),(SIZE,y)], rgb, 1.2)
for _ in range(1150):
    x,y = rng.randrange(SIZE),rng.randrange(30,440)
    length = rng.uniform(2,18)
    cut([(x,y),(x+length,y-rng.choice([0,0,1]))], rng.choice(['#ad7057','#c28663','#da9a70']), .65)
sx, sy = 377, 211
for i in range(148):
    a = i*tau/148
    tip = rng.uniform(91,134) + 15*cos(a*8)
    shape([orbit(sx,sy,74,a-.012), orbit(sx,sy,tip,a+.009), orbit(sx,sy,74,a+.012)],
          rng.choice([gilt, '#e9b27e', '#c28660']))
disc(sx,sy,85,None,straw,1)
disc(sx,sy,77,straw)
disc(sx-3,sy-4,71,ink)
for i in range(36):
    x,y = orbit(sx-3,sy-4,68,i*tau/36)
    cut([(x,y),orbit(sx-3,sy-4,66,i*tau/36)], blue)
# Far ridges and the exposed faces of their rock strata.
for base,amp,phase,colour,light in [(322,46,.3,'#a36f62','#d19979'),(354,39,2.7,'#765b58','#b1806c'),
                                     (382,26,1.1,'#47555a','#72726b')]:
    ridge = [(x,base+amp*(sin(x*.017+phase)*.64+cos(x*.046-phase)*.31)+rng.randrange(-5,6))
             for x in range(-10,740,10)]
    shape(ridge+[(740,720),(-10,720)],colour)
    for x,y in ridge:
        cut([(x,y+1),(x-8,y+7),(x-rng.randrange(12,26),y+17)],light,1.25)
for base,h,colour,light in [(410,48,'#415657','#64716b'),(437,82,'#2a4348','#526766')]:
    for x in range(-10,740,9):
        pine(x+rng.randrange(8),base+rng.randrange(14),h*rng.uniform(.55,1.4),colour,light)
shape([(0,427),(173,412),(316,431),(555,419),(720,426),(720,720),(0,720)], '#805d4e')
for x in range(0,720,7):
    top = 417+rng.randint(-6,4)
    shape([(x,452),(x,top),(x+2,top-6),(x+5,top),(x+5,451)], '#543f39')
    cut([(x+1,top+2),(x+1,443)], '#aa7857')
cut([(0,437),(720,437)],ink,3)
cottage(161,472,.93)
cottage(545,463,.69)
cottage(642,485,.91)
# Flagstones: a fanned path to the threshold, dark at the edges of the print.
shape([(0,492),(201,467),(356,460),(506,469),(720,486),(720,720),(0,720)], '#384447')
shape([(353,464),(400,466),(485,512),(452,539),(586,646),(678,720),(105,720),
       (210,630),(344,559),(377,535),(329,513)], '#b18361')
for y in range(475,710,5):
    for _ in range(8):
        x = rng.randrange(48,680)
        cut([(x,y),(x+rng.randrange(4,26),y-1)], '#78695a',rng.choice([.6,1,1.5]))
for x,y,w in [(375,487,16),(341,498,28),(382,506,37),(359,519,21),(408,529,40),
              (400,546,47),(354,561,56),(327,577,69),(387,607,63),(286,625,81),(336,656,91)]:
    shape([(x-w/2,y),(x-4,y-3),(x+w/2,y-2),(x+w*.37,y+1),(x-3,y+3)], '#e4ad78')
# The run gate: a standing ashlar arch with gold lozenges. Inside its aperture
# the sky turns sea-green and a different road winds out between two cliffs.
x, spring, floor, r, outer = 376, 397, 486, 53, 75
shape([(x-r,spring)]+[orbit(x,spring,r,pi+i*pi/40) for i in range(41)]+
      [(x+r,floor),(x-r,floor)], '#94cbbb')
for i in range(11):
    y = 397+6*i
    cut([(x-r+2,y),(x+r-2,y)],'#81b9ad')
disc(x+10,373,12,'#ffdfa1'); disc(x+15,369,11,'#94cbbb')
shape([(323,416),(338,409),(349,416),(358,412),(373,422),(388,427),(358,451),
       (390,466),(370,486),(323,486)], '#396368')
shape([(429,411),(411,404),(394,417),(381,423),(395,431),(368,450),
       (411,466),(389,486),(429,486)], '#4c7d7b')
for i in range(11):
    a,b=pi+i*pi/11,pi+(i+1)*pi/11
    pts=[orbit(x,spring,outer,a),orbit(x,spring,outer,b),orbit(x,spring,r,b),orbit(x,spring,r,a)]
    shape(pts, ['#687777','#83918a','#637170'][i%3], ink)
    cut([orbit(x,spring,outer-3,a+.03),orbit(x,spring,outer-3,b-.03)],'#afab91',1.4)
    if i%2 == 1:
        mx,my=orbit(x,spring,(outer+r)/2,(a+b)/2)
        diamond(mx,my,3,7,gilt)
for side in (-1,1):
    a,b=sorted([x+side*outer,x+side*r])
    for i in range(4):
        y = spring+i*22
        shape([(a,y),(b,y+1),(b,y+22),(a,y+23)], ['#657372','#7c827a'][i%2],ink)
        cut([(a+3,y+3),(b-2,y+4)],'#adaf95')
    shape([(a-4,483),(b+4,482),(b+5,491),(a-5,492)],'#697879',ink)
shape([(x-14,322),(x,307),(x+14,322),(x+9,342),(x,347),(x-9,342)],ink,gilt)
diamond(x,327,5,11,gilt)
# Hearthstead's suspended kettle, firestones and cut bankside grass.
for i in range(9):
    xx,yy=orbit(247,539,25,i*tau/9)
    shape([(xx-5,536+(yy-539)*.3),(xx,532+(yy-539)*.3),(xx+7,535+(yy-539)*.3),
           (xx+6,539+(yy-539)*.3),(xx-6,541+(yy-539)*.3)],'#7e8279',ink)
for i in range(14):
    xx=230+rng.randrange(33)
    shape([(xx-5,536),(xx-4,523),(xx+2,524-rng.randrange(15)),(xx+2,526),(xx+5,533)],
          rng.choice([gilt,'#ef9a5c',straw]))
for foot in [(216,540),(266,546),(250,529)]:
    cut([(245,475),foot], ink, 4)
cut([(245,479),(245,500)],ink,1.8)
shape([(231,500),(258,500),(255,512),(249,518),(240,518),(233,513)],ink)
cut([(233,501),(256,501)],gilt)
for _ in range(440):
    x,y=rng.randrange(710),rng.randrange(480,690)
    if x<260-(y-550)*.7 or x>466+(y-550)*.8:
        cut([(x,y),(x+rng.randrange(-6,7),y-rng.randrange(2,9))],rng.choice([ink,'#6a7268']))
for x,y,h in [(35,623,316),(75,562,190),(684,638,315),(651,568,180)]:
    pine(x,y,h,ink,'#4d6362')
# Circular print trimmed to the die, then mounted in an instrument-like bezel.
mask = Image.new('L',image.size)
ImageDraw.Draw(mask).ellipse(coords([(49,49),(671,671)]),fill=255)
image.putalpha(mask)
for radius,edge,w in [(311,ink,3),(315,gilt,1.5),(320,copper,1),(332,'#8e7060',1)]:
    disc(360,360,radius,None,edge,w)
for i in range(144):
    a = tau*i/144
    cut([orbit(360,360,321,a),orbit(360,360,330 if i%6==0 else 324,a)],gilt if i%6==0 else copper,1)
for i in range(4):
    a = tau*i/4
    shape([orbit(360,360,313,a),orbit(360,360,331,a-.022),orbit(360,360,351,a),
           orbit(360,360,331,a+.022)],ink,gilt)
    cut([orbit(360,360,324,a),orbit(360,360,341,a)],gilt)
# Preserve antialiased alpha on the outer dial. Indexed-PNG transparency
# becomes an opaque black square in the game's texture import pipeline.
image.resize((SIZE,SIZE),Image.Resampling.LANCZOS).save(OUT,optimize=True)

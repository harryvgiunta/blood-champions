"""Build the original, dry, positional Forge foley bank. No sample inputs.

    python tools/forge_combat_foley.py
    python tools/forge_combat_foley.py --mosaic   # build + .runtime/forge/audition.wav

Material names describe synthesis gestures, not recordings. A recipe adds
close-mic events in seconds to a mono bed; the take changes the performance,
not just the pitch/seed. The only space printed here is a few early returns.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np
import scipy
from scipy import signal

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/audio/sfx/forge"
QA = ROOT / ".runtime/forge"
SR = 48000
TAU = 2 * np.pi


def clock(seconds):
    return np.arange(max(1, round(seconds * SR)), dtype=float) / SR


def unit(x):
    return x / max(np.sqrt(np.mean(x * x)), 1e-10)


def envelope(t, points):
    """Breakpoints are fractions of event length; cosine ease avoids zippering."""
    times, levels = np.asarray(points).T
    p = np.clip(t / max(t[-1], 1 / SR), times[0], times[-1])
    k = np.clip(np.searchsorted(times, p, side="right") - 1, 0, len(times) - 2)
    f = (p - times[k]) / (times[k + 1] - times[k])
    return levels[k] + (levels[k + 1] - levels[k]) * (.5 - .5 * np.cos(np.pi * f))


# Relative frequencies, coupling strengths and decay scales for struck bodies.
# Higher modes usually lose energy first; metal plates exhibit split modes.
BODIES = {
    "iron": ((1, 1, 1), (1.018, .51, .84), (2.69, .60, .75), (4.08, .42, .47), (6.45, .22, .36)),
    "brass": ((1, .82, .78), (1.48, 1, 1), (2.38, .54, .68), (2.41, .22, .64), (3.96, .36, .48)),
    "wood": ((1, 1, 1), (1.72, .58, .77), (2.94, .42, .53), (4.22, .37, .28), (7.13, .15, .18)),
    "cane": ((1, .76, .86), (2.92, 1, 1), (4.86, .53, .67), (7.08, .29, .28)),
    "bone": ((1, .88, .64), (2.58, 1, .93), (3.07, .62, 1), (5.82, .35, .49), (8.25, .20, .34)),
    "rock": ((1, 1, 1), (1.39, .79, .67), (2.33, .66, .53), (3.75, .39, .42), (5.22, .23, .26)),
    "hide": ((1, 1, 1), (1.52, .71, .82), (2.18, .41, .62), (2.77, .39, .43), (4.18, .23, .29)),
}


class Bed:
    """Linear performance buffer. Layer levels are relative, before mastering."""

    def __init__(self, seed):
        self.r = np.random.default_rng(seed)
        self.x = np.zeros(SR * 2)

    def add(self, at, x):
        i = round(at * SR)
        if i < 0 or i + len(x) > len(self.x):
            raise ValueError(f"Event outside performance buffer: {at}s + {len(x)/SR}s")
        self.x[i:i + len(x)] += x

    def band(self, n, lo, hi):
        sos = signal.butter(2, [lo, min(hi, SR * .46)], 'bandpass', fs=SR, output='sos')
        return unit(signal.sosfilt(sos, self.r.normal(size=n)))

    def rub(self, at, dur, centers, amp, *, apex=.25, width=2.0, rough=85):
        """A moving band of turbulence. Crossfade noise bands in log-frequency;
        independent, nonperiodic contact pressure articulates the surface."""
        t = clock(dur)
        path = np.interp(t, np.linspace(0, t[-1], len(centers)), np.log(centers))
        grid = np.linspace(path.min() - .04, path.max() + .04,
                           max(2, int(np.ptp(path) / .48) + 2))
        mix = np.zeros_like(t)
        for log_hz in grid:
            w = np.maximum(0, 1 - np.abs(path - log_hz) / (grid[1] - grid[0]))
            hz = np.exp(log_hz)
            mix += np.sqrt(w) * self.band(len(t), hz / width, hz * width)
        knots = max(3, round(rough * dur))
        pressure = np.interp(t, np.linspace(0, t[-1], knots), self.r.uniform(.31, 1.12, knots))
        env = envelope(t, [(0, 0), (apex, 1), (apex + (1-apex)*.53, .42), (1, 0)])
        self.add(at, amp * mix * env * pressure)

    def hit(self, at, material, hz, tau, amp, *, bend=.03):
        """Short force impulse excites inharmonic modes. Initial flex relaxes
        quickly; onset noise is coupled separately so it can change with grip."""
        t = clock(min(.55, tau * 6))
        out = np.zeros_like(t)
        for ratio, amount, damping in BODIES[material]:
            f = hz * ratio * self.r.uniform(.982, 1.018)
            if f > SR * .45:
                continue
            phase = TAU * f * (t + bend * .012 * (-np.expm1(-t / .012)))
            out += amount * self.r.uniform(.77, 1.10) * np.sin(phase) * np.exp(-t / (tau*damping))
        self.add(at, amp * out * (-np.expm1(-t / .00055)) * np.minimum(1, (t[-1]-t)/.006))

    def grain(self, at, dur, lo, hi, amp):
        t = clock(dur)
        env = (-np.expm1(-t / min(.00065, dur / 12))) * np.exp(-t / (dur * .22))
        self.add(at, amp * self.band(len(t), lo, hi) * env * np.minimum(1, (t[-1]-t)/.001))

    def grit(self, at, span, count, band, length, amp, *, falling=True):
        # Individual fibres, flakes or grit particles: each has its own width,
        # bandwidth and load. Not a loop of the same transient.
        for p in np.sort(self.r.random(count)):
            f = self.r.uniform(.78, 1.22)
            level = self.r.uniform(.28, 1.) * (1 - .7 * p if falling else .4 + .6*p)
            self.grain(at + p*span, length*self.r.uniform(.48, 1.6),
                       band[0]*f, band[1]*f, level*amp)

    def string(self, at, dur, hz, amp, *, loss=.97, pick=.22):
        # One noise displacement, not an oscillator. Comb out the pluck point,
        # then propagate around the string; neighbouring cells lose treble at
        # each reflection. A stopped bowstring decays much faster than a harp.
        t = clock(dur)
        period = max(5, round(SR/hz))
        seed = self.r.normal(size=period)
        cell = unit(seed - np.roll(seed, max(1, round(period*pick))))
        out = np.empty_like(t)
        for j in range(0, len(t), period):
            n = min(period, len(t)-j)
            out[j:j+n] = cell[:n]
            cell = loss * (.51 * cell + .49 * np.roll(cell, -1))
        self.add(at, amp*out*np.exp(-t/(dur*.42))*(-np.expm1(-t/.00065))*np.minimum(1, (t[-1]-t)/.012))

    def throat(self, at, dur, start, end, formants, amp, *, apex=.33):
        # Uneven glottal closures filtered by flesh cavities. More breath leaks
        # between pulses than in a pitched reed; there is no sampled voice.
        t = clock(dur)
        f = np.linspace(start, end, len(t))
        excitation = np.zeros_like(t)
        j = 0
        while j < len(t):
            excitation[j] = self.r.uniform(.45, 1.2)
            j += max(1, round(SR / f[j] * self.r.uniform(.78, 1.22)))
        glottis = signal.lfilter([1], [1, -.955], excitation)
        source = unit(glottis - np.mean(glottis)) + .65 * self.band(len(t), 90, 3300)
        out = np.zeros_like(t)
        for hz, weight, q in formants:
            b, a = signal.iirpeak(hz, q, fs=SR)
            out += weight * unit(signal.lfilter(b, a, source))
        self.add(at, amp*out*envelope(t, [(0, 0), (apex, 1), (.86, .49), (1, 0)]))


# Each recipe is three small performances (k = 0/1/2), not one bounced master
# subjected to three transpositions. All offsets are local, in seconds.
def edge_air(b, k):
    d = (.153, .192, .128)[k]
    b.rub(0, d, [(750, 3900, 1400), (540, 2900, 830), (1250, 5100, 1850)][k], .32, apex=.36)
    b.rub(.004, d*.79, (250, 850, 350), (.17, .29, .11)[k], apex=.29)
    b.grit(.003, d*.41, (8, 15, 5)[k], (1200, 5700), .007, .18)
    b.hit(d*(.49, .70, .37)[k], 'iron', (1300, 950, 1720)[k], .012, (.065, .045, .09)[k])
    if k == 1:
        b.rub(.094, .068, (1500, 650, 460), .24, apex=.14)


def heavy_air(b, k):
    d = (.288, .342, .255)[k]
    b.rub(0, d, [(125, 590, 135), (100, 410, 90), (175, 870, 150)][k], .57, apex=(.40,.54,.33)[k], rough=36)
    b.rub(d*.14, d*.68, (480, 1900, 520), .29, apex=.40)
    for j in range((2, 3, 1)[k]):
        b.rub(d*(.40 + j*.12), .082, (590-j*90, 160), .24/(1+j*.28), apex=.14, rough=48)
    b.grit(.012, d*.25, (9, 7, 14)[k], (650, 2600), .012, .19)
    b.hit(.007, 'wood', (180, 142, 256)[k], .015, .105)


def edge_land(b, k):
    # Plated shoulder, padded side, glancing buckle.
    b.grain(0, (.011,.017,.008)[k], 740, 9100, (.88,.59,.92)[k])
    b.hit(.002, 'hide', (134,104,168)[k], (.040,.053,.028)[k], (.51,.68,.39)[k], bend=.20)
    b.rub(.008, (.085,.119,.061)[k], (2400, 1120, 410), .50, apex=.09, rough=185)
    b.grit(.010, (.071,.094,.045)[k], (12,20,7)[k], (1100,4700), .008, .38)
    b.hit((.004,.027,.011)[k], 'iron', (1340,960,1720)[k], (.038,.018,.050)[k], (.23,.09,.32)[k])
    if k == 2:
        b.hit(.047, 'iron', 1020, .021, .15)


def haft_land(b, k):
    b.hit(0, 'wood', (178,129,239)[k], (.044,.052,.038)[k], .57, bend=.12)
    b.grain(0, .020, (510,350,740)[k], (4500,3100,5200)[k], .77)
    b.hit(.008, 'hide', (87,72,105)[k], .056, (.61,.76,.46)[k], bend=.42)
    b.rub(.017, (.088,.127,.065)[k], (740,310,180), .34, apex=.16)
    for j, at in enumerate(((.055,), (.032,.080), (.023,.048,.075))[k]):
        b.hit(at, 'wood', 280+92*j, .014, .22/(j+1))
    b.grit(.012,.053,(7,4,11)[k],(850,3500),.008,.26)


def bow_loose(b, k):
    b.grit(0,.016,(5,9,3)[k],(1500,6700),.006,.45)
    release = (.010,.018,.006)[k]
    b.grain(release,.008,870,8500,.80)
    b.string(release, (.158,.196,.121)[k], (164,122,212)[k], .76, loss=(.954,.969,.948)[k], pick=(.20,.32,.14)[k])
    b.hit(release+.002,'cane',(243,171,310)[k],.037,.41)
    b.rub(release+.014, (.094,.119,.073)[k], (1400,3400,850), .27, apex=.25)
    if k == 1:
        b.hit(.066,'wood',282,.019,.18)


def cinder_loose(b, k):
    d = (.193,.233,.157)[k]
    b.throat(0,d*.64,(63,52,70)[k],48,[(330,.60,2.5),(890,.45,3.0)],.17)
    b.rub(.007,d,(260,1300,2450,670),.48,apex=(.38,.50,.30)[k],rough=60)
    b.grit(d*.27,d*.69,(13,22,8)[k],(1700,7200),.010,.44)
    if k != 1:
        b.grain(d*.28,.013,540,5100,.36)


def cinder_land(b, k):
    b.grain(0,.018,580,6300,.86)
    b.hit(.001,'hide',(96,127,78)[k],.039,(.48,.35,.61)[k],bend=.50)
    b.rub(.003,(.149,.185,.128)[k],(1980,3150,610),.43,apex=.08,rough=127)
    b.grit(.009,(.177,.221,.145)[k],(23,36,13)[k],(920,7600),(.009,.006,.016)[k],.59)
    if k == 2:
        b.grain(.063,.023,410,4250,.67)


def marrow(b, k):
    b.rub(0,(.106,.137,.088)[k],(550,2300,680),.27,apex=.27,width=1.65)
    b.grain(.004,.010,1080,7500,.68)
    for j, at in enumerate(((.009,.044),(.007,.035,.068),(.003,.029))[k]):
        b.hit(at,'bone',(462,340,578)[k]*(1-.13*j),(.036,.049,.028)[k],.48/(1+j*.48))
    b.rub(.018,(.079,.110,.065)[k],(820,1350,520),.27,width=1.33)
    b.grit(.029,.073,(7,12,4)[k],(1050,4700),.007,.31)


def grave(b, k):
    d = (.31,.37,.27)[k]
    b.rub(0,d*.81,(80,270,570,210),.65,apex=.44,rough=48)
    b.grit(.005,d*.60,(32,47,26)[k],(230,2350),.014,.55,falling=False)
    for j, at in enumerate(((.075,.124,.189),(.12,.145,.178,.25),(.056,.091))[k]):
        b.hit(at,'rock',(178,138,232)[k]*b.r.uniform(.82,1.32),.022,.43/(1+j*.22))
        b.grain(at,.018,420,3700,.48/(1+j*.15))
    b.grit(d*.47,d*.62,(18,27,14)[k],(750,4000),.010,.32)


def ray(b, k):
    # Ignition, briefly maintained ragged jet, valve-like cutoff. Not a loop.
    d = (.33,.40,.28)[k]
    b.grain(0,.016,760,7100,.66)
    b.rub(0,d,(490,1750,1470,650),.58,apex=.13,rough=57)
    b.rub(.005,d*.95,(142,350,280),.47,apex=.29,rough=74)
    # Comb-coloured turbulence is sustained under the otherwise decaying flame.
    t = clock(d*.83)
    air = b.band(len(t),580,4900)
    lag = round(SR/(480,367,618)[k])
    air[lag:] += .52 * air[:-lag].copy()
    cuff = .60 + .40*np.square(np.sin(TAU*((21,16,28)[k]*t + 12*t*t)))
    b.add(.014,.35*air*cuff*envelope(t,[(0,0),(.07,1),(.79,.88),(.95,.51),(1,0)]))
    b.grit(.013,d*.88,(18,25,14)[k],(1700,6500),.009,.36)
    b.rub(d*.84,.056,(1370,460,210),.35,apex=.12)


def ward(b, k):
    # Bundles drawn alternately across the weave, then a single binding tuck.
    times = ((0,.034,.067,.103), (0,.023,.055,.089,.137), (0,.047,.083))[k]
    for j, at in enumerate(times):
        hz = (730,540,890)[k] * (1+.19*j)
        b.rub(at,.068,(hz,2600 if j%2 else 1650,hz*.8),.24,apex=.43,rough=180)
        b.string(at+.010,.081,hz*.42,.26,loss=.92,pick=.26+.04*(j%3))
        b.grit(at,.019,5,(1700,5200),.005,.18)
    b.hit(times[-1]+.037,'brass',(940,710,1130)[k],.043,.14)
    b.rub(times[-1]+.020,.091,(700,340,260),.19,apex=.30)


def jaw(b, k):
    snap = (.034,.056,.022)[k]
    b.throat(0,snap+.057, (76,58,89)[k],42,[(280,.73,2.4),(780,.52,3),(1580,.24,4)],.33)
    b.grain(snap,.012,960,6750,.79)
    b.hit(snap,'bone',(374,285,461)[k],.021,.47)
    b.hit(snap+.004,'hide', (121,96,144)[k],.030,.45,bend=.31)
    b.rub(snap+.011,(.079,.104,.062)[k],(840,390,570),.42,apex=.14,rough=116)
    b.grit(snap+.013,.052,(7,10,5)[k],(530,3500),.011,.39)
    if k == 1:
        b.hit(.124,'bone',330,.016,.23)


def claw(b, k):
    for j, at in enumerate(((0,.014,.037),(0,.029,.058,.082),(0,.009,.022))[k]):
        d = (.061,.079,.043)[k]*(1-.08*j)
        hz = (1050,740,1400)[k]*(1+.11*j)
        b.grain(at,.007,hz,7300,.51)
        b.rub(at,d,(hz,3100-j*250,600),.36,apex=.16,rough=245)
        b.grit(at,d*.77,(7,11,4)[k],(1250,4200),.006,.38)
        b.hit(at+.002,'bone',hz*.55,.012,.13)
    b.rub(.008,.097,(210,600,250),.23,apex=.21)


def body(b, k):
    # Two different masses settle: first the pad, then shoulder/armour/soil.
    second = (.038,.063,.025)[k]
    b.grain(0,.036,185,2330,.71)
    b.hit(0,'hide',(88,69,108)[k],.057,.82,bend=.46)
    b.rub(.001,.140,(126,350,130),.47,apex=.10)
    b.hit(second,'rock',(153,118,187)[k],.031,.40)
    b.grain(second,.027,360,3500,.54)
    b.grit(second,.111,(17,23,11)[k],(360,2900),.014,.37)
    b.throat(second,.114,54,38,[(210,.71,2),(560,.37,2.6)],.18)


def prime(b, k):
    # Muscular, accelerating valves. End on a held intake, no impact here.
    d = (.39,.48,.34)[k]
    b.throat(0,d,(38,32,47)[k],(88,72,99)[k],[(183,.70,2),(520,.53,3),(1040,.25,4)],.48,apex=.78)
    b.rub(.008,d*.97,(160,440,1310),.44,apex=.85,rough=49)
    for j, p in enumerate(((.08,.37,.57,.72,.83),(.04,.32,.52,.67,.78,.86),(.10,.43,.68,.84))[k]):
        b.hit(p*d,'hide',(82,69,98)[k]+j*9,.027,.17+.035*j,bend=.22)
        b.grain(p*d,.019,200+j*65,1730+j*130,.23)
    b.grit(d*.61,d*.32,(9,14,7)[k],(950,3500),.009,.25,falling=False)


def burst(b, k):
    b.grain(0,.022,470,8100,.93)
    b.hit(.001,'hide',(77,62,94)[k],(.070,.084,.056)[k],.85,bend=.8)
    b.rub(.002,(.174,.214,.146)[k],(670,1440,120),.78,apex=.055,rough=68)
    for j, at in enumerate(((.017,.046,.096),(.014,.038,.068,.119),(.023,.060))[k]):
        b.grain(at,.026,295,4200,.68/(1+j*.17))
        b.hit(at,'bone',b.r.uniform(180,418),.025,.36/(1+j*.19))
    b.grit(.032,(.225,.277,.178)[k],(23,34,15)[k],(430,4400),.016,.48)


def keg(b, k):
    b.hit(0,'wood',(107,85,132)[k],.066,.73,bend=.17)
    b.grain(0,.025,380,5940,.87)
    b.rub(.003,(.135,.168,.105)[k],(155,680,130),.49,apex=.08)
    for j, at in enumerate(((.018,.051,.096),(.027,.069,.109,.146),(.011,.036))[k]):
        b.hit(at,'wood',b.r.uniform(250,550),.023,.40/(1+j*.23))
        b.grain(at,.014,850,5100,.49/(1+j*.18))
    b.hit((.061,.114,.039)[k],'iron',(794,589,992)[k],.052,.21)
    b.grit(.016,(.149,.204,.122)[k],(14,21,9)[k],(720,3800),.009,.38)


def water(b, k):
    d = (.29,.364,.242)[k]
    b.rub(0,d*.69,(580,3000,880),.46,apex=.23,rough=148)
    b.rub(.004,d*.55,(160,620,220),.37,apex=.32)
    # Small air cavities contract as they rise: broad, upward-curving droplet
    # resonances rather than bells. Each bubble is individually noise-excited.
    for p in np.sort(b.r.random((31,46,21)[k])):
        hz = b.r.uniform(430,2450) * (.65+.55*p)
        t = clock(b.r.uniform(.013,.047))
        phase = TAU*hz*(t + b.r.uniform(.18,.65)*t*t/t[-1])
        pop = np.sin(phase) + .25*b.band(len(t),hz*.62,hz*2.3)
        window = np.maximum(0, np.sin(np.pi*(t/t[-1])))**1.3
        b.add(p*d, pop*window*np.exp(-t/(.009+.008*p))*(.42-.17*p))
    b.grit(.015,d*.89,(19,30,13)[k],(1600,6900),.008,.35)


def wind(b, k):
    # Fountain of ether: air passing over a porous lip with sympathetic
    # bore resonances. No drop attacks or cymbal wash in the air fountain.
    d = (.31,.387,.257)[k]
    b.rub(0,d,(420,1260,760,330),.42,apex=.43,rough=37)
    t = clock(d)
    hiss = b.band(len(t),190,4600)
    breath = np.zeros_like(t)
    for hz, q, amp in ((398,8,.20),(752,13,.17),(1287,18,.11)):
        num, den = signal.iirpeak(hz*(1,.81,1.19)[k],q,fs=SR)
        breath += amp*unit(signal.lfilter(num,den,hiss))
    b.add(0,breath*envelope(t,[(0,0),(.22,.35),(.58,1),(.83,.54),(1,0)]))
    for j, at in enumerate(((.055,.151),(.047,.134,.218),(.078,))[k]):
        b.rub(at,.097,(2350,3710,1400),.16/(1+.19*j),apex=.57,width=1.46)


def coins(b, k):
    # Several free discs, each with its own modes; the SAME disc keeps its
    # resonances over ever shorter, softer bounces. Last one spins to a stop.
    span = (.086,.152,.043)[k]
    for j in range((5,8,3)[k]):
        at = 0 if j == 0 else b.r.uniform(.008,span)
        hz = b.r.uniform((1180,890,1520)[k],(2320,1950,2730)[k])
        gap = b.r.uniform(.035,.071)
        for n in range((3,3,2)[k]):
            b.hit(at,'brass',hz,.028*(1-.13*n),.39*.64**n,bend=.004)
            b.grain(at,.007,1500,7800,.39*.63**n)
            at += gap*.61**n
    roll = span+.088
    for j in range((6,8,4)[k]):
        b.hit(roll,'iron',(1100,910,1500)[k],.009,.13*.82**j,bend=0)
        roll += .024*.79**j


def rift(b, k):
    d = (.37,.448,.31)[k]
    b.rub(0,d*.90,(94,240,390,125),.63,apex=.36,rough=39)
    b.rub(.003,d*.66,(690,1480,390),.32,apex=.38,rough=157)
    # Large slabs shear in sequence, then the small chips fall back down.
    for j, p in enumerate(((.02,.20,.36,.55),(.03,.28,.42,.59,.70),(.01,.16,.39))[k]):
        at = d*p
        b.hit(at,'rock',(105,78,137)[k]*(1+.23*j),.057,.66/(1+j*.19),bend=.13)
        b.grain(at,.021,310+j*80,4500,.65/(1+j*.13))
    b.grit(d*.25,d*.72,(23,33,17)[k],(670,4100),.013,.43)


def lance_loose(b, k):
    # A pinched air jet lifts, then slips free. No furnace bass or ash.
    d = (.152, .181, .129)[k]
    b.rub(0, d, (630, 1840, 3450, 1260), .56, apex=.57, width=1.46, rough=32)
    b.rub(d*.49, d*.64, (2810, 1650, 480), .28, apex=.17, width=1.32)
    b.string(d*.53, .044, (921, 782, 1032)[k], .089, loss=.91)


def lance_chip(b, k):
    # A thin slit, not a miniature explosion: no low mass and no long tail.
    d = (.052, .064, .042)[k]
    b.rub(0, d, (3480, 2190, 1460), .42, apex=.16, width=1.6)
    b.grit(.004, d*.52, (3, 4, 2)[k], (2600, 6800), .005, .40)


def lance_stop(b, k):
    # Brittle hot point strikes, rings and spits off cooling scales.
    b.grain(0, .011, 1300, 8500, .71)
    b.hit(.001, 'iron', (587, 470, 690)[k], .031, .35)
    b.rub(.009, (.107, .135, .086)[k], (3900, 2240, 690), .34, apex=.16)
    b.grit(.017, .096, (9, 13, 7)[k], (1480, 5700), .009, .40)


def bone_chip(b, k):
    b.hit(0, 'bone', (871, 723, 946)[k], .009, .49)
    b.grain(.001, .009, 870, 5200, .44)
    b.rub(.005, (.034, .044, .029)[k], (1250, 760), .24, apex=.21)


def bone_break(b, k):
    # Load-bearing shaft fractures; separated high splinters follow the snap.
    b.hit(0, 'bone', (238, 195, 283)[k], .029, .65, bend=.13)
    b.grain(0, .020, 720, 8600, .81)
    for j, at in enumerate(((.018, .057, .094), (.023, .049, .087, .120), (.014, .042))[k]):
        b.hit(at, 'bone', (510+132*j)*b.r.uniform(.91, 1.12), .016, .34/(1+j*.6))
        b.grain(at, .008, 1650, 6400, .35/(1+j*.5))


def grave_seed(b, k):
    # A low vacuum draw ends in one dry seed dropping into the bore.
    d = (.139, .168, .118)[k]
    b.throat(0, d, 78, 53, [(239, .69, 2.8), (619, .45, 3.4)], .40, apex=.73)
    b.grit(.006, d*.78, (9, 13, 7)[k], (540, 2160), .009, .28, falling=False)
    b.hit(d*.83, 'wood', (317, 261, 379)[k], .019, .35)


def ember_fold(b, k):
    # Sparks zip inward in two arcs; a warm clasp closes the mantle.
    d = (.205, .236, .178)[k]
    for start, hz in ((0, 1900), (d*.32, 2950)):
        b.rub(start, d*.60, (hz, hz*1.42, 770), .34, apex=.57)
        b.grit(start, d*.60, (11, 15, 8)[k], (2050, 6800), .008, .43, falling=False)
    b.hit(d*.86, 'brass', (256, 217, 299)[k], .032, .37)


def focus_lock(b, k):
    # Two fine strings drawn into consonance; clear of the mantle's crackle.
    hz = (628, 573, 676)[k]
    b.rub(0, .073, (680, 1730), .16, apex=.72, width=1.35)
    b.string(.043, .132, hz, .32, loss=.981)
    b.string((.075, .094, .066)[k], .117, hz*1.5, .22, loss=.975)


def stone_lock(b, k):
    times = ((0, .042, .087), (0, .027, .064, .107), (0, .062))[k]
    for j, at in enumerate(times):
        b.hit(at, 'rock', (263, 224, 308)[k]/(1+j*.27), .023, .42+j*.07)
        b.grit(at, .035, 6+j, (380, 2930), .012, .29)
    b.rub(times[-1], .065, (880, 330, 160), .27, apex=.19)


def staff_air(b, k):
    # Flex and grip pass the listener before the lighter tip whistles past.
    d = (.143, .179, .124)[k]
    b.rub(0, d*.76, (280, 840, 430), .32, apex=.50, rough=44)
    b.rub(d*.31, d*.78, (860, 2460, 790), .45, apex=.53, width=1.49, rough=31)
    b.hit(.007, 'cane', (288, 239, 348)[k], .012, .11)


def staff_knock(b, k):
    b.hit(0, 'cane', (217, 182, 267)[k], .031, .56)
    b.grain(.001, .011, 910, 5600, .54)
    b.hit(.004, 'hide', (122, 104, 152)[k], .023, .26)
    b.hit((.029, .044, .021)[k], 'wood', 376, .013, .13)


# Delivery order is also the audition order. Peak targets reserve extra room
# for simultaneous events: a breath is not as loud as a landed blow.
BANK = (
    (edge_air, -8, ('steel edge / sleeve', 'folded cloth follow-through', 'short steel flick')),
    (heavy_air, -7, ('double rolling wake', 'deep three-lobed wake', 'fast single wake / binding')),
    (edge_land, -4.5, ('blade against plate and hide', 'long padded tear', 'buckle glance and rebound')),
    (haft_land, -4, ('shaft / padded knock', 'heavy butt and rebound', 'splintering triple knock')),
    (bow_loose, -6, ('taut string and cane', 'longbow with limb rattle', 'short stopped string')),
    (cinder_loose, -7, ('breath then ember snap', 'ash-heavy exhale', 'quick hot spit')),
    (cinder_land, -5, ('ember slap / crackle', 'fine ash scatter', 'deep pop / delayed flare')),
    (marrow, -6, ('bone shaft double knock', 'hollow three-joint chatter', 'brittle point and short whistle')),
    (grave, -6, ('clods rolling through grit', 'dense gravel upheaval', 'two hard stones in dry soil')),
    (ray, -7, ('flickering fire jet', 'broad slow-buffeting jet', 'pinched sputtering jet')),
    (ward, -8, ('four crossed threads', 'five low tight bindings', 'three high drawn strands')),
    (jaw, -5, ('guttural tooth snap', 'slow double bite', 'quick hard incisor')),
    (claw, -6, ('three hooked scratches', 'four dragging nails', 'tight cluster of tips')),
    (body, -4.5, ('pad then shoulder', 'heavy staggered collapse', 'fast compact landing')),
    (prime, -7, ('five swelling pulses', 'six deep constrictions', 'four sharp intakes')),
    (burst, -4, ('three tearing reports', 'heavy four-stage rupture', 'tight double rupture')),
    (keg, -4.5, ('staves and loose hoop', 'large cask / late hoop', 'small cask / fast split')),
    (water, -7, ('running splash', 'foaming basin', 'light stream / exposed drops')),
    (wind, -8, ('two plumes over an open bore', 'low three-plume exhale', 'single high ether plume')),
    (coins, -7, ('five discs / rolling finish', 'eight low discs scattering', 'three bright coins together')),
    (rift, -5, ('four slabs grind apart', 'deep five-stage fault', 'three sharp shear cracks')),
    (lance_loose, -7, ('narrow jet slipping free', 'long low vent', 'short high vent')),
    (lance_chip, -11, ('three bright scales', 'four trailing scales', 'double flash')),
    (lance_stop, -6, ('hot point snaps', 'low long hiss', 'fast ringing strike')),
    (bone_chip, -11, ('light point tick', 'scraping glance', 'sharp short tick')),
    (bone_break, -5, ('three loose splinters', 'heavy four-part fracture', 'short double split')),
    (grave_seed, -7, ('dry seed drawn in', 'deep slow draw', 'short pinched draw')),
    (ember_fold, -7, ('sparks into brass clasp', 'deep long wrap', 'short bright wrap')),
    (focus_lock, -9, ('paired taut filaments', 'separated low filaments', 'tight high filaments')),
    (stone_lock, -7, ('three interlocking plates', 'four overlapping plates', 'two broad plates')),
    (staff_air, -9, ('swept pole and whistling tip', 'long flexing sweep', 'short tip flick')),
    (staff_knock, -6, ('hollow cane knock', 'low butt and rebound', 'short sharp tip strike')),
)


def master(x, peak_db):
    x = signal.sosfilt(signal.butter(2, [47, 14700], 'bandpass', fs=SR, output='sos'), x)
    # A few dark, quiet near-field returns, never a long global reverb.
    wall = signal.sosfilt(signal.butter(1, 2850, fs=SR, output='sos'), x)
    for delay, gain in ((.0067,.082), (.0131,-.052), (.0229,.033)):
        n = round(delay*SR)
        x[n:] += wall[:-n]*gain
    peak = np.max(np.abs(x))
    if not np.isfinite(peak) or peak < 1e-5:
        raise ValueError('Non-finite or silent performance')
    last = np.flatnonzero(np.abs(x) > peak * .001)[-1]
    x = x[:last + round(.009*SR) + 1]
    # Very mild peak rounding without flattening small stick/fibre transients.
    x = np.tanh(.87*x/peak) / np.tanh(.87) * 10**(peak_db/20)
    x[:24] *= np.linspace(0, 1, 24)
    fade = round(.007*SR)
    x[-fade:] *= np.linspace(1, 0, fade)
    return x.astype('<f4')


def command(args, data=None):
    p = subprocess.run(args, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if p.returncode:
        raise RuntimeError(f'{args[0]} failed: {p.stderr.decode(errors="replace").strip()}')
    return p.stdout


def encode_and_measure(path, pcm):
    command(['ffmpeg','-nostdin','-v','error','-y','-f','f32le','-ar',str(SR),
             '-ac','1','-i','pipe:0','-map_metadata','-1','-c:a','libvorbis',
             '-q:a','6','-bitexact',str(path)], pcm.tobytes())
    info = json.loads(command(['ffprobe','-v','error','-select_streams','a:0',
                      '-show_entries','stream=codec_name,channels,sample_rate,duration',
                      '-of','json',str(path)]))['streams'][0]
    if (info['codec_name'], int(info['sample_rate']), info['channels']) != ('vorbis', SR, 1):
        raise ValueError(f'{path.name}: wrong runtime format: {info}')
    duration = float(info['duration'])
    if abs(duration - len(pcm)/SR) > .001:
        raise ValueError(f'{path.name}: container duration does not match source')
    raw = command(['ffmpeg','-nostdin','-v','error','-i',str(path),'-f','f32le','pipe:1'])
    x = np.frombuffer(raw, '<f4').astype(float)
    if not len(x) or not np.all(np.isfinite(x)):
        raise ValueError(f'{path.name}: empty or non-finite decode')
    peak = float(np.max(np.abs(x)))
    rms = float(np.sqrt(np.mean(x*x)))
    if peak >= .97 or rms < .003:
        raise ValueError(f'{path.name}: decoded level outside safety range ({peak=}, {rms=})')
    return x, {
        'duration_s': duration, 'decoded_samples': len(x),
        'peak_dbfs': round(20*np.log10(peak), 3), 'rms_dbfs': round(20*np.log10(rms), 3),
        'crest_db': round(20*np.log10(peak/rms), 3),
        'sha256': hashlib.sha256(path.read_bytes()).hexdigest(),
    }


def audition(entries):
    # Decode-based mosaic, at runtime gain relationships. No normalization.
    markers = ['start_s\tfile']
    with wave.open(str(QA / 'audition.wav'), 'wb') as wav:
        wav.setparams((1, 2, SR, 0, 'NONE', 'not compressed'))
        for name, k, x in entries:
            markers.append(f'{wav.getnframes()/SR:.4f}\t{name}')
            wav.writeframesraw(np.rint(x*32767).astype('<i2').tobytes())
            wav.writeframesraw(bytes(round(SR*(.46 if k == 2 else .15))*2))
    (QA / 'audition.tsv').write_text('\n'.join(markers)+'\n', encoding='utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--mosaic', action='store_true', help='Also sequence decoded takes under .runtime/forge/')
    args = parser.parse_args()
    QA.mkdir(parents=True, exist_ok=True)
    mosaic = []
    manifest = {
        'source': 'tools/forge_combat_foley.py', 'provenance': 'PROVENANCE.txt',
        'inputs': 'Original seeded synthesis only; no recordings, model weights or sample libraries.',
        'seed_scheme': 'little-endian first 8 bytes of SHA-256(UTF-8 forge-v1/<stem_NN>), PCG64',
        'format': '48 kHz mono Ogg Vorbis q6',
        'meters': 'Ogg stream duration; sample peak and unweighted RMS of full FFmpeg float decode, dB re full scale; crest = peak dBFS minus RMS dBFS.',
        'toolchain': {'numpy': np.__version__, 'scipy': scipy.__version__,
                      'ffmpeg': command(['ffmpeg','-version']).decode(errors='replace').splitlines()[0]},
        'cues': [],
    }
    # Stage away from the importer. A failed encode cannot publish a partial
    # Ogg, nor a manifest claiming that an unmeasured performance was built.
    with tempfile.TemporaryDirectory(prefix='render-', dir=QA) as stage:
        stage = Path(stage)
        for recipe, target, labels in BANK:
            stem = recipe.__name__
            for k, label in enumerate(labels):
                key = f'{stem}_{k+1:02d}'
                seed = int.from_bytes(hashlib.sha256(f'forge-v1/{key}'.encode()).digest()[:8], 'little')
                bed = Bed(seed)
                recipe(bed, k)
                path = stage / (key+'.ogg')
                decoded, metrics = encode_and_measure(path, master(bed.x, target))
                manifest['cues'].append({'stem': stem, 'take': k+1, 'cue': label, 'file': path.name,
                                         'seed_hex': f'{seed:016x}', **metrics})
                if args.mosaic:
                    mosaic.append((path.name, k, decoded))
        (stage / 'manifest.json').write_text(json.dumps(manifest, indent=2, allow_nan=False)+'\n', encoding='utf-8')
        OUT.mkdir(parents=True, exist_ok=True)
        for row in manifest['cues']:
            (stage / row['file']).replace(OUT / row['file'])
        (stage / 'manifest.json').replace(OUT / 'manifest.json')
    if args.mosaic:
        audition(mosaic)
        print(f'Audition: {QA / "audition.wav"} (seek points in audition.tsv)')
    print(f'Wrote {len(manifest["cues"])} measured one-shots and manifest to {OUT}')


if __name__ == '__main__':
    main()

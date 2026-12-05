"""Armature-space keys for the iron javelin cuts, on the melee phase clock.

Run tools/prepare_wide_sweep.py to bake these actions into the Ranger. The
shaft has a short bound rear station; its point cuts a fan while the narrow
clasp leads across the chest. A backhand coils the shoulders the other way,
without swapping the two hands or mirroring the actor's scale.
"""
import numpy as np
from scipy.interpolate import PchipInterpolator


def _keys(rows):
    points = np.asarray(rows, dtype=float)
    return PchipInterpolator(points[:, 0], points[:, 1:], extrapolate=False)


# Model-forward is +Z. Stable triangular stance; hips lead the shoulders.
_BODY = [
    (0, 0, 0, 0, 0, 0, 0, 0),
    (.15, -.018, -.021, -.013, -13, -20, 2, 2),
    (.29, -.032, -.046, -.021, -24, -39, 3, 5),
    (.38, -.009, -.034, .005, 1, -15, 4, 3),
    (.49, .019, -.018, .026, 15, 17, 5, -2),
    (.61, .032, -.023, .020, 23, 38, 4, -4),
    (.73, .027, -.030, .010, 17, 32, 4, -4),
    (.88, .009, -.018, .004, 5, 10, 2, -2),
    (1, 0, 0, 0, 0, 0, 0, 0),
]
_CARRY_YAW = np.degrees(np.arctan2(-.83, .30))
_CARRY_PITCH = np.degrees(np.arctan2(.72, np.hypot(.83, .30)))
# Yaw/elevation (degrees) and mid-grip relative to the shoulder line (metres).
_RIGHT = [
    (0, _CARRY_YAW, _CARRY_PITCH, -.058, -.236, .316),
    (.16, -82, 32, -.035, -.175, .301),
    (.29, -92, 26, -.028, -.090, .281),
    (.38, -56, 15, -.022, -.098, .318),
    (.47, 0, 4, -.017, -.121, .347),
    (.57, 51, -8, -.037, -.145, .322),
    (.66, 75, -16, -.034, -.162, .298),
    (.77, 76, 3, -.017, -.170, .306),
    (.88, 21, 48, -.032, -.203, .313),
    (1, _CARRY_YAW, _CARRY_PITCH, -.058, -.236, .316),
]
_LEFT = [
    (0, _CARRY_YAW, _CARRY_PITCH, -.058, -.236, .316),
    (.14, -11, 64, -.020, -.174, .314),
    (.23, 62, 49, .025, -.112, .295),
    (.30, 86, 27, .039, -.094, .277),
    (.38, 53, 16, .020, -.095, .306),
    (.47, 0, 3, -.019, -.115, .337),
    (.57, -55, -7, -.049, -.163, .325),
    (.65, -77, -14, -.064, -.172, .300),
    (.77, -85, -4, -.068, -.179, .296),
    (.90, -76, 23, -.065, -.201, .312),
    (1, _CARRY_YAW, _CARRY_PITCH, -.058, -.236, .316),
]

# Give the wrist its bank before the thrust passes the chest. No instantaneous
# up-vector switch at either end of the fan; both hands keep their finger order.
_R_ROLL = [(0, -86, -156), (.16, -81, -162), (.29, -79, -181), (.38, -85, -220),
           (.47, -94, -264), (.57, -108, -277), (.66, -128, -277), (.77, -121, -259),
           (.88, -93, -199), (1, -86, -156)]
_L_ROLL = [(0, -86, -156), (.14, -90, -202), (.23, -110, -254), (.30, -128, -275),
           (.38, -103, -264), (.47, -92, -233), (.57, -76, -182), (.65, -79, -164),
           (.77, -88, -157), (.90, -87, -156), (1, -86, -156)]
_GRIP = {'l': np.array([.061, .097, .014]), 'r': np.array([-.061, .097, .014])}
SPEAR_SWEEPS = {
    'Spear_Sweep_' + side: {
        'body': _keys(_BODY if side == 'Right' else [(t, -x, y, z, -hip, -chest, pitch, -lean)
                                                     for t, x, y, z, hip, chest, pitch, lean in _BODY]),
        'edge': _keys(edge), 'roll': _keys(roll), 'seconds': 1., 'depth': .098, 'grip': _GRIP, 'cue': .47,
    } for side, edge, roll in [('Right', _RIGHT, _R_ROLL), ('Left', _LEFT, _L_ROLL)]
}

# Overhand: lift from the same clasp, load above the brow, then turn the
# point down over the lead foot. Runtime maps .35–.67 onto the paid window,
# so a faster pole does not reach its low position before the hit opens.
SPEAR_SWEEPS['Spear_Overhand'] = {
    'seconds': 1., 'depth': .098, 'grip': _GRIP, 'cue': .51,
    'body': _keys([(0, 0, 0, 0, 0, 0, 0, 0), (.18, -.018, -.016, -.018, -8, -14, -4, 2),
                   (.35, -.028, -.036, -.025, -12, -18, -9, 3), (.44, -.006, -.022, .012, 4, -3, 1, 2),
                   (.54, .019, -.053, .038, 11, 16, 15, -2), (.67, .026, -.072, .042, 15, 18, 21, -3),
                   (.81, .010, -.029, .017, 7, 9, 9, -1), (1, 0, 0, 0, 0, 0, 0, 0)]),
    'edge': _keys([(0, _CARRY_YAW, _CARRY_PITCH, -.058, -.236, .316),
                   (.18, -39, 75, -.08, -.030, .320), (.35, -15, 108, -.066, .159, .346),
                   (.43, -8, 70, -.040, .120, .353), (.51, -7, 19, -.055, -.087, .399),
                   (.62, -1, -18, -.064, -.237, .337), (.69, 5, -20, -.042, -.253, .331),
                   (.75, 1, -9, -.044, -.250, .335), (.82, -13, 2, -.043, -.248, .328),
                   (1, _CARRY_YAW, _CARRY_PITCH, -.058, -.236, .316)]),
    # Pronate the guide palm before the drop. Keeping it in its resting
    # bank here forces the forearm rapidly through neutral at full load.
    'roll': _keys([(0, -86, -156), (.18, -92, -172), (.35, -99, -201), (.44, -92, -223),
                   (.54, -89, -238), (.67, -82, -238), (.82, -81, -192), (1, -86, -156)]),
}

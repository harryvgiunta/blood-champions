"""Original staff choreography. Ranger glTF metres: +X left, +Y up, +Z forward.

Keys are in runner seconds, not normalized clip time. Body columns: pelvis
travel (XYZ), pelvis turn, chest turn, pitch (bow), lateral tilt, gaze pitch
(degrees). Hands: right socket XYZ, staff-head direction, then either a free
left palm XYZ or its signed distance along the shaft from the right fist.
"""

SPELLS = {
    # Load on the back hip; the left palm sights the line, then folds back
    # beside the ribs as the right fist punches past it. Not a two-hand spear.
    'Staff_Cinder_Lance': {
        'id': 'cinder_lance', 'cue': .26, 'duration': .55,
        'body': [
            (0,     0, 0, 0,           0, 0, 0, 0, 0),
            (.135, -.035, -.046, -.03, -10, -17, -5, -5, -3),
            (.225, -.008, -.05, .024,   11, 15, 6, 1, -3),
            (.26,   .016, -.054, .047,  13, 21, 9, 2, -5),
            (.32,   .023, -.05, .049,   12, 18, 6, 3, -4),
            (.43,  -.004, -.025, .01,    2, 4, 1, -1, -1),
            (.55,   0, 0, 0,            0, 0, 0, 0, 0)],
        'hands': [
            (0,    -.23, 1.19, .25,   .61,.75,.25,     .16,1.19,.26),
            (.14,  -.29, 1.37, .05,   .14,.48,.87,     .18,1.34,.32),
            (.20,  -.28, 1.37, .17,   .18,.16,.97,     .15,1.34,.34),
            (.26,  -.23, 1.38, .47,   .16,.055,.99,    .29,1.23,.16),
            (.31,  -.225,1.37, .46,   .17,.065,.985,   .30,1.22,.15),
            (.418, -.28, 1.29, .30,   .57,.50,.65,     .22,1.17,.20),
            (.55,  -.23, 1.19, .25,   .61,.75,.25,     .16,1.19,.26)],
    },
    # Beam exists from the press until the last tick. Already sighting down
    # the shaft at frame zero. Both hands counter the recoil; the tip does not
    # wander with the pelvis. Small, damped reloads carry the held silhouette.
    'Staff_Fire_Ray': {
        'id': 'fire_ray', 'cue': 0., 'duration': 1.2,
        'body': [
            (0,     .012, -.028, .025, 9, 12, 5, 2, -4),
            (.095,  .037, -.075,-.025, 14, 17, -4, 7, 1),
            (.25,   .024, -.057, .016, 11, 14, 3, 4, -3),
            (.52,   .034, -.071, .006, 13, 17, 2, 5, -2),
            (.78,   .019, -.049, .022, 10, 12, 5, 3, -3),
            (1.04,  .032, -.061, .013, 12, 15, 3, 4, -3),
            (1.2,   .015, -.044, .026,  9, 12, 5, 2, -4)],
        'hands': [
            (0,    .19,1.48,.201, -.38,.045,.93, .175),
            (.082, .20,1.49,.176, -.39,.068,.92, .18),
            (.22,  .19,1.48,.207, -.38,.040,.93, .174),
            (.52,  .20,1.49,.198, -.39,.058,.92, .176),
            (.78,  .19,1.48,.220, -.37,.040,.93, .174),
            (1.04, .20,1.49,.200, -.39,.058,.92, .176),
            (1.2,  .19,1.48,.215, -.38,.045,.93, .175)],
    },
    # Scoop low, then pull the bloom up out of the earth. The casting palm
    # unfurls above shoulder height as the staff climbs out on the other side.
    'Staff_Grave_Bloom': {
        'id': 'grave_bloom', 'cue': .34, 'duration': .7,
        'body': [
            (0,   0,0,0,               0, 0, 0, 0, 0),
            (.16, -.033,-.095,.03,   -12,-14, 17,-6, 7),
            (.23, -.035,-.101,.035,   -9,-11, 14,-6, 5),
            (.34,  .019,-.009,.018,    9, 15,-4, 7,-8),
            (.41,  .026,-.006,.008,   10, 17,-7, 8,-7),
            (.54,  .014,-.028,.005,    5, 8,-2, 4,-2),
            (.7,   0,0,0,              0, 0, 0, 0, 0)],
        'hands': [
            (0,   -.28,1.18,.30,   -.16,.97,-.17,    .16,1.19,.26),
            (.17, -.30,1.03,.28,   -.81,.28,-.50,    .08,1.02,.34),
            (.23, -.33,1.09,.30,   -.54,.66,-.52,    .09,1.03,.36),
            (.34, -.32,1.46,.31,    .18,.98,-.12,    .28,1.51,.35),
            (.404,-.27,1.55,.24,    .18,.97,.15,     .36,1.57,.26),
            (.53, -.25,1.38,.24,    .26,.91,.31,     .37,1.41,.22),
            (.7,  -.28,1.18,.30,   -.16,.97,-.17,    .16,1.19,.26)],
    },
    # Turn a low crossbar up like a gate in front of the face. The shaft
    # stays forward of the head/coat; knees yield before the ward locks shut.
    'Staff_Ember_Ward': {
        'id': 'ember_ward', 'cue': .30, 'duration': .6,
        'body': [
            (0,   0,0,0,               0, 0, 0, 0, 0),
            (.13, .025,-.062,.02,      8, 12, 8, 4, 3),
            (.24,-.020,-.067,-.012,   -7,-11, 0,-4,-3),
            (.30,-.032,-.071,-.027,  -11,-16,-5,-6,-4),
            (.38,-.030,-.077,-.025,   -9,-14,-3,-5,-3),
            (.48,-.015,-.037,-.008,   -4, -7, 0,-2,-1),
            (.6,  0,0,0,               0, 0, 0, 0, 0)],
        'hands': [
            (0,   -.13,1.17,.25,  .84,.47,.27, .24),
            (.13, -.15,1.06,.30,  .96,-.15,.24,.25),
            (.22, -.14,1.20,.325, .83,.54,.10, .25),
            (.30, -.12,1.36,.315, .59,.80,.09, .235),
            (.38, -.12,1.35,.31,  .60,.79,.10, .235),
            (.48, -.13,1.25,.28,  .74,.65,.15, .24),
            (.6,  -.13,1.17,.25,  .84,.47,.27, .24)],
    },
}

# A second, separately owned GLB section. Keep the older ability-author's
# Fireball/Bone Spear actions intact; the runtime selects these new actions.
# `arms`: time, right elbow swing (0 down, 90 ahead), elbow abduction,
# staff rake (0 up, 90 forward), left palm XYZ relative to its shoulder,
# seal (0 carry -> 1 signed gesture). The shaft travels outside the right
# sleeve; the empty hand can cross the breastbone without crossing the shaft.
# `sign`: finger direction, palm facing and the five finger extensions in
# thumb-to-pinky order. A closed right hand suits either a staff or sidearm.
INVOCATIONS = {
    # A top-fed furnace. Roll the head back over the right shoulder while the
    # left palm cups the heat; sling it over the top, then let the arm fall.
    'Staff_Fireball_Sling': {
        'id': 'fireball', 'duration': 1.2, 'cue': .50,
        'sign': ((.3,.18,.93), (.02,.96,-.25), (.85,1,.9,.72,.55)),
        'body': [
            (0,      0,0,0,             0,0,0,0,0),
            (.18,   -.016,-.049,-.023, -9,-17,-5,-4,-5),
            (.34,   -.029,-.068,-.036,-14,-27,-8,-7,-9),
            (.425,  -.005,-.052,-.002, -2,-11,-3,-2,-6),
            (.50,    .021,-.048,.040,  11,22,11,6,-4),
            (.60,    .025,-.066,.042,  13,25,14,7,-1),
            (.81,    .008,-.041,.019,   4,9,4,2,-1),
            (1.2,    0,0,0,             0,0,0,0,0)],
        'arms': [
            (0,      34,17,25,   .07,-.17,.21,.08),
            (.18,    57,21,2,   -.04,-.05,.26,.42),
            (.34,    96,29,-39, -.10,.07,.29,.81),
            (.425,  113,25,-24, -.08,.12,.31,.95),
            (.50,   104,16,76,   .16,.02,.33,1),
            (.60,    77,18,107,  .21,-.11,.21,.76),
            (.81,    36,18,58,   .12,-.20,.19,.24),
            (1.2,    34,17,25,   .07,-.17,.21,.08)]},

    # Draw marrow through a die. First push the iron low and forward. The
    # elbows then travel in *opposite* directions: the casting hand shoots
    # out along the line as the shaft is stripped back past the right hip.
    'Staff_Bone_Spear_Draw': {
        'id': 'bone_spear', 'duration': 1.15, 'cue': .46,
        'sign': ((-.05,.02,1),(-.94,.32,-.02),(.4,1,.94,.16,.09)),
        'body': [
            (0,     0,0,0,              0,0,0,0,0),
            (.17,  -.018,-.046,.018,    7,12,9,-3,4),
            (.32,  -.024,-.073,.034,   15,24,13,-6,5),
            (.385, -.013,-.077,.028,    9,15,10,-3,2),
            (.46,   .016,-.062,-.018, -12,-23,3,5,-2),
            (.56,   .021,-.055,-.023, -14,-25,1,6,-2),
            (.78,   .006,-.034,-.008,  -5,-9,0,2,-1),
            (1.15,  0,0,0,              0,0,0,0,0)],
        'arms': [
            (0,    42,20,42,  .06,-.17,.20,.04),
            (.17,  65,19,65, -.06,-.13,.26,.15),
            (.32,  89,16,81, -.15,-.11,.29,.33),
            (.385, 76,18,85, -.11,-.08,.31,.44),
            (.46, -33,34,89, -.03, .01,.43,1),
            (.56, -40,34,90, -.02,-.01,.42,.98),
            (.78,   0,25,67,  .04,-.11,.31,.54),
            (1.15, 42,20,42,  .06,-.17,.20,.04)]},

    # Still the body, not a bolt. Two fingertips come beside the temple;
    # elbow and chin settle while the weapon hangs in the opposite hand.
    'Ward_Focus': {
        'id': 'focus', 'duration': .5, 'cue': .20,
        'sign': ((-.48,.85,.18),(-.81,-.48,.29),(.36,1,.95,.06,.02)),
        'body': [
            (0,    0,0,0,             0,0,0,0,0),
            (.09,  .006,-.019,.007,   2,5,5,2,9),
            (.20, -.004,-.011,-.004, -2,-5,-4,-2,-4),
            (.29, -.005,-.011,-.006, -2,-5,-4,-2,-3),
            (.5,   0,0,0,             0,0,0,0,0)],
        'arms': [
            (0,   32,17,26, .08,-.18,.19,.05),
            (.09, 24,17,20, .10,-.03,.24,.48),
            (.20, 19,18,16, .004,.17,.12,1),
            (.29, 19,18,16, .005,.168,.12,1),
            (.5,  32,17,26, .08,-.18,.19,.05)]},

    # Unfold a shell from the sternum. Wide, high, open outward palm and
    # nearly upright weapon form the two jambs; head stays between them.
    'Ward_Energy_Shield': {
        'id': 'energy_shield', 'duration': .9, 'cue': .42,
        'sign': ((.23,.96,.12),(.22,-.17,.96),(1,1,1,1,1)),
        'body': [
            (0,    0,0,0,             0,0,0,0,0),
            (.18,  .015,-.053,.013,   7,14,9,4,6),
            (.30,  .018,-.065,.017,   8,17,10,5,4),
            (.42, -.013,-.034,-.024, -6,-9,-7,-3,-3),
            (.51, -.016,-.045,-.027, -7,-10,-6,-4,-2),
            (.71, -.006,-.027,-.011, -3,-4,-2,-1,0),
            (.9,   0,0,0,             0,0,0,0,0)],
        'arms': [
            (0,    36,17,27,  .07,-.17,.20,.06),
            (.18,  47,14,42, -.12,-.07,.24,.27),
            (.30,  55,14,48, -.17,-.01,.26,.37),
            (.42, 110,41,7,   .26,.11,.28,1),
            (.51, 111,42,4,   .28,.12,.25,1),
            (.71,  65,28,14,  .22,-.02,.24,.56),
            (.9,   36,17,27,  .07,-.17,.20,.06)]},

    # Tamp down, don't throw. Breathe up first; closed fists drop on either
    # side of the belt as the knees take the weight. The staff cants forward
    # on compression so the long butt does not penetrate the floor.
    'Ward_Stone_Skin': {
        'id': 'stone_skin', 'duration': .5, 'cue': .20,
        'sign': ((.03,-.79,.61),(-.87,-.31,-.40),(0,0,0,0,0)),
        'body': [
            (0,    0,0,0,              0,0,0,0,0),
            (.10, -.010,-.016,-.014,  -4,-8,-5,-3,-4),
            (.20,  .011,-.112,.023,    5,8,14,4,10),
            (.25,  .012,-.119,.026,    5,9,15,4,11),
            (.35,  .007,-.082,.017,    3,6,9,2,5),
            (.5,   0,0,0,              0,0,0,0,0)],
        'arms': [
            (0,   38,18,36,  .07,-.15,.21,.06),
            (.10, 74,23,18, -.06,.04,.24,.52),
            (.20,  7,32,69,  .12,-.29,.17,1),
            (.25,  4,33,72,  .13,-.30,.15,1),
            (.35, 13,28,61,  .11,-.26,.16,.84),
            (.5,  38,18,36,  .07,-.15,.21,.06)]},
}

"""Ranger ranged strike keys: model +Z forward, -X anatomical right.

Bow keys sit underneath the live aim solve; there is no baked string, wrist
or projectile path. Foot pitches roll about planted soles, not lifted hips.
"""

CLIPS = {
    'Bow_Heron_Flight': {
        'id': 'heron_flight', 'duration': .26, 'cues': (0., .09, .18),
        'base': 'Idle_Loop',
        # Already on the string. Catch the first loose on the rear/right knee,
        # cross onto the left for the second, and check the third on the right.
        # Bank the opposite shoulder down; the gaze doesn't follow the hips.
        'body': [
            # t       x      y      z       hip chest pitch bank head
            (0.,    -.016, -.018, -.004,      -3,   2,  2, -2,  0),
            (.031,  -.061, -.049, -.017,      -9,   6, -2, -8,  1),
            (.060,  -.023, -.024, -.006,      -4,   3,  1, -3,  0),
            (.090,   .037, -.033,  .012,       6,  -5,  5,  5, -1),
            (.113,   .064, -.053,  .020,      10,  -8,  3,  9, -1),
            (.146,   .017, -.020,  .007,       2,  -3,  2,  3,  0),
            (.180,  -.044, -.034, -.011,      -7,   5,  4, -6,  1),
            (.202,  -.054, -.046, -.015,      -8,   7,  1, -8,  1),
            (.231,  -.018, -.017, -.004,      -3,   3,  2, -3,  0),
            (.260,   0,     0,     0,          0,   0,  0,  0,  0),
        ],
        # The unloaded shoe flicks off its ball; both balls keep their marks.
        'feet': {
            'l': [(0.,0,0,0,0,0), (.033,0,0,0,5,15), (.078,0,0,0,0,0),
                  (.135,0,0,0,0,0), (.191,0,0,0,7,22), (.215,0,0,0,4,11),
                  (.252,0,0,0,0,0), (.26,0,0,0,0,0)],
            'r': [(0.,0,0,0,0,0), (.046,0,0,0,0,0), (.090,0,0,0,-5,17),
                  (.112,0,0,0,-7,23), (.159,0,0,0,0,0), (.26,0,0,0,0,0)],
        },
    },
    'Bow_Belfry_Bolt': {
        'id': 'belfry_bolt', 'duration': .26, 'cues': (0.,), 'base': 'Idle_Loop',
        # A single impulse through the stock. Fold over the rear/right boot,
        # push off it into a small forward overshoot, then set the heel down.
        'body': [
            (0.,     .008, -.015,  .012,       2,   1,  4,  0, 0),
            (.023,  -.016, -.032, -.030,      -2,  -3, -6,  3, 0),
            (.051,  -.035, -.056, -.058,      -5,  -4, -9,  4, 1),
            (.079,  -.034, -.057, -.051,      -5,  -3, -4,  3, 0),
            (.131,  -.004, -.030, -.003,      -1,   2,  5,  0, 0),
            (.172,   .011, -.020,  .019,       2,   3,  7, -2, 0),
            (.218,   .006, -.011,  .009,       1,   1,  3, -1, 0),
            (.260,   0,     0,     0,          0,   0,  0,  0, 0),
        ],
        'feet': {
            'l': [(0.,0,0,0,0,0), (.052,0,0,0,0,-5), (.104,0,0,0,0,0),
                  (.26,0,0,0,0,0)],
            'r': [(0.,0,0,0,0,0), (.081,0,0,0,0,0), (.151,0,0,0,-3,9),
                  (.192,0,0,0,-2,6), (.26,0,0,0,0,0)],
        },
    },
    'Staff_Orrery_Seed': {
        'id': 'orrery_seed', 'duration': .86, 'cues': (.36,),
        'base': 'Sword_Block_Loop', 'grip': 'staff',
        'source': 'Staff_Fireball_Sling',
        # Normalized sampler times, NOT source seconds. Keep the high pass
        # outside the sleeve and carry the free palm's opening onto the cast.
        'source_time': [(0.,0.), (.12,.16/1.2), (.23,.34/1.2),
                        (.295,.425/1.2), (.36,.50/1.2), (.445,.60/1.2),
                        (.63,.81/1.2), (.86,1.)],
        # Wider horizontal sweep than the sling. Make a pocket over the back
        # (left) heel, roll the shoulders through, then drive over the right
        # knee. Match the source's chest yaw at release to sight along +Z.
        'body': [
            (0.,      0,     0,     0,         0,    0,   0,   0,  0),
            (.12,    .031, -.036, -.028,     -10,  -22,  -3,   7, -3),
            (.23,    .053, -.073, -.055,     -23,  -48, -10,  13, -8),
            (.295,   .016, -.058, -.010,      -4,  -23,  -4,   3, -2),
            (.36,   -.036, -.051,  .048,      17,   22,  19,  -7,  0),
            (.445,  -.048, -.072,  .063,      22,   34,  18, -11,  3),
            (.55,   -.037, -.054,  .044,      15,   24,  12,  -8,  2),
            (.69,   -.012, -.021,  .014,       6,    8,   3,  -2,  0),
            (.86,     0,     0,     0,         0,    0,   0,   0,  0),
        ],
        'feet': {
            'r': [(0.,0,0,0,0,0), (.86,0,0,0,0,0)],
            # Swing the rear heel out across the turn on the ball of the boot;
            # lose the pitch before finishing the unwind, not a hopping pivot.
            'l': [(0.,0,0,0,0,0), (.22,0,0,0,0,0), (.295,0,0,0,9,9),
                  (.36,0,0,0,24,20), (.445,0,0,0,30,23), (.60,0,0,0,20,11),
                  (.70,0,0,0,9,5), (.86,0,0,0,0,0)],
        },
    },
}

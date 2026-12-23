"""The three face versions. Only numbers differ; the cage topology is shared."""
from dataclasses import replace

from .face import Style

STYLES = {
    # A: as close to the reference turnaround as the measurements allow.
    "A": Style(name="A", extra={"iris_tall": 1.0}),
    # B: cuter. Rounder cheeks, larger and rounder eyes set lower, soft brows, a friendlier mouth.
    "B": Style(name="B", cheek=0.0105, jaw=0.085, chin=0.002, eye_x=0.0605, eye_z=-0.009,
               eye_w=0.0300, eye_h=0.0370, eye_tilt=0.0, eye_lid=0.0, eye_square=0.95, iris=0.93,
               iris_shift=(-0.04, -0.02), brow_in=(0.024, 0.040), brow_out=(0.086, 0.049),
               brow_arch=0.0065, brow_thick=0.0105, brow_taper=0.6, mouth_z=-0.062, mouth_w=0.035,
               mouth_corner=0.011, mouth_open=0.029, mouth_round=2.0, nose_z=-0.040, nose=0.0085,
               nose_r=0.0085, smile_muscle=0.0045, extra={"iris_tall": 1.0, "highlight": 1.25}),
    # C: the adventurer. Lids cut lower, steep thick brows with one raised, a lopsided grin.
    "C": Style(name="C", cheek=0.0075, jaw=0.055, eye_x=0.0585, eye_z=-0.003, eye_w=0.0275,
               eye_h=0.0315, eye_tilt=8.0, eye_lid=0.24, eye_square=0.82, iris=0.92,
               iris_shift=(-0.10, 0.02), brow_in=(0.017, 0.026), brow_out=(0.093, 0.057),
               brow_arch=0.002, brow_thick=0.0150, brow_taper=0.5, mouth_z=-0.057, mouth_w=0.046,
               mouth_corner=0.012, mouth_open=0.030, mouth_round=2.6, smirk=0.45, nose_z=-0.035,
               smile_muscle=0.0045, tongue=0.85,
               extra={"iris_tall": 1.0, "brow_raise": 0.006, "highlight": 1.1}),
    # R4B: B's round face with A's heroic brows and smile, on a flatter-fronted head, with the
    # eyes set almost flush in the face.
    "R4B": Style(name="R4B", radius=(0.130, 0.131, 0.114), sq_p=2.22, sq_q=2.25, eye_dish=0.0004, nose_bridge=0.0003,
                 cheek=0.0085, cheek_at=(0.070, -0.046), cheek_r=(0.042, 0.038), jaw=0.070,
                 chin=0.0030, chin_r=(0.040, 0.024),
                 eye_x=0.0610, eye_z=-0.0085, eye_w=0.0288, eye_h=0.0322, eye_tilt=2.5, eye_lid=0.07,
                 eye_square=0.90, iris=0.835, iris_shift=(-0.07, -0.03),
                 eye_scale=0.9915, eye_dome=0.0005, lash_top=0.045, lash_from=-0.12,
                 eye_rings=((0.955, 0.0007, 1), (0.975, 0.0019, 1), (1.10, 0.0070, 0)),
                 brow_in=(0.0185, 0.0325), brow_out=(0.0895, 0.0540), brow_arch=0.0048,
                 brow_thick=0.0142, brow_taper=0.52, brow_depth=0.0034,
                 mouth_z=-0.0595, mouth_w=0.0385, mouth_corner=0.0115, mouth_open=0.0335,
                 mouth_round=2.1, nose_z=-0.0375, nose=0.0106, nose_r=0.0108, nose_blush=0.5,
                 smile_muscle=0.0045, tongue=1.0,
                 extra={"highlight": 1.0, "teeth_w": 0.89, "flush": True}),
}
# R5: the approved R4B face with local fixes only: a slightly larger, clearly round nose, eyes flush
# with the finished face, a lash line that is its own tapered strip (so no lash rings here).
STYLES["R5"] = replace(STYLES["R4B"], name="R5", brow_in=(0.0185, 0.0300), brow_thick=0.0206, brow_taper=0.80,
                       brow_depth=0.0036, brow_lift=0.0002, brow_flat=0.60, brow_blunt=0.72,
                       nose=0.0150, nose_r=0.0146, nose_fillet=0.07, nose_round=0.55, nose_blush=0.7, nose_gloss=1.0,
                       mouth_wrap=0.0128, wrap_hold=(1.3, 3.0), lip_break=0.0018,
                       mouth_fill=(0.0057, 0.0028, 0.0060, 0.0220, 0.0230, 0.0120),
                       lash_top=0.0, lash_from=9.0,
                       # The mouth corners are no longer rounded off by the subdivision, so the outline
                       # is a little narrower to keep the approved width.
                       mouth_w=0.0368, extra={**STYLES["R4B"].extra, "teeth_w": 0.89, "teeth_back": 0.0020,
                                              "teeth_in": 0.0060, "teeth_thin": 0.6, "tongue_in": 0.0168,
                                              "lid_warmth": 0.62},
                       eye_rings=((0.985, 0.0010, 0), (0.965, 0.0030, 0), (1.06, 0.0080, 0)))

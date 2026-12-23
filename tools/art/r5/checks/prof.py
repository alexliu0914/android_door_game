"""Checks in every pose, without rendering: lift, hem check, distance of the cape to everything under it."""
import sys; sys.path.insert(0,'.')
import bpy, numpy as np, r5_main as R, parts5.cape as C
from pathlib import Path
from bust import figure
from bust.rig import solve
from mathutils import Vector
from mathutils.bvhtree import BVHTree
def tree(o,dg,T):
    e=o.evaluated_get(dg); me=e.to_mesh(); mw=T@o.matrix_world
    v=[mw@q.co for q in me.vertices]; return v,BVHTree.FromPolygons(v,[tuple(q.vertices) for q in me.polygons])
ref=None
for n in sys.argv[1:] or ("a_pose","hold","shoot","run_hold","run_shoot"):
    figure.clear_scene(); p=R.poses()[n]; obs=R.build(p,R.materials(True,Path('out/cape3')),["suit","pack","cape","gun","hands"],True)
    r=solve(p); T=r.torso.inverted(); bpy.context.view_layer.update(); dg=bpy.context.evaluated_depsgraph_get()
    cnt={o.name:len(o.data.vertices) for o in obs}
    if ref is None: ref=cnt
    bad=[k for k in set(ref)|set(cnt) if ref.get(k)!=cnt.get(k) and not k.startswith("R5_Gun")]
    tr={o.name:tree(o,dg,T) for o in obs if o.type=="MESH"}
    a=C._angles(); need=C._arm_lift(r,a); print("==",n,"count diff",bad,"lift mm",{int(d):round(float(np.interp(d,a,need))*1000,1) for d in (20,45,70,90,110,135,180,225,250,270,290,315,340)})
    cv,ct=tr["R5_Cape"]
    for k,(v,t) in tr.items():
        ov=len(ct.overlap(t)) if k not in("R5_Cape","R5_CapeStitch") else 0
        if ov: print("  cape x",k,ov, [tuple(round(c,3) for c in cv[0])] and "")
    for k in ("R5_PackFlap","R5_PackPouchFlap_L","R5_PackPouchFlap_R","R5_PackStraps"):
        if k not in tr: continue
        d=min((ct.find_nearest(q)[3]) for q in tr[k][0][::7]); print("  gap",k,round(d*1000,1))
    sv,st=tr["R5_Suit"]
    for k in ("R5_ChestBuckles","R5_ChestStraps","R5_PackPouch_L","R5_PackPouch_R","R5_PackPouchFlap_L","R5_PackPouchFlap_R","R5_PackBody"):
        print("  suit x",k,len(st.overlap(tr[k][1])),end=";")
    for h in tr:
        if "Hand" in h or "Gun" in h:
            for k in ("R5_ChestBuckles","R5_PackPouch_L","R5_BeltBuckle"):
                c=len(tr[h][1].overlap(tr[k][1])); 
                if c: print("  ",h,"x",k,c,end=";")
    print()

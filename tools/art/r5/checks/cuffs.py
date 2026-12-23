"""Boot shaft, cuff and trouser hem in 3 poses and 16 phases of both runs. All lengths in mm.
bite     how far above the cuff's lower edge any shaft leather, strap or stud still lies in front of its wall (the cuff is
         37 tall; at a bent ankle its front rests on the strap, in every pose its rounded edge does)  must be <= 7, studs 12
above    boot leather over the plug inside the cuff                                             must be <= 0
seen     leather points (without the studs, which lie on the strap in front of the cuff) above the cuff's lower edge that some of 162 directions sees            must be 0
plug     points of the cloth plug that show                                                     must be 0
hem      the trouser rings 2 to 10 under the cuff's top: how far they lie past the ring's inner wall, least and most
         over the girth (positive: the cloth is in the wall, so it touches all round)          least must be >= 0
out      the same rings past the outer wall                                                     must be <= 0
"""
import sys; sys.path.insert(0,'.')
import bpy, numpy as np, math, r5_main as H
from pathlib import Path
from bust import figure
from bust.rig import solve
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from parts5 import boots as B
from parts5.poses import run_cycle, POSES
P=[(k,POSES[k]) for k in("a_pose","hold","shoot")]+[(f"{m}{u}/16",run_cycle(u/16,m)) for m in("hold","shoot") for u in range(16)]
if len(sys.argv)>1: P=[q for q in P if any(q[0].startswith(a) for a in sys.argv[1:] if a!='-v')]
K=0;k=np.arange(162)+.5; ph=np.arccos(1-2*k/162); th=math.pi*(1+5**.5)*k
DIR=np.stack([np.cos(th)*np.sin(ph),np.sin(th)*np.sin(ph),np.cos(ph)],-1)
from parts5 import suit_cage; CAGE=suit_cage.build()
ref=None; bad=0
for n,p in P:
    figure.clear_scene(); r=solve(p); obs=H.build(p,H.materials(True,Path(__file__).parent),["suit","boots"],True)
    sig={o.name:len(o.data.vertices) for o in obs}; ref=ref or sig
    g=bpy.context.evaluated_depsgraph_get(); g.update(); M={}
    for o in obs:
        m=o.evaluated_get(g).to_mesh(); m.calc_loop_triangles(); v=np.array([q.co for q in m.vertices]); w=np.array(o.matrix_world)
        M[o.name]=(v@w[:3,:3].T+w[:3,3], [tuple(t.vertices) for t in m.loop_triangles])
    V=[];F=[];c=0
    for v,f in M.values(): V.append(v); F+= [tuple(i+c for i in t) for t in f]; c+=len(v)
    world=BVHTree.FromPolygons(np.vstack(V).tolist(),F)
    line=n.ljust(12)
    for side,tag in((1,"L"),(-1,"R")):
        C=np.array(B.cuff_frame(r,side)); loc=lambda v:(v-C[:3,3])@C[:3,:3]
        ring=loc(M[f"R5_TrouserCuff_{tag}"][0]); rt=BVHTree.FromPolygons(ring.tolist(),M[f"R5_TrouserCuff_{tag}"][1])
        def outer(a,z):
            d=Vector((math.cos(a),math.sin(a),0)); h=rt.ray_cast(d*0.2+Vector((0,0,z)),-d,.19); return None if h[0] is None else 0.2-h[3]
        def inner(a,z):
            d=Vector((math.cos(a),math.sin(a),0)); h=rt.ray_cast(Vector((0,0,z)),d); return None if h[0] is None else h[3]
        q=np.vstack([M[f"R5_{k}_{tag}"][0] for k in("Boot","BootVamp","BootCounter","BootStrap","BootRivets")]); lea=q; q=loc(q)
        lo,hi=ring[:,2].min(),ring[:,2].max(); size=np.hypot(q[:,0]/.0605,(q[:,1]+.001)/.068)
        W=np.array(r.legs[side][3]); toe=((lea-W[:3,3])@W[:3,:3])[:,1]<-.076
        big=(q[:,2]>lo+.0005)&(q[:,2]<hi)&(size>.86)&(size<1.2)&~toe; stud=np.zeros(len(q),bool); stud[-len(M[f"R5_BootRivets_{tag}"][0]):]=True
        def top(k): return max([t[2]-lo for t in q[k] for o in [outer(math.atan2(t[1],t[0]),t[2])] if o and np.hypot(*t[:2])>o],default=0)*1e3
        thr,studs=top(big&~stud),top(big&stud)
        ab=(q[size<1.2][:,2]-(B.CUFF_HIGH-.0045-.003)).max()
        def visible(pts):
            c=0
            for t in pts:
                for d in DIR:
                    if world.ray_cast(Vector(t+d*4e-4),Vector(d))[0] is None: c+=1; break
            return c
        hot=lea[(q[:,2]>lo+.007)&(size<1.0)&~toe&~stud][::11]; seen=visible(hot)
        if seen and '-v' in sys.argv: print([(np.round(loc(t[None])[0],4).tolist()) for t in hot if visible([t])])
        hole=visible(M[f"R5_CuffPlug_{tag}"][0])
        rows=CAGE.leg[side]; gap=[]; out=-9
        for ringv in rows[1:]:
            if not .1525<CAGE.co[ringv[0]][2]<.1615: continue
            for t in loc(M["R5_Suit"][0][ringv]):
                w=math.atan2(t[1],t[0]); i,o=inner(w,min(t[2],hi-.003)),outer(w,min(t[2],hi-.003)); g=np.hypot(*t[:2])
                if i and o: gap.append(g-i); out=max(out,g-o)
        ok=thr<=7 and studs<=12 and ab<=0 and seen==0 and hole==0 and min(gap)>=0 and out<=0
        bad+=not ok
        line+=f" | {tag} {'ok ' if ok else 'BAD'} bite {thr:4.1f} studs {studs:4.1f} above {ab*1e3:5.1f} seen {seen:3d}/{len(hot)} plug {hole:3d} hem {min(gap)*1e3:4.1f}..{max(gap)*1e3:4.1f} out {out*1e3:5.1f}"
    print(line, "" if sig==ref else "TOPOLOGY DIFFERS", flush=True)
print("bad legs", bad)

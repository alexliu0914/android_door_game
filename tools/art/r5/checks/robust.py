import sys; sys.path.insert(0,'.')
import numpy as np, r5_main as R, parts5.cape as C
from bust.rig import solve
from parts5.poses import run_cycle
a=C._angles(); N=[0]; f0=C._check
def chk(*x): N[0]+=1; f0(*x)
C._check=chk
P=[(n,R.poses()[n]) for n in ("a_pose","hold","shoot")]+[(f"{m}{u}",run_cycle(u/16,m)) for m in("hold","shoot") for u in range(16)]
for n,p in P:
    N[0]=0; q,h=C._shape(solve(p),a); print(n,"tries",N[0],"hem 45/75/90/110",[round(float(np.interp(d,a,q[-1,:,2]))*1000) for d in (45,75,90,110,250,270,285,315)])

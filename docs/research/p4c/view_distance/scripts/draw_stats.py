"""Tables of section 3.3. python3 draw_stats.py <w_ahead folder>"""
import collections,csv,statistics as st,sys
import numpy as np
S=sys.argv[1]; D=collections.defaultdict(dict); R=list(csv.DictReader(open(S+'/data/draw_calls.csv')))
for r in R: D[(r['level'],r['ahead'])][round(float(r['distance'])/4)]=int(r['draw_calls'])
for l in('c1','c3','c5'):
    a,b=D[(l,'40')],D[(l,'60')]; k=sorted(set(a)&set(b)); d=[b[i]-a[i] for i in k]
    print(f"| {l} | {len(k)} | {st.median(a[i] for i in k):.0f}；{max(a[i] for i in k)} | {st.median(b[i] for i in k):.0f}；{max(b[i] for i in k)} | {st.mean(d):+.1f}；最多 {max(d):+d} |")
y=np.array([float(r['draw_calls']) for r in R]); X=np.array([[1,float(r['barrels']),float(r['gates']),float(r['spikes'])] for r in R])
c,res,_,_=np.linalg.lstsq(X,y,rcond=None); print(len(R),'samples: base %.1f, per barrel %.2f, per gate %.2f, per spike %.2f, R2 %.3f'%(*c,1-((y-X@c)**2).sum()/((y-y.mean())**2).sum()))
for b,g in((9,4),(12,4),(14,4),(15,4),(16,8),(22,16),(31,14),(32,16)): print(b,g,round(c@[1,b,g,0]))

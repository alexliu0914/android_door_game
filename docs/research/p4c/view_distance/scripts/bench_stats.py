"""python3 bench_stats.py <w_ahead>: medians over blocks, spread between blocks, and paired
differences (same process, same round) against "40a full"."""
import csv,sys,glob,statistics as st,collections
S=sys.argv[1]; B=collections.defaultdict(dict); PRE=sys.argv[2] if len(sys.argv)>2 else 'bench'
for f in sorted(glob.glob(S+'/data/'+PRE+'_p?.csv')):
    for r in csv.DictReader(open(f)): B[(f[-5],r['round'])][r['config']]=r
B={k:v for k,v in B.items() if len(v)==8}
names=list(next(iter(B.values())))
names.sort(key=lambda n:n)
print('blocks per configuration',len(B))
out=csv.writer(open(S+'/data/'+PRE+'_summary.csv','w'))
out.writerow('config,median_ms,block_min,block_max,p95_ms,p10_ms,cpu_ms,cpu_vs_40a_median,cpu_vs_40a_min,cpu_vs_40a_max,eaters_us,eaters_tested'.split(','))
for n in names:
    q=lambda c:[float(b[n][c]) for b in B.values()]
    d=[float(b[n]['cpu_ms'])/float(b['40a full']['cpu_ms'])-1 for b in B.values()]
    m=q('median_ms')
    row=[n]+[round(x,2) for x in(st.median(m),min(m),max(m),st.median(q('p95_ms')),st.median(q('p10_ms')),st.median(q('cpu_ms')),100*st.median(d),100*min(d),100*max(d),st.median(q('eaters_median_us')),st.median(q('eaters_tested')))]
    out.writerow(row); print(row)
try:
    L=list(csv.DictReader(open(S+'/data/level_time.csv')))
    for l in sorted({r['level'] for r in L}):
        for a in('40','60'):
            x=[r for r in L if r['level']==l and r['ahead']==a]
            if x: print(l,a,'n',len(x),{c:round(st.median(float(r[c]) for r in x),2) for c in('median_ms','p95_ms','p99_ms','mean_ms','mean_eaters','mean_enemies','mean_bullets')},'block medians',sorted(round(float(r['median_ms']),2) for r in x))
        pairs=[(float(a['mean_ms']),float(b['mean_ms'])) for a in L for b in L if a['level']==b['level']==l and a['round']==b['round'] and a['ahead']=='40' and b['ahead']=='60']
        print(l,'60 vs 40, mean step, by round %',[round(100*(b/a-1),1) for a,b in pairs])
except FileNotFoundError: pass

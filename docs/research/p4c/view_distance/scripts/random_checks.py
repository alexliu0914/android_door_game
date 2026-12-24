"""Two counts on the random mode. python3 random_checks.py <w_ahead folder>
 1. runs in which a row would have to wait: CrateSim.flush waits when barrels + row_max (5) > 32
 2. schedule alone, 5 barrels a row, nothing broken: rows that would still be on the road ahead when
    the boss arrives at 43 s, so that the player never meets them although they were due to be met."""
import collections,csv,gzip,sys
S=sys.argv[1]
runs=collections.defaultdict(list)
for r in csv.DictReader(gzip.open(S+'/data/random_runs.csv.gz','rt')): runs[(r['bot'],r['seed'])].append((int(r['barrels']),int(r['new_barrels']),int(r['boss'])))
for A in (40,50,60):
    lead=int((A-40)/5*60); over=wait=0
    for rows in runs.values():
        cum=[0]
        for _,n,_ in rows: cum.append(cum[-1]+n)
        n=len(rows); o=q=False
        for i,(b,new,boss) in enumerate(rows):
            if boss: continue
            j=min(i+1+lead,n); there=b+cum[j]-cum[i+1]
            o|=there>32
            fresh=rows[i+lead][1] if i+lead<n else 0   # the row put down in this step
            if fresh: q|=there-fresh+5>32
        over+=o; wait+=q
    print(f'{A} m: runs over 32 barrels {over}, runs with a waiting row {wait}, of {len(runs)}')
sched=collections.defaultdict(list)
for r in csv.DictReader(open(S+'/data/schedule_1_600.csv')):
    if r['kind']=='barrel': sched[int(r['seed'])].append(float(r['time']))
longest=(0,0); gone=[]; waited=0
for seed,rows in sched.items():
    live=[]; any_=False
    free=0.0                                             # rows keep their order
    for t in rows:
        s=max(t,0.0); start=max(s,free)
        while True:
            live=[e for e in live if e>start+1e-9]
            if len(live)*5+5<=32: break
            start=min(live)
        free=start
        if start>s+1e-6:
            any_=True
            if start<43: longest=max(longest,(start-s,seed))
            if start+8>43 and t+8<=43: gone.append((seed,round(t,2),round(start,2)))
        live.append((start if start>s else t)+8+12/5)
    waited+=any_
print('schedule: seeds with a waiting row',waited,'longest wait %.2f s, seed %d'%longest); print('rows never met:',gone,'seeds',len({g[0] for g in gone}))

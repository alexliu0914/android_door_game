"""Recommended validator rule, checked against what the runs really had; and planning time.
 python3 density.py <w_ahead folder>"""
import json,csv,sys,statistics as st,collections
S=sys.argv[1]
CAP=dict(barrels=32,gates=24,spikes=8,enemies=600); BACK=12; RUN=5; WALK=3
def levels():
    for k in range(1,6): yield json.load(open(f'{S}/camp60/lab/levels/c{k}.json'))
def spans(level,ahead):
    """(kind, from distance, to distance, objects): while the squad has run between the two, the row
    is on the road if nothing breaks or kills it. Appears `ahead` metres in front."""
    f=RUN/(RUN+WALK)
    for r in level['rows']:
        a=r['at']
        if 'barrels' in r: yield 'barrels',max(a-ahead,0),a+BACK,len(r['barrels'])
        elif 'gates' in r: yield 'gates',max(a-ahead,0),a,len(r['gates'])
        elif 'spikes' in r: yield 'spikes',max(a-ahead,0),a+BACK,1
        else:
            e=r['enemies']; yield 'enemies',max(a-ahead*f,0),a+(BACK+e['depth'])*f,e['n']
def peak(level,ahead):
    out={}
    for kind in CAP:
        ev=[]
        for k,s,t,n in spans(level,ahead):
            if k==kind: ev+=[(s,0,n),(t+0.1,1,-n)]
        c=m=0
        for _,_,n in sorted(ev): c+=n; m=max(m,c)
        out[kind]=m
    return out
R=[json.loads(l[5:]) for l in open(f'{S}/data/camp_peaks.jsonl') if l.startswith('occ')]
bad=0
w=csv.writer(open(f'{S}/data/validator_vs_runs.csv','w')); w.writerow(['level','ahead','kind','rule','route H','skilled','greedy','nobody shoots','total in level'])
for L in levels():
    for A in (40,50,60):
        p=peak(L,A); row={r['play']:r for r in R if r['level']==L['id'] and r['ahead']==A}
        for k in CAP:
            tot=sum(len(r.get(k,[])) if k in('barrels','gates') else (r['enemies']['n'] if k=='enemies' and 'enemies' in r else int(k=='spikes' and 'spikes' in r)) for r in L['rows'])
            v=[row[q][k] for q in('replay','skilled','greedy','none')]
            w.writerow([L['id'],A,k,p[k]]+v+[tot])
            # Enemies stop to fight, so the interval is no bound for them: only the level's total is.
            if max(v)>p[k]: bad+=1; print('RULE TOO LOW',L['id'],A,k,p[k],v,'total',tot)
            if k=='enemies' and max(v)>tot: print('MORE THAN THE TOTAL?',L['id'],A,v,tot)
    print(L['id'],{A:peak(L,A) for A in(40,50,60)})
print('rule below a real run in',bad,'cases of',5*3*4)
print('\nclosest even spacing (m) that fits: rows per window = floor(window/spacing)+1 <= capacity/size')
for A in(40,50,60):
    W=A+BACK
    print(A,'m barrels 32:',{b:round(W/(32//b),1) for b in(1,2,3,4,5,6)},'| 48:',{b:round(W/(48//b),1) for b in(3,4,5,6)},'| gates 24:',{g:round(A/(24//g),1) for g in(1,2,3)},'| spikes 8:',round(W/8,1),'12:',round(W/12,1),'| per metre: barrels %.2f gates %.2f spikes %.3f enemies %.1f'%(32/W,24/A,8/W,600/(W*RUN/8)))
print('\nrows ahead of the squad (barrel, gate, spike rows; enemies apart), mean over the run')
for A in(40,45,50,55,60):
    allv=[];out=[]
    for L in levels():
        v=[];d=0.0
        last=max(r['at'] for r in L['rows'] if 'enemies' not in r)
        while d<last:
            v.append(sum(1 for r in L['rows'] if 'enemies' not in r and d<r['at']<=d+A)); d+=1
        # rows in front of the ones already in rifle range
        out.append(round(st.mean(v),1)); allv+=v
    print(A,'m mean',out,'all %.1f'%st.mean(allv),'max',max(allv),'| to the row %.1f s, to rifle range (18 m) %.1f s, enemies reach the squad in %.1f s'%(A/5,(A-18)/5,A/8))

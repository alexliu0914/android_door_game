"""The same rule on the redesigned levels n1-n5, and how wide their barrel numbers are.
 python3 density_n.py <w_ahead folder>"""
import csv,json,math,statistics as st,sys
S=sys.argv[1]; sys.argv=[sys.argv[0],S]
RUN,WALK,BACK=5,3,12; CAP=dict(barrels=32,gates=24,spikes=8,enemies=600); F=RUN/(RUN+WALK)
def size(r,k):
    if k not in r: return 0
    return r[k]['n'] if k=='enemies' else 1 if k=='spikes' else len(r[k])
def span(r,k,A):
    a=r['at']
    if k=='enemies': return max(a-A*F,0),a+(BACK+r[k]['depth'])*F
    return max(a-A,0),a+(0 if k=='gates' else BACK)
def peak(L,k,A):
    ev=[]
    for r in L['rows']:
        if size(r,k): s,t=span(r,k,A); ev+=[(s,0,size(r,k)),(t+.1,1,-size(r,k))]
    c=m=0
    for _,_,n in sorted(ev): c+=n; m=max(m,c)
    return m
def text(hp):
    """The P4-C0 format: rounded up, at most four characters."""
    n=max(math.ceil(hp),1)
    if n<1000: return str(n)
    if n<=9900: t=math.ceil(n/100); return f'{t//10}.{t%10}k'
    if n<=999000: return f'{math.ceil(n/1000)}k'
    t=math.ceil(n/1e5); return f'{t//10}.{t%10}M' if t<100 else f'{math.ceil(n/1e6)}M'
P={(r['level'],int(r['ahead']),r['play']):r for r in (json.loads(l[5:]) for l in open(S+'/data/n_peaks.jsonl'))}
plays=['skilled+','planner','greedy','none']
w=csv.writer(open(S+'/data/n_levels.csv','w')); w.writerow(['level','ahead','kind','rule']+['nobody shoots' if p=='none' else p for p in plays]+['total in level','capacity'])
low=[]
for i in range(1,6):
    L=json.load(open(f'{S}/camp_n/lab/levels/n{i}.json'))
    for A in (40,50,60):
        for k in CAP:
            v=[P[(L['id'],A,p)][k] if (L['id'],A,p) in P else '' for p in plays]; q=peak(L,k,A); tot=sum(size(r,k) for r in L['rows'])
            w.writerow([L['id'],A,k,q]+v+[tot,CAP[k]])
            if max(x for x in v if x!='')>q if any(x!='' for x in v) else False: low.append((L['id'],A,k,q,v,tot))
print('rule below a run:',*low,sep='\n ')
for A in (40,50,60):
    allv=[];each=[]
    for i in range(1,6):
        L=json.load(open(f'{S}/camp_n/lab/levels/n{i}.json')); R=[r['at'] for r in L['rows'] if 'enemies' not in r]
        v=[sum(d<a<=d+A for a in R) for d in range(0,int(max(R)))]; each.append(round(st.mean(v),1)); allv+=v
    print(A,'m rows ahead (barrels, gates, spikes)',each,'mean %.1f max %d'%(st.mean(allv),max(allv)))
w=csv.writer(open(S+'/data/number_width.csv','w')); w.writerow('level,barrels,plain_4_digits,plain_5_or_more,text_3_chars_or_less,text_like_1.2k,text_like_26k,total_enemies,enemies_rule'.split(','))
for set_ in ('c','n'):
    tot=[0]*7
    for i in range(1,6):
        L=json.load(open(f"{S}/{'camp60' if set_=='c' else 'camp_n'}/lab/levels/{set_}{i}.json"))
        hp=[b['hp'] for r in L['rows'] for b in r.get('barrels',[])]; T=[text(h) for h in hp]
        row=[len(hp),sum(1000<=h<1e4 for h in hp),sum(h>=1e4 for h in hp),sum(len(t)<=3 for t in T),sum(len(t)==4 and '.' in t for t in T),sum(t[-1]=='k' and '.' not in t for t in T),sum(size(r,'enemies') for r in L['rows'])]
        w.writerow([L['id']]+row+['ok' if row[-1]<=600 else 'reject']); tot=[a+b for a,b in zip(tot,row)]
    w.writerow([set_+' all']+tot[:-1]+['',''])

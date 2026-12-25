"""Most objects alive at once in the random mode, from the schedule alone and from real runs."""
import csv, sys, collections, statistics as st
D=sys.argv[1]
sched=collections.defaultdict(list)
for r in csv.DictReader(open(f"{D}/schedule_1_600.csv")):
    sched[int(r["seed"])].append((float(r["time"]),r["kind"]))
SPEED=5.0;BACK=12.0;BOSS=43.0
SIZE={"barrel":5,"gate":3,"spike":1}
CAP={"barrel":32,"gate":24,"spike":8}
def peak(rows,ahead,kind):
    # arrival = due + 8 s whatever the distance shown; barrels and spikes leave 12 m behind the front
    ev=[]
    for t,k in rows:
        if k!=kind: continue
        a=t+8; s=max(a-ahead/SPEED,0.0); e=min(a+(0 if kind=="gate" else BACK/SPEED),BOSS)
        if e>s: ev+=[(s,1),(e,-1)]
    n=m=0
    for _,d in sorted(ev,key=lambda x:(x[0],x[1])): n+=d; m=max(m,n)
    return m
def late(rows,ahead,kind,cap):
    """Rows that must wait when a row needs SIZE free places (today's flush rule); seconds waited."""
    live=[];waits=[]
    for t,k in rows:
        if k!=kind: continue
        s=max(t+8-ahead/SPEED,0.0); start=s
        life=(ahead+(0 if kind=="gate" else BACK))/SPEED
        while True:
            live=[e for e in live if e>start+1e-9]
            if (len(live)+1)*SIZE[kind]<=cap: break
            start=min(live)
        live.append(start+life if start>s else t+8+(0 if kind=="gate" else BACK/SPEED))
        if start>s and start<BOSS: waits.append(start-s)
    return waits
out=csv.writer(open(f"{D}/random_schedule_peaks.csv","w"))
out.writerow(["seed","ahead"]+[f"{k}_rows" for k in SIZE]+[f"{k}_objects" for k in SIZE])
res={}
for A in (40,45,50,55,60):
    P={k:[] for k in SIZE}
    for s,rows in sched.items():
        p=[peak(rows,A,k) for k in SIZE]
        for k,v in zip(SIZE,p): P[k].append(v)
        out.writerow([s,A]+p+[v*SIZE[k] for k,v in zip(SIZE,p)])
    res[A]=P
print("schedule alone, seeds 1-600, nothing broken, 5 barrels / 3 gates a row")
for A,P in res.items():
    msg=[]
    for k in SIZE:
        v=P[k]; o=[x*SIZE[k] for x in v]
        over=sum(x>CAP[k] for x in o)
        W=[late(r,A,k,CAP[k]) for r in sched.values()]
        lr=sum(len(w)>0 for w in W); mw=max([max(w) for w in W if w],default=0)
        msg.append(f"{k}: rows median {st.median(v)} max {max(v)} -> objects {max(o)}/{CAP[k]}, seeds over {over}, seeds with waiting row {lr}, longest wait {mw:.2f}s")
    print(A,"m |"," | ".join(msg))
# real runs
runs=collections.defaultdict(list)
for r in csv.DictReader(open(f"{D}/random_runs.csv")):
    runs[(r["bot"],int(r["seed"]))].append({k:(v if k=="bot" else int(v)) for k,v in r.items()})
w=csv.writer(open(f"{D}/random_runs_peaks.csv","w"))
w.writerow(["bot","seed","ahead","barrels","gates","spikes","enemies","projectiles","barrels_behind","enemies_behind","max_waiting_rows"])
best={}
for key,rows in runs.items():
    for A in (40,50,60):
        lead=int((A-40)/5*60); elead=int((A-40)/8*60); m=dict.fromkeys(["barrels","gates","spikes","enemies"],0)
        cum={k:[0] for k in m}
        for r in rows:
            for k in m: cum[k].append(cum[k][-1]+r["new_"+k])
        n=len(rows)
        for i,r in enumerate(rows):
            if r["boss"] and True:
                m["enemies"]=max(m["enemies"],r["enemies"]); continue
            for k in m:
                L=elead if k=="enemies" else lead
                m[k]=max(m[k],r[k]+cum[k][min(i+1+L,n)]-cum[k][i+1])
        row=[m["barrels"],m["gates"],m["spikes"],m["enemies"],max(r["projectiles"] for r in rows),max(r["barrels_behind"] for r in rows),max(r["enemies_behind"] for r in rows),max(r["waiting_barrel_rows"]+r["waiting_gate_rows"]+r["waiting_spikes"] for r in rows)]
        w.writerow(list(key)+[A]+row)
        best.setdefault(A,[]).append(row)
print("runs with a row that had to wait:",sum(any(r["waiting_barrel_rows"]+r["waiting_gate_rows"]+r["waiting_spikes"] for r in v) for v in runs.values()),"bots",collections.Counter(k[0] for k in runs))
print("real runs:",len(runs),"[barrels,gates,spikes,enemies,projectiles,barrels behind,enemies behind,waiting rows]")
for A,v in best.items(): print(A,"max",[max(c) for c in zip(*v)],"p95",[sorted(c)[int(len(c)*.95)] for c in zip(*v)],"median",[st.median(c) for c in zip(*v)])

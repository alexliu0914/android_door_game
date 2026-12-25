#!/usr/bin/env python3
"""The approved tolerance thresholds (D47) measured on the research levels n1-n5 as they stand. Research levels only: the
real levels are measured again in P4-C3. Kinds of evidence are never added up: fair bots, the known route, the model of an
ordinary player. A sample is effective when its final state differs from every other sample of the same cell.
thresholds.py OUT.json"""
import sys,json; sys.path.insert(0,"lab"); from run_jobs import run; import conditions as C
from matrix import search
F=C.FINAL; N=2; HAND={"delay":6,"slip":.3,"late":12}; FB=["weapon+","skilled+","planner"]
due=lambda r:r["at"]-(25 if "enemies" in r else 40)
def level(l): L=json.load(open(f"lab/levels/{l}.json")); L["rows"].sort(key=due); return L
def openings(L): return [i for i,r in enumerate(L["rows"]) if "barrels" in r][:2]
def only(L,keep):
    L=json.loads(json.dumps(L))
    for i in openings(L):
        for j,b in enumerate(L["rows"][i]["barrels"]): b["withhold"]=not keep(i,j,b)
    return L
def cell(rs): return {"runs":len(rs),"effective":len({x["hash"] for x in rs}),"won":sum(x["won"] for x in rs),"effective_won":len({x["hash"] for x in rs if x["won"]})}
H=run(search(["C"]),n=N); J=[]; W={}
def add(name,js):
    W[name]=[]
    for k,j in enumerate(js): i=f"{name}#{k}"; J.append(dict(j,id=i)); W[name].append(i)
for l in C.CLEVELS:
    L=level(l); R={"bot":"route","defend":True,"route":H[f"C.{l}.H100"]["route"]}; b={"level":L,"rules":F}
    add(f"{l}|正確攻略＋三種擾動|已知攻略",[dict(b,**R,**HAND,seed=s) for s in range(1,51)])
    for bot in FB: add(f"{l}|正確攻略＋三種擾動|公平 bot {C.NAME[bot].split()[0]}",[dict(b,bot=bot,**HAND,seed=s) for s in range(1,21)])
    miss=[]
    for i,row in enumerate(L["rows"]):
        for j,q in enumerate(row.get("barrels",[])):
            if not q.get("key") and q["reward"] not in("none","bomb"):
                M=json.loads(json.dumps(L)); M["rows"][i]["barrels"][j]["withhold"]=True; miss.append(M)
    add(f"{l}|少一個非關鍵獎勵|已知攻略",[dict(R,level=M,rules=F) for M in miss])
    add(f"{l}|少一個非關鍵獎勵|公平 bot G+",[{"level":M,"rules":F,"bot":"skilled+"} for M in miss])
    o=openings(L); one=[only(L,lambda i,j,q,a=a,c=c:j==(a if i==o[0] else c)) for a in range(len(L["rows"][o[0]]["barrels"])) for c in range(len(L["rows"][o[1]]["barrels"]))]
    key=only(L,lambda i,j,q:bool(q.get("key")))
    for name,Ls in (("開局兩排各只取得一個",one),("只取得開局關鍵獎勵",[key])):
        m=10 if name.startswith("只") else 3
        add(f"{l}|{name}|重新搜尋的路線（有沒有解）",[{"level":M,"rules":F,"bot":"route","defend":True,"do":"search","passes":1} for M in Ls])
        add(f"{l}|{name}|已知攻略",[dict(R,level=M,rules=F) for M in Ls]+[dict(R,level=M,rules=F,**HAND,seed=s) for M in Ls for s in range(1,m+1)])
        for bot in FB: add(f"{l}|{name}|公平 bot {C.NAME[bot].split()[0]}",[{"level":M,"rules":F,"bot":bot} for M in Ls]+[dict(level=M,rules=F,bot=bot,**HAND,seed=s) for M in Ls for s in range(1,m+1)])
        add(f"{l}|{name}|一般玩家模型",[{"level":M,"rules":F,"bot":"casual","seed":s} for M in Ls for s in range(20 if m==10 else 5)])
    add(f"{l}|正常遊玩|一般玩家模型",[dict(b,bot="casual",seed=s) for s in range(100)])
# Level 4 must be "eliminate everybody" again: can the present layout do that at all?
Z=level("n4"); Z["goal"]={"type":"clear"}
for s in(1,.75): add(f"n4 改為清光敵人|搜尋|手速 {int(s*100)}%",[{"level":Z,"rules":F,"bot":"route","defend":True,"do":"search","slow":s,"passes":1}])
for bot in FB: add(f"n4 改為清光敵人|正常遊玩|公平 bot {C.NAME[bot].split()[0]}",[{"level":Z,"rules":F,"bot":bot}])
add("n4 改為清光敵人|正常遊玩|一般玩家模型",[{"level":Z,"rules":F,"bot":"casual","seed":s} for s in range(20)])
# Approved loss caps on the one level that has a wall.
for cap in(.05,.08,.10,.12,.15):
    b={"level":level("n2"),"rules":dict(F,ram_cap=cap)}
    for bot in FB+["count+"]: add(f"n2 障礙上限 {cap:.0%}|正常遊玩|公平 bot {C.NAME[bot].split()[0]}",[dict(b,bot=bot)])
    add(f"n2 障礙上限 {cap:.0%}|正常遊玩|一般玩家模型",[dict(b,bot="casual",seed=s) for s in range(100)])
print(len(J),"jobs",flush=True); r=run(J,n=N,chunk=8)
out={k:dict(cell([r[i] for i in v]),**({"why":[r[i]["why"]+f" {r[i]['distance']:.0f}m" for i in v][:3]} if k.startswith("n4 改") else {}),**({"end":[r[i]["end"] for i in v][:1]} if "障礙上限" in k and "bot" in k else {})) for k,v in W.items()}
json.dump(out,open(sys.argv[1],"w"),ensure_ascii=False,indent=0)
for k,v in out.items(): print(k,v)

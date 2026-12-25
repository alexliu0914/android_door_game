"""lab/levels/busy22.json: about 22 barrels and 16 gates on the road all the time, with enemies, for the
draw calls of a busy moment. One barrel in three breaks. python3 busy_level.py <folder of the prototype>"""
import json,sys
rows=[]
for k in range(18):
    a=12+9.8*k
    rows.append({"at":a,"barrels":[{"x":x,"w":1.7,"hp":(400*(k+1) if j==k%3 else 1e6),"reward":r,"amount":5 if r=="count" else .5} for j,(x,r) in enumerate(((-3.1,"count"),(0,"weapon"),(3.1,"atk")))]})
for k in range(22):
    rows.append({"at":15+7.5*k,"gates":[{"from":-4.5,"to":0,"effect":"count","start":-5,"top":20,"steps":26,"damage":9000},{"from":0,"to":4.5,"effect":"count","start":3}]})
for k in range(16):
    rows.append({"at":40+8*k,"enemies":{"n":30,"x":[-3.6,3.6],"depth":6,"hp":300}})
json.dump({"id":"busy22","name":"busy22","length":160,"goal":{"type":"reach"},"start":{"soldiers":300,"tier":2},"rows":rows},open(sys.argv[1]+"/lab/levels/busy22.json","w"),indent=1)

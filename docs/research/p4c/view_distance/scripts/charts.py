"""python3 charts.py <w_ahead folder> <output folder> : the two pictures of the study."""
import csv,sys,json
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.font_manager import FontProperties,fontManager
from PIL import Image
S,OUT=sys.argv[1:3]
F='/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'; fontManager.addfont(F)
plt.rcParams.update({'font.family':FontProperties(fname=F).get_name(),'axes.unicode_minus':False,'font.size':12,'text.color':'#191919','axes.labelcolor':'#666666','xtick.color':'#666666','ytick.color':'#191919'})
BLUE,ORANGE,AQUA,GRAY='#257de0','#f47230','#00b894','#666666'
CAP={'木桶':32,'門':24,'地刺':8,'敵人':600}
E={'barrels':'木桶','gates':'門','spikes':'地刺','enemies':'敵人'}
def sched():
    o={40:{},60:{}}
    for r in csv.DictReader(open(S+'/data/random_schedule_peaks.csv')):
        a=int(r['ahead'])
        if a in o:
            for k,n in(('barrel','木桶'),('gate','門'),('spike','地刺')): o[a][n]=max(o[a].get(n,0),int(r[k+'_objects']))
    return o
def real():
    o={40:{},60:{}}
    for r in csv.DictReader(open(S+'/data/random_runs_peaks.csv')):
        a=int(r['ahead'])
        if a in o:
            for k,n in E.items(): o[a][n]=max(o[a].get(n,0),int(r[k]))
    return o
def fixed():
    o={40:{},60:{}}
    for r in csv.DictReader(open(S+'/data/validator_vs_runs.csv')):
        a=int(r['ahead'])
        if a in o: o[a][E[r['kind']]]=max(o[a].get(E[r['kind']],0),int(r['rule']))
    return o
fig,ax=plt.subplots(1,3,figsize=(14,5.8),sharex=True,sharey=True)
kinds=list(CAP)
for x,(title,d) in zip(ax,[('隨機模式：只看日程的最壞情況\n（種子 1–600，每排 5 桶／3 門，全部打不破）',sched()),('隨機模式：實際對局的最高值\n（種子 1–100 × 2 種 bot）',real()),('五個原型關卡：檢查公式算出的值\n（c1–c5 最高的一關；不殺敵時看最後一列）',fixed())]):
    for i,k in enumerate(kinds):
        for off,a,c in((-.19,40,BLUE),(.19,60,ORANGE)):
            v=d[a].get(k)
            if v is None:
                if a==40: x.text(3,i,'日程不含敵人',va='center',color=GRAY,fontsize=11)
                continue
            p=100*v/CAP[k]; x.barh(i+off,p,height=.34,color=c,label=f'{a} m 出現' if i==0 else None)
            x.text(p+2,i+off,f'{v}／{CAP[k]}',va='center',fontsize=11,zorder=5,bbox=dict(fc='white',ec='none',pad=1))
    if '公式' in title:
        t=max(int(r['total in level']) for r in csv.DictReader(open(S+'/data/validator_vs_runs.csv')) if r['kind']=='enemies')
        x.barh(4,100*t/600,height=.34,color='#666666'); x.text(100*t/600+2,4,f'{t}／600',va='center',fontsize=11,zorder=5,bbox=dict(fc='white',ec='none',pad=1))
    else: x.text(3,4,'不適用',va='center',color=GRAY,fontsize=11)
    x.axvline(100,color='#191919',lw=1.2,ls='--'); x.set_title(title,fontsize=12.5,loc='left'); x.set_xlim(0,185)
    for s in('top','right','left'): x.spines[s].set_visible(False)
    x.spines['bottom'].set_color('#cccccc'); x.tick_params(length=0); x.set_xlabel('佔目前容量的百分比（虛線＝滿）')
ax[0].set_yticks(range(5),['木桶','門','地刺','敵人（同時）','敵人（整關總數）']); ax[0].invert_yaxis()
fig.legend(*ax[0].get_legend_handles_labels(),loc='upper right',ncol=2,frameon=False)
fig.suptitle('同時存在的物件：五個原型關卡在 60 m 都沒有超過容量；隨機模式的木桶在 40 m 就已貼近上限',x=.012,ha='left',fontsize=16)
fig.tight_layout(rect=(0,0,1,.96)); fig.savefig(OUT+'/capacity.png',dpi=110,facecolor='white'); plt.close()

fig=plt.figure(figsize=(14,8.2)); g=fig.add_gridspec(1,2,width_ratios=(1.25,1))
x=fig.add_subplot(g[0]); R=[r for r in csv.DictReader(open(S+'/data/pixels.csv')) if r['height']=='2316' and r['safe_top']=='80']
for n,c,dy in(('1',BLUE,0.05),('100',ORANGE,0.0),('300',AQUA,-0.06)):
    q=[(int(r['metres']),float(r['digit_mm'])) for r in R if r['soldiers']==n]
    x.plot(*zip(*q),color=c,lw=2,marker='o',ms=8,mec='white',mew=1.5,label=f'{n} 名士兵')
    if n!='100':
        for z,v in q: x.text(z,v+(.07 if n=='1' else -.12),f'{v:.2f}',ha='center',fontsize=11)
x.axhline(1.6,color='#191919',ls='--',lw=1.2); x.text(61.5,1.63,'1.6 mm：本研究假設的字高（憑印象，35 cm 看約 16 分角）',ha='right',fontsize=11)
x.axhline(1.4,color='#666666',ls=':',lw=1.2); x.text(61.5,1.43,'1.4 mm：P4-C0 提案的「清楚」（30 cm 看約 16 分角）',ha='right',fontsize=11,color='#666666')
x.set_ylim(0,2); x.set_xlim(17,63); x.set_xticks([20,30,40,50,60]); x.set_xlabel('離軍團前排的距離（m）'); x.set_ylabel('0.5 m 高的數字在 6.6 吋手機上的高度（mm）')
x.grid(axis='y',color='#eeeeee'); x.set_axisbelow(True); x.legend(frameon=False,loc='upper right',bbox_to_anchor=(1,.70))
for s in('top','right'): x.spines[s].set_visible(False)
x.set_title('1080×2316，HUD 330 px，正式相機',loc='left',fontsize=12.5)
y=fig.add_subplot(g[1]); im=Image.open(S+'/shots/c3_60m_at93.png').convert('RGB').crop((330,470,750,1000)).resize((840,1060),Image.LANCZOS)
y.imshow(im); y.axis('off'); y.set_title('實際畫面放大 2 倍：第 3 關，軍團在 93 m，60 m 出現',loc='left',fontsize=12.5)
def note(t,xy,to): y.annotate(t,xy=xy,xytext=to,fontsize=11,color='#191919',ha='left',bbox=dict(boxstyle='round,pad=.3',fc='white',ec='none',alpha=.92),arrowprops=dict(arrowstyle='-',color='#191919'))
note('55 m 的門蓋住\n59 m 的桶與獎勵字',(260,170),(20,300))
note('17 m 的門與\n21 m 的桶：字剛好分開',(560,690),(450,520))
fig.suptitle('60 m 看得到「有一排」，但現在的字太小，也會被前一排門蓋住',x=.012,ha='left',fontsize=16)
fig.tight_layout(rect=(0,0,1,.97)); fig.savefig(OUT+'/readability.png',dpi=100,facecolor='white')

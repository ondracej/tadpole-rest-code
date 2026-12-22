# Methods:
# 1. Per-night still and swimming fractions (tracking-free analysis) from table4_allGroups.xlsx.
# 2. Nights with at least 2 h of both dark and the following light phase kept (21 of 26).
# 3. For each group, one line per night joins the dark value (left) to the following light value (right).
# 4. Solid line: higher in the dark; dashed: lower in the dark; dotted: equal. Below each group: nights higher in the dark / nights.
import sys, pandas as pd, matplotlib
matplotlib.use('Agg'); import matplotlib.pyplot as plt
plt.rcParams.update({'font.family':['Arial','Liberation Sans','DejaVu Sans'],'font.size':7,'axes.spines.top':False,'axes.spines.right':False,
                     'pdf.fonttype':42,'svg.fonttype':'none','xtick.direction':'out','ytick.direction':'out'})
T=pd.read_excel(sys.argv[1]); T=T[(T.darkHours>=2)&(T.lightHours>=2)]
G=['10-A','10-B','10-C','6-A','5-A','5-B','5-C']
col={'10-A':(0.62,0.79,0.88),'10-B':(0.26,0.57,0.78),'10-C':(0.03,0.27,0.58),'6-A':(0.17,0.60,0.17),
     '5-A':(0.99,0.68,0.42),'5-B':(0.90,0.33,0.05),'5-C':(0.55,0.14,0.00)}
fig,axs=plt.subplots(1,2,figsize=(462/72,170/72),constrained_layout=True)
for ax,(d,l,lab,let) in zip(axs,[('swimDarkPct','swimLightPct','Swimming (% of animals)','A'),
                                 ('stillDarkPct','stillLightPct','Still (% of animals)','B')]):
    cnt=[]
    for i,g in enumerate(G):
        S=T[T.group==g]
        for _,r in S.iterrows():
            ls='-' if r[d]>r[l] else ('--' if r[d]<r[l] else ':')
            ax.plot([i-0.17,i+0.17],[r[d],r[l]],ls,color=col[g],lw=1,marker='o',ms=3,mfc=col[g],mec=col[g])
        cnt.append(f'{g}\n{(S[d]>S[l]).sum()}/{len(S)}')
    ax.set_xticks(range(len(G))); ax.set_xticklabels(cnt,fontsize=6.5); ax.set_xlim(-0.6,len(G)-0.4)
    ax.set_ylim(0,80); ax.set_ylabel(lab)
    ax.text(-0.11,1.02,let,transform=ax.transAxes,fontweight='bold',fontsize=9)
    ax.text(0.0,1.02,'each night: dark (left) → following light (right)',transform=ax.transAxes,fontsize=7,color=(0.35,0.35,0.35))
    ax.tick_params(axis='x',length=0,pad=2)
fig.savefig(sys.argv[2] if len(sys.argv)>2 else 'FigS_swim_dark_light.pdf'); print(len(T))

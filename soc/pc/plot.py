"""Each input file is one run. Do not pool different seeds or configurations."""
import argparse
import csv
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt


def plot(files,out,source='uart'):
    out.mkdir(parents=True,exist_ok=True)
    groups=[]
    for file in files:
        with file.open(encoding='utf-8-sig') as f:
            rows=list(csv.DictReader(f))
        if not rows or any(r['source']!=source for r in rows):
            raise ValueError(f'empty or mismatched data source: {file}')
        if any(r['reason']!='COMPLETE' or int(r['valid'])!=int(r['requested']) for r in rows):
            raise ValueError(f'incomplete run: inspect raw counts in {file}')
        if len({tuple(r[k] for k in ('code','lw','hw','scale','seed','pl_hz')) for r in rows})!=1:
            raise ValueError('split configurations into separate CSV files')
        a=rows[0]
        label=f"{a['code']} {int(a['pl_hz'])/1e6:g} MHz LW{a['lw']}/HW{a['hw']} α={a['scale']} ({file.stem})"
        groups.append((label,sorted(rows,key=lambda r:float(r['db']))))
    charts={'ber':('Coded BER',['pre_ber','post_ber']),'bler':('BLER',['pre_bler','post_bler']),
            'mean':('Mean cycles',['avg_cycles']),'max':('Maximum cycles',['max_cycles']),
            'core':('Core Mbit/s',['core_mbps','historical_mbps']),
            'system':('End-to-end Mbit/s',['system_mbps']),'saturation':('Clipped fraction',['clip_rate'])}
    for key,(ylabel,metrics) in charts.items():
        fig,ax=plt.subplots(figsize=(9,5.5),layout='constrained')
        for i,(label,rows) in enumerate(groups):
            x=[float(r['db']) for r in rows]
            for j,metric in enumerate(metrics):
                y=[float(r[metric]) for r in rows]
                color=f'C{i%10}'
                if key in ('ber','bler'):
                    denom='cw_bits' if key=='ber' else 'valid'
                    zeros=[(a,1/int(r[denom])) for a,b,r in zip(x,y,rows) if b==0]
                    if zeros:
                        ax.scatter(*zip(*zeros),marker='v',facecolors='none',edgecolors=color)
                    y=[v or float('nan') for v in y]
                    ax.set_yscale('log')
                ax.plot(x,y,'o--' if j==0 and len(metrics)>1 else 's-',color=color,
                        label=f'{label} {metric}' if len(metrics)>1 else label)
        if key in ('ber','bler'):
            ax.set_title('Open triangles: 0 events observed, shown at 1 / sample count')
        if source!='uart':
            fig.suptitle('SIMULATION ONLY • synthetic timer • no board measurements')
        ax.set(xlabel='Eb/N0 (dB)',ylabel=ylabel)
        ax.grid(True,which='both',alpha=.25)
        ax.legend(fontsize=8)
        fig.savefig(out/(key+'.png'),dpi=150)
        plt.close(fig)


if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('files',nargs='+',type=Path)
    ap.add_argument('--out',type=Path,required=True)
    a=ap.parse_args()
    plot(a.files,a.out)

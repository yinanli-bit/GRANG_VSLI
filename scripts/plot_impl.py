"""Optional static figure from the independent OOC clock scan (matplotlib)."""

import json

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

from run_sim import ROOT


def main():
    results = json.loads((ROOT/'reports/v1_impl/summary.json').read_text())
    scan = sorted([row for row in results if row['kind']=='OOC' and row['synthesis_clock_constrained']
                   and 8 <= row['period_ns'] <= 10],key=lambda row:row['period_ns'])
    figure,axes = plt.subplots(1,2,figsize=(10,4),constrained_layout=True)
    for ax,metric,title in zip(axes,['wns_ns','whs_ns'],['Setup','Hold']):
        for row in scan:
            ax.scatter(row['period_ns'],row[metric],s=55,color='#18824d' if row[metric]>=0 else '#b53c35')
            ax.annotate(f"{row[metric]:.3f}",(row['period_ns'],row[metric]),xytext=(0,9),
                        textcoords='offset points',ha='center')
        ax.axhline(0,color='#555555',linewidth=1,linestyle='--')
        ax.set_xticks([8,9,9.5,10])
        ax.set_xlim(7.8,10.2)
        ax.set_ylim((-0.9,0.5) if metric=='wns_ns' else (-0.02,0.21))
        ax.set_xlabel('Target period (ns)')
        ax.set_ylabel('Worst slack (ns)')
        ax.set_title(title)
        ax.grid(alpha=0.2)
    figure.suptitle('V1 OOC clock scan: independent routed runs, internal register paths')
    figure.savefig(ROOT/'reports/v1_impl/clock_scan.png',dpi=160)
    plt.close(figure)


if __name__=='__main__':
    main()

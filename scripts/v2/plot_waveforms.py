"""Plot recorded XSim control traces, not reconstructed/ideal waveforms."""
import csv
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

ROOT=Path(__file__).resolve().parents[2]


def rows(path):
    with path.open(newline='') as stream: return list(csv.DictReader(stream))


def main():
    target=ROOT/'reports/v2/waveforms';target.mkdir(exist_ok=True)
    fig,axes=plt.subplots(2,1,figsize=(12,6),layout='constrained')
    for ax,stage,singles in zip(axes,['v2a','v2b'],[1,31]):
        data=rows(ROOT/'reports/v2'/stage/'simulation/core_01/core_trace.csv')
        # TB cycle=0 is the first active edge AFTER acceptance, i.e. clock 1.
        x=[int(row['cycle'])+1 for row in data]
        checked=[1 if row['check_zero']=='1' else singles if row['check_single']=='1' else
                 int(row['valid_lanes'],16).bit_count() if row['check_batch']=='1' else 0 for row in data]
        ax.step(x,checked,where='post',label='Candidates evaluated',color='#176b9b')
        ax.fill_between(x,0,33,where=[row['load']=='1' for row in data],step='post',alpha=.15,color='#e79b22',label='Window load')
        ax.set(title=stage.upper()+': exhaustive core trace',xlabel='Clock after accepted start',ylabel='Candidates / check')
        ax.grid(alpha=.2);ax.legend(loc='upper left');ax.set_ylim(0,36)
    fig.savefig(target/'core_schedule.png',dpi=160);plt.close(fig)
    data=rows(ROOT/'reports/v2/v2c/simulation/sorter_02/sorter_trace.csv')
    x=[int(row['cycle']) for row in data]
    fig,axes=plt.subplots(2,1,figsize=(8,5),layout='constrained')
    axes[0].imshow([[(int(row['valid_bits'])>>bit)&1 for row in data] for bit in range(6)],
                   aspect='auto',origin='lower',interpolation='nearest',cmap='Blues',extent=[-.5,5.5,-.5,5.5])
    axes[0].set(title='Bitonic valid token recorded by XSim',ylabel='Pipeline position',xticks=x,yticks=range(6))
    for signal,color in [('busy','#176b9b'),('done','#c24e34')]:
        axes[1].step(x,[int(row[signal]) for row in data],where='post',label=signal,color=color)
    axes[1].set(xlabel='Clocks after accepted start',ylabel='Control',xticks=x,yticks=[0,1],ylim=[-.1,1.2])
    axes[1].grid(alpha=.2);axes[1].legend()
    fig.savefig(target/'bitonic_pipeline.png',dpi=160);plt.close(fig)
    print('Saved XSim trace plots to',target)


if __name__=='__main__': main()

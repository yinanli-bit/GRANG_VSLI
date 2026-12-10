"""Read raw V2 reports, using the frozen V1 metric parser and V2 cycle data."""
import csv
import json
from pathlib import Path
import re
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from run_sim import ROOT
from summarize_impl import extract, table_value


def main():
    routed=[]; synthesis=[]; cycle_stats={}
    for stage in ['v2a','v2b','v2c']:
        simulation=ROOT/'reports/v2'/stage/'simulation'/('top_01' if stage=='v2b' else 'top_02')
        with (simulation/'frame_cycles.csv').open(newline='') as stream: frames=list(csv.DictReader(stream))
        cycles=sorted(int(row['cycles']) for row in frames)
        average=sum(cycles)/len(cycles)
        manifest=json.loads((ROOT/'tb/v2/vectors'/stage/'manifest.json').read_text())
        cycle_stats[stage]={'policy':manifest['policy'],'frames':len(frames),'expected_decode_failures':manifest['expected_decode_failures'],
                            'min':min(cycles),'max':max(cycles),'total':sum(cycles),'mean':average,
                            'p50':cycles[len(cycles)//2],'p95':cycles[len(cycles)*95//100]}
        for kind in ['ooc','board']:
            parent=ROOT/'reports/v2'/stage/kind
            for directory in sorted(parent.iterdir() if parent.exists() else []):
                if not (directory/'timing_status.txt').exists() or not (directory/'vivado.txt').exists(): continue
                row=extract(directory,kind=='board')
                overhead=3 if kind=='board' else 1
                period=row['period_ns']
                row.update(stage=stage,phase='routed',policy=manifest['policy'],
                    nominal_mean_decoder_latency_us=average*period/1000,nominal_max_decoder_latency_us=max(cycles)*period/1000,
                    mean_decoder_latency_us=average*period/1000 if row['timing_met'] else None,
                    max_decoder_latency_us=max(cycles)*period/1000 if row['timing_met'] else None,
                    nominal_information_throughput_mbps=21000/(period*(average+overhead)),
                    information_throughput_mbps=21000/(period*(average+overhead)) if row['timing_met'] else None,
                    source_report_directory=directory.relative_to(ROOT).as_posix(),hardware_verified=False)
                routed.append(row)
                if kind=='ooc':
                    timing=(directory/'timing_synth.rpt').read_text()
                    match=re.search(r'^\s*(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+\s+(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+\s+',timing,re.M)
                    # Vivado marks the pre-implementation estimate "Slice LUTs*".
                    util=(directory/'utilization_synth.rpt').read_text().replace('Slice LUTs*','Slice LUTs')
                    wns,tns,whs,ths=map(float,match.groups())
                    synthesis.append({'stage':stage,'experiment':directory.name,'phase':'synthesis','period_ns':period,
                        'lut':int(table_value(util,'Slice LUTs')),'ff':int(table_value(util,'Slice Registers')),
                        'bram36_equivalent':table_value(util,'Block RAM Tile'),'dsp':int(table_value(util,'DSPs')),
                        'wns_ns':wns,'tns_ns':tns,'whs_ns':whs,'ths_ns':ths})
    target=ROOT/'reports/v2'
    (target/'summary.json').write_text(json.dumps({'cycles':cycle_stats,'synthesis':synthesis,'routed':routed},indent=2)+'\n',encoding='utf-8')
    fields=['stage','experiment','phase','period_ns','lut','ff','bram36_equivalent','dsp','wns_ns','tns_ns','whs_ns','ths_ns','estimated_total_power_w','information_throughput_mbps','timing_met']
    with (target/'summary.csv').open('w',newline='') as stream:
        writer=csv.DictWriter(stream,fieldnames=fields,extrasaction='ignore');writer.writeheader();writer.writerows(synthesis+routed)
    for row in routed: print({name:row.get(name) for name in fields})


if __name__=='__main__': main()

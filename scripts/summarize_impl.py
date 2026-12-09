"""Derive performance tables from actual implementation reports and cycle CSVs."""

import csv
import json
import re
from pathlib import Path

from run_sim import ROOT


def table_value(text, label):
    match = re.search(r'\|\s*'+re.escape(label)+r'\s*\|\s*([0-9.]+)', text)
    if not match:
        raise ValueError(f'missing report field {label}')
    return float(match[1])


def extract(directory, board=False):
    timing = (directory/'timing_summary.rpt').read_text()
    match = re.search(r'^\s*(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+\s+(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+\s+',timing,re.M)
    if not match:
        raise ValueError('missing setup/hold summary')
    wns,tns,whs,ths = map(float,match.groups())
    status = dict(line.split('=',1) for line in (directory/'timing_status.txt').read_text().splitlines())
    period = float(status['period_ns'])
    util = (directory/'utilization.rpt').read_text()
    power = (directory/'power.rpt').read_text()
    provenance = json.loads((directory/'provenance.json').read_text())
    log = (directory/'vivado.txt').read_text(encoding='utf-8')
    guided = board or ('# add_files -fileset constrs_1' in log)
    with (ROOT/'reports/v1/tb_orbgrand/frame_cycles.csv').open() as stream:
        frames = list(csv.DictReader(stream))
    avg = sum(int(row['cycles']) for row in frames)/len(frames)
    overhead = 3 if board else 1
    route = (directory/'route_status.rpt').read_text()
    errors = int(re.search(r'# of nets with routing errors[. ]*:\s*(\d+)',route)[1])
    return {'experiment':directory.name,'kind':'board_ila' if board else 'OOC',
            'period_ns':period,'frequency_mhz':1000/period,'synthesis_clock_constrained':guided,
            'lut':int(table_value(util,'Slice LUTs')),'ff':int(table_value(util,'Slice Registers')),
            'bram36_equivalent':table_value(util,'Block RAM Tile'),'dsp':int(table_value(util,'DSPs')),
            'wns_ns':wns,'tns_ns':tns,'whs_ns':whs,'ths_ns':ths,
            'timing_met':wns>=0 and whs>=0 and errors==0,'routing_errors':errors,
            'setup_start':status['setup_start'],'setup_end':status['setup_end'],
            'hold_start':status['hold_start'],'hold_end':status['hold_end'],
            'same_placement_setup_estimate_mhz':1000/(period-wns),
            'mean_decoder_latency_us':avg*period/1000,
            'max_decoder_latency_us':max(int(row['cycles']) for row in frames)*period/1000,
            'schedule_overhead_cycles':overhead,
            'nominal_information_throughput_mbps':21000/(period*(avg+overhead)),
            'information_throughput_mbps':21000/(period*(avg+overhead)) if wns>=0 and whs>=0 and errors==0 else None,
            'estimated_total_power_w':table_value(power,'Total On-Chip Power (W)'),
            'estimated_dynamic_power_w':table_value(power,'Dynamic (W)'),
            'estimated_static_power_w':table_value(power,'Device Static (W)'),
            'power_activity':'Vivado vectorless defaults; no SAIF or measured board power',
            'source_sha256':provenance['source_sha256']}


def main():
    results = []
    for parent,board in [(ROOT/'reports/v1_impl',False),(ROOT/'reports/board/implementation',True)]:
        for directory in sorted(parent.iterdir() if parent.exists() else []):
            if (directory/'timing_status.txt').exists() and (directory/'power.rpt').exists():
                results.append(extract(directory,board))
    target = ROOT/'reports/v1_impl'
    (target/'summary.json').write_text(json.dumps(results,indent=2)+'\n')
    fields = ['experiment','kind','period_ns','frequency_mhz','synthesis_clock_constrained','lut','ff','bram36_equivalent','dsp',
              'wns_ns','tns_ns','whs_ns','ths_ns','timing_met','estimated_total_power_w','information_throughput_mbps']
    with (target/'summary.csv').open('w',newline='') as stream:
        writer = csv.DictWriter(stream,fieldnames=fields,extrasaction='ignore')
        writer.writeheader()
        writer.writerows(results)
    for result in results:
        print({key:result[key] for key in fields})


if __name__ == '__main__':
    main()

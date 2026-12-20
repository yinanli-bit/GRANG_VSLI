"""Read the two clock profiles. Never rebuild or connect to the target."""
import csv
from hashlib import sha256
import json
from pathlib import Path
import re

from check_freeze import audit, root

report = root/'reports'
output = report/'soc/sim_100mhz'


def regression():
    def rows(path):
        with path.open() as f:
            return list(csv.DictReader(f))

    old = rows(report/'soc/sim/frames.csv')
    assert old == rows(report/'general/l8/simulation/split_100mhz/bist.csv') == rows(output/'frames.csv')
    cycles = [int(r['cycles']) for r in old]
    assert cycles == [int(r['cycles']) for r in rows(report/'general/l8/simulation/split_bist/bist.csv')]
    assert (len(old),max(cycles),sum(cycles),sum(int(r['failed']) for r in old)) == (877,730,67347,359)
    print('PASS AXI 50 / AXI 100 / BIST 100 identical 877 (frame, cycles, failed, codeword), BIST 50 cycles match')
    signatures=[]
    for mhz in (50,100):
        log=(output/f'cosim_{mhz}.txt').read_text()
        assert 'PASS ARM ELF + RTL vs Python: 121 valid' in log
        signatures.append(re.search(r'SHA256 ([0-9a-f]{64})',log)[1])
    assert signatures[0]==signatures[1]
    print('PASS same ARM co-simulation inputs/outputs and cycles',signatures[0])


def ps_settings(directory):
    return {k:v for k,_,_,v in (line.split(maxsplit=3) for line in
            (directory/'ps7.txt').read_text().splitlines() if line.startswith('CONFIG.PCW_') and len(line.split())>=4)}


def design(kind,mhz):
    bist=kind=='split'
    name=f'{kind}_{mhz}mhz' if bist or mhz==100 else kind
    sub=Path('general/l8/board' if bist else 'soc')/name
    d,b=report/sub, root/'build'/sub
    if mhz==100:
        project=(b/('general.xpr' if bist else 'soc.xpr')).read_text()
        for f in (root/'build/l8_frozen/rtl.f').read_text().splitlines():
            assert 'l8_frozen/'+Path(f).name in project
        if bist:
            for mem in ('payload.mem','control.mem'):
                assert (b/mem).read_bytes()==(root/'tb/general/vectors'/mem).read_bytes()
            hashes=json.loads((d/'ready.json').read_text())['artifact_sha256']
            assert 'create_clock -period 20.000' in (b/'ax7020.xdc').read_text()
        else:
            original=ps_settings(report/'soc'/kind)
            new=ps_settings(d)
            changed={k.split('PCW_')[1] for k in set(original)|set(new) if original.get(k)!=new.get(k)}
            assert changed=={'ACT_FPGA0_PERIPHERAL_FREQMHZ','CLK0_FREQ','FCLK0_PERIPHERAL_DIVISOR1',
                             'FPGA0_PERIPHERAL_FREQMHZ','M_AXI_GP0_FREQMHZ'},changed
            manifest=json.loads((b/'manifest.json').read_text())
            assert manifest['pl_hz']==100000000
            hashes=manifest['sha256']
            assert hashes['ps7_init.tcl']!=sha256((root/'build/soc'/kind/'ps7_init.tcl').read_bytes()).hexdigest()
        for path,digest in hashes.items():
            assert sha256((b/path).read_bytes()).hexdigest()==digest
        if kind!='plain':
            ltx=json.loads((b/('general.ltx' if bist else 'soc.ltx')).read_text())
            hub=next(c for c in ltx['ltx_root']['ltx_data'][0]['debug_cores'] if c['name']=='dbg_hub')
            assert int(hub['clk_input_freq_hz'])==100000000
    timing=(d/'timing_summary.rpt').read_text()
    line=re.search(r'WNS\(ns\).*\n.*\n(.*)',timing)[1].split()
    wns,tns,whs,ths=map(float,line[:2]+line[4:6])
    assert min(wns,whs)>=0 and tns==ths==0
    check=(d/'check_timing.rpt').read_text()
    assert 'unconstrained_internal_endpoints (0)' in check and 'no_clock (0)' in check
    assert re.search(r'nets with routing errors[. ]*:\s*0\s*:',(d/'route_status.rpt').read_text())
    assert '| Error' not in (d/'drc.rpt').read_text()
    hier=(d/'utilization_hierarchical.rpt').read_text()
    lut,_,ram,srl,ff,r36,r18,dsp=map(int,next(l for l in hier.splitlines() if '(top)' in l).split('|')[-9:-1])
    power=re.search(r'Total On-Chip Power \(W\)\s*\|\s*([\d.]+)',(d/'power.rpt').read_text())[1]
    return [name,mhz,lut,ff,ram,srl,r36+r18/2,dsp,wns,tns,whs,ths,power]


if __name__=='__main__':
    audit()
    regression()
    results=[design(kind,f) for kind in ('split','plain','ila') for f in (50,100)]
    with (output/'comparison.csv').open('w',newline='') as stream:
        writer=csv.writer(stream,lineterminator='\n')
        writer.writerow('name,mhz,lut,ff,lutram,srl,bram36,dsp,wns_ns,tns_ns,whs_ns,ths_ns,power_w'.split(','))
        writer.writerows(results)
    print('PASS implementation checks, artifact hashes and clock metadata. Hardware not programmed.')

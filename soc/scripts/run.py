"""Build in separate directories. No JTAG operations."""
import argparse
import csv
from hashlib import sha256
import json
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]/'scripts'))
from run_sim import ROOT, run, vivado_bin
from general.frozen import export

soc = ROOT/'soc'
args = argparse.ArgumentParser()
args.add_argument('target', choices=['sim','plain','ila'])
args.add_argument('--mhz', type=int, choices=(50,100), default=100)
opt = args.parse_args()
target = opt.target
name = f'{target}_{opt.mhz}mhz'
work = ROOT/'build/soc'/name
report = ROOT/'reports/soc'/name
listing = export()
if (work/'soc.xpr').exists():
    args.error(f'project already exists: {work}')
for d in work, report:
    d.mkdir(exist_ok=True, parents=True)


def invoke(tool, *params):
    return run([vivado_bin()/(tool+'.bat'), *params], work, report/(tool+'.txt'))


if target == 'sim':
    files = [ROOT/p for p in listing.read_text().splitlines()]
    for name in ['program.mem']:
        shutil.copyfile(ROOT/'tb/general/vectors'/name, work/name)
    with (ROOT/'reports/general/l8/simulation/final_top/frames.csv').open() as f:
        cycles = [int(row['cycles']) for row in csv.DictReader(f)]
    (work/'cycles.mem').write_text(''.join(f'{c:04x}\n' for c in cycles))
    invoke('xvlog','-sv','-i',ROOT,'-d',f'PL_MHZ={opt.mhz}',*files,soc/'rtl/orb_regs.sv',soc/'rtl/orb_axi.v',soc/'tb/tb_axi.sv')
    invoke('xelab','--debug','typical','--mt','off','work.tb_axi','-s','tb_axi')
    (work/'sim.tcl').write_text('log_wave /tb_axi/key_n /tb_axi/dut/regs/pending\n'
                                'run 119 ms\nlog_wave /tb_axi/dut/regs/*\nrun all\nquit\n')
    output = invoke('xsim','tb_axi','-tclbatch','sim.tcl')
    if 'PASS tb_axi' not in output or 'Fatal:' in output:
        raise RuntimeError('AXI simulation failed')
    shutil.copyfile(work/'frames.csv', report/'frames.csv')
else:
    output = invoke('vivado','-mode','batch','-nojournal','-source',soc/'scripts/build.tcl','-tclargs',target,opt.mhz)
    if 'PASS hardware export' not in output:
        raise RuntimeError('Vivado build incomplete')
    files = ['soc.bit','soc.xsa','routed.dcp'] + (['soc.ltx'] if target=='ila' else [])
    hashes = {f:sha256((work/f).read_bytes()).hexdigest() for f in files}
    (report/'artifacts.json').write_text(json.dumps(hashes,indent=2)+'\n')

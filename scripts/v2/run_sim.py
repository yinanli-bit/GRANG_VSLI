"""V2 XSim runs with immutable, per-stage experiment directories."""
import argparse
import os
import shutil
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from run_sim import ROOT, run, vivado_bin


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--stage',required=True,choices=['v2a','v2b','v2c'])
    parser.add_argument('--tb',required=True)
    parser.add_argument('--filelist',type=Path,required=True)
    parser.add_argument('--vectors',type=Path,required=True)
    parser.add_argument('--name',required=True)
    args=parser.parse_args()
    build=ROOT/'build/v2'/args.stage/'simulation'/args.name
    report=ROOT/'reports/v2'/args.stage/'simulation'/args.name
    if build.exists() or report.exists(): parser.error('choose a new experiment name')
    build.mkdir(parents=True); report.mkdir(parents=True)
    sources=[ROOT/line for line in args.filelist.read_text().splitlines() if line]
    if args.tb=='tb_board_v2':
        sources += [ROOT/line for line in (ROOT/'board/rtl.f').read_text().splitlines() if line]
        shutil.copyfile(args.vectors/'frames.mem',build/'frames.mem')
    binary=vivado_bin(); suffix='.bat' if os.name=='nt' else ''
    run([binary/('xvlog'+suffix),'-sv','-i',ROOT,*sources,ROOT/'tb/v2'/(args.tb+'.sv')],build,report/'compile.txt')
    run([binary/('xelab'+suffix),'--debug','typical','--mt','off','work.'+args.tb,'-s',args.tb],build,report/'elaborate.txt')
    # Small control/data waves are logged without the large TB reference arrays.
    tcl=build/'simulate.tcl'
    scope=('windows/* /'+args.tb+'/array/* /'+args.tb+'/encoder/*') if args.tb=='tb_abbas_array' else 'dut/*'
    tcl.write_text('log_wave -r /'+args.tb+'/'+scope+'\nrun all\nquit\n',encoding='ascii')
    plusargs=['-testplusarg','ALL_SINGLES'] if args.stage!='v2a' else []
    if args.tb=='tb_abbas_scheduler':
        plusargs += ['-testplusarg','SCHEDULE_STEPS='+str(len((args.vectors/'schedule.mem').read_text().splitlines()))]
    output=run([binary/('xsim'+suffix),args.tb,'-testplusarg','VECTORS='+args.vectors.resolve().as_posix(),*plusargs,'-tclbatch',tcl.as_posix()],build,report/'simulate.txt')
    if 'PASS '+args.tb not in output or 'Fatal:' in output: raise RuntimeError('self-check failed')
    for path in build.glob('*.csv'):
        (report/path.name).write_bytes(path.read_bytes())


if __name__=='__main__': main()

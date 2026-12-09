"""Board/ROM regressions in new directories; never overwrite V1 test reports."""

import argparse
import os
import shutil
from pathlib import Path

from run_sim import ROOT, run, vivado_bin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--tb', choices=['tb_ax7020','tb_bist_faults'], default='tb_ax7020')
    parser.add_argument('--name', help='unique experiment name')
    parser.add_argument('--vivado-bin')
    parser.add_argument('--rtl-filelist',type=Path,default=ROOT/'scripts/rtl.f')
    args = parser.parse_args()
    name = args.name or args.tb
    build = ROOT/'build/board_sim'/name
    report = ROOT/'reports/board/simulation'/name
    if build.exists() or report.exists():
        parser.error('experiment exists; choose a new --name')
    build.mkdir(parents=True)
    report.mkdir(parents=True)
    shutil.copyfile(ROOT/'board/vectors/frames.mem', build/'frames.mem')
    sources = [ROOT/line for listing in [args.rtl_filelist.resolve(),ROOT/'board/rtl.f']
               for line in listing.read_text().splitlines() if line]
    binary = vivado_bin(args.vivado_bin)
    suffix = '.bat' if os.name == 'nt' else ''
    run([binary/('xvlog'+suffix),'-sv',*sources, ROOT/'board'/(args.tb+'.sv')],build,report/'compile.txt')
    run([binary/('xelab'+suffix),'--debug','typical','--mt','off','work.'+args.tb,'-s',args.tb],build,report/'elaborate.txt')
    # The fault fixture has a different hierarchy, so just run to $finish there.
    options = ['-R'] if args.tb == 'tb_bist_faults' else ['-tclbatch',(ROOT/'board/sim.tcl').as_posix()]
    output = run([binary/('xsim'+suffix),args.tb,*options],build,report/'simulate.txt')
    if 'PASS '+args.tb not in output or 'Fatal:' in output:
        raise RuntimeError('board test did not pass')
    if args.tb == 'tb_ax7020':
        shutil.copyfile(build/'board_cycles.csv',report/'board_cycles.csv')


if __name__ == '__main__':
    main()

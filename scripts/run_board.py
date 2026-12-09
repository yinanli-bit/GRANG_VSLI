"""Build a 50 MHz PL-only AX7020 bitstream with routed timing/DRC gates."""

import argparse
import hashlib
import json
import os
from datetime import datetime
from pathlib import Path

from run_sim import ROOT, run, vivado_bin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--name', default=None)
    parser.add_argument('--vivado-bin')
    parser.add_argument('--from-project',type=Path,help='copy a matching prior synthesis project to a new experiment')
    parser.add_argument('--rtl-filelist',type=Path,default=ROOT/'scripts/rtl.f')
    args = parser.parse_args()
    name = args.name or f'ax7020_50mhz_{datetime.now():%Y%m%d_%H%M%S}'
    if '/' in name or '\\' in name or name in ('.','..'):
        parser.error('name must be one directory name')
    build = ROOT/'build/board'/name
    report = ROOT/'reports/board/implementation'/name
    if build.exists() or report.exists():
        parser.error('experiment exists; choose a new --name')
    build.mkdir(parents=True)
    report.mkdir(parents=True)
    rtl_filelist = args.rtl_filelist.resolve()
    files = [ROOT/line for listing in [rtl_filelist,ROOT/'board/rtl.f']
             for line in listing.read_text().splitlines() if line]
    files += [ROOT/'board/ax7020.xdc',ROOT/'board/vectors/frames.mem',ROOT/'board/build.tcl']
    provenance = {'part':'xc7z020clg400-2','period_ns':20.0,'ila':True,'rtl_filelist':str(rtl_filelist),
                  'source_sha256':{p.relative_to(ROOT).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in files}}
    source_project = ''
    if args.from_project:
        source_project = args.from_project.resolve()
        previous = json.loads((ROOT/'reports/board/implementation'/source_project.parent.name/'provenance.json').read_text())
        for source,digest in provenance['source_sha256'].items():
            if source.endswith(('.sv','.xdc','.mem')) and previous['source_sha256'].get(source) != digest:
                raise RuntimeError(f'prior synthesis does not match source: {source}')
        provenance['copied_synthesis_project'] = str(source_project)
    (report/'provenance.json').write_text(json.dumps(provenance,indent=2)+'\n')
    binary = vivado_bin(args.vivado_bin)/('vivado.bat' if os.name == 'nt' else 'vivado')
    output = run([binary,'-mode','batch','-nojournal','-source',(ROOT/'board/build.tcl').as_posix(),'-tclargs',name,
                  source_project.as_posix() if source_project else 'fresh',rtl_filelist.as_posix()],build,report/'vivado.txt')
    if 'BOARD_BITSTREAM_READY period_ns=' not in output:
        raise RuntimeError('board build did not pass the bitstream gates')
    artifacts = {p.name:hashlib.sha256(p.read_bytes()).hexdigest()
                 for p in [build/'ax7020_bist.bit',build/'ax7020_bist.ltx',build/'routed.dcp']}
    ready = {'experiment':name,'period_ns':20.0,'implementation_gates_passed':True,
             'programmed':False,'hardware_verified':False,'artifact_sha256':artifacts}
    (report/'ready_to_program.json').write_text(json.dumps(ready,indent=2)+'\n')
    print('Ready to program:',build/'ax7020_bist.bit')


if __name__ == '__main__':
    main()

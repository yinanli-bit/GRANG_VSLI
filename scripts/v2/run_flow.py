"""Run one selected V2 architecture; never write to frozen V1 result trees."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from run_sim import ROOT, run, vivado_bin


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--stage',choices=['v2a','v2b','v2c'],required=True)
    parser.add_argument('--mode',choices=['ooc','board'],required=True)
    parser.add_argument('--period',type=float,choices=[10,20])
    parser.add_argument('--name',required=True)
    args=parser.parse_args()
    if args.mode=='ooc' and args.period is None: parser.error('OOC requires --period 10 or 20')
    period=20.0 if args.mode=='board' else args.period
    if Path(args.name).name!=args.name: parser.error('one directory name required')
    build=ROOT/'build/v2'/args.stage/args.mode/args.name
    reports=ROOT/'reports/v2'/args.stage/args.mode/args.name
    if build.exists() or reports.exists(): parser.error('choose a new experiment name')
    build.mkdir(parents=True);reports.mkdir(parents=True)
    listing=ROOT/'scripts/v2'/(args.stage+'.f')
    files=[ROOT/line for line in listing.read_text().splitlines() if line]
    script=ROOT/'scripts/v2'/('ooc.tcl' if args.mode=='ooc' else 'board_build.tcl')
    files += [script,ROOT/'scripts/implementation_reports.tcl']
    if args.mode=='board':
        files += [ROOT/line for line in (ROOT/'board/rtl.f').read_text().splitlines() if line]
        files += [ROOT/'board/ax7020.xdc',ROOT/'tb/v2/vectors'/args.stage/'frames.mem']
    provenance={'base_commit':'81a9a5f9d25c296834e1e2e2a0f4209dd026c9fc','stage':args.stage,
                'mode':args.mode,'period_ns':period,'part':'xc7z020clg400-2',
                'source_sha256':{p.relative_to(ROOT).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in files}}
    (reports/'provenance.json').write_text(json.dumps(provenance,indent=2)+'\n',encoding='utf-8')
    binary=vivado_bin()/('vivado.bat' if os.name=='nt' else 'vivado')
    output=run([binary,'-mode','batch','-nojournal','-source',script.as_posix(),'-tclargs',
                args.stage,args.name,str(period),listing.as_posix()],build,reports/'vivado.txt')
    marker='V2_OOC_COMPLETE' if args.mode=='ooc' else 'BOARD_BITSTREAM_READY'
    if marker not in output: raise RuntimeError('flow did not complete')
    if args.mode=='board':
        manifest=json.loads((ROOT/'tb/v2/vectors'/args.stage/'manifest.json').read_text())
        config={'stage':args.stage,'policy':manifest['policy'],'frames':manifest['frame_count'],
                'decode_failures':manifest['expected_decode_failures'],'failed':0,'timeouts':0,
                'programmed':False,'hardware_verified':False,'period_ns':20.0,
                'artifact_sha256':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in
                    [build/'ax7020_bist.bit',build/'ax7020_bist.ltx',build/'routed.dcp']}}
        (reports/'ready_to_program.json').write_text(json.dumps(config,indent=2)+'\n',encoding='utf-8')


if __name__=='__main__': main()

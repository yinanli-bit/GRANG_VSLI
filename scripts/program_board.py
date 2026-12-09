"""Discover JTAG, or program only a gated 50 MHz build and verify its ILA capture."""

import argparse
import hashlib
import json
import os
from datetime import datetime
from pathlib import Path

from check_hardware_capture import inspect_capture
from run_sim import ROOT, run, vivado_bin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--probe',action='store_true')
    parser.add_argument('--build',type=Path)
    parser.add_argument('--name')
    parser.add_argument('--vivado-bin')
    args = parser.parse_args()
    if not args.probe and args.build is None:
        parser.error('specify --probe or --build')
    build = args.build.resolve() if args.build else ROOT
    if not args.probe:
        gate = json.loads((ROOT/'reports/board/implementation'/build.name/'ready_to_program.json').read_text())
        if gate['period_ns'] != 20.0 or not gate['implementation_gates_passed']:
            raise RuntimeError('50 MHz implementation gates have not passed')
        for name, digest in gate['artifact_sha256'].items():
            if hashlib.sha256((build/name).read_bytes()).hexdigest() != digest:
                raise RuntimeError(f'build artifact changed after timing/DRC checks: {name}')
    name = args.name or f'jtag_{datetime.now():%Y%m%d_%H%M%S}'
    work = ROOT/'build/board_hardware'/name
    report = ROOT/'reports/board/hardware'/name
    work.mkdir(parents=True,exist_ok=False)
    report.mkdir(parents=True,exist_ok=False)
    binary = vivado_bin(args.vivado_bin)/('vivado.bat' if os.name == 'nt' else 'vivado')
    status = {'programmed':False,'hardware_verified':False,'build':str(build)}
    try:
        output = run([binary,'-mode','batch','-nojournal','-source',(ROOT/'board/program.tcl').as_posix(),
                      '-tclargs','probe' if args.probe else 'program',build.as_posix(),report.as_posix()],work,report/'vivado.txt')
        if args.probe:
            status['accessible'] = 'HARDWARE_ACCESSIBLE device=' in output
        else:
            status['programmed'] = 'PROGRAM_DEVICE_SUCCEEDED device=' in output
            status.update(inspect_capture(report/'hardware_capture.csv'))
    except (RuntimeError, AssertionError, ValueError, KeyError, OSError, StopIteration) as error:
        transcript = (report/'vivado.txt').read_text(encoding='utf-8')
        status['programmed'] = '\nPROGRAM_DEVICE_SUCCEEDED device=' in transcript
        reason = next((line for line in transcript.splitlines() if line.startswith('HARDWARE_BLOCKED')),str(error))
        status['blocked_reason'] = reason
        print(reason)
    (report/'status.json').write_text(json.dumps(status,indent=2)+'\n')
    print(json.dumps(status,indent=2))
    if 'blocked_reason' in status:
        raise SystemExit(2)


if __name__ == '__main__':
    main()

"""Prepare expected ILA counters for later human-authorized V2 board testing."""
import argparse
import csv
import hashlib
import json
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--build-report',type=Path,required=True)
    parser.add_argument('--cycles',type=Path,required=True)
    args=parser.parse_args()
    ready=json.loads((args.build_report/'ready_to_program.json').read_text())
    stage=ready['stage']
    manifest=json.loads((ROOT/'tb/v2/vectors'/stage/'manifest.json').read_text())
    with args.cycles.open(newline='') as stream: frames=list(csv.DictReader(stream))
    assert [int(row['frame']) for row in frames]==list(range(manifest['frame_count']))
    expected={'frame_index':len(frames)-1,'frames':len(frames),'passed':len(frames),'failed':0,
              'decode_failures':manifest['expected_decode_failures'],'timeouts':0,
              'last_cycles':int(frames[-1]['cycles']),
              'max_cycles':max(int(row['cycles']) for row in frames),
              'total_cycles':sum(int(row['cycles']) for row in frames)}
    target=args.build_report/'capture_expectations.json'
    if target.exists(): parser.error('capture configuration already exists')
    data={'stage':stage,'policy':manifest['policy'],'purpose':'Expected counters, NOT a hardware capture',
          'hardware_verified':False,'expected_terminal':expected,
          'simulated_cycles_csv':args.cycles.as_posix(),
          'simulated_cycles_sha256':hashlib.sha256(args.cycles.read_bytes()).hexdigest(),
          'rom_sha256':manifest['sha256']['frames.mem'],'artifact_sha256':ready['artifact_sha256']}
    target.write_text(json.dumps(data,indent=2)+'\n',encoding='utf-8')
    print(target,expected)


if __name__=='__main__': main()

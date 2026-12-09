"""Validate terminal BIST counters from an actual exported ILA CSV."""

import argparse
import csv
import json
from pathlib import Path


def inspect_capture(path):
    with path.open(encoding='utf-8-sig') as stream:
        rows = list(csv.reader(stream))
    header_index = next(i for i, row in enumerate(rows) if any('debug_counts' in cell for cell in row))
    header = rows[header_index]
    indices = {name: next(i for i, cell in enumerate(header) if name in cell)
               for name in ['debug_control','debug_counts','debug_cycles','debug_actual','debug_expected']}
    radix = rows[header_index+1]

    def number(text, fmt):
        text = text.strip().replace('_','')
        # Vivado CSV includes a radix row; do not silently guess decimal as hex.
        base = {'HEX':16,'BINARY':2,'UNSIGNED':10,'SIGNED':10,'OCTAL':8}[fmt.upper()]
        return int(text, base)

    terminal = []
    for row in rows[header_index+2:]:
        try:
            value = {name:number(row[index],radix[index]) for name,index in indices.items()}
        except (ValueError, IndexError):
            continue
        control = value['debug_control']
        if not (control >> 9) & 1:
            continue
        counts = value['debug_counts']
        frame_index, frames, passed, failed, decode_failed, timed_out = [(counts >> (i*9)) & 0x1ff for i in range(6)]
        cycles = value['debug_cycles']
        result = {'frame_index':frame_index,'frames':frames,'passed':passed,'failed':failed,
                  'decode_failures':decode_failed,'timeouts':timed_out,
                  'last_cycles':(cycles >> 16) & 0xffff,'max_cycles':(cycles >> 32) & 0xffff,
                  'total_cycles':cycles >> 48}
        if (frames,passed,failed,decode_failed,timed_out) != (299,299,0,138,0):
            raise AssertionError(f'hardware BIST did not pass: {result}')
        if not ((control >> 10) & 1) or ((control >> 11) & 1) or ((control >> 7) & 1):
            raise AssertionError('hardware terminal status indicates failure')
        if value['debug_actual'] != value['debug_expected']:
            raise AssertionError('last hardware result differs from expected word')
        terminal.append(result)
    if not terminal:
        raise AssertionError('capture contains no complete BIST result')
    return {'hardware_verified':True,'terminal_samples':len(terminal),'result':terminal[-1]}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('capture',type=Path)
    args = parser.parse_args()
    print(json.dumps(inspect_capture(args.capture),indent=2))


if __name__ == '__main__':
    main()

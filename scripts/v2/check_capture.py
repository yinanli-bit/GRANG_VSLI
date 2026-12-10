"""Check a real future V2 ILA CSV against its selected build configuration."""
import argparse
import csv
import json
from pathlib import Path


def inspect_capture(path,config):
    with path.open(encoding='utf-8-sig',newline='') as stream: rows=list(csv.reader(stream))
    row_index=next(i for i,row in enumerate(rows) if any('debug_counts' in cell for cell in row))
    header,radix=rows[row_index:row_index+2]
    names=['debug_control','debug_counts','debug_cycles','debug_actual','debug_expected']
    indices={name:next(i for i,cell in enumerate(header) if name in cell) for name in names}
    bases={'HEX':16,'BINARY':2,'UNSIGNED':10,'SIGNED':10,'OCTAL':8}
    matched=[]
    for row in rows[row_index+2:]:
        try:
            values={name:int(row[i].strip().replace('_',''),bases[radix[i].upper()]) for name,i in indices.items()}
        except (ValueError,IndexError):
            continue
        control=values['debug_control']
        if not (control>>9)&1: continue
        if not (control>>10)&1 or control&((1<<11)|(1<<7)):
            raise AssertionError('terminal hardware status reports a test failure')
        counts,cycles=values['debug_counts'],values['debug_cycles']
        result={name:(counts>>(9*i))&511 for i,name in enumerate(
            ['frame_index','frames','passed','failed','decode_failures','timeouts'])}
        result.update(last_cycles=(cycles>>16)&65535,max_cycles=(cycles>>32)&65535,total_cycles=cycles>>48)
        if result!=config['expected_terminal']:
            raise AssertionError(f'capture does not match {config["stage"]}: {result}')
        if values['debug_actual']!=values['debug_expected']:
            raise AssertionError('last decoded result differs from expected ROM word')
        matched.append(result)
    if not matched: raise AssertionError('capture has no completed BIST result')
    return {'stage':config['stage'],'hardware_verified':True,'terminal_samples':len(matched),'result':matched[-1]}


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('capture',type=Path)
    parser.add_argument('--config',type=Path,required=True)
    args=parser.parse_args()
    print(json.dumps(inspect_capture(args.capture,json.loads(args.config.read_text())),indent=2))


if __name__=='__main__': main()

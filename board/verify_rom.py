"""Re-decode the packed board ROM with the independent Python Golden Model."""

import json
from pathlib import Path

from model.orbgrand import decode


def main():
    root = Path(__file__).resolve().parents[1]
    rows = [int(line,16) for line in (root/'board/vectors/frames.mem').read_text().splitlines()]
    failed = 0
    for index,row in enumerate(rows):
        llrs = [(row >> (i*5)) & 31 for i in range(31)]
        llrs = [value-32 if value & 16 else value for value in llrs]
        result = decode(llrs)
        actual = result.codeword | (result.message << 31) | (int(result.failed) << 52)
        assert actual == row >> 155, f'ROM record {index} differs from Golden Model'
        failed += result.failed
    summary = {'frames':len(rows),'expected_decode_failures':failed,'result':'PASS',
               'verification':'Independent software decode of each unpacked ROM record'}
    assert len(rows) == 299 and failed == 138
    (root/'reports/board/rom_check.json').write_text(json.dumps(summary,indent=2)+'\n')
    print(json.dumps(summary,indent=2))


if __name__ == '__main__':
    main()

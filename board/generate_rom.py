"""Pack the unchanged V0 vectors into a synchronous FPGA ROM image."""

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    source = ROOT / 'tb/vectors'
    target = ROOT / 'board/vectors'
    target.mkdir(parents=True, exist_ok=True)
    llrs = [int(line, 16) for line in (source/'llrs.mem').read_text().splitlines()]
    expected = [int(line, 16) & ((1 << 53)-1) for line in (source/'expected.mem').read_text().splitlines()]
    assert len(llrs) == len(expected) == 299
    image = ''.join(f'{llr | (result << 155):052x}\n' for llr, result in zip(llrs, expected))
    (target/'frames.mem').write_text(image, encoding='ascii')
    metadata = {'frames': len(llrs), 'width_bits': 208,
                'layout': 'LLR[154:0], expected_word[185:155], expected_message[206:186], expected_decode_fail[207]',
                'expected_decode_failures': sum(result >> 52 for result in expected),
                'source_sha256': {name: hashlib.sha256((source/name).read_bytes()).hexdigest()
                                  for name in ['llrs.mem','expected.mem','manifest.json']},
                'rom_sha256': hashlib.sha256((target/'frames.mem').read_bytes()).hexdigest()}
    (target/'manifest.json').write_text(json.dumps(metadata, indent=2)+'\n')
    print(json.dumps(metadata, indent=2))


if __name__ == '__main__':
    main()

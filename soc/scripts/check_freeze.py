"""Audit the board build snapshot separately from the existing checkout."""
from pathlib import Path
from subprocess import check_output
import csv
import hashlib
import json
import sys

root = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(root/'scripts'))
from general.frozen import BASE as base, export

before = '9f7d6a28e43305a327df83369c176d52f114d725'
tag = 'v3-general-l8-freeze'
board = root/'build/general/l8/board/split_50mhz'
reports = root/'reports/general/l8'


def git(*args):
    return check_output(['git', *args], cwd=root)


def audit():
    target = git('rev-parse', tag+'^{}').decode().strip()
    print('Reference', base, 'tag', tag, target)
    print(git('diff', '--name-status', base, target).decode().strip())
    files = (root/'scripts/general/rtl.f').read_text().splitlines()
    assert len(files) == 5
    git('diff', '--exit-code', base, target, '--', *files)
    git('diff', '--exit-code', before, '--', *files, 'board/general/ax7020_general.sv',
        'tb/general/vectors', 'scripts/general/rtl.f', 'board/ax7020.xdc',
        'reports/general/l8/board/split_50mhz','reports/soc/ila','reports/soc/plain','reports/soc/sim')
    print('Pre-existing differences vs frozen Git blobs (unchanged since '+before+'):')
    print(git('diff','--name-status',base,before,'--',*files).decode().strip())
    listing = export().read_text().splitlines()
    for name,source in zip(files,listing,strict=True):
        data = (root/source).read_bytes()
        frozen = git('show', base+':'+name)
        assert data.replace(b'\r\n', b'\n') == frozen
        print(name,'snapshot',hashlib.sha256(data).hexdigest(),'checkout',hashlib.sha256((root/name).read_bytes()).hexdigest())
    ready = json.loads((reports/'board/split_50mhz/ready.json').read_text())
    for name, digest in ready['artifact_sha256'].items():
        assert hashlib.sha256((board/name).read_bytes()).hexdigest() == digest
        print(name, digest)
    for name in ['control.mem','payload.mem']:
        assert (board/name).read_bytes() == (root/'tb/general/vectors'/name).read_bytes()
    assert (board/'general.xpr').is_file() and (root/'scripts/general/board.tcl').is_file()
    sim = reports/'simulation'
    with (sim/'final_top/frames.csv').open() as f:
        rows = list(csv.DictReader(f))
    cycles = [int(row['cycles']) for row in rows]
    with (sim/'split_bist/bist.csv').open() as f:
        assert cycles == [int(row['cycles']) for row in csv.DictReader(f)]
    assert (len(rows),len({r['profile'] for r in rows}),sum(int(r['failed']) for r in rows),
            max(cycles),sum(cycles)) == (877,31,359,730,67347)
    line = next(x for x in (sim/'split_bist/simulate.txt').read_text(encoding='utf8').splitlines()
                if x.startswith('PASS tb_bist'))
    assert 'passed=877' in line and 'header_to_halt=72432' in line
    print(line)
    for v in ('plain','ila'):
        d = root/'build/soc'/v
        for name, digest in json.loads((d/'manifest.json').read_text())['sha256'].items():
            assert hashlib.sha256((d/name).read_bytes()).hexdigest()==digest
    print('PASS frozen L8 snapshot, unchanged checkout since pre-upgrade commit, 50 MHz artifacts. No board access.')


if __name__ == '__main__':
    audit()

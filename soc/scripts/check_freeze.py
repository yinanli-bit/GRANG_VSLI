"""Read-only audit of the frozen sources, BIST inputs, artifacts and cycles."""
from pathlib import Path
from subprocess import check_output
import csv
import hashlib
import json

root = Path(__file__).resolve().parents[2]
base = 'a56d6cb8ecdce5b7484b49dc618cc9d637421a1d'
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
    git('diff', '--exit-code', base, '--', *files, 'board/general', 'tb/general',
        'reports/general', 'scripts/general', 'board/ax7020.xdc')
    for name in files:
        data = (root/name).read_bytes()
        frozen = git('show', base+':'+name)
        assert data.replace(b'\r\n', b'\n') == frozen
        print(name, 'git/LF', hashlib.sha256(frozen).hexdigest(), 'raw', hashlib.sha256(data).hexdigest())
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
    print('PASS frozen L8 and pure PL files. No board access.')


if __name__ == '__main__':
    audit()

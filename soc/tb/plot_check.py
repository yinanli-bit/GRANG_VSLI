"""Smoke test using the last instruction simulation, never physical capture data."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[2]))
from soc.pc.plot import plot

out=Path(Path('build/soc/cosim_100mhz/latest').read_text())
files=list(out.glob('*.csv'))
assert len(files)==2
plot(files,out/'plots','simulation')
assert len(list((out/'plots').glob('*.png')))==7
try:
    plot(files,out/'plots')
except ValueError as e:
    assert 'mismatched' in str(e)
else:
    raise AssertionError('mixed simulation and UART sources')
print('PASS simulation-only plotting: 7 charts, 2 configurations, UART source guard')

"""Verify paired handoffs, extract the PS init script and stage the freestanding ELF."""
import hashlib
import argparse
import json
from pathlib import Path
from subprocess import check_output
from zipfile import ZipFile

root=Path(__file__).resolve().parents[2]
build=root/'build/soc'
reports=root/'reports/soc'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def git(*args):
    return check_output(['git',*args],cwd=root).decode().strip()


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--mhz',type=int,choices=(50,100),default=100)
    mhz=parser.parse_args().mhz
    hz=mhz*1000000
    arm=build/f'arm_{mhz}mhz'
    assert int((arm/'pl_hz.txt').read_text())==hz
    elf=(arm/'orb.elf').read_bytes()
    assert elf[:5]==b'\x7fELF\x01' and elf[18:20]==b'\x28\x00'
    for variant in ('plain','ila'):
        label=f'{variant}_{mhz}mhz'
        path=build/label
        config=dict(l.split('=') for l in (reports/label/'clock_config.txt').read_text().splitlines())
        assert int(config.pop('DEBOUNCE'))==hz//50 and config.pop('C_EXT_RESET_HIGH')=='0'
        assert config['ps7/FCLK_CLK0']==str(hz) and set(config.values())=={str(hz)}
        expected=json.loads((reports/label/'artifacts.json').read_text())
        for name,digest in expected.items():
            assert sha((path/name).read_bytes())==digest,name
        with ZipFile(path/'soc.xsa') as z:
            assert sha(z.read('soc.bit'))==expected['soc.bit']
            init=z.read('ps7_init.tcl')
            assert b'proc ps7_init' in init and b'proc ps7_post_config' in init
            assert f'NAME="PCW_CLK0_FREQ" VALUE="{hz}"' in z.read('system.hwh').decode()
        if variant=='ila':
            ltx=(path/'soc.ltx').read_text()
            assert f'"clk_input_freq_hz": "{hz}"' in ltx
            assert all(f'orb_trace_bus[{i}]' in ltx for i in range(128))
        (path/'ps7_init.tcl').write_bytes(init)
        (path/'orb.elf').write_bytes(elf)
        expected.update({'orb.elf':sha(elf),'ps7_init.tcl':sha(init)})
        dirty=git('status','--porcelain','--','soc','rtl/general')
        rev='uncommitted' if dirty else git('log','-1','--format=%H','--','soc')
        manifest={'source_commit':rev,'variant':variant,'pl_hz':hz,'sha256':expected}
        (path/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
        print(variant,'XSA bit matches, PS init and ARM ELF staged.',rev)


if __name__=='__main__':
    main()

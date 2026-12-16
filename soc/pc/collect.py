"""Capture AX7020 UART. By default the user starts each job with KEY1."""
import argparse
import csv
import json
from pathlib import Path
import re
import time

root = Path(__file__).resolve().parents[2]
FIELDS = ("code,n,k,r,db,lw,hw,seed,rng_start,rng_end,scale,pl_hz,requested,attempted,valid,"
          "cw_bits,info_bits,pre_bits,post_bits,info_errors,pre_frames,post_frames,exhausted,undetected,"
          "nonzero,timeouts,io_errors,clips,min_cycles,max_cycles,total_cycles,ps_ticks,"
          "pre_ber,post_ber,info_ber,pre_bler,post_bler,clip_rate,exception_rate,avg_cycles,"
          "core_mbps,historical_mbps,system_mbps,reason").split(',')


def diagnostic(index):
    vec=root/'tb/general/vectors'
    profiles=json.loads((vec/'profiles.json').read_text())['profiles']
    p=next((x for x in profiles if x['first']<=index<x['first']+x['frames']),None)
    if not p or p['name'] not in ('ham7','bch31','crc64_all'):
        raise ValueError('choose a ham7, bch31 or crc64_all frame')
    words=[int(x,16) for x in (vec/'program.mem').read_text().splitlines()]
    w=[v for v in words if v>>385==2][index]
    q=[((w>>(5*i)&31)^16)-16 for i in range(p['n'])]
    cmd=['MODE MANUAL','CODE '+p['name'].split('_')[0].upper(),f"LW {p['lw']}",f"HW {p['hw']}",
         'LLR '+' '.join(map(str,q))]
    with (root/'reports/general/l8/simulation/final_top/frames.csv').open() as f:
        cycles=int(list(csv.DictReader(f))[index]['cycles'])
    return cmd,(w>>320 & ((1<<64)-1),w>>384 & 1,cycles)


def verify_diag(line,expected):
    cw,fail,cycles=[re.search(key+r'=(\S+)',line)[1] for key in ('PL_CW','DECODE_FAIL','CYCLES')]
    actual=int(cw,16),int(fail),int(cycles)
    if actual!=expected:
        raise ValueError(f'PL {actual} vs golden {expected}')
    print('PASS diagnostic',actual)


def capture(port,cmds,base,auto,timeout,expected=None,source='uart'):
    base.parent.mkdir(parents=True,exist_ok=True)
    ready='READY. Press KEY1 to start.'
    raw=Path(str(base)+'.txt')
    data=Path(str(base)+'.csv')
    if data.exists():
        raise FileExistsError(data)
    with raw.open('x',encoding='utf8') as log:
        print('source',source,file=log)
        def send(s):
            print('>',s,file=log,flush=True)
            port.write((s+'\n').encode('ascii'))

        def lines():
            deadline=time.monotonic()+timeout
            partial=b''
            while time.monotonic()<deadline:
                try:
                    partial+=port.readline()
                except KeyboardInterrupt:
                    send('STOP')
                    continue
                if partial.endswith(b'\n'):
                    line=partial.decode('ascii').strip()
                    partial=b''
                    print(line,flush=True)
                    print(line,file=log,flush=True)
                    if line.startswith(('ERR','BUSY','Invalid')):
                        raise RuntimeError(line)
                    yield line
                    deadline=time.monotonic()+timeout
            raise TimeoutError('UART idle. Check COM, clocks, PS launch and KEY1.')

        port.reset_input_buffer()
        for s in cmds:
            send(s)
            for line in lines():
                if line==ready:
                    break
                if line=='RUNNING':
                    raise RuntimeError('KEY1 pressed during configuration')
        if auto:
            send('RUN')
        else:
            print('Waiting for KEY1')
        header=got=running=False
        stream=None
        try:
            for line in lines():
                if line=='RUNNING':
                    running=True
                if not running:
                    continue
                if line.startswith('FIELDS,'):
                    if line.split(',')[1:]!=FIELDS:
                        raise ValueError('firmware CSV schema mismatch')
                    header=True
                if line.startswith('DATA,'):
                    if not header or expected:
                        raise ValueError('unexpected DATA')
                    values=line.split(',')[1:]
                    row=dict(zip(FIELDS,values,strict=True))
                    n=int(row['valid'])
                    if (int(row['attempted'])!=n+int(row['timeouts'])+int(row['io_errors']) or
                        int(row['cw_bits'])!=n*int(row['n']) or int(row['info_bits'])!=n*int(row['k'])):
                        raise ValueError('inconsistent denominators')
                    if stream is None:
                        stream=data.open('x',newline='',encoding='utf8')
                        writer=csv.writer(stream)
                        writer.writerow(['source',*FIELDS])
                    writer.writerow([source,*values])
                    stream.flush()
                    header=False
                    got=True
                if expected and 'PL_CW=' in line:
                    verify_diag(line,expected)
                    got=True
                if line==ready:
                    if not got or header:
                        raise RuntimeError('missing result')
                    break
        finally:
            if stream:
                stream.close()


def main():
    import serial
    ap=argparse.ArgumentParser()
    ap.add_argument('port')
    ap.add_argument('output',type=Path,help='new file prefix without extension')
    ap.add_argument('--code',choices=['HAM7','BCH31','CRC64'],default='BCH31')
    ap.add_argument('--frames',type=int,default=10000)
    ap.add_argument('--seed',type=int,default=12345)
    ap.add_argument('--scale',type=float,default=0.125)
    ap.add_argument('--lw',type=int,default=40)
    ap.add_argument('--hw',type=int,default=8)
    ap.add_argument('--sweep',nargs=3,type=float,default=[0,6,1])
    ap.add_argument('--snr',type=float)
    ap.add_argument('--diag',type=int)
    ap.add_argument('--run',action='store_true',help='send RUN instead of waiting for KEY1')
    ap.add_argument('--timeout',type=float,default=1800)
    a=ap.parse_args()
    expect=None
    if a.diag is not None:
        cmds,expect=diagnostic(a.diag)
    else:
        cmds=['MODE BATCH','CODE '+a.code,f'LW {a.lw}',f'HW {a.hw}',f'FRAMES {a.frames}',
              f'SEED {a.seed}',f'SCALE {a.scale}',
              'SWEEP '+' '.join(map(str,a.sweep)) if a.snr is None else f'SNR {a.snr}']
    with serial.Serial(a.port,115200,timeout=0.3,write_timeout=3) as port:
        capture(port,cmds,a.output,a.run,a.timeout,expect)


if __name__=='__main__':
    main()

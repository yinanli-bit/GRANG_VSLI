"""Execute the linked Cortex-A9 ELF against Verilated AXI RTL. No wall-time measurements."""
from pathlib import Path
from ctypes import CDLL, c_uint32
from collections import deque
import argparse
import hashlib
import contextlib
import io
import math
import re
import sys
import tempfile

sys.path.insert(0, str(Path.cwd()))
sys.path.insert(0, 'build/soc/wslpy')
from elftools.elf.elffile import ELFFile
from unicorn import Uc, UC_ARCH_ARM, UC_MODE_ARM, UC_HOOK_MEM_READ, UC_HOOK_MEM_WRITE, UC_MEM_WRITE
from unicorn.arm_const import UC_ARM_REG_PC, UC_ARM_REG_CPSR, UC_CPU_ARM_CORTEX_A9
from model.bch import H_COLUMNS, encode
from model.general_vectors import CRC
from model.orbgrand import decode, ABBAS_SCHEDULE, quantize, hard_decision
from soc.pc.collect import capture, diagnostic
from soc.tb.channel import next32

parser=argparse.ArgumentParser()
parser.add_argument('--mhz',type=int,choices=(50,100),default=100)
mhz=parser.parse_args().mhz
work=Path('build/soc/cosim_100mhz')
firmware=Path('build/soc/arm_100mhz' if mhz==100 else 'build/soc/arm')/'orb.elf'
bus = CDLL(str(work/'bus.so'))
bus.get.restype = c_uint32
bus.init()
cpu = Uc(UC_ARCH_ARM,UC_MODE_ARM)
cpu.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_A9)
cpu.mem_map(0x100000,8<<20)
with firmware.open('rb') as stream:
    elf = ELFFile(stream)
    for seg in elf.iter_segments():
        if seg['p_type']=='PT_LOAD':
            cpu.mem_write(seg['p_vaddr'],seg.data())
    cpu.reg_write(UC_ARM_REG_PC,elf.header.e_entry)

AXI,UART,TIMER = 0x43c00000,0xe0001000,0xf8f00200
rx,tx = deque(),bytearray()
columns,records,inputs = [],[],[]
words = [0]*10
counter = headers = starts = 0
inject = False
verifying = False
stop_at = 0
prompt = b'READY. Press KEY1 to start.\r\n'


def mmio(uc,op,addr,size,value,user):
    global headers,starts,header,counter,inject,verifying,want,stop_at
    writing = op==UC_MEM_WRITE
    result = 0
    if AXI<=addr<AXI+0x1000:
        a=addr-AXI
        if writing:
            if a==16:
                header=value
                columns.clear()
                headers+=1
            if a==20:
                columns.append(value)
            if 64<=a<=100:
                words[(a-64)//4]=value
            if a==8 and value==8:
                starts+=1
                if inject:
                    bus.put(28,0)
                    inject=False
                else:
                    n=header&127
                    assert tuple(columns)=={7:(6,2,5,1,3,7,4),31:H_COLUMNS,64:CRC}[n]
                    v=sum(x<<(32*i) for i,x in enumerate(words))
                    q=[((v>>(5*i)&31)^16)-16 for i in range(n)]
                    inputs.append(q)
                    want=decode(q,ABBAS_SCHEDULE,lw_max=(header>>12)&63,hw_max=header>>18,
                                columns=tuple(columns),parity_bits=(header>>7)&31)
                    verifying=True
                    if starts==stop_at:
                        rx.extend(b'MODE MANUAL\nSTOP\n')
            bus.put(a,value)
        else:
            result=bus.get(a)
            if a==12 and result&4 and verifying:
                actual=bus.get(36)|(bus.get(40)<<32)
                assert (actual,bool(result&8))==(want.codeword,want.failed)
                records.append((actual,want.failed,bus.get(32)))
                verifying=False
    elif UART<=addr<UART+4096:
        if addr==UART+0x30:
            if writing:
                tx.append(value)
            else:
                result=rx.popleft()
        if addr==UART+0x2c:
            result=0 if rx else 2
            if not rx and tx.endswith(marker):
                uc.emu_stop()
    else:
        counter+=1  # synthetic timer for exercising firmware only
        result=counter if addr==TIMER else 0
    if not writing:
        uc.mem_write(addr,result.to_bytes(size,'little'))


for base in (AXI,UART,TIMER&~4095):
    cpu.mem_map(base,4096)
    cpu.hook_add(UC_HOOK_MEM_READ | UC_HOOK_MEM_WRITE,mmio,begin=base,end=base+4095)


def run(line='',end=prompt):
    global marker
    marker=end
    tx.clear()
    if line:
        rx.extend((line+'\n').encode())
    pc=cpu.reg_read(UC_ARM_REG_PC)
    thumb=(cpu.reg_read(UC_ARM_REG_CPSR)>>5)&1
    cpu.emu_start(pc|thumb,0,count=30000000)
    if not tx.endswith(end):
        raise AssertionError((line,hex(cpu.reg_read(UC_ARM_REG_PC)),tx[-350:]))
    return tx.decode()


def rows(text):
    entries=[s for s in text.splitlines() if s.startswith(('FIELDS,','DATA,'))]
    return [dict(zip(a.split(',')[1:],b.split(',')[1:],strict=True)) for a,b in zip(entries[::2],entries[1::2])]


def verify_counts(row,start):
    # Independently regenerate the BCH batch using only CSV parameters.
    state=int(row['rng_start'])
    var=31/(42*10**(float(row['db'])/10))
    clips=pre=post=info=pre_frames=post_frames=exhausted=undetected=0
    for i in range(start,start+int(row['valid'])):
        state=next32(next32(state))
        tx_word=encode(state&0x1fffff)
        noise=[]
        for _ in range(16):
            a=next32(state)
            state=next32(a)
            r=math.sqrt(-2*var*math.log(a/2**32))
            theta=math.tau*state/2**32
            noise.extend([r*math.cos(theta),r*math.sin(theta)])
        llr=[float(row['scale'])*2*(2*((tx_word>>j)&1)-1+noise[j])/var for j in range(31)]
        q=list(map(quantize,llr))
        assert inputs[i]==q
        clips+=sum(8*x>=15.5 or 8*x<=-16.5 for x in llr)
        word,fail,_=records[i]
        before=hard_decision(q)^tx_word
        after=word^tx_word
        pre+=before.bit_count()
        post+=after.bit_count()
        info+=(after>>10).bit_count()
        pre_frames+=bool(before)
        post_frames+=bool(after)
        exhausted+=fail
        undetected+=not fail and bool(after)
    for k,v in dict(rng_end=state,clips=clips,pre_bits=pre,post_bits=post,info_errors=info,
                    pre_frames=pre_frames,post_frames=post_frames,exhausted=exhausted,
                    undetected=undetected,nonzero=exhausted).items():
        assert int(row[k])==v,(k,row[k],v)


class SimPort:
    def reset_input_buffer(self):
        self.buffer=deque()

    def write(self,line):
        self.buffer.extend(run(line.decode().strip()).encode().splitlines(keepends=True))

    def readline(self):
        return self.buffer.popleft()


def main():
    global inject,stop_at
    banner=run()
    assert 'MANUAL BCH31 AWGN' in banner
    if mhz==100:
        assert 'PL_HZ=100000000' in banner
    print('ELF',firmware,hashlib.sha256(firmware.read_bytes()).hexdigest())
    assert 'MSG=0x12345' in run('MSG 0x12345')
    for bad in ['CW 0x1','MSG 01','MSG 0x200000','FRAMES 0','SEED 0','SCALE nan','CODE BAD',
                'HW 9','LW 41','MODE ZZ','SWEEP 2 1 1','X'*330]:
        run(bad,b'ERR invalid command or range. HELP\r\n')
    assert 'MSG=0x12345' in run('STATUS')
    run('CHANNEL CLEAN')
    bus.key(0)
    assert f'PL_CW=0x{encode(0x12345):X}' in run()
    bus.key(1)
    assert starts==headers==1
    run('CHANNEL AWGN')
    run('SEED 17')
    first=run('RUN')
    second=run('RUN')
    noise=lambda t:re.search('NOISE (.*)',t)[1]
    assert noise(first)!=noise(second)
    run('SEED 17')
    assert noise(first)==noise(run('RUN'))
    assert headers==1
    print('PASS boot, malformed commands, KEY1, clean BCH, seed replay and H reuse')
    run('CODE HAM7')
    run('CW 0000000')
    run('LLR 1 -1 -1 -1 -1 -1 -1')
    one=run('RUN')
    assert 'PL_CW=0x0' in one and f'CYCLES=5 US={5/mhz:.3f}' in one
    print(f'PASS manual 5 cycles = {5/mhz:.3f} us')
    run('CODE CRC64')
    run('LLR '+' '.join(['-16','15','0','-1']*16))
    assert 'DIRECT' in run('RUN')
    run('MODE BATCH')
    run('CODE BCH31')
    run('LW 20')
    run('HW 4')
    run('FRAMES 12')
    run('SWEEP 0 2 1')
    h=headers
    sweep=rows(run('RUN'))
    assert headers==h+1 and len(sweep)==3
    for i,row in enumerate(sweep):
        verify_counts(row,len(records)-36+i*12)
        assert int(row['valid'])==12 and float(row['db'])==i
        assert int(row['total_cycles'])==sum(x[2] for x in records[-36+i*12:][:12])
        total=int(row['total_cycles'])
        assert int(row['pl_hz'])==mhz*1000000
        assert math.isclose(float(row['core_mbps']),21*12*mhz/total)
        assert math.isclose(float(row['historical_mbps']),21*12*mhz/(total+12))
        assert math.isclose(float(row['system_mbps']),21*12*333.333333/int(row['ps_ticks']))
        print('PASS CSV',row['pl_hz'],'Hz, BCH31 cycles',total,'core/historical Mbps',
              row['core_mbps'],row['historical_mbps'])
        assert float(row['post_ber'])==float(f"{int(row['post_bits'])/(31*12):.10g}")
    assert sum(int(x['undetected']) for x in sweep)>0
    assert sum(int(x['exhausted']) for x in sweep)>0
    print('PASS direct HAM7/CRC64, 3-point BCH sweep, CSV, exhaustion and undetected errors')
    run('SNR 2')
    stop_at=starts+3
    result=run('RUN')
    row=rows(result)[0]
    assert 'BUSY' in result and row['reason']=='STOP' and row['valid']=='3' and bus.get(44)==5
    inject=True
    row=rows(run('RUN'))[0]
    assert row['timeouts']=='1' and row['valid']=='0' and row['attempted']=='1' and bus.get(44)==9
    assert rows(run('RUN'))[0]['valid']=='12'
    print('PASS busy lock, STOP, forced hardware timeout, reset and automatic H reload')
    out=Path(tempfile.mkdtemp(dir=work))
    with contextlib.redirect_stdout(io.StringIO()):
        for index in [40,50,300,820]:
            cmds,expected=diagnostic(index)
            capture(SimPort(),cmds,out/str(index),True,10,expected,source='simulation')
        for lw,hw in [(20,4),(40,8)]:
            cmds=['MODE BATCH','CODE BCH31',f'LW {lw}',f'HW {hw}','SEED 12345','FRAMES 10','SWEEP 0 2 1']
            capture(SimPort(),cmds,out/f'lw{lw}',True,10,source='simulation')
    print('PASS PC diagnostics 40/50/300/820, independent BCH error counts, simulated UART collection')
    (work/'latest').write_text(str(out.relative_to(Path.cwd())))
    print('Input and (codeword, fail, cycles) SHA256',
          hashlib.sha256(repr((inputs,records)).encode()).hexdigest())
    print('PASS ARM ELF + RTL vs Python:',len(records),'valid frames,',headers,'headers. Synthetic timer only.')


if __name__=='__main__':
    main()

"""Native C vs repository Python golden functions. No decoder or board timing estimates."""
import ctypes as c
import math
from pathlib import Path
import random
import subprocess
import sys

root=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(root))
from model.bch import H_COLUMNS,encode,poly_mod,syndrome
from model.general_vectors import CRC
from model.orbgrand import quantize,hard_decision

u32,u64=c.c_uint32,c.c_uint64
class Matrix(c.Structure):
    _fields_=[('code',c.c_int),('n',u32),('k',u32),('r',u32),('h',c.c_uint16*64)]

class Frame(c.Structure):
    _fields_=[('tx',u64),('hard',u64),('noise',c.c_double*64),('y',c.c_double*64),
              ('llr',c.c_double*64),('q',c.c_int8*64),('words',u32*10),('clips',u32)]

def next32(x):
    x ^= (x<<13)&0xffffffff
    x ^= x>>17
    return x ^ ((x<<5)&0xffffffff)

def reference(m, msg):
    if m.code==1:
        return encode(msg)
    if m.code==2:
        return (msg<<16) ^ poly_mod(msg<<16,0x11021)
    return next(x for x in range(128) if not syndrome(x,m.h[:7]) and
                sum(((x>>i)&1)<<j for j,i in enumerate((0,2,4,5)))==msg)

def main():
    work=root/'build/soc/channel_test'
    work.mkdir(parents=True,exist_ok=True)
    dll=work/'link.dll'
    subprocess.run(['gcc','-Wall','-Wextra','-Werror','-O2','-fPIC','-shared',str(root/'soc/ps/link.c'),
                    '-lm','-o',str(dll)],check=True)
    api=c.CDLL(str(dll))
    api.encode.restype=api.message.restype=u64
    m,f=Matrix(),Frame()
    pm,pf=c.byref(m),c.byref(f)
    rng=random.Random(2026)
    for i in range(-100,101):
        clips=u32()
        assert api.quantize(c.c_double(i/16),c.byref(clips))==quantize(i/16)
        assert clips.value==int(i<=-33 or i>=31)
    for j in range(32):
        q=[(i+j)%32-16 for i in range(64)]
        f.q[:]=q
        api.pack(pf,64)
        v=sum(w<<(32*i) for i,w in enumerate(f.words))
        assert [((v>>(5*i)&31)^16)-16 for i in range(64)]==q
        assert f.hard==hard_decision(q)
    print('PASS 201 rounding/clip cases, 32 signed values at all 64 offsets')
    for code,h in enumerate(((6,2,5,1,3,7,4),H_COLUMNS,CRC)):
        api.matrix(pm,code)
        assert tuple(m.h[:m.n])==h
        for i in range(16 if not code else 1024):
            msg=i if not code else rng.randrange(1<<m.k)
            f.tx=api.encode(pm,u64(msg))
            assert f.tx==reference(m,msg) and not syndrome(f.tx,h)
            assert api.message(pm,u64(f.tx))==msg
            v=rng.randrange(1<<m.n)
            assert api.syndrome(pm,u64(v))==syndrome(v,h)
        state=u32(12345)
        ref=state.value
        var=m.n/(2*m.k*10**0.2)
        samples=[]
        for _ in range(2000):
            api.channel(pf,pm,c.byref(state),c.c_double(2),c.c_double(0.125),0)
            noise=[]
            for i in range(0,m.n,2):
                u=next32(ref)
                ref=next32(u)
                radius=math.sqrt(-2*var*math.log(u/2**32))
                a=math.tau*ref/2**32
                noise.extend((radius*math.cos(a),radius*math.sin(a)))
            assert ref==state.value
            for i,w in enumerate(noise[:m.n]):
                y=2*((f.tx>>i)&1)-1+w
                assert abs(f.noise[i]-w)<1e-11 and abs(f.y[i]-y)<1e-11
                assert abs(f.llr[i]-2*y/var)<1e-10
                assert f.q[i]==quantize(y/var/4)
            samples.extend(f.noise[:m.n])
        mean=sum(samples)/len(samples)
        variance=sum((x-mean)**2 for x in samples)/len(samples)
        assert abs(mean)<0.02 and abs(variance/var-1)<0.04
        print(f'PASS n={m.n} k={m.k} encoder H syndrome BPSK AWGN LLR Q5 samples={len(samples)} '
              f'mean={mean:.7f} variance={variance:.7f} target={var:.7f}')
    api.matrix(pm,1)
    print('C channel only: BCH31, 2000 random words/point, seed=12345, same words/noise by scale')
    print('db scale clips/62000 fraction mean_distinct_magnitudes')
    for db in [0,2,4,6]:
        for scale in (0.0625,0.125,0.25,1):
            state=u32(12345)
            rng.seed(17)
            clips=distinct=0
            for _ in range(2000):
                f.tx=encode(rng.randrange(1<<21))
                api.channel(pf,pm,c.byref(state),c.c_double(db),c.c_double(scale),0)
                clips+=f.clips
                distinct+=len(set(map(abs,f.q[:31])))
            print(db,scale,clips,f'{clips/62000:.6f}',distinct/2000)

if __name__=='__main__':
    main()

"""V2 physical-layout checks; decode expectations still use independent combinations."""

from pathlib import Path
from model.bch import H_COLUMNS, N, R, syndrome
from model.orbgrand import candidates
from model.generate_vectors import pack, write_mem, rank_mask

SLOTS, THIRD, BUSES = 12, 5, 6


def batches():
    for lw in range(3, 21):
        yield lw, 0
        for a in range(1, (lw-6)//4+1):
            yield lw, a


def patterns(lw, a):
    # Filter the combinations-based Golden; do not reproduce a hardware iterator.
    return [r for r in candidates() if sum(r)==lw and
            ((a==0 and len(r) in (2, 3)) or (len(r)==4 and r[-1]==a))]


def physical_lanes(lw, a):
    result = {}
    for b in range(BUSES):
        for j in range(1, SLOTS+1):
            if j<=b or j+b>SLOTS or (b==0 and a):
                continue
            ranks = (lw-3*a-j-b, j+a) + ((b+a,) if b else ()) + ((a,) if a else ())
            if all(1<=rank<=N for rank in ranks) and all(x>y for x,y in zip(ranks,ranks[1:])):
                result[b*SLOTS+j-1] = ranks
    return result


def generate_array_vectors(directory=Path('tb/v2/vectors/array')):
    directory.mkdir(parents=True,exist_ok=True)
    records=[]
    configurations=[H_COLUMNS, tuple(reversed(H_COLUMNS)), (0,)*N, (1,)*N]
    for columns in configurations:
        for lw,a in batches():
            expected=patterns(lw,a)
            locations={((0 if len(r)==2 else r[2]-a)*SLOTS+r[1]-a-1):r for r in expected}
            for sc in [0,1,0x155,syndrome(rank_mask(expected[-1]),columns)]:
                sr1=[columns[rank-1] if rank>0 else 0 for rank in range(lw-3*a-1,lw-3*a-SLOTS-1,-1)]
                sr2=columns[a:a+SLOTS]
                sr3=columns[a:a+THIRD]
                comp=sc ^ (columns[a-1] if a else 0)
                valid=sum(1<<lane for lane in locations)
                matches=[r for r in expected if syndrome(rank_mask(r),columns)==sc]
                hits=sum(1<<lane for lane,r in locations.items() if r in matches)
                winner=rank_mask(matches[0]) if matches else 0
                fields=[(pack(columns,R),310),(sc,10),(lw,5),(a,2),
                        (pack(sr1,R),120),(pack(sr2,R),120),(pack(sr3,R),50),
                        (comp,10),(valid,72),(hits,72),(winner,31),(bool(matches),1)]
                record=shift=0
                for value,width in fields:
                    record|=int(value)<<shift
                    shift+=width
                assert shift==803
                records.append(record)
    write_mem(directory,'array.mem',records,803)
    (directory/'count.svh').write_text(f'localparam int ARRAY_CASES={len(records)};\n',encoding='ascii')
    schedule=[(0,1,0)]
    for lw in range(1,21):
        schedule.append((1,lw,0))
        if lw>=3:
            for a in [0,*range(1,(lw-6)//4+1)]:
                schedule.extend([(2,lw,a),(3,lw,a)])
    schedule.append((4,20,3))
    write_mem(directory,'schedule.mem',[kind|(lw<<3)|(a<<8) for kind,lw,a in schedule],10)
    (directory/'schedule_count.svh').write_text(f'localparam int SCHEDULE_STEPS={len(schedule)};\n',encoding='ascii')
    return len(records)


if __name__=='__main__':
    print('array cases',generate_array_vectors())

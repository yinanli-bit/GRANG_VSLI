"""Reuse frozen inputs, independently regenerate policy-specific V2 expectations."""
import argparse
import hashlib
import json
from pathlib import Path
from model.bch import N, R, syndrome
from model.orbgrand import STRICT_LW, ABBAS_SCHEDULE, decode, candidates
from model.generate_vectors import write_mem, rank_mask


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--stage',choices=['v2a','v2b','v2c'],required=True)
    args=parser.parse_args()
    policy=STRICT_LW if args.stage=='v2a' else ABBAS_SCHEDULE
    target=Path('tb/v2/vectors')/args.stage
    target.mkdir(parents=True,exist_ok=True)
    llr_values=[int(line,16) for line in Path('tb/vectors/llrs.mem').read_text().splitlines()]
    expected=[]; frames=[]
    for index,value in enumerate(llr_values):
        llrs=[(value>>(5*i))&31 for i in range(N)]
        llrs=[number-32 if number&16 else number for number in llrs]
        result=decode(llrs,policy)
        expected.append(result.codeword|(result.message<<31)|(int(result.failed)<<52)|
                        (result.queries<<53)|(rank_mask(result.ranks)<<62))
        frames.append({'frame':index,'failed':result.failed,'queries':result.queries,'ranks':result.ranks})
    for filename in ['llrs.mem','frontend.mem']:
        (target/filename).write_bytes((Path('tb/vectors')/filename).read_bytes())
    write_mem(target,'expected.mem',expected,93)
    rom=[llr|((result&((1<<53)-1))<<155) for llr,result in zip(llr_values,expected)]
    write_mem(target,'frames.mem',rom,208)
    patterns=candidates(policy=policy)
    core=[]
    for line in Path('tb/vectors/core.mem').read_text().splitlines():
        original=int(line,16)
        columns=tuple((original>>(R*i))&((1<<R)-1) for i in range(N))
        sc=(original>>310)&1023
        for query,ranks in enumerate(patterns,1):
            mask=rank_mask(ranks)
            if syndrome(mask,columns)==sc:
                fail=False; break
        else:
            fail=True;mask=0
        core.append((original&((1<<320)-1))|(int(fail)<<320)|(mask<<321)|(query<<352))
    write_mem(target,'core.mem',core,361)
    schedule=[(0,1,0)]
    if policy==ABBAS_SCHEDULE:
        schedule.append((1,1,0))
    for lw in range(1,21):
        if policy==STRICT_LW: schedule.append((1,lw,0))
        if lw>=3:
            for a in [0,*range(1,(lw-6)//4+1)]: schedule.extend([(2,lw,a),(3,lw,a)])
    schedule.append((4,20,3))
    write_mem(target,'schedule.mem',[kind|(lw<<3)|(a<<8) for kind,lw,a in schedule],10)
    manifest={'stage':args.stage,'policy':policy,'frame_count':len(frames),'core_cases':len(core),
              'candidate_count':len(patterns),'expected_decode_failures':sum(frame['failed'] for frame in frames),
              'frames':frames,'source_llr_sha256':hashlib.sha256(Path('tb/vectors/llrs.mem').read_bytes()).hexdigest(),
              'sha256':{path.name:hashlib.sha256(path.read_bytes()).hexdigest() for path in target.glob('*.mem')}}
    (target/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n',encoding='utf-8')
    print(args.stage,policy,'frames',len(frames),'expected failures',manifest['expected_decode_failures'])


if __name__=='__main__': main()

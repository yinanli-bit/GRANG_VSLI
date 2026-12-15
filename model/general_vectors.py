"""Golden stimulus for a single decoder reconfigured in place. No RTL schedule."""
import json
import random
from pathlib import Path
from model.bch import H_COLUMNS, poly_mod, syndrome
from model.orbgrand import ABBAS_SCHEDULE, candidates, decode, reliability_order
from model.generate_vectors import pack, rank_mask, write_mem

OUT = Path("tb/general/vectors")
SEED = 0x640410
CRC = tuple(poly_mod(1 << i, 0x11021) for i in range(64))


def rank(columns):
    basis = {}
    for x in columns:
        while x:
            pivot = x.bit_length()
            if pivot not in basis:
                basis[pivot] = x
                break
            x ^= basis[pivot]
    return len(basis)


def patterns(n, lw, hw):
    return candidates(n, lw, hw, ABBAS_SCHEDULE)


def configurations():
    rng = random.Random(SEED)
    def uniform(n, count):
        return [[rng.randrange(-16,16) for _ in range(n)] for _ in range(count)]

    original = [int(s,16) for s in Path("tb/vectors/llrs.mem").read_text().splitlines()]
    llrs = [[((v >> (i*5) & 31) ^ 16)-16 for i in range(31)] for v in original]
    yield "bch31", H_COLUMNS, 10, 20, 4, llrs

    # Exhaustively cover the hard inputs of an unsystematic column ordering.
    perm = (6, 2, 5, 1, 3, 7, 4)
    yield "ham7", perm, 3, 7, 3, [[1 if w>>i & 1 else -1 for i in range(7)] for w in range(128)]
    yield "ham15", tuple(range(15,0,-1)), 4, 12, 2, uniform(15,32)
    # Non-contiguous duplicate columns: winners differ with LLR order.
    dup = (1,2,4,0,1,2,7,1)
    yield "duplicate", dup, 3, 40, 4, [[9,-4,-4,-4,-2,-4,-4,-1],
        [3,-4,-4,-4,-1,-4,-4,-1],[-16,-4,-4,-4,-1,-4,-4,1],
        [0]*8,[-16]*8]+uniform(8,32)
    yield "min", (1,1), 1, 1, 1, [[1,-2],[0,0],[-16,15]]
    yield "dependent", (3,5,6,0,3,5,6), 3, 40, 4, uniform(7,16)
    yield "tiny", (1,2,4,8,0), 4, 40, 4, [[1,1,1,1,-1]]+uniform(5,20)
    # A second H with exactly the BCH dimensions, different code and same inputs.
    cols = [1<<i for i in range(10)] + [rng.randrange(1,1024) for _ in range(21)]
    rng.shuffle(cols)
    yield "dense31", tuple(cols), 10, 20, 4, llrs[:48]
    yield "short31", H_COLUMNS, 10, 2, 4, llrs[30:54]
    yield "single31", H_COLUMNS, 10, 20, 1, llrs[30:54]

    # Fixed inputs for the search sweep, systematic CRC remainder columns.
    large = [[-16]*64,[1]+[-1]*63,[-15]*63+[1]]+uniform(64,29)
    for lw,hw in [(20,4),(40,2),(40,3),(40,4)]:
        yield f"crc64_{lw}_{hw}", CRC, 16, lw, hw, large

    # Permuted H, nontrivial rate. Exercise length 47 and a last valid rank.
    cols = [1<<i for i in range(12)] + [rng.randrange(1,4096) for _ in range(35)]
    rng.shuffle(cols)
    yield "dense47", tuple(cols), 12, 32, 4, uniform(47,32)
    # Controlled length sweep: same ten parity rows, no <=4-bit match.
    for n in (15,31,47,64):
        yield f"stress{n}", tuple(1<<(i%10) for i in range(n)), 10, 40, 4, [[1]*10+[-1]*(n-10)]

    # Bit i carries syndrome basis i for the first 16 ranks. All earlier
    # patterns must miss the four independent columns of the final candidate.
    last = patterns(64,40,4)[-1]
    word = rank_mask(last)
    assert max(last) <= 16
    yield "last64", tuple([1<<i for i in range(16)]+[0]*48),16,40,4, [
        [1 if word>>i & 1 else -1 for i in range(64)]]
    yield "reload", H_COLUMNS, 10, 20, 4, llrs[35:43]

    # Keep the first 805 frames byte-identical. Identity columns force
    # a unique h-bit correction even at the final allowed query.
    basis = tuple([1<<i for i in range(16)]+[0]*48)
    def signs(mask):
        return [1 if mask>>i & 1 else -1 for i in range(64)]
    for h in range(5,9):
        last = patterns(64,40,h)[-1]
        assert len(last)==h and max(last)<=16
        yield f"hw{h}", basis, 16, 40, h, [
            signs((1<<h)-1), signs(rank_mask(last)), signs((1<<(h+1))-1)]
    yield "crc64_all", CRC, 16, 40, 8, large
    yield "below8", basis, 16, 35, 8, [signs(255)]
    yield "at8", basis, 16, 36, 8, [signs(255)]
    yield "short8", tuple(range(1,10)), 4, 40, 8, uniform(9,24)
    # Pair (1,8) and (3,4) hit together in the 7..10 band.
    # The later j has smaller LW and must win.
    yield "band_priority", (1,8,4,7,16,0,0,2), 5, 10, 4, [[1,-1,-1,-1,-1,-1,-1,1]]
    # Earlier physical row hits (1,8) at LW9, later triple (1,2,4)
    # wins at LW7. No pair at LW <= 8 can cancel the syndrome.
    yield "late_priority", (1,2,8,4,16,0,0,6), 5, 10, 4, [[1,-1,-1,-1,-1,-1,-1,1]]


def main():
    OUT.mkdir(exist_ok=True,parents=True)
    program, meta, profiles = [], [], []
    expectations = [int(s,16) for s in Path("tb/v3/vectors/expected.mem").read_text().splitlines()]
    for name,columns,r,lw,hw,frames in configurations():
        n = len(columns)
        start = len(meta)
        pats = patterns(n,lw,hw)
        fail = 0
        program.append(n | r<<7 | lw<<12 | hw<<18)
        # Poison unused parity rows and inactive LLRs to expose stale data.
        program.extend(1<<385 | h | ((65535<<r)&65535) for h in columns)
        for values in frames:
            assert len(values)==n
            result = decode(values,ABBAS_SCHEDULE,lw_max=lw,hw_max=hw,columns=columns,parity_bits=r)
            assert result.failed or syndrome(result.codeword,columns)==0
            order = reliability_order(values)
            raw = pack(values+[15]*(64-n),5)
            data = result.codeword | int(result.failed)<<64
            program.append((2<<385) | data<<320 | raw)
            mask = rank_mask(result.ranks)
            meta.append(result.queries | mask<<16 | pack(order,6)<<80)
            fail += result.failed
            if name=="bch31":
                expected = expectations[len(meta)-1]
                assert expected == (result.codeword | result.message<<31 | int(result.failed)<<52 |
                                    result.queries<<53 | mask<<62)
            if name=="last64" or (name.startswith("hw") and len(meta)==start+2):
                assert result.queries==len(pats) and not result.failed
        profiles.append(dict(name=name,n=n,r=r,k=n-rank(columns),lw=lw,hw=hw,first=start,
                             frames=len(frames),fail=fail,candidates=len(pats)))
    program.append(3<<385)
    write_mem(OUT,"program.mem",program,387)
    # The PL BIST consumes the same stream, but H writes and headers do
    # not need 385 payload bits. Keep one short opcode per original PC.
    control = [(w>>385)<<22 | (w & ((1<<22)-1) if w>>385 < 2 else 0) for w in program]
    payload = [w & ((1<<385)-1) for w in program if w>>385 == 2]
    write_mem(OUT,"control.mem",control,24)
    write_mem(OUT,"payload.mem",payload,385)
    write_mem(OUT,"meta.mem",meta,464)
    sweeps, tuples = [], []
    for n,lw,hw in [(64,40,4),(31,20,4),(31,40,4),(15,40,4),(7,40,4),
                    (2,40,2),(64,40,3),(64,40,2),(39,39,4),(4,10,4),(31,3,2),
                    (64,40,8),(64,40,5),(31,39,6),(17,36,7),(3,40,8),
                    (8,40,8),(9,40,8),(15,40,8),(10,19,8),(12,35,8),(64,4,8)]:
        suffix = patterns(n,lw,hw)[n+1:]
        sweeps.append(n | lw<<7 | hw<<13 | len(suffix)<<17)
        tuples.extend(pack(ranks,6) for ranks in suffix)
    write_mem(OUT,"sweeps.mem",sweeps,32)
    write_mem(OUT,"tuples.mem",tuples,48)
    counts = dict(WORDS=len(program), FRAMES=len(meta), CONFIGS=len(profiles),
                  FAILURES=sum(p["fail"] for p in profiles), SWEEPS=len(sweeps), TUPLES=len(tuples))
    (OUT/"counts.svh").write_text("".join(f"localparam int {k} = {v};\n" for k,v in counts.items()))
    (OUT/"profiles.json").write_text(json.dumps(dict(seed=SEED,policy=ABBAS_SCHEDULE,
                                                profiles=profiles,counts=counts),indent=2)+"\n")
    print(counts)
    for p in profiles:
        print(p["name"],p["candidates"],p["frames"],p["fail"])


if __name__=="__main__":
    main()

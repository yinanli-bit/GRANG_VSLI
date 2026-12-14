"""Independent combinatorial Golden for the V3 front end and multi-bit cores."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import random

from model.bch import H_COLUMNS, N, R, syndrome
from model.generate_vectors import pack, rank_mask, write_mem
from model.orbgrand import ABBAS_SCHEDULE, Q, candidates, decode, reliability_order

BASE = Path("tb/vectors")
DEST = Path("tb/v3/vectors")
MULTI = candidates(policy=ABBAS_SCHEDULE)[N+1:]
MASKS = tuple(map(rank_mask, MULTI))
SEED = 0x33AB


def matches(columns, sc):
    return sum(1 << i for i, mask in enumerate(MASKS) if syndrome(mask, columns) == sc)


def main():
    DEST.mkdir(parents=True, exist_ok=True)
    assert 0 not in H_COLUMNS and len(set(H_COLUMNS)) == N
    assert len(set(MASKS)) == len(MULTI) == 331
    rng = random.Random(SEED)
    inputs = [int(s, 16) for s in (BASE/"llrs.mem").read_text().splitlines()]
    expected, rom = [], []
    for value in inputs:
        llrs = [((value >> (Q*i) & 31) ^ 16) - 16 for i in range(N)]
        result = decode(llrs, ABBAS_SCHEDULE)
        data = result.codeword | result.message << N | int(result.failed) << 52
        expected.append(data | result.queries << 53 | rank_mask(result.ranks) << 62)
        rom.append(value | data << (N*Q))
    write_mem(DEST, "llrs.mem", inputs, N*Q)
    write_mem(DEST, "expected.mem", expected, 93)
    write_mem(DEST, "frames.mem", rom, 208)
    # Independent sorter stress, including reverse blocks, ties and magnitude 16.
    magnitudes = [[abs(((v >> (i*Q) & 31) ^ 16)-16) for i in range(N)] for v in inputs]
    magnitudes += [[16]*(N-k)+[0]*k for k in range(N+1)]
    magnitudes += [[rng.randrange(17) for _ in range(N)] for _ in range(1024)]
    sorts = []
    for values in magnitudes:
        order = reliability_order(values)
        sorts.append(pack(values, Q) | pack(order, 5) << 155 |
                     pack([H_COLUMNS[i] for i in order], R) << 310)
    write_mem(DEST, "sort.mem", sorts, 620)

    # Core now starts AFTER singles. Test every original sc/H pair against
    # the 331-pattern suffix alone, even on inputs bypassed by the real top.
    cases = []
    for line in (BASE/"core.mem").read_text().splitlines():
        raw = int(line, 16)
        cases.append(([(raw >> (R*i)) & 1023 for i in range(N)], (raw >> 310) & 1023))
    for index, mask in enumerate(MASKS):
        columns = list(H_COLUMNS)
        while True:
            rng.shuffle(columns)
            sc = syndrome(mask, columns)
            if all(syndrome(prev, columns) != sc for prev in MASKS[:index]):
                cases.append((columns, sc))
                break
    records, counts = [], Counter()
    for columns, sc in cases:
        hits = matches(columns, sc)
        winner = (hits & -hits).bit_length()
        counts["multi_hit" if hits.bit_count() > 1 else "hit" if winner else "miss"] += 1
        mask = MASKS[winner-1] if winner else 0
        records.append(pack(columns, R) | sc << 310 | mask << 320 | hits << 351)
    write_mem(DEST, "multi.mem", records, 682)
    (DEST/"counts.svh").write_text(f"localparam int FRAMES={len(inputs)}, SORTS={len(sorts)}, CASES={len(cases)};\n")
    for name in ["llrs.mem", "expected.mem", "frames.mem"]:
        assert (DEST/name).read_text() == (Path("tb/v2/vectors/v2c")/name).read_text()
    manifest = dict(policy=ABBAS_SCHEDULE, frame_count=len(inputs), seed=SEED, sort_count=len(sorts),
                    multi_count=len(cases), multi_outcomes=counts, forced_first_hits=len(MASKS),
                    expected_decode_failures=sum(v >> 52 & 1 for v in expected),
                    sha256={p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(DEST.glob("*.mem"))})
    (DEST/"manifest.json").write_text(json.dumps(manifest, indent=2)+"\n")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()

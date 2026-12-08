"""Deterministic readmemh inputs and expectations. Run from the project root."""

import argparse
import hashlib
import json
import random
from collections import Counter
from pathlib import Path

from model.bch import H_COLUMNS, K, N, R, encode, syndrome
from model.orbgrand import (ABBAS_SCHEDULE, Q, candidates, decode,
                            hard_decision, quantize, reliability_order)

SEED = 0x202231


def pack(values, width):
    return sum((value & ((1 << width) - 1)) << (i * width) for i, value in enumerate(values))


def write_mem(directory, name, values, width):
    text = "".join(f"{value:0{(width + 3) // 4}x}\n" for value in values)
    (directory / name).write_text(text, encoding="ascii")


def rank_mask(ranks):
    return sum(1 << (rank - 1) for rank in ranks) if ranks is not None else 0


def signed_llrs(word, magnitudes):
    return [magnitude if word >> i & 1 else -magnitude for i, magnitude in enumerate(magnitudes)]


def pattern_syndromes(order):
    return [syndrome(sum(1 << order[rank - 1] for rank in ranks)) for ranks in candidates()]


def make_frames(rng, random_count):
    frames = []

    def add(name, llrs):
        frames.append((name, llrs))

    for message in (0, (1 << K) - 1, 0x12345):
        add(f"no_error_{message:x}", signed_llrs(encode(message), [12] * N))
    add("all_zero_llr", [0] * N)
    add("minimum_negative", [-16] * N)
    word = encode(0x13579)
    for i in range(N):
        magnitudes = [12] * N
        magnitudes[i] = 1
        add(f"single_original_{i}", signed_llrs(word ^ (1 << i), magnitudes))

    # Find real, quantized inputs which actually reach each directed condition.
    targets = {"hit_hw2", "hit_hw3", "hit_hw4", "last_candidate", "exhausted", "multiple_hits"}
    for _ in range(10000):
        if not targets:
            break
        magnitudes = [rng.randint(1, 15) for _ in range(N)]
        order = reliability_order(magnitudes)
        syndromes = pattern_syndromes(order)
        for weight in (2, 3, 4):
            name = f"hit_hw{weight}"
            if name in targets:
                ranks = tuple(range(weight, 0, -1))
                error = sum(1 << order[rank - 1] for rank in ranks)
                llrs = signed_llrs(word ^ error, magnitudes)
                if len(decode(llrs).ranks or ()) == weight:
                    add(name, llrs)
                    targets.remove(name)
        if "last_candidate" in targets and syndromes[-1] not in syndromes[:-1]:
            error = sum(1 << order[rank - 1] for rank in candidates()[-1])
            add("last_candidate", signed_llrs(word ^ error, magnitudes))
            targets.remove("last_candidate")
        if "exhausted" in targets:
            missing = next(sc for sc in range(1, 1 << R) if sc not in syndromes)
            # Low R columns are the identity, so this hard word has syndrome missing.
            add("exhausted", signed_llrs(missing, magnitudes))
            targets.remove("exhausted")
        if "multiple_hits" in targets:
            sc = next(sc for sc, count in Counter(syndromes).items() if sc and count > 1)
            add("multiple_hits", signed_llrs(sc, magnitudes))
            targets.remove("multiple_hits")
    if targets:
        raise AssertionError(f"directed cases not constructed: {targets}")

    # Ties, zeros, saturation, arbitrary hard vectors, and BPSK/AWGN examples.
    add("ties_and_zero", [0, -16, 15, 1, -1] * 6 + [0])
    for i in range(random_count):
        if i & 1:
            add(f"uniform_{i}", [rng.randrange(-16, 16) for _ in range(N)])
        else:
            transmitted = encode(rng.getrandbits(K))
            sigma = rng.choice([0.45, 0.8, 1.2])
            observations = [(1 if transmitted >> bit & 1 else -1) + rng.gauss(0, sigma)
                            for bit in range(N)]
            add(f"awgn_{i}", [quantize(2 * y / (sigma * sigma)) for y in observations])
    return frames


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seed", type=lambda value: int(value, 0), default=SEED)
    parser.add_argument("--random-frames", type=int, default=256)
    parser.add_argument("--out", type=Path, default=Path("tb/vectors"))
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    rng = random.Random(args.seed)
    patterns = candidates()
    partitions = [pack((*ranks, *(0 for _ in range(4 - len(ranks)))), 5)
                  | (len(ranks) << 20) | (sum(ranks) << 23) for ranks in patterns]
    write_mem(args.out, "partitions.mem", partitions, 28)

    frames = make_frames(rng, args.random_frames)
    inputs, expected, frontend, details = [], [], [], []
    for name, llrs in frames:
        result = decode(llrs)
        abbas = decode(llrs, ABBAS_SCHEDULE)
        order = reliability_order(llrs)
        hard = hard_decision(llrs)
        inputs.append(pack(llrs, Q))
        # [30:0] word, [51:31] message, [52] fail, [61:53] queries, [92:62] rank mask.
        expected.append(result.codeword | (result.message << 31) | (int(result.failed) << 52)
                        | (result.queries << 53) | (rank_mask(result.ranks) << 62))
        # [30:0] hard, [40:31] sc, [195:41] ind, [505:196] sorted H.
        frontend.append(hard | (syndrome(hard) << 31) | (pack(order, 5) << 41)
                        | (pack([H_COLUMNS[i] for i in order], R) << 196))
        details.append({"name": name, "queries": result.queries, "failed": result.failed,
                        "ranks": result.ranks, "abbas_queries": abbas.queries,
                        "policy_results_differ": result.codeword != abbas.codeword
                                                 or result.failed != abbas.failed})
    write_mem(args.out, "llrs.mem", inputs, N * Q)
    write_mem(args.out, "expected.mem", expected, 93)
    write_mem(args.out, "frontend.mem", frontend, 506)

    # Core-only test: every BCH syndrome plus permutations and synthetic columns.
    core = []
    configurations = [(H_COLUMNS, sc) for sc in range(1 << R)]
    for _ in range(128):
        columns = list(H_COLUMNS)
        rng.shuffle(columns)
        configurations.append((tuple(columns), rng.randrange(1 << R)))
    configurations += [((0,) * N, 1), ((1,) * N, 1), ((1,) * N, 0)]
    for columns, sc in configurations:
        for queries, ranks in enumerate(patterns, 1):
            error_sc = 0
            for rank in ranks:
                error_sc ^= columns[rank - 1]
            if error_sc == sc:
                failed, mask = False, rank_mask(ranks)
                break
        else:
            failed, mask = True, 0
        # H[309:0], sc[319:310], fail[320], mask[351:321], queries[360:352].
        core.append(pack(columns, R) | (sc << 310) | (int(failed) << 320)
                    | (mask << 321) | (queries << 352))
    write_mem(args.out, "core.mem", core, 361)
    counts = (f"localparam int FRAME_COUNT = {len(frames)};\n"
              f"localparam int PARTITION_COUNT = {len(patterns)};\n"
              f"localparam int CORE_COUNT = {len(core)};\n"
              f"localparam int LAST_HIT_FRAME = {next(i for i, (name, _) in enumerate(frames) if name == 'last_candidate')};\n"
              f"localparam int EXHAUSTED_FRAME = {next(i for i, (name, _) in enumerate(frames) if name == 'exhausted')};\n")
    (args.out / "vector_counts.svh").write_text(counts, encoding="ascii")
    hashes = {path.name: hashlib.sha256(path.read_bytes()).hexdigest()
              for path in sorted(args.out.glob("*.mem"))}
    manifest = {"seed": args.seed, "random_frames": args.random_frames,
                "frame_count": len(frames), "core_count": len(core),
                "strict_candidates": len(patterns), "abbas_candidates": len(candidates(policy=ABBAS_SCHEDULE)),
                "sha256": hashes, "frames": details}
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Generated {len(patterns)} partitions, {len(frames)} frames, {len(core)} core cases; seed=0x{args.seed:x}")


if __name__ == "__main__":
    main()

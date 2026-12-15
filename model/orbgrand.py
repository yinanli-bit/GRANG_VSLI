"""Independent combinations-based Basic ORBGRAND reference, no RTL iterator."""

from dataclasses import dataclass
from functools import lru_cache
from itertools import combinations
from math import floor

from model.bch import H_COLUMNS, R, syndrome

Q, FRAC_BITS, LW_MAX, HW_MAX = 5, 3, 20, 4
STRICT_LW = "STRICT_LW"
ABBAS_SCHEDULE = "ABBAS_SCHEDULE"


def quantize(llr: float) -> int:
    """Round half away from zero, then saturate to signed Q-bit integer."""
    scaled = llr * (1 << FRAC_BITS)
    rounded = floor(abs(scaled) + 0.5)
    rounded = -rounded if scaled < 0 else rounded
    return max(-(1 << (Q - 1)), min((1 << (Q - 1)) - 1, rounded))


def hard_decision(llrs: list[int]) -> int:
    return sum(int(value > 0) << i for i, value in enumerate(llrs))


def reliability_order(llrs: list[int]) -> tuple[int, ...]:
    return tuple(sorted(range(len(llrs)), key=lambda i: (abs(llrs[i]), i)))


@lru_cache(maxsize=None)
def candidates(n: int = 31, lw_max: int = LW_MAX, hw_max: int = HW_MAX,
               policy: str = STRICT_LW) -> tuple[tuple[int, ...], ...]:
    """Return descending, 1-based ranks. Empty tuple is the zero pattern."""
    if policy not in (STRICT_LW, ABBAS_SCHEDULE):
        raise ValueError(f"unknown search policy: {policy}")
    patterns = []
    for weight in range(1, min(n, hw_max) + 1):
        # The other w-1 distinct positive ranks cost at least w(w-1)/2.
        # Keep the independent combinations oracle practical for w=5..8.
        largest = min(n, lw_max - weight * (weight - 1) // 2)
        for ranks in combinations(range(1, largest + 1), weight):
            if sum(ranks) <= lw_max:
                patterns.append(tuple(reversed(ranks)))
    patterns.sort(key=lambda ranks: (sum(ranks), len(ranks), *reversed(ranks[1:])))
    if policy == ABBAS_SCHEDULE:
        # Section IV-D: all single-bit checks precede multi-bit checks.
        singles = [(rank,) for rank in range(1, n + 1)] if hw_max >= 1 else []
        patterns = singles + [ranks for ranks in patterns if len(ranks) > 1]
    return ((), *patterns)


@dataclass(frozen=True)
class DecodeResult:
    codeword: int
    message: int
    failed: bool
    ranks: tuple[int, ...] | None
    queries: int


def decode(llrs: list[int], policy: str = STRICT_LW, *,
           lw_max: int = LW_MAX, hw_max: int = HW_MAX,
           columns: tuple[int, ...] = H_COLUMNS, parity_bits: int = R) -> DecodeResult:
    if len(llrs) != len(columns):
        raise ValueError("LLR and parity-check column counts differ")
    order = reliability_order(llrs)
    hard = hard_decision(llrs)
    for queries, ranks in enumerate(candidates(len(llrs), lw_max, hw_max, policy), 1):
        error = sum(1 << order[rank - 1] for rank in ranks)
        word = hard ^ error
        if syndrome(word, columns) == 0:
            return DecodeResult(word, word >> parity_bits, False, ranks, queries)
    # A failed word is the original hard decision, for diagnosis only.
    return DecodeResult(hard, hard >> parity_bits, True, None, queries)

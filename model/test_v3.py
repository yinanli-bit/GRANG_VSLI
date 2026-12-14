"""Properties needed for the V3 exact bypass, folding and spatial expansion."""
import random
import unittest

from model.bch import H_COLUMNS, N
from model.orbgrand import ABBAS_SCHEDULE, candidates, reliability_order


class V3Properties(unittest.TestCase):
    def test_single_bypass(self):
        # A single hit is unique in original coordinates, even with LLR ties.
        for sc in range(1024):
            original = [i for i, h in enumerate(H_COLUMNS) if h == sc]
            self.assertLessEqual(len(original), 1)
            if sc == 0:
                self.assertEqual(original, [])
            for order in [range(N), reversed(range(N))]:
                self.assertEqual([i for i in order if H_COLUMNS[i] == sc], original)

    def test_exact_adjacent_sort(self):
        rng = random.Random(31)
        for _ in range(512):
            llrs = [rng.randint(-16, 15) for _ in range(N)]
            items = [(abs(x), i) for i, x in enumerate(llrs)]
            for phase in range(32):
                for i in range(phase % 2, N-1, 2):
                    if items[i] > items[i+1]:
                        items[i], items[i+1] = items[i+1], items[i]
            self.assertEqual(tuple(i for _, i in items), reliability_order(llrs))

    def test_lane_order(self):
        suffix = candidates(policy=ABBAS_SCHEDULE)[N+1:]
        expanded = []
        batches = set()
        for m in range(3, 21):
            for a in range(4):
                for b in range(6):
                    for j in range(b+1, 10):
                        if m > 4*a+2*j+b and (b or not a):
                            tail = ((b+a,) if b else ()) + ((a,) if a else ())
                            expanded.append((m-3*a-j-b, j+a) + tail)
                            batches.add((m, a))
        self.assertEqual(tuple(expanded), suffix)
        self.assertEqual((len(batches), len(suffix), max(map(max, suffix))), (39, 331, 19))

    def test_first_hit_groups(self):
        # All pairs of concurrent winners, including the short final group.
        for first in range(331):
            for later in range(first, 331):
                bits = (1 << first) | (1 << later)
                groups = [bits >> (16*i) & 65535 for i in range(21)]
                valid = sum(int(bool(v)) << i for i, v in enumerate(groups))
                g = (valid & -valid).bit_length()-1
                j = (groups[g] & -groups[g]).bit_length()-1
                self.assertEqual(16*g+j, first)

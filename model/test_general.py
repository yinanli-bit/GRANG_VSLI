"""Algebraic checks independent of the window FSM and of the RTL testbench."""
import unittest
from model.general_vectors import CRC, configurations, patterns, rank
from model.orbgrand import ABBAS_SCHEDULE, decode


def partitions(n, lw, hw):
    # Fix smallest ranks (if present). The two remaining ranks sum to t.
    for m in range(3, lw+1):
        for h in range(2, hw+1):
            for a in (range(1, m//4+1) if h == 4 else [0]):
                for b in (range(a+1, m//3+1) if h >= 3 else [0]):
                    t = m-a-b
                    for j in range(max(b+1, t-n), (t+1)//2):
                        yield (t-j, j, b, a)[:h]


class GeneralTests(unittest.TestCase):
    def test_order_and_bounds(self):
        # At a fixed n, each smaller LW bound truncates the ordered suffix.
        for n in (2, 4, 7, 15, 31, 39, 40, 64):
            for hw in range(1, 5):
                replay = patterns(n, 40, hw)
                self.assertEqual(replay[:n+1], ((), *((i,) for i in range(1, n+1))))
                self.assertEqual(replay[n+1:], tuple(partitions(n, 40, hw)))
        self.assertEqual(len(patterns(64, 40, 4)), 4630)
        self.assertEqual(len(patterns(31, 20, 4)), 363)
        self.assertEqual(len(patterns(31, 2, 4)), 32)

    def test_column_priority(self):
        dup = (1, 2, 4, 0, 1, 2, 7, 1)
        for x, winner in ((-2, 7), (-1, 4)):
            result = decode([9,-4,-4,-4,x,-4,-4,-1], ABBAS_SCHEDULE,
                            columns=dup, parity_bits=3, lw_max=1, hw_max=1)
            self.assertEqual(result.codeword, 1 | (1 << winner))
            self.assertEqual(result.queries, 2)
        # All columns 1,2,4,7 XOR to zero. For syndrome 3 both pairs
        # (1,4) and (2,3) hit at LW=5. Smaller second-largest rank wins.
        result = decode([1,-1,-1,1], ABBAS_SCHEDULE,
                        columns=(1,4,7,2), parity_bits=3, lw_max=5, hw_max=2)
        self.assertEqual(result.ranks, (4, 1))
        self.assertEqual(result.codeword, 0)

    def test_dimensions(self):
        self.assertEqual(rank(CRC), 16)
        self.assertEqual(rank((3,5,6,0,3,5,6)), 2)
        profiles = list(configurations())
        self.assertEqual(sum(len(row[-1]) for row in profiles), 805)
        for _, columns, r, _, _, _ in profiles:
            self.assertTrue(all(0 <= c < 1 << r for c in columns))
            self.assertLessEqual(rank(columns), r)


if __name__ == "__main__":
    unittest.main()

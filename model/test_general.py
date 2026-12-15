"""Algebraic checks independent of the window FSM and of the RTL testbench."""
import unittest
from model.general_vectors import CRC, OUT, configurations, patterns, rank
from model.orbgrand import ABBAS_SCHEDULE, decode


def partitions(n, lw, hw):
    # Independent recursive fixed-sum reference for the combinations bound.
    def visit(first, left, count):
        if count==1:
            if first<=left<=n:
                yield (left,)
            return
        for r in range(first, min(n, left//count)+1):
            for tail in visit(r+1, left-r, count-1):
                yield (*tail, r)

    for m in range(3, lw+1):
        for h in range(2, hw+1):
            yield from visit(1, m, h)


class GeneralTests(unittest.TestCase):
    def test_order_and_bounds(self):
        # At a fixed n, each smaller LW bound truncates the ordered suffix.
        for n in (2, 4, 7, 15, 31, 39, 40, 64):
            for hw in range(1, 9):
                replay = patterns(n, 40, hw)
                self.assertEqual(replay[:n+1], ((), *((i,) for i in range(1, n+1))))
                self.assertEqual(replay[n+1:], tuple(partitions(n, 40, hw)))
        self.assertEqual(len(patterns(64, 40, 4)), 4630)
        self.assertEqual(len(patterns(31, 20, 4)), 363)
        self.assertEqual(len(patterns(31, 2, 4)), 32)
        self.assertEqual(len(patterns(64, 40, 8)), 8721)
        self.assertEqual(patterns(64, 35, 8), patterns(64, 35, 7))
        self.assertEqual(patterns(64, 36, 8)[-1], tuple(range(8,0,-1)))

    def test_band_priority(self):
        for name, columns, r, lw, hw, frames in configurations():
            if name not in ("band_priority","late_priority"):
                continue
            result = decode(frames[0], ABBAS_SCHEDULE, columns=columns, parity_bits=r,
                            lw_max=lw, hw_max=hw)
            self.assertEqual(result.ranks, (4,3) if name=="band_priority" else (4,2,1))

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
        self.assertEqual(sum(len(row[-1]) for row in profiles[:21]), 805)
        self.assertEqual(sum(len(row[-1]) for row in profiles), 877)
        for _, columns, r, _, _, _ in profiles:
            self.assertTrue(all(0 <= c < 1 << r for c in columns))
            self.assertLessEqual(rank(columns), r)

    def test_board_rom(self):
        def words(name):
            return [int(line, 16) for line in (OUT/name).read_text().splitlines()]

        payload = iter(words("payload.mem"))
        replay = []
        for entry in words("control.mem"):
            op = entry >> 22
            data = next(payload) if op==2 else entry & ((1<<22)-1)
            replay.append(op<<385 | data)
        self.assertIsNone(next(payload, None))
        self.assertEqual(replay, words("program.mem"))


if __name__ == "__main__":
    unittest.main()

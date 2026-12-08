import random
import unittest
from collections import Counter
from itertools import combinations

from model.bch import (FIELD_POLY, GENERATOR, H_COLUMNS, K, N, R,
                       derive_generator, encode, gf32_mul, poly_mod, syndrome)
from model.orbgrand import (ABBAS_SCHEDULE, STRICT_LW, candidates, decode,
                            hard_decision, quantize, reliability_order)
from model.generate_vectors import SEED, make_frames, pattern_syndromes


class BCHTests(unittest.TestCase):
    def test_generator_and_field(self):
        self.assertEqual(derive_generator(), GENERATOR)
        self.assertEqual(poly_mod((1 << N) | 1), 0)
        powers = [1]
        for _ in range(31):
            powers.append(gf32_mul(powers[-1], 2))
        self.assertEqual(len(set(powers[:-1])), 31)
        self.assertEqual(powers[-1], 1)
        self.assertEqual(FIELD_POLY, 0x25)
        for exponent in range(1, 5):
            value = 0
            for bit in range(R, -1, -1):
                value = gf32_mul(value, powers[exponent]) ^ ((GENERATOR >> bit) & 1)
            self.assertEqual(value, 0)

    def test_columns_and_rank(self):
        # LFSR recurrence is independent of the polynomial long division.
        column = 1
        for actual in H_COLUMNS:
            self.assertEqual(actual, column)
            column <<= 1
            if column & (1 << R):
                column ^= GENERATOR
        pivots = {}
        for column in H_COLUMNS:
            while column:
                pivot = column.bit_length() - 1
                if pivot in pivots:
                    column ^= pivots[pivot]
                else:
                    pivots[pivot] = column
                    break
        self.assertEqual(len(pivots), R)
        self.assertEqual(H_COLUMNS[:R], tuple(1 << i for i in range(R)))

    def test_encoding_and_syndrome(self):
        rng = random.Random(0xBC31)
        messages = [0, (1 << K) - 1] + [1 << i for i in range(K)]
        messages += [rng.getrandbits(K) for _ in range(4096)]
        for message in messages:
            word = encode(message)
            self.assertEqual(word >> R, message)
            self.assertEqual(syndrome(word), 0)
            self.assertEqual(poly_mod(word), 0)
        for _ in range(4096):
            word = rng.getrandbits(N)
            self.assertEqual(syndrome(word), poly_mod(word))

    def test_minimum_distance_bound(self):
        # All nonzero errors of weight <= 4 must have nonzero syndrome (d >= 5).
        for weight in range(1, 5):
            for indices in combinations(range(N), weight):
                self.assertNotEqual(syndrome(sum(1 << i for i in indices)), 0)


class ORBGRANDTests(unittest.TestCase):
    def test_counts_and_order(self):
        patterns = candidates()
        self.assertEqual(len(patterns), 352)
        self.assertEqual(Counter(map(len, patterns)), {0: 1, 1: 20, 2: 90, 3: 147, 4: 94})
        self.assertEqual(len(set(patterns)), 352)
        keys = [(sum(p), len(p), *reversed(p[1:])) for p in patterns]
        self.assertEqual(keys, sorted(keys))
        for weight, count in [(2, 9), (3, 24), (4, 23)]:
            self.assertEqual(sum(sum(p) == 20 and len(p) == weight for p in patterns), count)
        self.assertEqual(len(candidates(policy=ABBAS_SCHEDULE)), 363)
        self.assertEqual(candidates(policy=ABBAS_SCHEDULE)[1:32], tuple((i,) for i in range(1, 32)))

    def test_quantization_and_ties(self):
        self.assertEqual([quantize(v) for v in [-9, -2, -0.0625, 0, 0.0625, 9]],
                         [-16, -16, -1, 0, 1, 15])
        self.assertEqual(hard_decision([0, -16, 15, 1, -1]), 0b01100)
        self.assertEqual(reliability_order([-16, 1, -1, 0, 15]), (3, 1, 2, 4, 0))

    def test_no_error_and_single_errors(self):
        word = encode(0x12345)
        for position in range(N):
            llrs = [12 if word >> i & 1 else -12 for i in range(N)]
            self.assertEqual(decode(llrs).codeword, word)
            llrs[position] = -1 if word >> position & 1 else 1
            result = decode(llrs)
            self.assertEqual(result.codeword, word)
            self.assertEqual(result.ranks, (1,))
            self.assertEqual(result.queries, 2)

    def test_full_small_codebook_reference(self):
        # Exhaust all received words of Hamming(7,4), against all 16 codewords.
        g, n, r = 0xB, 7, 3
        columns = tuple(poly_mod(1 << i, g) for i in range(n))
        codebook = [word for word in range(1 << n) if poly_mod(word, g) == 0]
        self.assertEqual(len(codebook), 16)
        for order in [tuple(range(n)), (4, 1, 6, 0, 5, 2, 3)]:
            for received in range(1 << n):
                llrs = [0] * n
                for rank, index in enumerate(order, 1):
                    llrs[index] = rank if received >> index & 1 else -rank
                for policy in (STRICT_LW, ABBAS_SCHEDULE):
                    def key(word):
                        ranks = tuple(rank for rank, index in enumerate(order, 1)
                                      if (word ^ received) >> index & 1)
                        if not ranks:
                            return (0, 0, 0)
                        if policy == ABBAS_SCHEDULE and len(ranks) == 1:
                            return (1, ranks[0], 0)
                        return (2, sum(ranks), len(ranks), *ranks[:-1])
                    expected = min(codebook, key=key)
                    actual = decode(llrs, policy, lw_max=28, hw_max=7,
                                    columns=columns, parity_bits=r)
                    self.assertFalse(actual.failed)
                    self.assertEqual(actual.codeword, expected)

    def test_directed_search_boundaries(self):
        frames = dict(make_frames(random.Random(SEED), 0))
        for weight in (2, 3, 4):
            result = decode(frames[f"hit_hw{weight}"])
            self.assertEqual(len(result.ranks), weight)
        last = decode(frames["last_candidate"])
        self.assertEqual(last.ranks, candidates()[-1])
        self.assertEqual(last.queries, 352)
        failed = decode(frames["exhausted"])
        self.assertTrue(failed.failed)
        self.assertEqual(failed.queries, 352)
        self.assertEqual(failed.codeword, hard_decision(frames["exhausted"]))
        llrs = frames["multiple_hits"]
        sc = syndrome(hard_decision(llrs))
        matches = [i for i, value in enumerate(pattern_syndromes(reliability_order(llrs)), 1) if value == sc]
        self.assertGreater(len(matches), 1)
        self.assertEqual(decode(llrs).queries, matches[0])

    def test_policies_are_distinct(self):
        frames = dict(make_frames(random.Random(SEED), 0))
        llrs = frames["exhausted"]
        self.assertTrue(decode(llrs).failed)
        self.assertFalse(decode(llrs, ABBAS_SCHEDULE).failed)
        self.assertEqual(decode(llrs, ABBAS_SCHEDULE).ranks, (31,))


if __name__ == "__main__":
    unittest.main()

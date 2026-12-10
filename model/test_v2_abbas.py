import unittest
from model.orbgrand import candidates, ABBAS_SCHEDULE
from model.v2_abbas import batches, patterns, physical_lanes, SLOTS


class AbbasLayoutTests(unittest.TestCase):
    def test_figures_5_6(self):
        lanes=physical_lanes(20,0)
        self.assertEqual([sum(lane//SLOTS==b for lane in lanes) for b in range(6)], [9,8,6,5,3,2])

    def test_figure_9(self):
        self.assertEqual([len(physical_lanes(20,a)) for a in (1,2,3)],[14,7,2])

    def test_all_batches_against_combinations(self):
        seen=[]
        for lw,a in batches():
            actual=list(physical_lanes(lw,a).values())
            self.assertEqual(actual,patterns(lw,a),(lw,a))
            seen.extend(actual)
        self.assertEqual(len(seen),331)
        self.assertEqual(len(set(seen)),331)
        self.assertEqual(set(seen),{r for r in candidates() if len(r)>1})

    def test_search_counts(self):
        self.assertEqual(len(candidates()),352)
        self.assertEqual(len(candidates(policy=ABBAS_SCHEDULE)),363)


if __name__=='__main__':
    unittest.main()

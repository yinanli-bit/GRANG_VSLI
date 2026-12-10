"""Synthetic parser fixtures only; never write them into hardware evidence paths."""
import csv
from pathlib import Path
import tempfile
import unittest
from scripts.v2.check_capture import inspect_capture


class V2CaptureTests(unittest.TestCase):
    def fixture(self,path,expected,control=0x640,actual=1):
        counts=sum(expected[name]<<(9*i) for i,name in enumerate(
            ['frame_index','frames','passed','failed','decode_failures','timeouts']))
        cycles=(expected['last_cycles']<<16)|(expected['max_cycles']<<32)|(expected['total_cycles']<<48)
        with path.open('w',newline='') as stream:
            writer=csv.writer(stream)
            writer.writerow(['debug_control','debug_counts','debug_cycles','debug_actual','debug_expected'])
            writer.writerow(['HEX']*5)
            writer.writerow([f'{value:x}' for value in [control,counts,cycles,actual,1]])

    def test_policy_specific_counts(self):
        expected=dict(frame_index=2,frames=3,passed=3,failed=0,decode_failures=1,timeouts=0,last_cycles=4,max_cycles=9,total_cycles=17)
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'synthetic_fixture.csv'
            self.fixture(path,expected)
            config={'stage':'synthetic','expected_terminal':expected}
            self.assertTrue(inspect_capture(path,config)['hardware_verified'])
            config['expected_terminal']={**expected,'decode_failures':2}
            with self.assertRaises(AssertionError): inspect_capture(path,config)

    def test_incomplete_rejected(self):
        expected=dict(frame_index=0,frames=1,passed=1,failed=0,decode_failures=0,timeouts=0,last_cycles=1,max_cycles=1,total_cycles=1)
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'synthetic_fixture.csv'
            self.fixture(path,expected,control=0)
            with self.assertRaises(AssertionError): inspect_capture(path,{'stage':'synthetic','expected_terminal':expected})

    def test_mismatched_word_rejected(self):
        expected=dict(frame_index=0,frames=1,passed=1,failed=0,decode_failures=0,timeouts=0,last_cycles=1,max_cycles=1,total_cycles=1)
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'synthetic_fixture.csv'
            self.fixture(path,expected,actual=2)
            with self.assertRaises(AssertionError): inspect_capture(path,{'stage':'synthetic','expected_terminal':expected})


if __name__=='__main__': unittest.main()

"""Synthetic parser fixtures only; these tests are not FPGA measurements."""

import csv
from pathlib import Path
import tempfile
import unittest

from scripts.check_hardware_capture import inspect_capture


class CaptureCheckerTests(unittest.TestCase):
    def capture(self,passed=299,complete=True):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name)/'fixture.csv'
        control = (int(complete) << 9) | (1 << 10)
        counts = 298 | (299 << 9) | (passed << 18) | ((299-passed) << 27) | (138 << 36)
        with path.open('w',newline='') as stream:
            writer = csv.writer(stream)
            writer.writerow(['Sample','debug_control[11:0]','debug_counts[53:0]','debug_cycles[79:0]',
                             'debug_actual[52:0]','debug_expected[52:0]'])
            writer.writerow(['Radix - UNSIGNED','HEX','HEX','HEX','HEX','HEX'])
            writer.writerow(['0',f'{control:x}',f'{counts:x}','0','123','123'])
        return path

    def test_complete_fixture(self):
        self.assertEqual(inspect_capture(self.capture())['result']['passed'],299)

    def test_failed_fixture_rejected(self):
        with self.assertRaises(AssertionError): inspect_capture(self.capture(passed=298))

    def test_incomplete_fixture_rejected(self):
        with self.assertRaises(AssertionError): inspect_capture(self.capture(complete=False))


if __name__ == '__main__':
    unittest.main()

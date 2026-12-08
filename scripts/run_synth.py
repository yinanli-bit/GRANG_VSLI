"""Create the review project and synthesize the V1 baseline out of context."""

import argparse
import os
from run_sim import ROOT, run, vivado_bin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--part", default="xc7z020clg400-2",
                        help="provisional reference part; confirm actual board before implementation")
    parser.add_argument("--vivado-bin")
    args = parser.parse_args()
    directory = ROOT / "build" / "vivado_batch"
    directory.mkdir(parents=True, exist_ok=True)
    report = ROOT / "reports" / "v1" / "synthesis"
    report.mkdir(parents=True, exist_ok=True)
    binary = vivado_bin(args.vivado_bin) / ("vivado.bat" if os.name == "nt" else "vivado")
    output = run([binary, "-mode", "batch", "-nojournal", "-source",
                  (ROOT / "scripts/baseline.tcl").as_posix(), "-tclargs", args.part],
                 directory, report / "vivado.txt")
    if "BASELINE_SYNTH_PASS" not in output:
        raise RuntimeError("Vivado did not complete baseline synthesis")


if __name__ == "__main__":
    main()

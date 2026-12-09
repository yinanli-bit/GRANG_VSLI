"""Independent V1 OOC implementation experiments, with immutable result folders."""

import argparse
import hashlib
import json
import os
from datetime import datetime
from pathlib import Path

from run_sim import ROOT, run, vivado_bin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--period", type=float, required=True, help="clock period in ns")
    parser.add_argument("--name", help="new experiment name; existing results are never overwritten")
    parser.add_argument("--vivado-bin")
    parser.add_argument("--rtl-filelist",type=Path,default=ROOT/'scripts/rtl.f')
    args = parser.parse_args()
    if args.period <= 0:
        parser.error("period must be positive")
    name = args.name or f"ooc_{args.period:g}ns_{datetime.now():%Y%m%d_%H%M%S}"
    if Path(name).name != name or name in (".", ".."):
        parser.error("name must be one directory name")
    build = ROOT / "build/v1_impl" / name
    report = ROOT / "reports/v1_impl" / name
    if build.exists() or report.exists():
        parser.error("experiment already exists; choose a new --name")
    report.mkdir(parents=True)
    build.mkdir(parents=True)
    listing = args.rtl_filelist.resolve()
    files = [ROOT / line for line in listing.read_text().splitlines() if line]
    provenance = {"period_ns": args.period, "part": "xc7z020clg400-2", "mode": "OOC", "rtl_filelist":str(listing),
                  "source_sha256": {p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}}
    (report/'provenance.json').write_text(json.dumps(provenance, indent=2)+'\n')
    binary = vivado_bin(args.vivado_bin) / ("vivado.bat" if os.name == "nt" else "vivado")
    output = run([binary, "-mode", "batch", "-nojournal", "-source",
                  (ROOT/'scripts/implementation.tcl').as_posix(), "-tclargs", str(args.period), name,listing.as_posix()],
                 build, report/'vivado.txt')
    if "OOC_IMPLEMENTATION_COMPLETE period_ns=" not in output:
        raise RuntimeError("implementation did not finish")


if __name__ == "__main__":
    main()

"""Run one isolated V3 self-check or Vivado implementation. No device access."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from run_sim import ROOT, run, vivado_bin

VECTORS = ROOT/"tb/v3/vectors"
SCRIPTS = ROOT/"scripts/v3"
TESTS = {"sort": "tb_sort", "multi": "tb_multi", "top": "tb_top", "bist": "tb_board_v2"}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("design", choices=["stream", "parallel"])
    parser.add_argument("task", choices=[*TESTS, "ooc", "board"])
    parser.add_argument("name")
    parser.add_argument("--period", type=float)
    args = parser.parse_args()
    if args.task == "ooc":
        if not args.period or args.period <= 0:
            parser.error("specify a positive OOC period in ns")
    elif args.period is not None:
        parser.error("only OOC uses --period")
    if Path(args.name).name != args.name or args.name in ("", ".."):
        parser.error("use a new experiment directory name")
    design, task = args.design, args.task
    period = args.period if task == "ooc" else 20.0 if task == "board" else None
    relative = Path(design)/("simulation" if task in TESTS else task)/args.name
    build, reports = ROOT/"build/v3"/relative, ROOT/"reports/v3"/relative
    if build.exists() or reports.exists():
        parser.error("choose a new experiment name")
    build.mkdir(parents=True)
    reports.mkdir(parents=True)
    listing = SCRIPTS/(design+".f")
    sources = [ROOT/s for s in listing.read_text().splitlines() if s]
    files = [listing, Path(__file__), ROOT/"scripts/run_sim.py"]
    if task in ("board", "bist"):
        sources += [ROOT/s for s in (ROOT/"board/rtl.f").read_text().splitlines() if s]
        files += [ROOT/"board/rtl.f", VECTORS/"frames.mem", ROOT/"tb/v2/tb_board_v2.sv"]
    if task in TESTS:
        tb = TESTS[task]
        sources.append(ROOT/("tb/v2" if task == "bist" else "tb/v3")/(tb+".sv"))
        files += list(VECTORS.glob("*.mem")) + [VECTORS/"counts.svh"]
    else:
        script = SCRIPTS/("ooc.tcl" if task == "ooc" else "board_build.tcl")
        files += [script, ROOT/"scripts/implementation_reports.tcl"]
        if task == "board":
            files += [ROOT/"board/ax7020.xdc", VECTORS/"manifest.json"]
    provenance = dict(base_commit="2180d015321a4ca1553d378541e195b7a2ae8d44", design=design,
                      task=task, period_ns=period, part="xc7z020clg400-2",
                      source_sha256={p.relative_to(ROOT).as_posix(): sha(p) for p in files+sources})
    (reports/"provenance.json").write_text(json.dumps(provenance, indent=2)+"\n")

    def invoke(tool, arguments, log):
        binary = vivado_bin()/(tool+(".bat" if os.name == "nt" else ""))
        return run([binary, *arguments], build, reports/(log+".txt"))

    if task in TESTS:
        if task == "bist":
            shutil.copyfile(VECTORS/"frames.mem", build/"frames.mem")
        invoke("xvlog", ["-sv", "-i", ROOT, "-d", design.upper(), *sources], "compile")
        invoke("xelab", ["--debug", "typical", "--mt", "off", "work."+tb, "-s", tb], "elaborate")
        tcl = build/"simulate.tcl"
        tcl.write_text(f"log_wave /{tb}/dut/*\nrun all\nquit\n")
        out = invoke("xsim", [tb, "-testplusarg", "VECTORS="+VECTORS.as_posix(),
                              "-tclbatch", tcl.as_posix()], "simulate")
        if "PASS "+tb not in out or "Fatal:" in out:
            raise RuntimeError("self-check failed")
        for p in build.glob("*.csv"):
            shutil.copyfile(p, reports/p.name)
        return

    out = invoke("vivado", ["-mode", "batch", "-nojournal", "-source", script.as_posix(),
                            "-tclargs", design, args.name, str(period), listing.as_posix()], "vivado")
    if ("V3_OOC_COMPLETE" if task == "ooc" else "BOARD_BITSTREAM_READY") not in out:
        raise RuntimeError("implementation did not complete")
    if task == "board":
        manifest = json.loads((VECTORS/"manifest.json").read_text())
        config = dict(design=design, policy=manifest["policy"], frames=manifest["frame_count"],
                      expected_decode_failures=manifest["expected_decode_failures"],
                      programmed=False, hardware_verified=False, period_ns=period,
                      artifact_sha256={f: sha(build/f) for f in ("ax7020_bist.bit", "ax7020_bist.ltx", "routed.dcp")})
        (reports/"ready_to_program.json").write_text(json.dumps(config, indent=2)+"\n")


if __name__ == "__main__":
    main()

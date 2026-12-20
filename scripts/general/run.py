"""Isolated behavioral, OOC and board runs for one lane count. No device access."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from run_sim import ROOT, run, vivado_bin
from general.frozen import BASE, export

SCRIPTS = ROOT/"scripts/general"
VECTORS = ROOT/"tb/general/vectors"


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("design", choices=["l4", "l8"])
    ap.add_argument("task", choices=["ooc", "board", "rows", "priority", "top", "bist"])
    ap.add_argument("name")
    ap.add_argument("--period", type=float)
    args = ap.parse_args()
    design, task, name = args.design, args.task, args.name
    if not name or Path(name).name != name or name=="..":
        ap.error("specify a new run name")
    if task=="ooc" and (not args.period or args.period<=0):
        ap.error("specify --period in ns")
    board = task in ("board","bist")
    simulation = task not in ("ooc","board")
    period = 20.0 if board and args.period is None else args.period
    if task!="ooc" and args.period is not None and not (board and period in (10,20)):
        ap.error("board and bist support --period 20 or 10 ns")
    doubled = board and period==10
    if doubled and design!="l8":
        ap.error("100 MHz BIST requires L8")
    suffix = Path(design)/("simulation" if simulation else task)/name
    build, report = ROOT/"build/general"/suffix, ROOT/"reports/general"/suffix
    if build.exists() or report.exists():
        ap.error("choose a new run name")
    listing = export() if board and design=="l8" else SCRIPTS/"rtl.f"
    sources = [ROOT/p for p in listing.read_text().splitlines() if p]
    files = [listing, ROOT/"scripts/run_sim.py", Path(__file__)]
    if board:
        sources += [ROOT/"board/general/ax7020_general.sv"]
        if doubled:
            sources += [ROOT/"board/general/ax7020_l8_100.sv"]
        files += [VECTORS/"program.mem", VECTORS/"counts.svh", ROOT/"board/ax7020.xdc"]
    if simulation:
        tb = "tb_bist_100" if doubled else "tb_"+task
        sources += [ROOT/"tb/general"/(tb+".sv")]
        files += list(VECTORS.glob("*.mem"))+[VECTORS/"counts.svh"]
    else:
        script = SCRIPTS/(task+".tcl")
        files += [script, ROOT/"scripts/implementation_reports.tcl"]
    build.mkdir(parents=True)
    report.mkdir(parents=True)
    provenance = dict(design=design, task=task, period_ns=period, part="xc7z020clg400-2",
                      base_commit=BASE if board and design=="l8" else "6cc12b4b3f658aaf6ccf81287357641938d16ee1",
                      source_sha256={p.relative_to(ROOT).as_posix():sha(p) for p in files+sources})
    (report/"provenance.json").write_text(json.dumps(provenance,indent=2)+"\n")

    def invoke(tool, arguments, log):
        return run([vivado_bin()/(tool+".bat"), *arguments],build,report/(log+".txt"))

    if simulation:
        for path in VECTORS.glob("*.mem"):
            shutil.copyfile(path,build/path.name)
        if doubled:
            sources.append(vivado_bin().parent/"data/verilog/src/glbl.v")
        invoke("xvlog", ["-sv","-i",ROOT,"-d","LANES="+design[1:],*sources],"compile")
        libs = ["-L","unisims_ver","-L","secureip","work.glbl"] if doubled else []
        invoke("xelab", ["--debug","typical","--mt","off","work."+tb,*libs,"-s",tb],"elaborate")
        (build/"test.tcl").write_text(f"log_wave /{tb}/dut/*\nrun all\nquit\n")
        out = invoke("xsim",[tb,"-tclbatch","test.tcl"],"simulate")
        if "PASS "+tb not in out or "Fatal:" in out:
            raise RuntimeError("XSim self-check failed")
        for p in build.glob("*.csv"):
            shutil.copyfile(p,report/p.name)
    else:
        out = invoke("vivado",["-mode","batch","-nojournal","-source",script.as_posix(),"-tclargs",
                               design,name,str(period),listing.as_posix()],"vivado")
        if ("BOARD_BITSTREAM_READY" if board else "GENERAL_OOC_COMPLETE") not in out:
            raise RuntimeError("incomplete Vivado run")
        if board:
            status = dict(design=design, period_ns=period, programmed=False, hardware_verified=False,
                          artifact_sha256={s:sha(build/s) for s in ("general.bit","general.ltx","routed.dcp")})
            (report/"ready.json").write_text(json.dumps(status,indent=2)+"\n")


if __name__ == "__main__":
    main()

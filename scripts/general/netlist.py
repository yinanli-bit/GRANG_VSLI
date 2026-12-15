"""Compare routed OOC functional simulation with Golden and RTL cycles (no SDF)."""
import argparse
import csv
import json
import shutil
from pathlib import Path
from run import ROOT, VECTORS, run, sha, vivado_bin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("design", choices=["l4", "l8"])
    parser.add_argument("experiment")
    parser.add_argument("name")
    parser.add_argument("--rtl", default="final_top")
    args = parser.parse_args()
    for label in (args.experiment, args.name, args.rtl):
        if Path(label).name != label or label in ("", ".."):
            parser.error("invalid experiment name")
    base = ROOT/"build/general"/args.design
    report = ROOT/"reports/general"/args.design/"simulation"
    dcp = base/"ooc"/args.experiment/"routed.dcp"
    rtl = report/args.rtl/"frames.csv"
    build = base/"simulation"/args.name
    target = report/args.name
    if not dcp.exists() or not rtl.exists():
        parser.error("need a routed checkpoint and RTL cycle results")
    if build.exists() or target.exists():
        parser.error("choose a new run name")
    build.mkdir(parents=True)
    target.mkdir(parents=True)
    tools = vivado_bin()
    tb = ROOT/"tb/general/tb_netlist.sv"
    shutil.copyfile(VECTORS/"program.mem", build/"program.mem")
    (build/"export.tcl").write_text("set_param general.maxThreads 2\nopen_checkpoint {" +
        dcp.as_posix() + "}\nwrite_verilog -mode funcsim netlist.v\nclose_design\n")
    run([tools/"vivado.bat", "-mode", "batch", "-nojournal", "-source", "export.tcl"],
        build, target/"export.txt")
    run([tools/"xvlog.bat", "netlist.v", tools.parent/"data/verilog/src/glbl.v"],
        build, target/"compile_netlist.txt")
    run([tools/"xvlog.bat", "-sv", "-i", ROOT, tb], build, target/"compile_tb.txt")
    run([tools/"xelab.bat", "work.tb_netlist", "work.glbl", "-L", "unisims_ver",
         "-L", "unimacro_ver", "-L", "secureip", "-s", "routed_sim"], build, target/"elaborate.txt")
    out = run([tools/"xsim.bat", "routed_sim", "-R"], build, target/"simulate.txt")
    if "PASS tb_netlist" not in out or "Fatal:" in out:
        raise RuntimeError("netlist did not pass")
    result = target/"netlist_cycles.csv"
    shutil.copyfile(build/result.name, result)
    with result.open() as a, rtl.open() as b:
        actual = list(csv.DictReader(a))
        ref = [dict(frame=r["frame"], cycles=r["cycles"]) for r in csv.DictReader(b)]
    assert actual and actual == ref
    hashes = {p.relative_to(ROOT).as_posix(): sha(p) for p in
              [dcp, rtl, tb, Path(__file__), VECTORS/"program.mem", VECTORS/"counts.svh", result]}
    (target/"comparison.json").write_text(json.dumps(dict(frames=len(actual), matches_rtl=True,
        mode="routed funcsim, no SDF", sha256=hashes), indent=2)+"\n")


if __name__ == "__main__":
    main()

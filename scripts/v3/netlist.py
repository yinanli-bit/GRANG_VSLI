"""Compare routed OOC functional simulation with Golden and RTL cycles (no SDF)."""
import argparse
import csv
import json
import shutil
from run import ROOT, VECTORS, run, sha, vivado_bin


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("design", choices=["stream", "parallel"])
    parser.add_argument("experiment")
    parser.add_argument("name")
    parser.add_argument("--rtl", default="top_01")
    args = parser.parse_args()
    base = ROOT/"build/v3"/args.design
    report = ROOT/"reports/v3"/args.design/"simulation"
    dcp = base/"ooc"/args.experiment/"routed.dcp"
    rtl = report/args.rtl/"frame_cycles.csv"
    build = base/"simulation"/args.name
    target = report/args.name
    if not dcp.exists() or not rtl.exists():
        parser.error("need a routed checkpoint and RTL cycle results")
    build.mkdir(parents=True)
    target.mkdir(parents=True)
    tools = vivado_bin()
    tb = ROOT/"tb/v3/tb_netlist.sv"
    shutil.copyfile(VECTORS/"frames.mem", build/"frames.mem")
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
    assert len(actual) == 299 and actual == ref
    hashes = {p.relative_to(ROOT).as_posix(): sha(p) for p in
              [dcp, rtl, tb, VECTORS/"frames.mem", VECTORS/"counts.svh", result]}
    (target/"comparison.json").write_text(json.dumps(dict(frames=len(actual), matches_rtl=True,
        mode="routed funcsim, no SDF", sha256=hashes), indent=2)+"\n")


if __name__ == "__main__":
    main()

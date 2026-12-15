"""Reconcile the archived V3-General runs. Use --artifacts on the build machine."""
import argparse
import csv
import hashlib
import json
import re
import sys
from run import ROOT, VECTORS, sha
from summarize_impl import extract, table_value

sys.path.insert(0, str(ROOT))
from model.general_vectors import patterns

REPORT = ROOT/"reports/general"


def check_sources(paths):
    for path, digest in paths.items():
        lf = (ROOT/path).read_bytes().replace(b"\r\n", b"\n")
        assert any(hashlib.sha256(data).hexdigest() == digest
                   for data in (lf, lf.replace(b"\n", b"\r\n"))), path


def read(path):
    with path.open(newline="") as f:
        return [{k:int(v) for k,v in row.items()} for row in csv.DictReader(f)]


def save(name, rows):
    with (REPORT/name).open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(dict.fromkeys(k for r in rows for k in r)))
        writer.writeheader()
        writer.writerows(rows)


def physical(pats, n, q, lanes):
    # Count legal candidates through the entire winning group, including
    # other lanes after the reference hit. Disabled lanes do not count.
    if q == 1:
        return 1
    if q <= n+1:
        return n+1

    def group(t):
        return sum(t), t[2:], (t[1]-1)//lanes
    while q < len(pats) and group(pats[q]) == group(pats[q-1]):
        q += 1
    return q


def profiles(d, manifest, artifacts):
    sim = REPORT/d/"simulation"
    for run in ("rows_01", "priority_01", "top_02", "netlist_01", *(["bist_01"] if d=="g19" else [])):
        log = (sim/run/"simulate.txt").read_text(encoding="utf-8")
        assert "PASS tb_"+run.split("_")[0] in log and "Fatal:" not in log
        if run != "netlist_01":
            check_sources(json.loads((sim/run/"provenance.json").read_text())["source_sha256"])
    comparison = json.loads((sim/"netlist_01/comparison.json").read_text())
    for path, digest in comparison["sha256"].items():
        if path.startswith("build/"):
            if artifacts:
                assert sha(ROOT/path)==digest
        else:
            check_sources({path:digest})
    rows = read(sim/"top_02/frames.csv")
    assert len(rows)==manifest["counts"]["FRAMES"]==comparison["frames"]
    assert sum(r["failed"] for r in rows)==manifest["counts"]["FAILURES"]
    cycles = [dict(frame=i,cycles=r["cycles"]) for i,r in enumerate(rows)]
    assert cycles==read(sim/"netlist_01/netlist_cycles.csv")
    if d=="g19":
        assert cycles==read(sim/"bist_01/bist.csv")
    sweeps = read(sim/"rows_01/rows.csv")
    assert sum(s["candidates"] for s in sweeps)==manifest["counts"]["TUPLES"]
    for s in sweeps:
        assert len(patterns(s["n"],s["lw"],s["hw"]))==1+s["n"]+s["candidates"]
    bch = read(ROOT/"reports/v3/parallel/simulation/top_01/frame_cycles.csv")
    for i, p in enumerate(manifest["profiles"]):
        a = rows[p["first"]:p["first"]+p["frames"]]
        pats = patterns(p["n"],p["lw"],p["hw"])
        assert len(pats)==p["candidates"] and len(a)==p["frames"]
        assert sum(r["failed"] for r in a)==p["fail"]
        if p["name"]=="bch31":
            assert [(r["queries"],r["failed"]) for r in a]==[(r["reference_queries"],r["failed"]) for r in bch]
        for j,r in enumerate(a):
            assert r["profile"]==i and r["frame"]==p["first"]+j
            assert r["physical"]==physical(pats,p["n"],r["queries"],int(d[1:]))
        c = [r["cycles"] for r in a]
        avg = sum(c)/len(c)
        stats = {k:sum(r[k] for r in a) for k in ("physical","queries","batches","rank_outputs","stalls")}
        result = dict(design=d, **p, **stats, total_cycles=sum(c), mean_cycles=avg, max_cycles=max(c))
        for mhz in (50,100):
            result[f"latency_us_{mhz}"] = avg/mhz
            result[f"info_mbps_{mhz}"] = p["k"]*mhz/(avg+1)
            result[f"coded_mbps_{mhz}"] = p["n"]*mhz/(avg+1)
        yield result


def implementation(path, artifacts):
    d = path.parents[1].name
    board = path.parent.name=="board"
    routed = extract(path, board)
    check_sources(routed["source_sha256"])
    assert routed["synthesis_clock_constrained"] and not routed["routing_errors"]
    if board:
        ready = json.loads((path/"ready.json").read_text())
        assert routed["timing_met"] and not ready["programmed"] and not ready["hardware_verified"]
        if artifacts:
            for name, digest in ready["artifact_sha256"].items():
                assert sha(ROOT/"build/general"/path.relative_to(REPORT)/name)==digest
    else:
        text = (path/"timing_synth.rpt").read_text()
        slack = re.search(r"^\s*(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+\s+"
                          r"(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+", text, re.M)
        util = (path/"utilization_synth.rpt").read_text().replace("Slice LUTs*", "Slice LUTs")
        yield dict(design=d, phase="synthesis", kind="OOC", experiment=path.name,
                   frequency_mhz=routed["frequency_mhz"], lut=int(table_value(util,"Slice LUTs")),
                   ff=int(table_value(util,"Slice Registers")), bram36_equivalent=table_value(util,"Block RAM Tile"),
                   dsp=int(table_value(util,"DSPs")), **dict(zip("wns_ns tns_ns whs_ns ths_ns".split(),map(float,slack.groups()))))
    # Whitelist physical data only. The legacy extract() also computes V1-specific latency.
    fields = ("kind experiment frequency_mhz lut ff bram36_equivalent dsp wns_ns tns_ns whs_ns ths_ns "
              "timing_met routing_errors estimated_total_power_w estimated_dynamic_power_w "
              "estimated_static_power_w setup_start setup_end hold_start hold_end")
    critical = (path/"critical_setup.rpt").read_text()
    delays = re.search(r"Data Path Delay:\s*([\d.]+)ns.*logic ([\d.]+)ns.*route ([\d.]+)ns",critical)
    yield dict(design=d, phase="routed", **{k:routed[k] for k in fields.split()},
               **dict(zip(("path_ns","logic_ns","route_ns"),map(float,delays.groups()))),
               levels=int(re.search(r"Logic Levels:\s*(\d+)",critical)[1]))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--artifacts", action="store_true", help="also verify ignored DCP, BIT and LTX")
    args = parser.parse_args()
    manifest = json.loads((VECTORS/"profiles.json").read_text())
    measurements, results = [], []
    for d in ("g4","g19"):
        for period in (20,10,9,8):
            measurements.extend(implementation(REPORT/d/"ooc"/f"clk{period}",args.artifacts))
            if period>=10:
                assert measurements[-1]["timing_met"]
        results.extend(profiles(d,manifest,args.artifacts))
    measurements.extend(implementation(REPORT/"g19/board/ax7020_50mhz",args.artifacts))
    save("implementation.csv",measurements)
    save("profiles.csv",results)
    print(f"Verified {len(results)} profile runs and {len(measurements)} implementation records")


if __name__=="__main__":
    main()

"""Reconcile the archived V3-General runs. Use --artifacts on the build machine."""
import argparse
from collections import Counter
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


def physical(pats, n, lanes):
    # Group the independent Golden tuples by band, HW and increasing prefix.
    # The smallest legal second-largest rank starts the first packed block.
    if n+1==len(pats):
        return [1]+[n+1]*n, 0
    # The maximum feasible weight equals the weight of the final tuple.
    offset = 3-(sum(pats[-1])-3)%4

    def group(t):
        return (sum(t)-3+offset)//4, len(t), *reversed(t[2:])
    starts = {}
    for t in pats[n+1:]:
        g = group(t)
        starts[g] = min(starts.get(g, t[1]), t[1])

    def block(t):
        g = group(t)
        return (*g, (t[1]-starts[g])//lanes)

    counts = Counter(block(t) for t in pats[n+1:])
    end, band_end = {}, {}
    checked = n+1
    for key in sorted(counts):
        checked += counts[key]
        end[key] = band_end[key[0]] = checked
    # Only a hit at the bottom LW allows immediate retirement.
    sizes = [1] + [n+1]*n
    for t in pats[n+1:]:
        key = block(t)
        sizes.append(end[key] if sum(t)==3 or (sum(t)-3+offset)%4==0 else band_end[key[0]])
    return sizes, len(counts)


def profiles(d, manifest, artifacts, passed):
    sim = REPORT/d/"simulation"
    for run in ("final_rows", "final_priority", "final_top", "netlist", *(["split_bist"] if d=="l8" else [])):
        log = (sim/run/"simulate.txt").read_text(encoding="utf-8")
        assert "PASS tb_"+run.split("_")[-1] in log and "Fatal:" not in log
        if run != "netlist":
            check_sources(json.loads((sim/run/"provenance.json").read_text())["source_sha256"])
    comparison = json.loads((sim/"netlist/comparison.json").read_text())
    for path, digest in comparison["sha256"].items():
        if path.startswith("build/"):
            if artifacts:
                assert sha(ROOT/path)==digest
        else:
            check_sources({path:digest})
    rows = read(sim/"final_top/frames.csv")
    assert len(rows)==manifest["counts"]["FRAMES"]==comparison["frames"]
    assert sum(r["failed"] for r in rows)==manifest["counts"]["FAILURES"]
    cycles = [dict(frame=i,cycles=r["cycles"]) for i,r in enumerate(rows)]
    assert cycles==read(sim/"netlist/netlist_cycles.csv")
    if d=="l8":
        assert cycles==read(sim/"split_bist/bist.csv")==read(sim/"final_bist/bist.csv")
    sweeps = read(sim/"final_rows/rows.csv")
    assert sum(s["candidates"] for s in sweeps)==manifest["counts"]["TUPLES"]
    lanes = int(d[1:])
    for s in sweeps:
        pats = patterns(s["n"],s["lw"],s["hw"])
        assert len(pats)==1+s["n"]+s["candidates"]
        assert physical(pats,s["n"],lanes)[1]==s["batches"]
    bch = read(ROOT/"reports/v3/parallel/simulation/top_01/frame_cycles.csv")
    baseline = read(REPORT/"g19/simulation/top_02/frames.csv")
    assert len(baseline)==805
    for old, new in zip(baseline,rows):
        assert all(old[key]==new[key] for key in ("frame","profile","failed","queries"))
    for i, p in enumerate(manifest["profiles"]):
        a = rows[p["first"]:p["first"]+p["frames"]]
        pats = patterns(p["n"],p["lw"],p["hw"])
        assert len(pats)==p["candidates"] and len(a)==p["frames"]
        assert sum(r["failed"] for r in a)==p["fail"]
        if p["name"]=="bch31":
            assert [(r["queries"],r["failed"]) for r in a]==[(r["reference_queries"],r["failed"]) for r in bch]
        expected, _ = physical(pats,p["n"],lanes)
        for j,r in enumerate(a):
            assert r["profile"]==i and r["frame"]==p["first"]+j
            assert r["physical"]==expected[r["queries"]-1]
        c = [r["cycles"] for r in a]
        avg = sum(c)/len(c)
        stats = {k:sum(r[k] for r in a) for k in ("physical","queries","batches","rank_outputs","stalls")}
        multi = sum(r["physical"]-p["n"]-1 for r in a if r["batches"])
        utilization = multi/(4*lanes*stats["batches"]) if stats["batches"] else None
        result = dict(design=d, lane_utilization=utilization, **p, **stats, total_cycles=sum(c), mean_cycles=avg, max_cycles=max(c))
        for mhz in passed:
            result[f"latency_us_{mhz}"] = avg/mhz
            result[f"info_mbps_{mhz}"] = p["k"]*mhz/(avg+1)
            result[f"coded_mbps_{mhz}"] = p["n"]*mhz/(avg+1)
        yield result


def implementation(path, artifacts):
    d = path.parents[1].name
    board = path.parent.name=="board"
    routed = extract(path, board)
    # clk*/ram* are archived intermediate experiments. Only final* is current.
    if path.name.startswith(("final","split")):
        check_sources(routed["source_sha256"])
    assert routed["synthesis_clock_constrained"] and not routed["routing_errors"]
    if board:
        ready = json.loads((path/"ready.json").read_text())
        assert routed["timing_met"] and not ready["programmed"] and not ready["hardware_verified"]
        if artifacts:
            build = ROOT/"build/general"/path.relative_to(REPORT)
            for name, digest in ready["artifact_sha256"].items():
                assert sha(build/name)==digest
            if path.name=="split_50mhz":
                for name in ("control.mem", "payload.mem"):
                    assert sha(build/name)==sha(VECTORS/name)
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
    for d in ("l4","l8"):
        passed = []
        for prefix in ("clk","ram","final"):
            for period in ((20,10,9,8) if prefix=="final" else (10,)):
                path = REPORT/d/"ooc"/f"{prefix}{period}"
                measurements.extend(implementation(path,args.artifacts))
                if prefix=="final" and period in (20,10) and measurements[-1]["timing_met"]:
                    passed.append(1000//period)
        results.extend(profiles(d,manifest,args.artifacts,passed))
    for experiment in ("ax7020_50mhz","split_50mhz"):
        measurements.extend(implementation(REPORT/"l8/board"/experiment,args.artifacts))
    save("landslide_implementation.csv",measurements)
    save("landslide_profiles.csv",results)
    print(f"Verified {len(results)} profile runs and {len(measurements)} implementation records")


if __name__=="__main__":
    main()

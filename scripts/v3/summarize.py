"""Reconcile the V3 simulations, then compare actual, constrained Vivado runs."""
import argparse
import csv
import hashlib
import json
import re
from run import ROOT, VECTORS, sha
from summarize_impl import extract, table_value

REPORT = ROOT/"reports/v3"


def source_matches(path, digest):
    # Git worktrees may check out the same text with LF or CRLF.
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() == digest:
        return True
    lf = data.replace(b"\r\n", b"\n")
    return any(hashlib.sha256(text).hexdigest() == digest
               for text in (lf, lf.replace(b"\n", b"\r\n")))


def read_csv(path):
    with path.open(newline="") as stream:
        return [{k: int(v) for k, v in row.items()} for row in csv.DictReader(stream)]


def cycles(design, suffix):
    sim = REPORT/design/"simulation"
    rows = read_csv(sim/f"top_{suffix}/frame_cycles.csv")
    bist = read_csv(sim/f"bist_{suffix}/board_cycles.csv")
    gates = read_csv(sim/f"netlist_{suffix}/netlist_cycles.csv")
    baseline = read_csv(ROOT/"reports/v2/v2c/simulation/top_02/frame_cycles.csv")
    assert len(rows) == len(baseline) == 299
    assert bist == gates == [dict(frame=r["frame"], cycles=r["cycles"]) for r in rows]
    for r, v2 in zip(rows, baseline):
        assert all(r[k] == v2[k] for k in ("frame", "reference_queries", "failed"))
        short = r["reference_queries"] <= 32
        assert r["physical_checks"] == (v2["physical_checks"] if short or design=="stream" else 363)
    lengths = sorted(r["cycles"] for r in rows)
    return dict(frames=len(rows), total=sum(lengths), mean=sum(lengths)/len(rows),
                min=min(lengths), max=max(lengths), p50=lengths[len(rows)//2],
                p95=lengths[len(rows)*95//100], last=rows[-1]["cycles"],
                **{key: sum(r[key] for r in rows) for key in ("physical_checks", "reference_queries", "failed")})


def synthesis(directory, design, period):
    text = (directory/"timing_synth.rpt").read_text()
    match = re.search(r"^\s*(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+\s+"
                      r"(-?\d+\.\d+)\s+(-?\d+\.\d+)\s+\d+\s+\d+", text, re.M)
    wns, tns, whs, ths = map(float, match.groups())
    util = (directory/"utilization_synth.rpt").read_text().replace("Slice LUTs*", "Slice LUTs")
    return dict(stage=design, experiment=directory.name, phase="synthesis", period_ns=period,
                lut=int(table_value(util, "Slice LUTs")), ff=int(table_value(util, "Slice Registers")),
                bram36_equivalent=table_value(util, "Block RAM Tile"), dsp=int(table_value(util, "DSPs")),
                wns_ns=wns, tns_ns=tns, whs_ns=whs, ths_ns=ths)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--suffix", default="01", help="suffix of matching top, BIST and netlist runs")
    args = parser.parse_args()
    designs = ["stream", "parallel"]
    stats = {d: cycles(d, args.suffix) for d in designs}
    manifest = json.loads((VECTORS/"manifest.json").read_text())
    routed, synth = [], []
    for design in designs:
        c = stats[design]
        for path in sorted((REPORT/design).glob("*/*/timing_status.txt")):
            directory = path.parent
            board = directory.parent.name == "board"
            if not (directory/"vivado.txt").exists():
                continue
            row = extract(directory, board)
            for p, digest in row["source_sha256"].items():
                assert source_matches(ROOT/p, digest), f"source differs from {directory}: {p}"
            assert row["synthesis_clock_constrained"]
            period = row["period_ns"]
            speed = 21000 / (period * (c["mean"] + row["schedule_overhead_cycles"]))
            met = row["timing_met"]
            # The frozen parser defaults to V1 latencies. Replace all cycle-derived values.
            row.update(stage=design, phase="routed", policy=manifest["policy"],
                       mean_decoder_latency_us=c["mean"]*period/1000 if met else None,
                       max_decoder_latency_us=c["max"]*period/1000 if met else None,
                       nominal_information_throughput_mbps=speed,
                       information_throughput_mbps=speed if met else None,
                       reports=directory.relative_to(ROOT).as_posix(), hardware_verified=False)
            routed.append(row)
            if not board:
                synth.append(synthesis(directory, design, period))
            else:
                ready = json.loads((directory/"ready_to_program.json").read_text())
                assert met and not ready["programmed"] and not ready["hardware_verified"]
                assert ready["expected_decode_failures"] == c["failed"]
                for name, digest in ready["artifact_sha256"].items():
                    assert sha(ROOT/"build/v3"/directory.relative_to(REPORT)/name) == digest
                terminal = dict(frame_index=c["frames"]-1, frames=c["frames"], passed=c["frames"],
                                failed=0, decode_failures=c["failed"], timeouts=0, last_cycles=c["last"],
                                max_cycles=c["max"], total_cycles=c["total"])
                expected = dict(stage=design, purpose="Simulated expectations only", hardware_verified=False,
                                expected_terminal=terminal, rom_sha256=manifest["sha256"]["frames.mem"],
                                artifact_sha256=ready["artifact_sha256"])
                (directory/"capture_expectations.json").write_text(json.dumps(expected, indent=2)+"\n")

    data = dict(cycles=stats, synthesis=synth, routed=routed)
    (REPORT/"summary.json").write_text(json.dumps(data, indent=2)+"\n")
    v1 = json.loads((ROOT/"reports/v1_impl/summary.json").read_text())
    v2 = json.loads((ROOT/"reports/v2/summary.json").read_text())
    baseline = [dict(row, stage="v1", policy="STRICT_LW", phase="routed") for row in v1
                if row["synthesis_clock_constrained"] and row["period_ns"] in (10,20)]
    fields = ("stage policy experiment phase kind period_ns frequency_mhz lut ff bram36_equivalent dsp "
              "wns_ns tns_ns whs_ns ths_ns timing_met estimated_total_power_w mean_decoder_latency_us "
              "max_decoder_latency_us information_throughput_mbps setup_start setup_end").split()
    with (REPORT/"comparison.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(baseline + v2["routed"] + synth + routed)
    print(json.dumps(stats, indent=2))
    print("V3 synth/routed:", len(synth), len(routed))


if __name__ == "__main__":
    main()

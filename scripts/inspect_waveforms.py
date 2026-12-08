"""Check actual XSim VCD protocol samples; optionally plot four review windows."""

import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def samples(path):
    names, values = {}, {}
    time = 0
    with path.open() as stream:
        for line in stream:
            words = line.split()
            if words[:1] == ["$var"]:
                names[words[3]] = words[4]
            if words[:1] == ["$enddefinitions"]:
                break
        for line in stream:
            line = line.strip()
            if line.startswith("#"):
                yield time, values.copy()
                time = int(line[1:])
            elif line and line[0] in "01xz":
                values[names[line[1:]]] = line[0]
            elif line.startswith("b"):
                value, symbol = line[1:].split()
                values[names[symbol]] = value
        yield time, values.copy()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--plot", action="store_true", help="requires matplotlib")
    args = parser.parse_args()
    vectors = ROOT / "tb/vectors"
    manifest = json.loads((vectors / "manifest.json").read_text())
    expected = [int(line, 16) for line in (vectors / "expected.mem").read_text().splitlines()]
    last = next(i for i, frame in enumerate(manifest["frames"]) if frame["name"] == "last_candidate")
    exhausted = next(i for i, frame in enumerate(manifest["frames"]) if frame["name"] == "exhausted")
    sequence = [*range(manifest["frame_count"]), last, last, 0, 1]
    pending, completed, aborted, rising = None, [], [], []
    previous = {"clk": "0", "busy": "0", "done": "0", "rst": "1", "start": "0"}
    busy_starts = 0
    for time, values in samples(ROOT / "build/tb_orbgrand/protocol.vcd"):
        if values.get("clk") == "1" and previous.get("clk") == "0":
            if values["rst"] == "1":
                assert values["busy"] == values["done"] == values["decode_fail"] == "0"
                if pending is not None:
                    aborted.append({"accepted_ps": pending, "reset_ps": time})
                pending = None
            else:
                assert not (values["done"] == "1" and previous["done"] == "1"), "done wider than one clock"
                if previous["busy"] == "0" and values["start"] == "1":
                    assert pending is None and values["busy"] == "1"
                    pending = time
                elif previous["busy"] == "1" and values["start"] == "1":
                    busy_starts += 1
                if values["done"] == "1":
                    assert pending is not None and values["busy"] == "0"
                    index = sequence[len(completed)]
                    word = int(values["codeword_out"], 2)
                    failed = int(values["decode_fail"], 2)
                    assert word == (expected[index] & ((1 << 31) - 1))
                    assert failed == ((expected[index] >> 52) & 1)
                    completed.append({"frame": index, "accepted_ps": pending, "done_ps": time,
                                      "cycles": (time - pending) // 10000, "failed": failed})
                    pending = None
                if previous["busy"] == "0" and values["busy"] == "0" and values["done"] == "0":
                    assert values["codeword_out"] == previous["codeword_out"]
                    assert values["decode_fail"] == previous["decode_fail"]
            rising.append((time, values.copy()))
        previous = values
    assert len(completed) == len(sequence) and len(aborted) == 2 and pending is None
    assert completed[last]["cycles"] < completed[exhausted]["cycles"]
    summary = {"source": "build/tb_orbgrand/protocol.vcd", "timescale": "1ps",
               "completed": len(completed), "reset_aborts": aborted, "busy_start_edges": busy_starts,
               "fast_path": completed[0], "last_candidate": completed[last],
               "exhausted": completed[exhausted], "result": "PASS"}
    report = ROOT / "reports/v1"
    (report / "waveform_review.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary, indent=2))
    if args.plot:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        windows = [("Zero syndrome: 1 cycle", completed[0]["accepted_ps"], -2, 6),
                   (f"Last candidate: {completed[last]['cycles']} cycles", completed[last]["done_ps"], -6, 4),
                   (f"Exhausted: {completed[exhausted]['cycles']} cycles", completed[exhausted]["done_ps"], -6, 4),
                   ("Reset during search", aborted[1]["reset_ps"], -6, 5)]
        fig, axes = plt.subplots(2, 2, figsize=(13, 6), constrained_layout=True)
        signals = ["rst", "start", "busy", "done", "decode_fail"]
        for ax, (title, origin, low, high) in zip(axes.flat, windows):
            points = [(time, state) for time, state in rising
                      if low - 1 <= (time-origin)/10000 <= high + 1]
            for row, signal in enumerate(reversed(signals)):
                ax.step([(time-origin)/10000 for time, _ in points],
                        [row*1.4 + int(state[signal])*0.8 for _, state in points], where="post")
            ax.set_yticks([i*1.4+0.4 for i in range(5)], list(reversed(signals)))
            ax.set_xlim(low, high)
            ax.set_xticks(range(low, high+1))
            ax.grid(axis="x", alpha=0.25)
            ax.set_title(title)
            ax.set_xlabel("Clock edges relative to acceptance (first panel) / event")
        fig.savefig(report / "waveform_review.png", dpi=150)
        plt.close(fig)


if __name__ == "__main__":
    main()

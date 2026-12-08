"""Keep all Verilator diagnostics; intentional unused outputs are nonfatal."""

import argparse

from run_sim import ROOT, run


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--distribution", default="Ubuntu")
    args = parser.parse_args()
    prefix = ["wsl", "-d", args.distribution, "--cd", str(ROOT), "--exec", "verilator"]
    report = ROOT / "reports/v1"
    report.mkdir(parents=True, exist_ok=True)
    run([*prefix, "--version"], ROOT, report / "verilator_version.txt")
    run([*prefix, "--lint-only", "--sv", "-Wall", "-Wno-fatal", "--top-module",
         "orbgrand_top", "-f", "scripts/rtl.f"], ROOT, report / "verilator.txt")


if __name__ == "__main__":
    main()

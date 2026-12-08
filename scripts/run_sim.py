"""Run one self-checking XSim test from an isolated build directory."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def vivado_bin(explicit=None):
    if explicit:
        return Path(explicit)
    executable = shutil.which("xvlog")
    if executable:
        return Path(executable).parent
    installed = Path("C:/Xilinx/2025.1/Vivado/bin")
    if installed.is_dir():
        return installed
    raise FileNotFoundError("set --vivado-bin to the Vivado 2025.1 bin directory")


def run(command, directory, transcript):
    command_text = subprocess.list2cmdline([str(arg) for arg in command])
    print("COMMAND:", command_text, flush=True)
    arguments = [str(arg) for arg in command]
    if os.name == "nt":
        # Vivado's batch wrappers split unquoted '=' tokens (testplusarg).
        arguments = " ".join(('"' + arg + '"') if '=' in arg and ' ' not in arg
                             else subprocess.list2cmdline([arg]) for arg in arguments)
    process = subprocess.run(arguments, cwd=directory,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    output = process.stdout.decode("utf-8", errors="replace").replace("\r", "")
    transcript.write_text(f"COMMAND: {command_text}\nEXIT_CODE: {process.returncode}\n\n" + output, encoding="utf-8")
    print(output, end="", flush=True)
    if process.returncode:
        raise RuntimeError(f"exit {process.returncode}: {command[0]}; see {transcript}")
    return output


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tb", default="tb_partition_iterator")
    parser.add_argument("--vivado-bin")
    args = parser.parse_args()
    directory = ROOT / "build" / args.tb
    directory.mkdir(parents=True, exist_ok=True)
    report = ROOT / "reports" / "v1" / args.tb
    report.mkdir(parents=True, exist_ok=True)
    suffix = ".bat" if os.name == "nt" else ""
    binary = vivado_bin(args.vivado_bin)
    files = [ROOT / line.strip() for line in (ROOT / "scripts/rtl.f").read_text().splitlines()
             if line.strip() and not line.startswith("#")]
    run([binary / ("xvlog" + suffix), "-sv", "-i", ROOT, *files,
         ROOT / "tb" / (args.tb + ".sv")], directory, report / "compile.txt")
    run([binary / ("xelab" + suffix), "--debug", "typical", "--mt", "off",
         "work." + args.tb, "-s", args.tb], directory, report / "elaborate.txt")
    output = run([binary / ("xsim" + suffix), args.tb, "-testplusarg",
                  "VECTORS=" + (ROOT / "tb/vectors").as_posix(),
                  "-tclbatch", (ROOT / "scripts/sim.tcl").as_posix()], directory, report / "simulate.txt")
    # XSim may return zero even when the testbench calls $fatal.
    if "PASS " + args.tb not in output or "Fatal:" in output or "FATAL" in output:
        raise RuntimeError(f"testbench did not pass; see {report / 'simulate.txt'}")
    if args.tb == "tb_orbgrand":
        shutil.copyfile(directory / "frame_cycles.csv", report / "frame_cycles.csv")


if __name__ == "__main__":
    main()

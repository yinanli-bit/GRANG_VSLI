"""Materialize the L8 used by the archived 50 MHz designs without checking out files."""
from hashlib import sha256
import json
from pathlib import Path
from subprocess import check_output

ROOT = Path(__file__).resolve().parents[2]
BASE = "a56d6cb8ecdce5b7484b49dc618cc9d637421a1d"
OUT = ROOT/"build/l8_frozen"


def export():
    OUT.mkdir(parents=True, exist_ok=True)
    record = ROOT/"reports/general/l8/board/split_50mhz/provenance.json"
    hashes = json.loads(record.read_text())["source_sha256"]
    paths = []
    for name in (ROOT/"scripts/general/rtl.f").read_text().splitlines():
        data = check_output(["git", "show", BASE+":"+name], cwd=ROOT)
        # Match the archived Windows checkout, including its per-file line endings.
        if sha256(data).hexdigest()!=hashes[name]:
            data = data.replace(b"\n",b"\r\n")
        if sha256(data).hexdigest()!=hashes[name]:
            raise ValueError(f"50 MHz source mismatch: {name}")
        target = OUT/Path(name).name
        if not target.exists():
            target.write_bytes(data)
        if target.read_bytes()!=data:
            raise ValueError(f"stale snapshot: {target}")
        paths.append(target.relative_to(ROOT).as_posix())
    listing = OUT/"rtl.f"
    content = "\n".join(paths)+"\n"
    if not listing.exists():
        listing.write_bytes(content.encode())
    if listing.read_text()!=content:
        raise ValueError("unexpected frozen filelist")
    return listing


if __name__=="__main__":
    print(export())

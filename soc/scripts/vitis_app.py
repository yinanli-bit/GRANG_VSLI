"""Run with Vitis Unified 2025.1 -s from the repository root, in a fresh workspace."""
import os
from pathlib import Path
import shutil
import vitis

root = Path(__file__).resolve().parents[2]
variant = os.environ.get("ORB_VARIANT","ila")
assert variant in ("ila","plain")
# Match io.h's default PL_MHZ when the IDE supplies no compiler override.
out = root/"build/soc"/(variant+"_100mhz")
ws = Path(os.environ.get("ORB_WORKSPACE", str(out/"workspace"))).resolve()
src = root/"soc/ps"
assert (out/"soc.xsa").is_file()
client = vitis.create_client()
try:
    client.set_workspace(path=str(ws))
    platform = client.create_platform_component(name="ax7020", hw_design=str(out/"soc.xsa"),
        cpu="ps7_cortexa9_0", os="standalone", domain_name="bare")
    platform.build()
    xpfm = next((ws/"ax7020/export").rglob("ax7020.xpfm"))
    app = client.create_app_component(name="orb", platform=str(xpfm),
                                     domain="bare", template="empty_application")
    app.import_files(from_loc=str(src), files=[p.name for p in src.iterdir() if p.suffix in (".h",".c")],
                     dest_dir_in_cmp="src")
    app.build()
    elf = next((ws/"orb").rglob("orb.elf"))
    shutil.copyfile(elf,out/"vitis.elf")
    print("PASS Vitis",elf)
finally:
    vitis.dispose()

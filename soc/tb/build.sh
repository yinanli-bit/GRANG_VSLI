#!/bin/sh
set -eu
d=build/soc/cosim_100mhz
python3 scripts/general/frozen.py
mkdir -p "$d"
v=$(verilator --getenv VERILATOR_ROOT)/include
verilator --cc --build --top-module orb_axi -GDEBOUNCE=6 -CFLAGS -fPIC -j 4 \
    --Mdir "$d" -f build/l8_frozen/rtl.f soc/rtl/orb_regs.sv soc/rtl/orb_axi.v
g++ -std=c++20 -O2 -shared -fPIC -pthread -I"$d" -I"$v" -I"$v/vltstd" soc/tb/bus.cpp \
    "$d"/Vorb_axi__ALL.a "$v"/verilated.cpp "$v"/verilated_threads.cpp -o "$d"/bus.so

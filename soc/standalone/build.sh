#!/bin/sh
# From project root under WSL Ubuntu 24.04 with libLLVM20. Only local extraction.
set -eu
mhz=${1:-100}
case "$mhz" in 50|100) ;; *) echo "Expected PL MHz: 50 or 100" >&2; exit 1;; esac
root=$PWD
cc=$root/build/soc/cc
mkdir -p "$cc"
cd "$cc"
if [ ! -f usr/lib/arm-none-eabi/newlib/thumb/v7-a+fp/hard/libc.a ]; then
    apt-get download clang-20 libclang-cpp20 libclang-common-20-dev lld-20 \
        libnewlib-dev libnewlib-arm-none-eabi libgcc-13-dev-armhf-cross
    for file in clang-*.deb libclang*.deb lld-*.deb libnewlib-dev*.deb libgcc-*.deb; do
        dpkg-deb -x "$file" .
    done
    dpkg-deb --fsys-tarfile libnewlib-arm*.deb | tar -xf - ./usr/lib/arm-none-eabi/newlib/thumb/v7-a+fp/hard/
fi
export LD_LIBRARY_PATH=$cc/usr/lib/x86_64-linux-gnu
export PATH=$cc/usr/bin:$PATH
cd "$root"
out=build/soc/arm_${mhz}mhz
mkdir -p "$out"
clang-20 --version
ld.lld-20 --version
for pkg in "$cc"/*.deb; do dpkg-deb -W "$pkg"; done
clang-20 --target=arm-none-eabi -mcpu=cortex-a9 -mfpu=vfpv3 -mfloat-abi=hard \
    -marm -DPL_MHZ="$mhz" -Wall -Wextra -Werror -O2 -g -ffunction-sections -fdata-sections \
    -isystem "$cc/usr/include/newlib" -nostdlib --ld-path="$cc/usr/bin/ld.lld-20" \
    -Wl,--gc-sections,-Map,"$out/orb.map" -T soc/standalone/ddr.ld \
    soc/standalone/start.S soc/ps/*.c \
    -L"$cc/usr/lib/arm-none-eabi/newlib/thumb/v7-a+fp/hard" \
    -L"$cc/usr/lib/gcc-cross/arm-linux-gnueabihf/13" -lm -lc -lnosys -lgcc -o "$out/orb.elf"
readelf -h -l -d "$out/orb.elf"
nm -u "$out/orb.elf"
test -z "$(nm -u "$out/orb.elf")"
sha256sum "$out/orb.elf"
echo "$((mhz*1000000))" > "$out/pl_hz.txt"

#!/bin/sh
# Builds 7.4.0-rc3-min-b36: mainline 7.4-rc3 with this repo's config and patches, Clang 23, ThinLTO, -O3, AutoFDO.
#   sh build-clang.sh           build in $K
#   sh build-clang.sh --check   unpack, patch and compare the config, don't build
# Set these for your machine (or give them in the environment):
#   K    work directory: sources and build tree, about 3 GB
#   FW   folder with the firmware files named in CONFIG_EXTRA_FIRMWARE
#   LLVM_BIN  Clang 23's bin folder
# Needs bison, flex, bc, perl and curl. Run as a normal user.
set -eu
REPO=$(cd "$(dirname "$0")" && pwd)
K=${K:-$HOME/kernel-build}
FW=${FW:-/lib/firmware}
LLVM_BIN=${LLVM_BIN:-$HOME/.local/opt/llvm/bin}
CFG=$REPO/config-7.4.0-rc3-min-b36
PROF=$REPO/autofdo/kernel.afdo
S=$K/src
O=$K/build
export PATH="$LLVM_BIN:$PATH"
[ "$(id -u)" != 0 ] || { echo "run as a normal user"; exit 1; }
clang --version | grep -q 'clang version 23' || { echo "clang 23 not found in $LLVM_BIN"; exit 1; }
for f in $(sed -n 's/^CONFIG_EXTRA_FIRMWARE="\(.*\)"$/\1/p' "$CFG"); do
    [ -s "$FW/$f" ] || { echo "missing firmware $FW/$f"; exit 1; }
done
mkdir -p "$K/dl" "$O"; cd "$K/dl"
[ -s linux-7.3.tar.xz ] || curl -fLO https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.tar.xz
[ -s patch-7.4-rc3.patch ] || curl -fL -o patch-7.4-rc3.patch https://git.kernel.org/torvalds/p/v7.4-rc3/v7.3
b2sum -c --quiet - <<'EOF'
b7fb8c74de664fdd0cd7b42afff2720bda5c4bdb2ffffa80a745c5fecd029c6fe739a3ecbdaa5c5e27194a8acb9bf861271e7bafe6eb475bb3ccd6862e4caf60  linux-7.3.tar.xz
8de4bd1063e7d511a5c530a1c98f9908477db69ab4b54394289dde1a39b36c8f17e5cfddc12449adf76eccee86deaecdc1541d61565add9fa891035e7eec9c73  patch-7.4-rc3.patch
EOF
if [ ! -f "$S/.patched" ]; then
    rm -rf "$S"; mkdir -p "$S"
    tar -xJf linux-7.3.tar.xz -C "$S" --strip-components=1
    patch -d "$S" -p1 -s < patch-7.4-rc3.patch
    for p in cachy-O3-kconfig clang-lto-O3 cs35l41-103c8f2e-7.4-rc3 ip-idents-2048 rtw89-rpq-64 \
             workqueue-no-rescuers workqueue-one-idle-worker rtw89-cqm-no-sample; do
        patch -d "$S" -p1 -s --forward < "$REPO/patches/$p.patch"
    done
    touch "$S/.patched"
fi
cp "$CFG" "$O/.config"
"$S/scripts/config" --file "$O/.config" --set-str EXTRA_FIRMWARE_DIR "$FW"
make -s -C "$S" O="$O" LLVM=1 olddefconfig
echo "config changes against $(basename "$CFG"):"
"$S/scripts/diffconfig" "$CFG" "$O/.config"
[ "${1:-}" = --check ] && exit 0
nice make -s -C "$S" O="$O" LLVM=1 -j"$(nproc)" CLANG_AUTOFDO_PROFILE="$PROF"
ls -l "$O/arch/x86/boot/bzImage"

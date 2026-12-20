#!/usr/bin/env bash
set -euo pipefail

# Build Linux 6.12 GKI + MT6789 devices_modules + vendor_mediatek_kernel_modules
# and stage artifacts into device_infinix_X6837-kernel-6.12 (or $OUT_KERNEL_REPO).
#
# Tested design target: x86_64 Linux build server.
# Uses ACK CLANG_VERSION & RUSTC_VERSION pinned in common/build.config.constants
# to avoid LineageOS 24.0 Soong toolchain mismatches (r584948 / rustc 1.93.1).

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# When initialized via `repo init -u ...x6837_kernel_manifest-6.12`, sibling dirs live at $WS.
WS="${KERNEL_WS:-$(pwd)}"
COMMON_DIR="${COMMON_DIR:-$WS/common}"
DM_DIR="${DM_DIR:-$WS/kernel_device_modules-6.12}"
VM_DIR="${VM_DIR:-$WS/vendor_mediatek_kernel_modules-6.12}"
OUT_KERNEL_REPO="${OUT_KERNEL_REPO:-$WS/device_infinix_X6837-kernel-6.12}"
OUT_DIR="${OUT_DIR:-$WS/out-k612}"
JOBS="${JOBS:-$(nproc)}"

for d in "$COMMON_DIR" "$DM_DIR" "$VM_DIR"; do
    if [[ ! -d "$d" ]]; then
        echo "ERROR: Missing directory: $d" >&2
        echo "Run inside repo workspace initialized with x6837_kernel_manifest-6.12." >&2
        exit 1
    fi
done

# Read pinned toolchain versions from common/build.config.constants
CONST_FILE="$COMMON_DIR/build.config.constants"
CLANG_VERSION="$(grep -E '^CLANG_VERSION=' "$CONST_FILE" | cut -d= -f2)"
RUSTC_VERSION="$(grep -E '^RUSTC_VERSION=' "$CONST_FILE" | cut -d= -f2)"
echo "==> Pinned ACK toolchain: clang-${CLANG_VERSION}, rustc ${RUSTC_VERSION}"

CLANG_BIN="$WS/prebuilts/clang/host/linux-x86/clang-${CLANG_VERSION}/bin"
RUST_BIN="$WS/prebuilts/rust/linux-x86/${RUSTC_VERSION}/bin"
CLANG_TOOLS_BIN="$WS/prebuilts/clang-tools/linux-x86/bin"
BUILD_TOOLS_BIN="$WS/prebuilts/build-tools/linux-x86/bin"
KBUILD_TOOLS_BIN="$WS/prebuilts/kernel-build-tools/linux-x86/bin"
LIBCLANG_PATH="$(dirname "$CLANG_BIN")/lib"

for p in "$CLANG_BIN/clang" "$RUST_BIN/rustc"; do
    if [[ ! -x "$p" ]]; then
        echo "ERROR: Missing required toolchain binary: $p" >&2
        echo "Ensure repo sync pulled platform/prebuilts/clang/host/linux-x86 and platform/prebuilts/rust." >&2
        exit 1
    fi
done

export PATH="$CLANG_BIN:$RUST_BIN:$CLANG_TOOLS_BIN:$KBUILD_TOOLS_BIN:$BUILD_TOOLS_BIN:$PATH"
export LD_LIBRARY_PATH="$LIBCLANG_PATH:$WS/prebuilts/clang-tools/linux-x86/lib64:$WS/prebuilts/kernel-build-tools/linux-x86/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export KCFLAGS="-D__ANDROID_COMMON_KERNEL__"
export LIBCLANG_PATH
export ARCH=arm64
export SUBARCH=arm64
export LLVM=1
export LLVM_IAS=1

GKI_OUT="$OUT_DIR/common"
mkdir -p "$GKI_OUT"

echo "==> [1/6] Configuring GKI 6.12 + x6837_gki_612.fragment..."
"$COMMON_DIR/scripts/kconfig/merge_config.sh" -m -O "$GKI_OUT" \
    "$COMMON_DIR/arch/arm64/configs/gki_defconfig" \
    "$COMMON_DIR/arch/arm64/configs/x6837_gki_612.fragment"
make -C "$COMMON_DIR" O="$GKI_OUT" olddefconfig

echo "==> [2/6] Building GKI Image.gz, in-tree modules, and headers..."
make -C "$COMMON_DIR" O="$GKI_OUT" -j"$JOBS" Image.gz modules modules_prepare
make -C "$COMMON_DIR" O="$GKI_OUT" INSTALL_HDR_PATH="$OUT_DIR/kernel-headers" headers_install

echo "==> [3/6] Building devices_modules-6.12 out-of-tree..."
make -C "$COMMON_DIR" O="$GKI_OUT" M="$DM_DIR" \
    DM="$DM_DIR" KS="$COMMON_DIR" DEVICE_MODULES_PATH="$DM_DIR" \
    -j"$JOBS" modules

echo "==> [4/6] Building mt6789-x6837_h897.dtb & checking DTBO overlay..."
DTS_DIR="$DM_DIR/arch/arm64/boot/dts/mediatek"
DTB_OUT="$OUT_DIR/dtb"
mkdir -p "$DTB_OUT"
DTC_BIN="$(command -v dtc || true)"
if [[ -x "$GKI_OUT/scripts/dtc/dtc" ]]; then
    DTC_BIN="$GKI_OUT/scripts/dtc/dtc"
fi
if [[ -z "$DTC_BIN" ]]; then
    echo "ERROR: dtc not found!" >&2
    exit 1
fi
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
    -I"$DM_DIR/include" -I"$COMMON_DIR/include" -I"$DTS_DIR" \
    "$DTS_DIR/mt6789-x6837_h897.dts" -o "$OUT_DIR/mt6789-x6837_h897.dts.pp"
MKDTBOIMG="$WS/external/libufdt/utils/src/mkdtboimg.py"
"$DTC_BIN" -@ -I dts -O dtb -o "$DTB_OUT/mt6789-x6837_h897.raw.dtb" "$OUT_DIR/mt6789-x6837_h897.dts.pp"
if [[ -f "$MKDTBOIMG" ]]; then
    # MediaTek MT6789 LK (dtbo.c) expects dt_table_header (0xd7b7ab1e) wrapping vendor_boot dtb
    python3 "$MKDTBOIMG" create "$DTB_OUT/mt6789-x6837_h897.dtb" "$DTB_OUT/mt6789-x6837_h897.raw.dtb"
else
    echo "ERROR: mkdtboimg.py not found at $MKDTBOIMG (required to wrap vendor_boot DTB with 0xd7b7ab1e header)." >&2
    exit 1
fi

OVL_DTS="$DTS_DIR/mt6789-x6837_h897-overlay.dts"
if "$DTC_BIN" -@ -I dts -O dtb -o "$OUT_DIR/mt6789-x6837_h897-overlay.dtbo" "$OVL_DTS" 2>"$OUT_DIR/dtbo_dtc.log"; then
    if [[ -f "$MKDTBOIMG" ]]; then
        python3 "$MKDTBOIMG" create "$OUT_DIR/dtbo.img" "$OUT_DIR/mt6789-x6837_h897-overlay.dtbo"
    else
        echo "WARN: mkdtboimg.py not found at $MKDTBOIMG; leaving raw .dtbo at $OUT_DIR/mt6789-x6837_h897-overlay.dtbo" >&2
    fi
else
    echo "WARN: mt6789-x6837_h897-overlay.dts failed raw dtc compilation (expected if decompiled header lacks /plugin/;)." >&2
    echo "      See $OUT_DIR/dtbo_dtc.log — restore /plugin/; & symbolic labels before packing dtbo.img." >&2
fi

echo "==> [5/6] Building vendor_mediatek_kernel_modules-6.12 (chained Module.symvers)..."
"$VM_DIR/build_vendor_modules.sh" all \
    || { echo "ERROR: vendor_mediatek_kernel_modules-6.12 build failed." >&2; exit 1; }

echo "==> [6/6] Stripping and staging artifacts into $OUT_KERNEL_REPO..."
mkdir -p "$OUT_KERNEL_REPO/dtb" "$OUT_KERNEL_REPO/ramdisk" "$OUT_KERNEL_REPO/vendor_dlkm" "$OUT_KERNEL_REPO/kernel-headers"
cp -f "$GKI_OUT/arch/arm64/boot/Image.gz" "$OUT_KERNEL_REPO/Image.gz"
cp -f "$DTB_OUT/mt6789-x6837_h897.dtb" "$OUT_KERNEL_REPO/dtb/mt6789-x6837_h897.dtb"
if [[ -f "$OUT_DIR/dtbo.img" ]]; then
    cp -f "$OUT_DIR/dtbo.img" "$OUT_KERNEL_REPO/dtbo.img"
fi
rm -rf "$OUT_KERNEL_REPO/kernel-headers"/*
cp -a "$OUT_DIR/kernel-headers"/* "$OUT_KERNEL_REPO/kernel-headers/"

# Index all built .ko files
declare -A KO_MAP=()
while IFS= read -r -d '' ko; do
    base="$(basename "$ko")"
    KO_MAP["$base"]="$ko"
done < <(find "$GKI_OUT" "$DM_DIR" "$VM_DIR" -name '*.ko' -print0)

copy_from_load() {
    local load_file="$1"
    local dest_dir="$2"
    local found=0 missing=0
    mkdir -p "$dest_dir"
    while IFS= read -r mod || [[ -n "$mod" ]]; do
        [[ -z "$mod" || "$mod" == \#* ]] && continue
        if [[ -n "${KO_MAP[$mod]:-}" ]]; then
            llvm-strip --strip-debug -o "$dest_dir/$mod" "${KO_MAP[$mod]}"
            found=$((found + 1))
        else
            echo "WARN: module listed in $load_file was not built: $mod" >&2
            missing=$((missing + 1))
        fi
    done < "$load_file"
    echo "    Staged $found modules into $dest_dir ($missing missing)."
}

copy_from_load "$OUT_KERNEL_REPO/ramdisk/modules.load" "$OUT_KERNEL_REPO/ramdisk"
copy_from_load "$OUT_KERNEL_REPO/ramdisk/modules.load.recovery" "$OUT_KERNEL_REPO/ramdisk"
copy_from_load "$OUT_KERNEL_REPO/vendor_dlkm/modules.load" "$OUT_KERNEL_REPO/vendor_dlkm"

echo "==> Verifying DT table headers (0xd7b7ab1e) & module hard deps..."
python3 - "$OUT_KERNEL_REPO" <<'PYEOF'
import os, struct, subprocess, sys
stage = sys.argv[1]
ok = True
for rel in ["dtb/mt6789-x6837_h897.dtb", "dtbo.img"]:
    p = os.path.join(stage, rel)
    if not os.path.exists(p):
        continue
    with open(p, "rb") as f:
        hdr = struct.unpack(">8I", f.read(32))
        ent = struct.unpack(">8I", f.read(32))
        f.seek(ent[1])
        inner = f.read(4)
    if hdr[0] != 0xd7b7ab1e or inner != b"\xd0\x0d\xfe\xed":
        print(f"ERROR: {rel} bad DT table header: magic=0x{hdr[0]:x} inner={inner.hex()}", file=sys.stderr)
        ok = False
    else:
        print(f"OK: {rel} magic=0xd7b7ab1e total={hdr[1]} entry0={ent[0]}@{ent[1]} inner=d00dfeed")

def load_set(path):
    return [l.strip() for l in open(path) if l.strip() and not l.strip().startswith("#")]

def avail_kos(dirs):
    s = set()
    for d in dirs:
        for fn in os.listdir(d):
            if fn.endswith(".ko"):
                s.add(fn[:-3])
    return s

ram_dir = os.path.join(stage, "ramdisk")
vdl_dir = os.path.join(stage, "vendor_dlkm")
for label, mods, mdir, avail in [
    ("ramdisk/modules.load", load_set(os.path.join(ram_dir, "modules.load")), ram_dir, avail_kos([ram_dir])),
    ("ramdisk/modules.load.recovery", load_set(os.path.join(ram_dir, "modules.load.recovery")), ram_dir, avail_kos([ram_dir])),
    ("vendor_dlkm/modules.load", load_set(os.path.join(vdl_dir, "modules.load")), vdl_dir, avail_kos([ram_dir, vdl_dir])),
]:
    miss = []
    for m in mods:
        p = os.path.join(mdir, m)
        if not os.path.exists(p):
            miss.append(f"{m} (FILE MISSING)")
            continue
        out = subprocess.check_output(["modinfo", p], text=True, stderr=subprocess.DEVNULL)
        for line in out.splitlines():
            if line.startswith("depends:"):
                for dep in [x.strip() for x in line.split(":", 1)[1].split(",") if x.strip()]:
                    if dep not in avail:
                        miss.append(f"{m} -> {dep}.ko")
    if miss:
        print(f"ERROR: {label} unsatisfied deps: {miss}", file=sys.stderr)
        ok = False
    else:
        print(f"OK: {label} ({len(mods)} modules, 0 missing deps)")
sys.exit(0 if ok else 1)
PYEOF

echo "==> Done! Review any WARN lines above, then use $OUT_KERNEL_REPO for LineageOS 24.0."

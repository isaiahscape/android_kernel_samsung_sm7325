#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Package a flashable AnyKernel3 archive for the Samsung Galaxy M52 5G (m52xq).

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: package_m52xq.sh --kout <out_dir> --ak3 <ak3_dir> --mkdtboimg <mkdtboimg.py> --out <zip_path>
EOF
}

KOUT=""
AK3=""
MKDTBOIMG=""
OUT_ZIP=""

while [ $# -gt 0 ]; do
  case "$1" in
    --kout) KOUT="$2"; shift 2 ;;
    --ak3) AK3="$2"; shift 2 ;;
    --mkdtboimg) MKDTBOIMG="$2"; shift 2 ;;
    --out) OUT_ZIP="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

[ -n "$KOUT" ] && [ -n "$AK3" ] && [ -n "$MKDTBOIMG" ] && [ -n "$OUT_ZIP" ] || {
  usage
  exit 1
}

KSRC=$(cd "$(dirname "$0")/.." && pwd)
KOUT=$(cd "$KOUT" && pwd)
AK3=$(cd "$AK3" && pwd)
MKDTBOIMG=$(readlink -f "$MKDTBOIMG")
OUT_ZIP=$(readlink -f "$OUT_ZIP")
mkdir -p "$(dirname "$OUT_ZIP")"

REL=$(cat "$KOUT/include/config/kernel.release")
QCOM_DTS="$KOUT/arch/arm64/boot/dts/vendor/qcom"
IMAGE="$KOUT/arch/arm64/boot/Image"
BASE_DTB="$QCOM_DTS/yupik-m52xq.dtb"
OV_DTBO="$QCOM_DTS/m52xq-sm7325-overlay.dtbo"

for f in "$IMAGE" "$BASE_DTB" "$OV_DTBO" "$KOUT/.config"; do
  [ -s "$f" ] || { echo "Missing required build output: $f" >&2; exit 1; }
done
[ -f "$AK3/META-INF/com/google/android/update-binary" ] || {
  echo "Invalid AnyKernel3 directory: $AK3" >&2
  exit 1
}
[ -f "$MKDTBOIMG" ] || { echo "Missing mkdtboimg.py: $MKDTBOIMG" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/pkg" "$STAGE/modinst"
cp -f "$IMAGE" "$STAGE/pkg/Image"
cp -f "$BASE_DTB" "$STAGE/pkg/dtb"
PYTHONDONTWRITEBYTECODE=1 python3 "$MKDTBOIMG" create "$STAGE/pkg/dtbo.img" \
  --page_size=4096 "$OV_DTBO"
fdtoverlay -i "$BASE_DTB" -o "$STAGE/pkg/merged.dtb" "$OV_DTBO"

make -C "$KSRC" O="$KOUT" -j"$(nproc)" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
  LOCALVERSION="" INSTALL_MOD_PATH="$STAGE/modinst" INSTALL_MOD_STRIP=1 modules_install > "$STAGE/modules_install.log"

MODLIB="$STAGE/modinst/lib/modules/$REL"
FLAT="$STAGE/flat/lib/modules/$REL"
SEL="$STAGE/sel/lib/modules/$REL"
mkdir -p "$FLAT" "$SEL"

DUPES=$(find "$MODLIB" -name '*.ko' -printf '%f\n' | sort | uniq -d)
if [ -n "$DUPES" ]; then
  echo "Duplicate .ko basenames found: $DUPES" >&2
  exit 1
fi

find "$MODLIB" -name '*.ko' -exec cp -f {} "$FLAT/" \;
cp -f "$MODLIB/modules.builtin" "$MODLIB/modules.builtin.modinfo" "$FLAT/"
sed "s|.*/||" "$MODLIB/modules.order" > "$FLAT/modules.order"
depmod -b "$STAGE/flat" "$REL"

PYTHONDONTWRITEBYTECODE=1 python3 "$KSRC/scripts/gen_vendor_boot_modules.py" \
  --dir "$FLAT" --out "$SEL" --builtin "$MODLIB/modules.builtin" \
  --config "$KOUT/.config"
cp -f "$MODLIB/modules.builtin" "$MODLIB/modules.builtin.modinfo" \
  "$MODLIB/modules.order" "$SEL/" 2>/dev/null || true
depmod -b "$STAGE/sel" "$REL"

if compgen -G "$SEL/*kunit*.ko" >/dev/null; then
  echo "Forbidden KUnit module found in vendor_boot staging" >&2
  exit 1
fi

FIRST_KO=""
for f in "$SEL/"*.ko; do
  if [ -f "$f" ]; then
    FIRST_KO="$f"
    break
  fi
done
[ -n "$FIRST_KO" ] || { echo "No .ko modules staged in $SEL" >&2; exit 1; }
VMAGIC=$(modinfo -F vermagic "$FIRST_KO" | awk '{print $1}')
[ "$VMAGIC" = "$REL" ] || {
  echo "Module vermagic ($VMAGIC) != kernel.release ($REL)" >&2
  exit 1
}

cp -a "$AK3" "$STAGE/ak3"
rm -rf "$STAGE/ak3/.git" "$STAGE/ak3/.github" "$STAGE/ak3/README.md" \
  "$STAGE/ak3/modules" "$STAGE/ak3/patch" "$STAGE/ak3/ramdisk"
cp -f "$KSRC/anykernel/m52xq/anykernel.sh" "$STAGE/ak3/anykernel.sh"
cp -f "$KSRC/anykernel/ty-lib.sh" "$STAGE/ak3/tools/ty-lib.sh"
mkdir -p "$STAGE/ak3/restore"
cp -f "$KSRC/anykernel/restore/update-binary" "$STAGE/ak3/restore/update-binary"
cp -f "$KSRC/anykernel/restore/restore.sh" "$STAGE/ak3/restore/restore.sh"
chmod 0755 "$STAGE/ak3/restore/update-binary" "$STAGE/ak3/restore/restore.sh"
cp -f "$KSRC/COPYING" "$STAGE/ak3/LICENSE"

cp -f "$STAGE/pkg/Image" "$STAGE/ak3/Image"
cp -f "$STAGE/pkg/dtb" "$STAGE/ak3/dtb"
cp -f "$STAGE/pkg/dtbo.img" "$STAGE/ak3/dtbo.img"

for meta in modules.dep modules.alias modules.softdep modules.builtin modules.builtin.modinfo; do
  [ -f "$SEL/$meta" ] || : > "$SEL/$meta"
done
mkdir -p "$STAGE/ak3/vmods"
cp -f "$SEL/"*.ko "$SEL/modules.load" "$SEL/modules.load.recovery" \
  "$SEL/modules.load.charger" "$SEL/modules.dep" "$SEL/modules.alias" \
  "$SEL/modules.softdep" "$SEL/modules.builtin" "$SEL/modules.builtin.modinfo" \
  "$STAGE/ak3/vmods/"
printf '%s\n' "$REL" > "$STAGE/ak3/vmods/kernel.release"

GIT_SHA12=$(git -C "$KSRC" rev-parse --short=12 HEAD)
BUILD_UTC=$(date -u +"%Y-%m-%d %H:%M:%S UTC")
{
  printf 'Linux %s, built %s\n' "$REL" "$BUILD_UTC"
  printf 'board m52xq, commit %s\n' "$GIT_SHA12"
} > "$STAGE/ak3/version"

rm -f "$OUT_ZIP" "${OUT_ZIP}.sha256"
(cd "$STAGE/ak3" && zip -r9q "$OUT_ZIP" .)
(cd "$(dirname "$OUT_ZIP")" && sha256sum "$(basename "$OUT_ZIP")" > "$(basename "$OUT_ZIP").sha256")
printf 'Packaged %s (%s, %s vendor_boot modules)\n' \
  "$OUT_ZIP" "$REL" "$(wc -l < "$STAGE/ak3/vmods/modules.load")"

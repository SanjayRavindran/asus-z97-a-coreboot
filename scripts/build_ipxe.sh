#!/usr/bin/env bash
set -euo pipefail

# Build pinned upstream iPXE UEFI (x86_64-efi-sb) binary for ASUS Z97-A:
#   - ipxe-full.efi : All iPXE drivers (~350 KiB LZMA) for 8 MiB SPI ROMs

COREBOOT_DIR="${COREBOOT_DIR:-$PWD/coreboot}"
IPXE_REV="${IPXE_REV:-7c39c04a537ce29dccc6f2bae9749d1d371429c1}"
IPXE_REPO="${IPXE_REPO:-https://github.com/ipxe/ipxe.git}"
IPXE_WORK_DIR="${IPXE_WORK_DIR:-$COREBOOT_DIR/payloads/external/iPXE/ipxe}"
IPXE_OUT_DIR="${IPXE_OUT_DIR:?must set IPXE_OUT_DIR}"

mkdir -p "$(dirname "$IPXE_WORK_DIR")" "$IPXE_OUT_DIR"

if [ ! -d "$IPXE_WORK_DIR/.git" ]; then
  echo "Cloning iPXE ($IPXE_REPO) into $IPXE_WORK_DIR..."
  git clone --filter=blob:none --no-checkout "$IPXE_REPO" "$IPXE_WORK_DIR"
fi

if ! git -C "$IPXE_WORK_DIR" cat-file -e "${IPXE_REV}^{commit}" 2>/dev/null; then
  echo "Fetching iPXE commit $IPXE_REV..."
  git -C "$IPXE_WORK_DIR" fetch --depth 1 origin "$IPXE_REV"
fi

git -C "$IPXE_WORK_DIR" checkout --detach -f "$IPXE_REV"

mkdir -p "$IPXE_WORK_DIR/src/config/local"

cat > "$IPXE_WORK_DIR/src/config/local/general.h" <<'EOCFG'
/* Local iPXE feature configuration for ASUS Z97-A */
#define DOWNLOAD_PROTO_HTTPS
#define IMAGE_TRUST_CMD
#define PING_CMD
#define NSLOOKUP_CMD
#define REBOOT_CMD
#define POWEROFF_CMD
#define NTP_CMD
#define CERT_CMD
EOCFG

cat > "$IPXE_WORK_DIR/src/config/local/console.h" <<'EOCFG'
/* Keep EFI console only; EDK2 TerminalDxe already mirrors to COM1 115200 8N1 */
#undef CONSOLE_SERIAL
EOCFG

echo "Building iPXE ($IPXE_REV) EFI binary..."
make -C "$IPXE_WORK_DIR/src" -j"$(nproc)" NO_WERROR=1 \
  bin-x86_64-efi-sb/ipxe.efi

OUT_EFI="$IPXE_OUT_DIR/ipxe-full.efi"
cp -f "$IPXE_WORK_DIR/src/bin-x86_64-efi-sb/ipxe.efi" "$OUT_EFI"

if [ ! -s "$OUT_EFI" ]; then
  echo "ERROR: Built iPXE binary missing or empty: $OUT_EFI" >&2
  exit 1
fi
magic="$(od -An -tx1 -N2 "$OUT_EFI" | tr -d ' \n')"
if [ "$magic" != "4d5a" ]; then
  echo "ERROR: Invalid PE/MZ header ($magic) in $OUT_EFI" >&2
  exit 1
fi
raw_sz="$(stat -c%s "$OUT_EFI")"
if command -v xz >/dev/null 2>&1; then
  lzma_sz="$(xz --format=lzma -9 -c "$OUT_EFI" | wc -c)"
  echo "Verified $OUT_EFI: raw=${raw_sz} B, lzma=${lzma_sz} B"
else
  echo "Verified $OUT_EFI: raw=${raw_sz} B"
fi

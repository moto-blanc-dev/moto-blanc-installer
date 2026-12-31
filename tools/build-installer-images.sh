#!/usr/bin/env bash
# Build the read-only EROFS live installer image, lowest-priority systemd-boot
# installer UKI, 512 MiB FAT32 ESP image, and sparse Android dynamic `super`
# image (`esp` + `installer`) purely on an x86_64 host (zero QEMU).
#
# Usage (run with sudo for pacman --root & file ownership):
#   sudo ./build-installer-images.sh \
#     --local-repo /path/to/renegade-repo/aarch64 \
#     --kernel-out /path/to/kbuild-release \
#     --sysroot    /path/to/sysroot-aarch64 \
#     --work-dir   /path/to/work/installer-build \
#     --out-dir    /path/to/release/flasher
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

LOCAL_REPO=""
KERNEL_OUT=""
SYSROOT=""
WORK_DIR=""
OUT_DIR=""
PACMAN_CACHE="/var/cache/pacman-blanc-aarch64"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --local-repo)   LOCAL_REPO="$2"; shift 2 ;;
    --kernel-out)   KERNEL_OUT="$2"; shift 2 ;;
    --sysroot)      SYSROOT="$2"; shift 2 ;;
    --work-dir)     WORK_DIR="$2"; shift 2 ;;
    --out-dir)      OUT_DIR="$2"; shift 2 ;;
    --pacman-cache) PACMAN_CACHE="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

: "${LOCAL_REPO:?--local-repo required}"
: "${KERNEL_OUT:?--kernel-out required}"
: "${SYSROOT:?--sysroot required}"
: "${WORK_DIR:?--work-dir required}"
: "${OUT_DIR:?--out-dir required}"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "ERROR: Must be run as root (for pacman --root and root-owned EROFS)." >&2
  exit 1
fi

KVER="$(cat "$KERNEL_OUT/include/config/kernel.release")"
KERNEL_IMAGE="$KERNEL_OUT/arch/arm64/boot/Image"
KERNEL_DTB="$KERNEL_OUT/arch/arm64/boot/dts/qcom/alor-motorola-blanc.dtb"
EFI_STUB="$SYSROOT/usr/lib/systemd/boot/efi/linuxaa64.efi.stub"
SDBOOT_EFI="$SYSROOT/usr/lib/systemd/boot/efi/systemd-bootaa64.efi"

for f in "$KERNEL_IMAGE" "$KERNEL_DTB" "$EFI_STUB" "$SDBOOT_EFI"; do
  [[ -f "$f" ]] || { echo "ERROR: missing required file: $f" >&2; exit 1; }
done

mkdir -p "$WORK_DIR" "$OUT_DIR" "$PACMAN_CACHE"
ROOTFS="$WORK_DIR/rootfs"
STAGE_LOCAL="$WORK_DIR/local-repo"
INITRD_DIR="$WORK_DIR/initramfs"
PAC_CONF="$WORK_DIR/pacman-installer.conf"

echo "=== [1/7] Staging local aarch64 repo database ==="
rm -rf "$STAGE_LOCAL"
mkdir -p "$STAGE_LOCAL"
cp -a "$LOCAL_REPO"/*.pkg.tar.zst "$STAGE_LOCAL/"
for f in "$STAGE_LOCAL"/*.pkg.tar.zst; do
  rm -f "$PACMAN_CACHE/$(basename "$f")"
done
repo-add "$STAGE_LOCAL/blanc-local.db.tar.gz" "$STAGE_LOCAL"/*.pkg.tar.zst

cat > "$PAC_CONF" <<EOF
[options]
HoldPkg     = pacman glibc
Architecture = aarch64
ParallelDownloads = 6
SigLevel    = Never
CacheDir    = ${PACMAN_CACHE}

[blanc-local]
Server = file://${STAGE_LOCAL}

[renegade-project]
Server = https://mirror.renegade-project.tech/arch/\$arch

[core]
Server = https://arch-linux-repo.drzee.net/arch/\$repo/os/\$arch

[extra]
Server = https://arch-linux-repo.drzee.net/arch/\$repo/os/\$arch

[forge]
Server = https://arch-linux-repo.drzee.net/arch/\$repo/os/\$arch
EOF

echo "=== [2/7] Installing minimal live installer rootfs (zero QEMU) ==="
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"/{var/lib/pacman,var/cache/pacman/pkg,etc,proc,sys,dev,run,tmp,mnt,efi}

LIVE_PKGS=(
  base
  systemd
  systemd-sysvcompat
  dbus-broker-units
  linux-moto-blanc
  moto-blanc-config
  moto-blanc-installer
  robot-shell-wm
  mesa-adreno8
  vulkan-freedreno-adreno8
  vulkan-mesa-implicit-layers-adreno8
  linux-firmware-qcom
  linux-firmware-atheros
  wireless-regdb
  networkmanager
  wpa_supplicant
  arch-install-scripts
  pacman
  archlinux-keyring
  renegade-project-keyring
  gnupg
  ca-certificates
  curl
  tar
  zstd
  gzip
  xz
  e2fsprogs
  dosfstools
  device-mapper
  util-linux
  python
  seatd
  qbootctl
  chrony
  qt6-base
  qt6-declarative
  qt6-wayland
  qt6-svg
  noto-fonts
  noto-fonts-cjk
  ttf-dejavu
)

pacman --config "$PAC_CONF" --root "$ROOTFS" --cachedir "$PACMAN_CACHE" \
  --noscriptlet --noconfirm --needed -Sy "${LIVE_PKGS[@]}"

echo "=== [3/7] Host-native rootfs post-processing ==="
# 3a. Module dependencies (critical for auto-loading ath12k Wi-Fi and USB Ethernet dongles!)
depmod -b "$ROOTFS" "$KVER"

# 3b. System users, shadow, tmpfiles, udev hwdb, glib schemas
systemd-sysusers --root="$ROOTFS"
cat > "$ROOTFS/etc/shadow" <<'SHADOW'
root:*:19000:0:99999:7:::
SHADOW
chmod 600 "$ROOTFS/etc/shadow"
cat > "$ROOTFS/etc/gshadow" <<'GSHADOW'
root:::
GSHADOW
chmod 600 "$ROOTFS/etc/gshadow"

systemd-tmpfiles --root="$ROOTFS" --create 2>/dev/null || true
systemd-hwdb --root="$ROOTFS" update
if [[ -d "$ROOTFS/usr/share/glib-2.0/schemas" ]]; then
  glib-compile-schemas "$ROOTFS/usr/share/glib-2.0/schemas"
fi

# 3c. Extract TLS CA trust store so curl & Qt6::Network HTTPS work immediately
mkdir -p "$ROOTFS/etc/ca-certificates/extracted/cadir" \
         "$ROOTFS/etc/ssl/certs/java"
if command -v p11-kit >/dev/null 2>&1 && [[ -d /etc/ca-certificates/extracted ]]; then
  cp -a /etc/ca-certificates/extracted/. "$ROOTFS/etc/ca-certificates/extracted/"
  ln -sf ../../ca-certificates/extracted/tls-ca-bundle.pem "$ROOTFS/etc/ssl/certs/ca-certificates.crt"
  ln -sf ../../ca-certificates/extracted/tls-ca-bundle.pem "$ROOTFS/etc/ssl/cert.pem"
fi

# 3d. Hostname, locale (C.UTF-8 built into glibc), empty fstab/machine-id, resolv.conf
echo "moto-blanc-installer" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'HOSTS'
127.0.0.1 localhost moto-blanc-installer
::1       localhost moto-blanc-installer
HOSTS
echo "LANG=C.UTF-8" > "$ROOTFS/etc/locale.conf"
echo "KEYMAP=us" > "$ROOTFS/etc/vconsole.conf"
: > "$ROOTFS/etc/machine-id"
cat > "$ROOTFS/etc/fstab" <<'FSTAB'
# Live EROFS + overlayfs installer root (managed by initramfs)
FSTAB
ln -sf /run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"

# 3e. Pre-initialize pacman GPG keyring with Arch Linux Ports + Renegade Project keys (zero QEMU)
mkdir -p "$ROOTFS/etc/pacman.d/gnupg"
chmod 700 "$ROOTFS/etc/pacman.d/gnupg"
pacman-key --gpgdir "$ROOTFS/etc/pacman.d/gnupg" --init
pacman-key --gpgdir "$ROOTFS/etc/pacman.d/gnupg" \
  --populate-from "$ROOTFS/usr/share/pacman/keyrings" \
  --populate archlinux renegade-project
if [[ -f "$ROOTFS/usr/share/moto-blanc-installer/arch-ports.pub" ]]; then
  pacman-key --gpgdir "$ROOTFS/etc/pacman.d/gnupg" \
    --add "$ROOTFS/usr/share/moto-blanc-installer/arch-ports.pub"
  pacman-key --gpgdir "$ROOTFS/etc/pacman.d/gnupg" \
    --lsign-key 9B2C213B21883BB65CE2FB900CF25682E6BA0751
fi
# Ensure no lingering host gpg-agent holds sockets open inside rootfs
gpgconf --homedir "$ROOTFS/etc/pacman.d/gnupg" --kill all 2>/dev/null || true
rm -f "$ROOTFS/etc/pacman.d/gnupg"/S.*

# 3f. Persist default /etc/pacman.conf inside live installer
cat > "$ROOTFS/etc/pacman.conf" <<'PAC'
[options]
HoldPkg     = pacman glibc
Architecture = aarch64
ParallelDownloads = 6
SigLevel    = Required DatabaseOptional
LocalFileSigLevel = Optional

[core]
Server = https://arch-linux-repo.drzee.net/arch/$repo/os/$arch

[extra]
Server = https://arch-linux-repo.drzee.net/arch/$repo/os/$arch

[forge]
Server = https://arch-linux-repo.drzee.net/arch/$repo/os/$arch

[renegade-project]
Server = https://mirror.renegade-project.tech/arch/$arch
PAC

# 3g. Mask Android GPT auto-mounts & USB gadget (keep USB-C ready for external USB Ethernet!)
mkdir -p "$ROOTFS/etc/systemd/system-generators" "$ROOTFS/etc/systemd/system"
ln -sf /dev/null "$ROOTFS/etc/systemd/system-generators/systemd-gpt-auto-generator"
systemctl --root="$ROOTFS" mask \
  boot.mount boot.automount getty@tty1.service blanc-usb-gadget.service 2>/dev/null || true

# 3h. Enable live installer runtime services
systemctl --root="$ROOTFS" enable \
  dbus-broker.service \
  systemd-resolved.service \
  chronyd.service \
  blanc-fw-mount.service \
  blanc-hw-init.service \
  NetworkManager.service \
  seatd.service \
  qbootctl-mark-successful.service \
  moto-blanc-installer.service
systemctl --root="$ROOTFS" set-default graphical.target

# 3i. Trim non-essential files from the read-only live installer EROFS
# (installed target system gets full upstream packages via pacstrap)
rm -rf \
  "$ROOTFS/var/cache/pacman/pkg"/* \
  "$ROOTFS/usr/share/doc"/* \
  "$ROOTFS/usr/share/man"/* \
  "$ROOTFS/usr/share/info"/* \
  "$ROOTFS/usr/include"/* \
  "$ROOTFS/boot"/* \
  "$ROOTFS/usr/lib/modules/$KVER/vmlinuz" \
  "$ROOTFS/usr/lib/firmware"/{ath10k,ath11k,ath6k,ath9k_htc,ar3k,ar5523.bin*,ar7010*,ar9170*,ar9271*,ath3k*,carl9170*,htc_*,wil6210*}

# Keep only SM8845 / alor / canoe / molokai / Adreno Gen8 / VPU / blanc qcom firmware in live installer
if [[ -d "$ROOTFS/usr/lib/firmware/qcom" ]]; then
  for entry in "$ROOTFS/usr/lib/firmware/qcom"/*; do
    bn="$(basename "$entry")"
    case "$bn" in
      alor|canoe|molokai|vpu*|gen8*|blanc*|qca*|*alor*|*canoe*|*molokai*) ;;
      *) rm -rf "$entry" ;;
    esac
  done
fi

# Keep Regular/Medium/Bold CJK sans + NotoSans Latin/Mono + DejaVu for crisp live QML UI
if [[ -d "$ROOTFS/usr/share/fonts/noto-cjk" ]]; then
  for f in "$ROOTFS/usr/share/fonts/noto-cjk"/*; do
    case "$(basename "$f")" in
      NotoSansCJK-Regular.ttc|NotoSansCJK-Medium.ttc|NotoSansCJK-Bold.ttc) ;;
      *) rm -f "$f" ;;
    esac
  done
fi
if [[ -d "$ROOTFS/usr/share/fonts/noto" ]]; then
  for f in "$ROOTFS/usr/share/fonts/noto"/*; do
    case "$(basename "$f")" in
      NotoSans-Regular.ttf|NotoSans-Medium.ttf|NotoSans-Bold.ttf|NotoSans-SemiBold.ttf|NotoSansMono-Regular.ttf|NotoSansSymbols*) ;;
      *) rm -f "$f" ;;
    esac
  done
fi

echo "=== [4/7] Building read-only EROFS installer image (1 MiB aligned) ==="
EROFS_IMG="$WORK_DIR/installer-moto-blanc.erofs"
rm -f "$EROFS_IMG"
mkfs.erofs -zzstd,9 -C 65536 -b 4096 -L "blanc_installer" "$EROFS_IMG" "$ROOTFS"
RAW_SIZE="$(stat -c%s "$EROFS_IMG")"
ALIGN=1048576
PADDED_SIZE=$(( (RAW_SIZE + ALIGN - 1) / ALIGN * ALIGN ))
truncate -s "$PADDED_SIZE" "$EROFS_IMG"
echo "EROFS image: raw=$((RAW_SIZE / 1048576)) MiB -> aligned=$((PADDED_SIZE / 1048576)) MiB"

echo "=== [5/7] Compiling static aarch64 initramfs (/init) ==="
rm -rf "$INITRD_DIR"
mkdir -p "$INITRD_DIR"/{dev,proc,sys,run,newroot}
aarch64-linux-gnu-gcc -O2 -Wall -Wextra -static \
  -o "$INITRD_DIR/init" \
  "$SCRIPT_DIR/blanc-installer-init.c"
aarch64-linux-gnu-strip "$INITRD_DIR/init"
chmod 0755 "$INITRD_DIR/init"

# Also compile host binary for automated liblp self-test
gcc -O2 -Wall -Wextra -o "$WORK_DIR/blanc-installer-init-host" "$SCRIPT_DIR/blanc-installer-init.c"

INITRD_IMG="$WORK_DIR/initramfs-installer.cpio.zst"
(
  cd "$INITRD_DIR"
  find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner=0:0 2>/dev/null | zstd -19 -T0 > "$INITRD_IMG"
)
echo "Initramfs size: $(du -h "$INITRD_IMG" | awk '{print $1}')"

echo "=== [6/7] Building lowest-priority installer UKI & 512 MiB FAT32 ESP ==="
OSREL_FILE="$WORK_DIR/os-release-installer"
cat > "$OSREL_FILE" <<'OSREL'
NAME="Motorola Razr Fold Linux Installer"
PRETTY_NAME="Motorola Razr Fold Linux Installer"
ID=zzz-installer
SORT_KEY=zzz-installer
VERSION_ID=1.0.0
OSREL

CMDLINE="efi=noruntime acpi=off systemd.gpt_auto=0 quiet loglevel=3 vt.global_cursor_default=0 msm.fbdev=0 drm_kms_helper.fbdev_emulation=0 mem_sleep_default=s2idle clk_ignore_unused pd_ignore_unused regulator_ignore_unused arm-smmu.disable_bypass=0 arm64.nosme pstore.compress=none console=ttyMSM0,115200n8 oops=panic panic=15 deferred_probe_timeout=15 blanc.installer=1"

UKI_EFI="$WORK_DIR/zzz-moto-blanc-installer.efi"
rm -f "$UKI_EFI"
ukify build \
  --linux="$KERNEL_IMAGE" \
  --initrd="$INITRD_IMG" \
  --devicetree="$KERNEL_DTB" \
  --cmdline="$CMDLINE" \
  --os-release="@$OSREL_FILE" \
  --uname="$KVER" \
  --stub="$EFI_STUB" \
  --output="$UKI_EFI"
echo "Installer UKI size: $(du -h "$UKI_EFI" | awk '{print $1}')"

ESP_IMG="$WORK_DIR/esp-moto-blanc.img"
ESP_SIZE_BYTES=536870912
rm -f "$ESP_IMG"
truncate -s "$ESP_SIZE_BYTES" "$ESP_IMG"
mkfs.fat -F 32 -S 512 -s 8 -n "ESP" "$ESP_IMG" >/dev/null

LOADER_CONF="$WORK_DIR/loader.conf"
cat > "$LOADER_CONF" <<'LCONF'
default arch-linux-moto-blanc*
timeout 3
console-mode auto
editor yes
LCONF

mmd -i "$ESP_IMG" ::/EFI ::/EFI/BOOT ::/EFI/systemd ::/EFI/Linux ::/loader ::/loader/entries
mcopy -i "$ESP_IMG" "$SDBOOT_EFI" ::/EFI/BOOT/BOOTAA64.EFI
mcopy -i "$ESP_IMG" "$SDBOOT_EFI" ::/EFI/systemd/systemd-bootaa64.efi
mcopy -i "$ESP_IMG" "$UKI_EFI"    ::/EFI/Linux/zzz-moto-blanc-installer.efi
mcopy -i "$ESP_IMG" "$LOADER_CONF" ::/loader/loader.conf

echo "=== [7/7] Packing sparse super-moto-blanc-installer.simg via lpmake ==="
SUPER_SIZE_BYTES=40466644992
SUPER_GROUP_BYTES=40460000000
SUPER_SIMG="$OUT_DIR/super-moto-blanc-installer.simg"
rm -f "$SUPER_SIMG"

lpmake \
  --metadata-size 65536 \
  --super-name super \
  --metadata-slots 2 \
  --device-size "${SUPER_SIZE_BYTES}" \
  --group "blanc_dyn:${SUPER_GROUP_BYTES}" \
  --alignment 1048576 \
  --block-size 4096 \
  --partition "esp:none:${ESP_SIZE_BYTES}:blanc_dyn" \
  --image "esp=${ESP_IMG}" \
  --partition "installer:readonly:${PADDED_SIZE}:blanc_dyn" \
  --image "installer=${EROFS_IMG}" \
  --sparse \
  --output "$SUPER_SIMG"

echo "=== Verifying super image metadata and liblp parser ==="
# Decode first 2 MiB of sparse super image to test lpdump & blanc-installer-init liblp parser natively
HDR_CHECK="$WORK_DIR/super-hdr-check.img"
python3 - "$SUPER_SIMG" "$HDR_CHECK" <<'PY'
import struct, sys
with open(sys.argv[1], "rb") as f, open(sys.argv[2], "wb") as out:
    magic, maj, minv, fhdr_sz, chdr_sz, blk_sz, total_blks, total_chunks, _ = struct.unpack("<IHHHHIIII", f.read(28))
    assert magic == 0xed26ff3a, f"Not an Android sparse image: {magic:#x}"
    f.seek(fhdr_sz)
    pos = 0
    limit = 2 * 1024 * 1024
    for _ in range(total_chunks):
        ctype, _, chunk_blks, total_sz = struct.unpack("<HHII", f.read(12))
        if chdr_sz > 12:
            f.seek(chdr_sz - 12, 1)
        data_sz = total_sz - chdr_sz
        out_bytes = chunk_blks * blk_sz
        if pos >= limit:
            break
        take = min(out_bytes, limit - pos)
        if ctype == 0xCAC1:  # RAW
            out.write(f.read(take))
            if data_sz > take:
                f.seek(data_sz - take, 1)
        elif ctype == 0xCAC2:  # FILL
            val = f.read(4)
            out.write(val * (take // 4))
        elif ctype == 0xCAC3:  # DONT_CARE
            out.write(b"\x00" * take)
        else:
            if data_sz:
                f.seek(data_sz, 1)
        pos += take
PY
lpdump "$HDR_CHECK"
"$WORK_DIR/blanc-installer-init-host" --inspect "$HDR_CHECK" esp
"$WORK_DIR/blanc-installer-init-host" --inspect "$HDR_CHECK" installer
rm -f "$HDR_CHECK"

echo "=== ESP contents ==="
mdir -i "$ESP_IMG" -/ ::/

ls -lh "$SUPER_SIMG"
echo "=== DONE: $SUPER_SIMG ==="

# moto-blanc-installer

Touch-first **Qt6 / QML Material 3** live system installer and GitHub package manifest (`manifest.json`) for installing **Arch Linux (`aarch64`)** on **Motorola Razr Fold (`blanc` / SM8845)**.

## Features

- Runs directly from the read-only EROFS `installer` dynamic logical partition inside Android `super` (booted via EDK2 + `systemd-boot` lowest-priority UKI)
- Fullscreen foldable dual-screen touch experience via `robot-wm` (automatically adapts between the 8.09" inner display and 6.67" outer cover display)
- Built-in touch QWERTY and numeric PIN keyboards (no external keyboard required)
- Bilingual UI (简体中文 / English)
- Wi-Fi management + external USB Ethernet support (explicitly excluding device-side USB gadget interfaces)
- Live GitHub installation manifest (`manifest.json`) supporting:
  - Complete hardware base package set (zero test/debug packages)
  - **Robot Shell** (Recommended — Android + Linux desktop experience; downloads device-specific Vanilla or GApps LineageOS 23.2 `user` image from Cloudflare R2 with SHA-256 verification; enforces numeric PIN password)
  - **KDE Plasma** (`plasma-desktop` + `plasma-login-manager` + automatic foldable display switcher + `plasma-keyboard-foldable`)
  - **GNOME** (`gnome-shell` + `gdm` + automatic foldable display switcher + built-in touch virtual keyboard)
- Automatically trusts `https://mirror.renegade-project.tech/arch/$arch` (`renegade-project-keyring`), runs `pacstrap`, configures user/hostname/conflicting configs, and generates the Arch Linux UKI onto `super:esp` (which automatically supersedes the lowest-priority installer UKI).

## Building Locally (Host Test / Dry-Run)

```bash
cmake -B build -S . -G Ninja
cmake --build build
./build/moto-blanc-installer --dry-run --manifest ./manifest.json
```

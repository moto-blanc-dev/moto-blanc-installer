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
  - **Robot Shell** combines Android and Linux apps and uses a numeric PIN. Choose Vanilla or GApps for the LineageOS 23.2 image.
  - **KDE Plasma** (`plasma-desktop` + `plasma-login-manager` + automatic foldable display switcher + `plasma-keyboard`)
  - **GNOME** (`gnome-shell` + `gdm` + automatic foldable display switcher + built-in touch virtual keyboard)
- Automatically trusts `https://mirror.renegade-project.tech/arch/$arch` (`renegade-project-keyring`), runs `pacstrap`, configures user/hostname/conflicting configs, and generates the Arch Linux UKI onto `super:esp` (which automatically supersedes the lowest-priority installer UKI).

## Android releases

The installer and `robot-images` use the [same Android release manifest](https://blanc-ota.hcgstudio.com/robot-shell/moto-blanc/manifest.json). The GitHub installer manifest defines the variant choices and `android_manifest_url`. Publish new image versions, download URLs and SHA-256 checksums only in the shared release manifest.

When Robot Shell is selected, the backend resolves the requested variant before formatting the target. Missing, duplicate or invalid entries stop installation at this step. The backend uses that selection throughout installation, checks the archive digest, and verifies both image digests and the release metadata before moving the new files into place. KDE and GNOME skip this step.

## Building Locally (Host Test / Dry-Run)

```bash
cmake -B build -S . -G Ninja
cmake --build build
./build/moto-blanc-installer --dry-run --manifest ./manifest.json
python3 -m unittest discover -s tests
```

A Robot Shell dry run checks the release manifest without downloading the images. For an offline backend test, set `"dry_run": true` in the test config and use a local copy of the shared release manifest.

```bash
python3 backend/moto-blanc-install-backend --manifest ./manifest.json \
  --config ./dry-run.json --android-manifest ./android-manifest.json
```

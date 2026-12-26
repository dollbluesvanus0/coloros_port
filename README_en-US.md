<div align="center">

# ColorOS Porting Project (Realme GT 2 Pro)

[简体中文](/README.md)&nbsp;&nbsp;|&nbsp;&nbsp;English

</div>

## About

Automation tools for porting ColorOS / OxygenOS ROMs (Android 14–17) specifically to **Realme GT 2 Pro**. This fork is maintained alongside the paired GKI 5.10 LTS kernel repository [`dollbluesvanus0/android_kernel_common_oneplus_sm8450`](https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450).

## Target device

This repository is dedicated exclusively to **Realme GT 2 Pro**:

- **Models / Codenames**: `RMX3300` (CN), `RMX3301` (Global), `RE547F`, `RED8ACL1` (`ferrarri`, SM8450)
- **Paired kernel**: [`dollbluesvanus0/android_kernel_common_oneplus_sm8450`](https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450) (GKI 5.10 LTS with KernelSU + SUSFS)

## Key features

- **KernelSU + SUSFS + Play Integrity preset**: Automatically stages `susfs4ksu` and `PlayIntegrityFork` KernelSU modules (enabled by default in CI via `enable_play_integrity_preset`), with optional `keybox.xml` provisioning (`PI_KEYBOX_XML_B64` / `PORT_PI_KEYBOX_PATH`).
- **TEESimulator support**: Optional `teesim_payload_url` (`PORT_TEESIM_PAYLOAD_URL`) workflow input and environment variable for staging TEESimulator payloads.
- **Synchronized kernel & SUSFS releases (`kernel_release_tag`)**: Set `kernel_release_tag` (or `PORT_KERNEL_RELEASE_TAG`) to sync both the AnyKernel3 kernel ZIP and matching `susfs4ksu` module from the same GitHub Release in `dollbluesvanus0/android_kernel_common_oneplus_sm8450` (use `latest`, a specific tag such as `build-...`, or `local` to force the local `devices/RE547F/` AnyKernel3 ZIP).
- **Native Rust toolchain (`tools-rust`)**: Builds `coloros-tools` (`rom-fs-patcher`, `dex-patcher`, `smali-patcher`, `prop-tool`, `xml-tool`, `rom-ops`, `payload-gen`) for faster and more reliable ROM patching and payload generation.
- **OTA and Fastboot packaging**: Supports recovery OTA (`payload.bin`) and fastboot package outputs with configurable `ota_pre_device` (defaults to `RED8ACL1` for Realme GT 2 Pro).

## Usage

Run the tools in a Linux environment such as Ubuntu or WSL:

```shell
sudo apt update
sudo apt install git -y
git clone https://github.com/dollbluesvanus0/coloros_port.git
cd coloros_port
sudo ./setup.sh
sudo ./port.sh /path/to/base-rom /path/to/port-rom
```

Partition packing uses up to two jobs automatically. Set `PORT_PACK_JOBS=1`
for sequential packing, or a value from 1 to 32 to tune concurrency.
See [performance settings](docs/PERFORMANCE.md) (Russian) for cache behavior,
resource limits, and packing logs.

Use base and port packages that you are authorized to obtain. Back up important data and verify the target device, partition layout, and flashing method first; mistakes can cause data loss or leave a device unable to boot. Do not upload full ROM packages, keys, device serial numbers, or other personal data in an issue.

## Local test setup

Install the Python dependencies listed in [requirements.txt](requirements.txt) and run the unit test suite:

```shell
python3 -m pip install -r requirements.txt
# Or on Debian/Ubuntu:
# sudo apt install -y python3-requests python3-tqdm

python3 -m unittest discover -s tests -v
```

To run the APK/resource smoke tests locally as well (requires Java 21):

```shell
python3 tests/smoke_wallpapers_patch.py
python3 tests/smoke_cos17_engineer.py
python3 tests/smoke_apktool_resources.py
```

## GitHub Actions

Use **Actions → Port ROM → Run workflow** to provide direct HTTPS URLs (or supported device queries) for base and donor ROM ZIPs. Set the `PIXELDRAIN_API_KEY` Actions secret first.

Key workflow inputs:

- `base_rom_url` / `port_rom_url`: Base and donor ROM URLs or device codes.
- `second_port_rom_url` / `port_parts`: Optional second donor ROM and comma-separated partition list.
- `pack_method`: `ota` (default), `fastboot`, or `recovery_and_fastboot` (hybrid recovery and fastboot flashable ZIP with `update-binary`, `super.zst`, and fastboot scripts, tagged `_HYBRID`).
- `recovery_type`: `orangefox` (default, uses `devices/RE547F/recovery.zip`) or `skyward` (uses `skyward_recovery_url`, local `devices/RE547F/skyward_recovery.{zip,img}`, or the latest `rmx3301` asset in `dollbluesvanus0/skyward-realme-gt2pro` Releases).
- `skyward_recovery_url`: Optional direct HTTPS URL to a Skyward recovery ZIP/IMG when `recovery_type` is `skyward`.
- `ota_pre_device`: Optional OTA `pre-device` override (e.g. `rmx3301` or `RED8ACL1`).
- `enable_play_integrity_preset`: Stage `susfs4ksu` + `PlayIntegrityFork` preset (default: `true`).
- `teesim_payload_url`: Optional HTTPS URL to a TEESimulator `payload.zip`.
- `kernel_release_tag`: Optional release tag in `dollbluesvanus0/android_kernel_common_oneplus_sm8450` to sync AnyKernel3 + `susfs4ksu` (`latest`, `build-...`, or `local`).

Completed packages are uploaded to Pixeldrain, with links in the run summary;
GitHub artifact uploads are disabled. See the [workflow guide](docs/GITHUB_ACTIONS.md) (Russian) for
runner requirements, optional second donor inputs, and limitations.

## Contributing

- [Contribution guide](CONTRIBUTING.md): information to include in issues and pull requests.
- [Maintenance plan](docs/MAINTENANCE_PLAN.md): planned work on compatibility records, release notes, and automated checks.

## Credits

This project uses parts or all of the following open-source projects. Thanks to their developers (in no particular order):

- [BypassSignCheck](https://github.com/Weverses/BypassSignCheck) by Weverses
- [contextpatch](https://github.com/ColdWindScholar/TIK) by ColdWindScholar
- [fspatch](https://github.com/affggh/fspatch) by affggh
- [gettype](https://github.com/affggh/gettype) by affggh
- [lpunpack](https://github.com/unix3dgforce/lpunpack) by unix3dgforce
- [miui_port](https://github.com/ljc-fight/miui_port) by ljc-fight

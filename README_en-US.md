<div align="center">

# ColorOS Porting Project

[简体中文](/README.md)&nbsp;&nbsp;|&nbsp;&nbsp;English

</div>

## About

Automation tools for porting ColorOS / OxygenOS / RealmeUI to **Realme GT 2 Pro** (Virtual A/B). The repository covers Android 14–17 generations across CN (`RMX3300` / `RE547F`) and Global (`RMX3301` / `RED8ACL1`) base ROMs. Check the branch and ROM builds before starting.

## Target device

- Realme GT 2 Pro (`RMX3300` / `RMX3301` / `RE547F` / `RE547FL1` / `RED8ACL1` / `ferrarri`)

## Usage

Run the tools in a Linux environment such as WSL, Ubuntu, or Deepin:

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

## GitHub Actions

Use **Actions → Port ROM → Run workflow** to provide direct HTTPS URLs of full
base and donor ROM ZIPs. Set the `PIXELDRAIN_API_KEY` Actions secret first.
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

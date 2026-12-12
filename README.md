<div align="center">

# ColorOS 移植项目（Realme GT 2 Pro）

简体中文&nbsp;&nbsp;|&nbsp;&nbsp;[English](/README_en-US.md)

</div>

## 项目简介

专为 **Realme GT 2 Pro** 维护的 ColorOS / OxygenOS（Android 14–17）自动化移植工具。本仓库与配套的 GKI 5.10 LTS 内核仓库 [`dollbluesvanus0/android_kernel_common_oneplus_sm8450`](https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450) 协同使用。

## 目标机型

本分支仅面向 **Realme GT 2 Pro**：

- **型号 / 代号**：`RMX3300`（国行）、`RMX3301`（国际版）、`RE547F`、`RED8ACL1`（`ferrarri`，SM8450）
- **配套内核**：[`dollbluesvanus0/android_kernel_common_oneplus_sm8450`](https://github.com/dollbluesvanus0/android_kernel_common_oneplus_sm8450)（GKI 5.10 LTS，集成 KernelSU + SUSFS）

## 主要特性

- **KernelSU + SUSFS + Play Integrity 预设**：自动预置 `susfs4ksu` 与 `PlayIntegrityFork` 模块（CI 中默认通过 `enable_play_integrity_preset` 开启），支持通过 `PI_KEYBOX_XML_B64` / `PORT_PI_KEYBOX_PATH` 注入 `keybox.xml`。
- **TEESimulator 支持**：可通过 `teesim_payload_url`（`PORT_TEESIM_PAYLOAD_URL`）指定 TEESimulator `payload.zip`。
- **内核与 SUSFS 版本同步（`kernel_release_tag`）**：通过 `kernel_release_tag`（或 `PORT_KERNEL_RELEASE_TAG`）从 `dollbluesvanus0/android_kernel_common_oneplus_sm8450` 的同一 GitHub Release 同步 AnyKernel3 内核包与匹配的 `susfs4ksu` 模块（支持 `latest`、指定标签如 `build-...`，或 `local` 强制使用本地 `devices/RE547F/` 内核包）。
- **Rust 原生工具链（`tools-rust`）**：内置 `coloros-tools`（`rom-fs-patcher`、`dex-patcher`、`smali-patcher`、`prop-tool`、`xml-tool`、`rom-ops`、`payload-gen`），显著提升补丁与打包效率。

## 使用方法

在 Ubuntu 或 WSL 等 Linux 环境中操作：

```shell
sudo apt update
sudo apt install git -y
git clone https://github.com/dollbluesvanus0/coloros_port.git
cd coloros_port
sudo ./setup.sh
sudo ./port.sh /path/to/base-rom /path/to/port-rom
```

请使用你有权获取的底包和移植包。刷机前备份重要数据，并核对目标设备、分区和刷机方式；操作不当可能导致数据丢失或设备无法启动。请勿在 Issue 中上传完整 ROM、密钥、设备序列号或其他个人数据。

## 本地测试

安装 [requirements.txt](requirements.txt) 中的 Python 依赖并运行单元测试：

```shell
python3 -m pip install -r requirements.txt
# 或在 Debian/Ubuntu 上：
# sudo apt install -y python3-requests python3-tqdm

python3 -m unittest discover -s tests -v
```

## GitHub Actions

在 **Actions → Port ROM → Run workflow** 中填写底包与移植包 URL，并提前配置 `PIXELDRAIN_API_KEY` Secret。支持 `kernel_release_tag`、`enable_play_integrity_preset`、`teesim_payload_url`、`ota_pre_device`、`pack_method` 等参数；构建完成后将自动上传至 Pixeldrain 并在运行摘要中提供链接。更多说明见 [工作流指南](docs/GITHUB_ACTIONS.md)。

## 参与维护

- [贡献指南](CONTRIBUTING.md)：提交问题和 Pull Request 时需要提供的信息。
- [维护计划](docs/MAINTENANCE_PLAN.md)：兼容性记录、发布说明和自动化检查的后续计划。

## 致谢

本项目使用了以下开源项目的部分或全部内容，感谢这些项目的开发者（排名不分先后）：

- [BypassSignCheck](https://github.com/Weverses/BypassSignCheck) by Weverses
- [contextpatch](https://github.com/ColdWindScholar/TIK) by ColdWindScholar
- [fspatch](https://github.com/affggh/fspatch) by affggh
- [gettype](https://github.com/affggh/gettype) by affggh
- [lpunpack](https://github.com/unix3dgforce/lpunpack) by unix3dgforce
- [miui_port](https://github.com/ljc-fight/miui_port) by ljc-fight

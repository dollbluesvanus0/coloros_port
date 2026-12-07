<div align="center">

# ColorOS 移植项目

简体中文&nbsp;&nbsp;|&nbsp;&nbsp;[English](/README_en-US.md)

</div>

## 项目简介

用于将 ColorOS / OxygenOS / RealmeUI 移植到 **Realme GT 2 Pro**（V-A/B）的自动化工具。仓库覆盖 Android 14–17 代际，兼容 CN (`RMX3300` / `RE547F`) 与 Global (`RMX3301` / `RED8ACL1`) 底包。开始前请确认当前分支和 ROM 版本。

## 目标机型

- Realme GT 2 Pro（`RMX3300` / `RMX3301` / `RE547F` / `RE547FL1` / `RED8ACL1` / `ferrarri`）

## 使用方法

在 WSL、Ubuntu、Deepin 等 Linux 环境中操作：

```shell
sudo apt update
sudo apt install git -y
git clone https://github.com/dollbluesvanus0/coloros_port.git
cd coloros_port
sudo ./setup.sh
sudo ./port.sh /path/to/base-rom /path/to/port-rom
```

请使用你有权获取的底包和移植包。刷机前备份重要数据，并核对目标设备、分区和刷机方式；操作不当可能导致数据丢失或设备无法启动。请勿在 Issue 中上传完整 ROM、密钥、设备序列号或其他个人数据。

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

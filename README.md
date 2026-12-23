<p align="center"><img src="docs/icon.svg" width="128" alt="Zbasa"></p>

# Zbasa

tsubasa 协议的安卓客户端，fork 自 [jidori0527/marmot-android](https://github.com/jidori0527/marmot-android)。Flutter 界面 + Kotlin `VpnService`，TUN 数据包直送 gomobile 绑定的 Go 核心，不经 tun2socks、没有本地 SOCKS 中转。图标是双马尾土拨鼠。

## 与上游的差异

- **核心升至 tsubasa 310.29**（线缆 v2，须与节点同代）：310 删除了 `nat` 包并收回 `TunMux`/`WriteFileAtomic`，本仓库 vendor 了旧 `nat` 包、移植了 `tunmux`/`writefile` 并移除已废弃的 `CCCompete`，适配细节都在代码里。
- **分应用自动选择**：分应用代理页一键勾选常见需走隧道的已安装应用（含 Google Play 服务、服务框架与同步适配器等谷歌组件），与已有选择取并集。
- **节点页改版**：名称完整显示、延迟徽标靠右、地址第二行；修复 IPv6 节点测不出延迟（探测未剥方括号）与失败不显示的问题；V6 地址显示去括号。
- **改名换图标**：应用名 Zbasa，图标换双马尾土拨鼠。

其余功能（分流规则、流量账本、多节点/订阅、液体玻璃外观、快捷设置磁贴等）与上游一致，见上游仓库说明。

## 致谢与许可证

- 上游安卓客户端：[jidori0527/marmot-android](https://github.com/jidori0527/marmot-android)
- 核心与桌面客户端：[AFK-in-RL/tsubasa](https://github.com/AFK-in-RL/tsubasa)、[AFK-in-RL/yamabiko](https://github.com/AFK-in-RL/yamabiko)

许可证为 [PolyForm Noncommercial License 1.0.0](LICENSE)，仅限非商业用途；上游要求的声明保留在 [NOTICE](NOTICE)，相对上游的改动说明见 [NOTICE.md](NOTICE.md)。

## 免责声明

本项目为个人自用 fork，按「现状」提供，不作任何担保。使用前请自行评估并遵守所在地法律法规；因使用本软件产生的任何后果由使用者自行承担。

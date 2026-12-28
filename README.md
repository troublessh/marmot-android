<p align="center"><img src="docs/icon.svg" width="128" alt="Zbasa"></p>

# Zbasa

tsubasa 协议的安卓客户端，fork 自 [jidori0527/marmot-android](https://github.com/jidori0527/marmot-android)。Flutter 界面 + Kotlin `VpnService`，TUN 数据包直送 gomobile 绑定的 Go 核心，不经 tun2socks、没有本地 SOCKS 中转。图标是双马尾土拨鼠。

## 与上游的差异

- **核心升至 tsubasa 313.42**（`go.mod` 由实际锁定的 `v1.312.25` 升至 `v1.313.42`，兼容 310 / 312 / 313 服务端）：同步适配 `netcfg.NewRoutes` 与 `relay.PrefixWarning` 新接口，保留本地移植的 `nat` / `tunmux` / `writefile`，并通过 `/status` 实时暴露 `streams` 与 `streams_open`（界面自动显示“按流传输 / 包模式”及活动流数）。
- **应用单独节点**：状态页分主节点/分流节点两栏，指定应用走单独一条隧道、多条并发；改指定热更新、后台自动连接不用重连。优先级高于分应用代理，不设置分应用也可单独指定；节点连不上或被删时兜底回落默认节点。选节点按国家展开（国旗、最优延迟排序），已指定应用按节点分组图标网格显示。
- **内网始终直连**：私有/保留网段（192.168、10、172.16 等）不进隧道，规则与全局模式下都直连。
- **分应用自动选择**：分应用代理页一键勾选常见需走隧道的已安装应用（含 Google Play 服务、服务框架与同步适配器等谷歌组件），与已有选择取并集。
- **节点页改版**：名称完整显示、延迟徽标靠右、地址第二行；修复 IPv6 节点测不出延迟（探测未剥方括号）与失败不显示的问题；V6 地址显示去括号。
- **改名换图标**：应用名 Zbasa，图标换双马尾土拨鼠。
- **视觉与包名重构（本次变更）**：统一 `YamabikoColors.accent` 与深色自动派生色、`running/late/stopped` 语义状态色及中日字形回退；状态页区分「异常」态、浮动切换提示、展示 `ML-KEM-768` 加密标签与中文友好错误提示；节点页统一为「全部节点 / 应用节点」分段并复用 `geo.dart`；设置页精简为「外观与主题 / 连接与协议 / 系统与关于」三组卡片并对齐上游中文术语；Android 包名迁移为 `dev.zbasa.app`。

其余功能（分流规则、流量账本、多节点/订阅、液体玻璃外观、快捷设置磁贴等）与上游一致，见上游仓库说明。

## 致谢与许可证

- 上游安卓客户端：[jidori0527/marmot-android](https://github.com/jidori0527/marmot-android)
- 核心与桌面客户端：[AFK-in-RL/tsubasa](https://github.com/AFK-in-RL/tsubasa)、[AFK-in-RL/yamabiko](https://github.com/AFK-in-RL/yamabiko)

许可证为 [PolyForm Noncommercial License 1.0.0](LICENSE)，仅限非商业用途；上游要求的声明保留在 [NOTICE](NOTICE)，相对上游的改动说明见 [NOTICE.md](NOTICE.md)。

## 免责声明

本项目为个人自用 fork，按「现状」提供，不作任何担保。使用前请自行评估并遵守所在地法律法规；因使用本软件产生的任何后果由使用者自行承担。

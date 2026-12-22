# Zbasa

tsubasa 协议的安卓客户端，fork 自 [jidori0527/marmot-android](https://github.com/jidori0527/marmot-android)。Flutter 界面 + Kotlin `VpnService`，TUN 数据包直送 gomobile 绑定的 Go 核心，不经 tun2socks、没有本地 SOCKS 中转。图标是双马尾土拨鼠。

## 与上游的差异

- **核心升至 tsubasa 310.29**（线缆 v2，须与节点同代）：310 删除了 `nat` 包并收回 `TunMux`/`WriteFileAtomic`，本仓库 vendor 了旧 `nat` 包、移植了 `tunmux`/`writefile` 并移除已废弃的 `CCCompete`，适配细节都在代码里。
- **分应用自动选择**：分应用代理页一键勾选常见需走隧道的已安装应用（含 Google Play 服务、服务框架与同步适配器等谷歌组件），与已有选择取并集。
- **节点页改版**：名称完整显示、延迟徽标靠右、地址第二行；修复 IPv6 节点测不出延迟（探测未剥方括号）与失败不显示的问题；V6 地址显示去括号。
- **固定签名**：CI 用固定 keystore 签名，每版同签名，可直接覆盖更新，不用卸载重装。
- **Releases 自动发布**：Actions 构建完成后自动建 Release 并挂 APK 附件。
- **改名换图标**：应用名 Zbasa，图标换双马尾土拨鼠。

其余功能（分流规则、流量账本、多节点/订阅、液体玻璃外观、快捷设置磁贴等）与上游一致，见上游仓库说明。

## 下载安装

到 [Releases](https://github.com/troublessh/marmot-android/releases) 下载最新 APK（arm64-v8a，绝大多数手机适用），直接安装即可；后续版本覆盖安装，配置不丢。需要 Android 7.0 及以上，首次连接会弹系统 VPN 授权。

注意：与上游 Marmot 或早期 debug 签名版签名不同，从那些版本换过来需先卸载（备份节点链接），之后即可覆盖更新。应用内「检查更新」指向的仍是上游发布源，请忽略，更新以本仓库 Releases 为准。

## 构建

构建走 GitHub Actions 的 `build-apk` workflow（手动触发）：装 Go/JDK/Flutter/Android SDK、绑 Go 核心 AAR、编 arm64 APK、上传 Artifact 并发布到 Releases，全程约 8 分钟。

固定签名通过仓库 Secrets 注入：workflow 把 `KEYSTORE_BASE64` 解码为 keystore 文件，`KEYSTORE_PASSWORD` / `KEY_PASSWORD` 经环境变量传给 Gradle 的 release 签名配置；未配置 Secrets 时自动回退 debug 签名（本地构建不受影响）。本地构建方法与上游相同，见上游 README。

## 使用概要

- **导入节点**：代理页点 +，粘贴 `tsubasa://` 分享链接或订阅 URL；节点须为 310 代核心（旧代节点连不上，先升级节点再换客户端）。
- **传输模式**：默认 `auto`——先走 UDP，8 秒无回应或发包无回包时切 TCP/TLS 流，每 30 秒探一次 UDP、探通切回。也可手动指定 `udp` / `tcp`。
- **分应用代理**：设置里选「仅选中」或「排除选中」，点「自动选择」一键勾常见应用，也可手动增删；改动下次连接生效。只有勾选应用进隧道时，谷歌组件靠自动选择一并勾入，推送与商店流量才会走隧道。

## 致谢与许可证

- 上游安卓客户端：[jidori0527/marmot-android](https://github.com/jidori0527/marmot-android)
- 核心与桌面客户端：[AFK-in-RL/tsubasa](https://github.com/AFK-in-RL/tsubasa)、[AFK-in-RL/yamabiko](https://github.com/AFK-in-RL/yamabiko)

许可证为 [PolyForm Noncommercial License 1.0.0](LICENSE)，仅限非商业用途；上游要求的声明保留在 [NOTICE](NOTICE)，相对上游的改动说明见 [NOTICE.md](NOTICE.md)。

## 免责声明

本项目为个人自用 fork，按「现状」提供，不作任何担保。使用前请自行评估并遵守所在地法律法规；因使用本软件产生的任何后果由使用者自行承担。

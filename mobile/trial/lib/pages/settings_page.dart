// Zbasa (marmot-android) — the 设置 (settings) page.
//
// Grouped into three cards aligned with the cross-repo visual system:
//   1. 外观与主题 — theme mode, seven Shinkansen palettes, and 设计参数.
//   2. 连接与协议 — routing rules, per-app proxy, per-app node hint, battery
//      saver, UDP datagrams-over-streams, and IP lookup.
//   3. 系统与关于 — diagnostic logs and update check.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../update_ui.dart';
import '../widgets.dart';
import 'design_page.dart';
import 'logs_page.dart';
import 'mesh_section.dart';
import 'per_app_page.dart';
import 'split_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  void _push(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final accent = YamabikoColors.accentFor(context);
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: '设置'),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.only(
                    top: kPageHeaderContentGap - 16,
                    bottom: MediaQuery.paddingOf(context).bottom + 104,
                  ),
                  children: [
                    // ---- 1. 外观与主题 ----
                    const _SectionLabel('外观与主题'),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SegmentedControl<String>(
                            values: const ['auto', 'light', 'dark'],
                            labels: const ['自动', '浅色', '深色'],
                            value: s.themeMode,
                            onChanged: s.setThemeMode,
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 62,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: yamabikoPalettes.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 4),
                              itemBuilder: (context, i) {
                                final p = yamabikoPalettes[i];
                                return _PaletteDot(
                                  palette: p,
                                  selected: p.id == s.palette,
                                  onTap: () => s.setPalette(p.id),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Divider(height: 1),
                          Material(
                            type: MaterialType.transparency,
                            child: _Entry(
                              icon: Icons.tune,
                              title: '设计参数',
                              subtitle: '圆角 · 间距 · 字号 · 阴影 · 玻璃材质',
                              onTap: () => _push(const DesignPage()),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ---- 2. 连接与协议 ----
                    const _SectionLabel('连接与协议'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Column(
                          children: [
                            _Entry(
                              icon: Icons.alt_route,
                              title: '分流规则',
                              subtitle: '域名规则 · 通道 · 实时连接',
                              onTap: () => _push(const SplitPage()),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            _Entry(
                              icon: Icons.apps_outlined,
                              title: '分应用代理',
                              subtitle: _perAppLine(s),
                              onTap: () => _push(const PerAppPage()),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            _Entry(
                              icon: Icons.hub_outlined,
                              title: '组网设备',
                              subtitle: s.meshSummaryLine,
                              onTap: () => _push(
                                Scaffold(
                                  appBar: AppBar(title: const Text('组网设备')),
                                  body: ListenableBuilder(
                                    listenable: AppState.instance,
                                    builder: (_, _) => MeshSection(
                                      state: AppState.instance,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              leading: Icon(
                                Icons.push_pin_outlined,
                                color: accent,
                                size: 22,
                              ),
                              title: const Text(
                                '应用单独节点',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                s.perAppNode.isEmpty
                                    ? '在「节点 → 应用节点」或「状态 → 分流节点」中绑定独立隧道'
                                    : '已指定 ${s.perAppNode.length} 个应用，可在「节点 → 应用节点」或「状态」管理',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            SwitchListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              secondary: Icon(
                                Icons.bolt_rounded,
                                color: accent,
                                size: 22,
                              ),
                              value: s.batterySaver,
                              onChanged: s.setBatterySaver,
                              title: const Text(
                                '省电模式',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '可选：单路径 · 关闭修复包 · 不跳端口 · 停用 IP 归属查询（会降速）',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            SwitchListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              secondary: Icon(
                                Icons.swap_horiz_rounded,
                                color: accent,
                                size: 22,
                              ),
                              value: s.streamsUdp,
                              onChanged: s.setStreamsUdp,
                              title: const Text(
                                'UDP 以数据报经流传输',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '默认关：UDP 走隧道包（使用修复包）。建议服务端升至 312 后再开启',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            SwitchListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              secondary: Icon(
                                Icons.public_rounded,
                                color: accent,
                                size: 22,
                              ),
                              value: s.ipLookup,
                              onChanged: s.setIpLookup,
                              title: const Text(
                                'IP 归属查询',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '将无域名的地址交由 ip-api.com 标注归属，离线时仅显示 IP',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // ---- 3. 系统与关于 ----
                    const _SectionLabel('系统与关于'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Column(
                          children: [
                            _Entry(
                              icon: Icons.bug_report_outlined,
                              title: '诊断日志',
                              subtitle: '查看握手、路由与隧道核心输出',
                              onTap: () => _push(const LogsPage()),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              leading: Icon(
                                Icons.system_update_outlined,
                                color: accent,
                                size: 22,
                              ),
                              title: const Text(
                                '检查更新',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                updateLine(s),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                              trailing: s.updateChecking
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      Icons.chevron_right,
                                      color: YamabikoColors.muted(context),
                                    ),
                              onTap: s.updateChecking
                                  ? null
                                  : () => onUpdateTap(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Center(
                      child: Text(
                        'Zbasa v$kAppVersion',
                        style: TextStyle(
                          fontSize: 13,
                          color: YamabikoColors.muted(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A settings row: leading icon, title, optional subtitle, chevron.
class _Entry extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _Entry({
    required this.icon,
    required this.title,
    this.subtitle = '',
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(icon, color: YamabikoColors.accentFor(context), size: 22),
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(
              subtitle,
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.muted(context),
              ),
            ),
      trailing: Icon(Icons.chevron_right, color: YamabikoColors.muted(context)),
      onTap: onTap,
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: YamabikoColors.muted(context),
        ),
      ),
    );
  }
}

/// One palette swatch: a colour dot over its name, a ring when picked.
class _PaletteDot extends StatelessWidget {
  final YamabikoPalette palette;
  final bool selected;
  final VoidCallback onTap;
  const _PaletteDot({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = YamabikoColors.accentFor(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 56,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? accent : Colors.transparent,
                  width: 2.5,
                ),
              ),
              padding: const EdgeInsets.all(3),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.accent,
                  shape: BoxShape.circle,
                ),
                child: selected
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : null,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              palette.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : YamabikoColors.muted(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _perAppLine(AppState s) {
  if (s.perAppMode == 'off' || s.perApp.isEmpty) return '关闭 · 全部应用走隧道';
  return s.perAppMode == 'allow'
      ? '仅选中的 ${s.perApp.length} 个应用走隧道'
      : '${s.perApp.length} 个应用不走隧道';
}

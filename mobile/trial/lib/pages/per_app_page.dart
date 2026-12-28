// Yamabiko Android client — 分应用代理 (per-app routing).
//
// Off: everything goes through the tunnel. 仅选中: only the ticked apps do.
// 排除选中: everything but the ticked apps does. The system VPN filters by
// package name (addAllowedApplication / addDisallowedApplication); a change
// takes effect the next time the tunnel is raised.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

class _AppInfo {
  final String package;
  final String label;
  final String icon;
  const _AppInfo(this.package, this.label, this.icon);
}

// 「自动选择」内置的常见需走隧道应用（精确包名）。只勾选已安装的；
// 不用 com.google.android.* 前缀通配，免得误勾 Gboard 等不需要代理的。
const _commonProxyApps = <String>{
  // Google 系
  'com.android.vending', // Play 商店
  'com.android.chrome',
  'com.google.android.youtube',
  'com.google.android.apps.youtube.music',
  'com.google.android.gm', // Gmail
  'com.google.android.apps.maps',
  'com.google.android.apps.docs', // Drive
  'com.google.android.apps.photos',
  'com.google.android.apps.translate',
  'com.google.android.apps.bard', // Gemini
  'com.google.android.googlequicksearchbox',
  'com.google.android.calendar',
  'com.google.android.keep',
  'com.google.android.apps.authenticator2',
  'com.google.android.apps.walletnfcrel',
  'com.google.android.apps.magazines', // News
  'com.google.android.play.games',
  // 社交 / 通讯
  'org.telegram.messenger',
  'com.whatsapp',
  'org.thoughtcrime.securesms', // Signal
  'com.twitter.android', // X
  'com.instagram.android',
  'com.instagram.barcelona', // Threads
  'com.facebook.katana',
  'com.facebook.orca', // Messenger
  'com.discord',
  'com.reddit.frontpage',
  'com.zhiliaoapp.musically', // TikTok
  'com.ss.android.ugc.trill', // TikTok 部分地区版
  'com.pinterest',
  'com.linkedin.android',
  'com.snapchat.android',
  // AI / 开发 / 工具
  'com.openai.chatgpt',
  'com.anthropic.claude',
  'ai.perplexity.app.android',
  'com.microsoft.copilot',
  'com.github.android',
  'org.wikipedia',
  'notion.id',
  'com.Slack',
  'us.zoom.videomeetings',
  'ch.protonmail.android',
  'com.dropbox.android',
  'com.x8bit.bitwarden',
  // 影音 / 购物 / 其他
  'com.netflix.mediaclient',
  'com.spotify.music',
  'tv.twitch.android.app',
  'com.amazon.mShop.android.shopping',
  'com.ebay.mobile',
  'com.paypal.android.p2pmobile',
  'com.transferwise.android', // Wise
  'com.valvesoftware.android.steam.community',
  'com.duolingo',
  'com.medium.reader',
  'com.substack.app',
  'org.mozilla.firefox',
  'com.brave.browser',
  'com.microsoft.emmx', // Edge
};

// 包名前缀匹配（覆盖 Telegram 的 X / Plus 等变体）。
const _commonProxyPrefixes = <String>['org.telegram.'];

// 谷歌系统组件：没有桌面图标、不在应用列表里，自动选择时直接加入
// 选中列表让其流量也走隧道（FCM 推送、Play 下载、同步等）。设备上
// 不存在的包名在连接时会被 VpnService 跳过。已选中的会在列表顶部
// 显示，可手动取消勾选。
const _googleSystemComponents = <String, String>{
  'com.google.android.gms': 'Google Play 服务',
  'com.google.android.gsf': 'Google 服务框架',
  'com.google.android.syncadapters.contacts': 'Google 联系人同步',
  'com.google.android.syncadapters.calendar': 'Google 日历同步',
};

/// Installed apps, loaded once per process and kept resident (same
/// scheme as the dashboard's 应用单独节点 card): re-entering this page
/// seeds from the cache instead of re-running the async enumeration
/// and flashing a spinner / letter placeholders over the icons.
List<_AppInfo>? _appsCache;
Future<List<_AppInfo>>? _appsFuture;

Future<List<_AppInfo>> _loadAppsShared() {
  final cached = _appsCache;
  if (cached != null) return Future.value(cached);
  return _appsFuture ??= _fetchApps().then((list) {
    if (list.isNotEmpty) {
      _appsCache = list;
    } else {
      // Failed/empty enumeration is not cached; next open retries.
      _appsFuture = null;
    }
    return list;
  });
}

Future<List<_AppInfo>> _fetchApps() async {
  try {
    final raw = await YamabikoCore.listApps();
    final list = (jsonDecode(raw) as List)
        .map(
          (e) => _AppInfo(
            (e['package'] ?? '').toString(),
            (e['label'] ?? '').toString(),
            (e['icon'] ?? '').toString(),
          ),
        )
        .where((a) => a.package.isNotEmpty)
        .toList();
    // 同一包多个启动入口会重复出现，按包名去重保留第一个。
    final seen = <String>{};
    list.retainWhere((a) => seen.add(a.package));
    return list;
  } catch (_) {
    return [];
  }
}

class PerAppPage extends StatefulWidget {
  const PerAppPage({super.key});

  @override
  State<PerAppPage> createState() => _PerAppPageState();
}

class _PerAppPageState extends State<PerAppPage> {
  List<_AppInfo> _apps = _appsCache ?? [];
  bool _loading = _appsCache == null;
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (_appsCache != null) return; // warm cache, already seeded
    _loadAppsShared().then((list) {
      if (!mounted) return;
      setState(() {
        _apps = list;
        _loading = false;
      });
    });
  }

  void _toggle(_AppInfo app) {
    final s = AppState.instance;
    // Priority 0: an app pinned to its own node always enters the TUN,
    // so its tick here is not the user's to flip. Unpin it on the
    // dashboard first. (AppState.setPerApp enforces this too.)
    final pinnedNode = s.perAppNode[app.package];
    if (pinnedNode != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '「${app.label}」已指定走「$pinnedNode」节点，优先走隧道；'
            '在首页取消指定后才能改分应用名单',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    final next = List<String>.from(s.perApp);
    if (next.contains(app.package)) {
      next.remove(app.package);
    } else {
      next.add(app.package);
    }
    s.setPerApp(next);
  }

  // 自动选择常见需走隧道的应用（含谷歌系统组件）：已安装 ∩ 内置清单，
  // 与现有选中取并集，不覆盖用户已选。语义是「让这些应用走隧道」，
  // 只对 allow 模式成立；off 时先切到 allow，block 时按钮禁用。
  void _autoSelect() {
    final s = AppState.instance;
    if (s.perAppMode == 'block') return;
    if (s.perAppMode == 'off') s.setPerAppMode('allow');
    final merged = List<String>.from(s.perApp);
    var added = 0;
    void add(String pkg) {
      if (!merged.contains(pkg)) {
        merged.add(pkg);
        added++;
      }
    }

    for (final a in _apps) {
      if (_commonProxyApps.contains(a.package) ||
          _commonProxyPrefixes.any((p) => a.package.startsWith(p))) {
        add(a.package);
      }
    }
    for (final pkg in _googleSystemComponents.keys) {
      add(pkg);
    }
    s.setPerApp(merged);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added > 0 ? '已添加 $added 个常见应用（含谷歌组件）' : '常见应用都已选中',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final q = _query.trim().toLowerCase();
        bool matches(String label, String package) =>
            q.isEmpty ||
            label.toLowerCase().contains(q) ||
            package.toLowerCase().contains(q);
        final visible = _apps
            .where((a) => matches(a.label, a.package))
            .toList();
        // 已选中的谷歌系统组件不在 _apps 里，单独列在顶部可取消勾选。
        final systemRows = _googleSystemComponents.entries
            .where(
              (e) =>
                  s.perApp.contains(e.key) &&
                  !_apps.any((a) => a.package == e.key) &&
                  matches(e.value, e.key),
            )
            .map((e) => _AppInfo(e.key, e.value, ''))
            .toList();
        final rows = [...systemRows, ...visible];
        final on = s.perAppMode != 'off';
        return Scaffold(
          appBar: AppBar(
            title: const Text('分应用代理'),
            actions: [
              TextButton(
                // block 模式下勾选意味着绕开隧道，与自动选择意图相反，禁用。
                onPressed: (_loading || s.perAppMode == 'block')
                    ? null
                    : _autoSelect,
                child: const Text('自动选择'),
              ),
              // Pinned apps survive 清空 (priority 0), so only offer it
              // when something else is ticked.
              if (s.perApp.any((p) => !s.perAppNode.containsKey(p)))
                TextButton(
                  onPressed: () => s.setPerApp(const []),
                  child: const Text('清空'),
                ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: SegmentedControl<String>(
                  values: const ['off', 'allow', 'block'],
                  labels: const ['不启用', '仅选中', '排除选中'],
                  value: s.perAppMode,
                  onChanged: s.setPerAppMode,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
                child: Text(
                  !on
                      ? '不启用时全部应用走隧道（应用自身除外）。'
                      : s.perApp.isEmpty
                      ? '勾选要${s.perAppMode == 'allow' ? '走隧道' : '绕开隧道'}的应用。'
                      : s.perAppMode == 'allow'
                      ? '只让 ${s.perApp.length} 个应用走隧道，其余直连。'
                      : '${s.perApp.length} 个应用不走隧道，其余全部走隧道。'
                            '「自动选择」只适用于仅选中模式。',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              ),
              if (s.perAppNode.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
                  child: Text(
                    '带节点胶囊的应用已指定单独节点（0 优先级，高于本页名单），'
                    '始终走隧道，名单会自动保持。',
                    style: TextStyle(
                      fontSize: 12,
                      // Palette accent (blue by default), despite the name.
                      color: YamabikoColors.accent,
                    ),
                  ),
                ),
              if (s.isConnected)
                const Padding(
                  padding: EdgeInsets.fromLTRB(22, 6, 22, 0),
                  child: Text(
                    '本页名单 / 模式改动在重新连接后生效；'
                    '首页的应用单独节点改动会热更新，不用手动重连。',
                    style: TextStyle(
                      fontSize: 12,
                      color: YamabikoColors.orange,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: '搜索应用',
                    hintStyle: TextStyle(
                      color: YamabikoColors.muted(context),
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      size: 20,
                      color: YamabikoColors.muted(context),
                    ),
                    isDense: true,
                    filled: true,
                    fillColor:
                        Theme.of(context).brightness == Brightness.dark
                        ? YamabikoColors.cardDark
                        : YamabikoColors.field,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(
                        color: YamabikoColors.muted(
                          context,
                        ).withValues(alpha: 0.25),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(
                        color: YamabikoColors.muted(
                          context,
                        ).withValues(alpha: 0.25),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(
                        color: YamabikoColors.accent.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : rows.isEmpty
                    ? Center(
                        child: Text(
                          '没有匹配的应用',
                          style: TextStyle(
                            color: YamabikoColors.muted(context),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.only(
                          bottom: MediaQuery.paddingOf(context).bottom + 24,
                        ),
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final a = rows[i];
                          final checked = s.perApp.contains(a.package);
                          return _AppRow(
                            app: a,
                            checked: checked,
                            enabled: on,
                            pinnedNode: s.perAppNode[a.package],
                            onTap: on ? () => _toggle(a) : null,
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AppRow extends StatelessWidget {
  final _AppInfo app;
  final bool checked;
  final bool enabled;
  final String? pinnedNode; // 指定单独节点 (priority 0), when pinned
  final VoidCallback? onTap;
  const _AppRow({
    required this.app,
    required this.checked,
    required this.enabled,
    this.pinnedNode,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          child: Row(
            children: [
              _icon(context, dark),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.label,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      app.package,
                      style: TextStyle(
                        fontSize: 11,
                        color: YamabikoColors.muted(context),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (pinnedNode != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      // Palette accent (blue by default), despite the name.
                      color: YamabikoColors.accent.withValues(
                        alpha: dark ? 0.22 : 0.13,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      pinnedNode!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: YamabikoColors.accent,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Icon(
                checked ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 22,
                color: checked
                    ? YamabikoColors.accent
                    : YamabikoColors.muted(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _icon(BuildContext context, bool dark) {
    // Letter placeholder only when there is no icon file (or it fails
    // to load), never while the real icon is on its way.
    Widget letterTile() {
      final letter = app.label.isEmpty ? '?' : app.label.substring(0, 1);
      return Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          letter,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      );
    }

    if (app.icon.isEmpty) return letterTile();
    // No existsSync in build; a missing file falls back through
    // errorBuilder. cacheWidth pins the decode to the displayed size
    // so recycled rows reuse the ImageCache entry, and
    // gaplessPlayback keeps the old frame up — no placeholder flash.
    final px = (36 * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Image.file(
        File(app.icon),
        width: 36,
        height: 36,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: px,
        cacheHeight: px,
        errorBuilder: (context, error, stackTrace) => letterTile(),
      ),
    );
  }
}

// Yamabiko Android client — 应用单独节点 (per-app pinned node), dashboard.
//
// 指定某个应用走单独一条隧道: the app is pinned to one saved node while
// everything else follows the default lane. The core runs one app-<node>
// lane per distinct node (apps sharing a node share the session), so the
// cost is in distinct nodes, not in pinned apps. Lives on the dashboard,
// not in 分应用代理: that page only decides which apps enter the tunnel.
// LAN addresses always go direct and are not affected by a pin.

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

/// Loads installed apps the same way 分应用代理 does (package/label/icon,
/// de-duplicated by package).
Future<List<_AppInfo>> _loadApps() async {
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
    final seen = <String>{};
    list.retainWhere((a) => seen.add(a.package));
    return list;
  } catch (_) {
    return [];
  }
}

class AppNodeCard extends StatefulWidget {
  const AppNodeCard({super.key});

  @override
  State<AppNodeCard> createState() => _AppNodeCardState();
}

class _AppNodeCardState extends State<AppNodeCard> {
  // package → app, for labels/icons of pinned rows; loaded once.
  Map<String, _AppInfo> _apps = {};

  @override
  void initState() {
    super.initState();
    _loadApps().then((list) {
      if (!mounted) return;
      setState(() => _apps = {for (final a in list) a.package: a});
    });
  }

  // 添加: pick an app first, then the node it goes by. Picking a node
  // pins it (setPerAppNode also ticks the app in allow mode, so its
  // traffic actually enters the tunnel).
  Future<void> _add() async {
    final app = await Navigator.push<_AppInfo>(
      context,
      MaterialPageRoute(builder: (_) => const _PickAppPage()),
    );
    if (app == null || !mounted) return;
    final node = await _pickNode(app);
    if (node == null || !mounted) return;
    AppState.instance.setPerAppNode(app.package, node);
  }

  // Change the node of an already pinned app (tap its row). 「取消指定」
  // returns it to the default lane; deleting from the card does the same.
  Future<void> _change(_AppInfo app) async {
    final s = AppState.instance;
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('${app.label} 走哪个节点'),
              subtitle: const Text('内网地址始终直连，不受此设置影响'),
            ),
            for (final n in s.nodes)
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(n.name),
                trailing: s.perAppNode[app.package] == n.name
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, n.name),
              ),
            ListTile(
              leading: const Icon(Icons.alt_route),
              title: const Text('取消指定（走默认节点）'),
              onTap: () => Navigator.pop(context, ''),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    s.setPerAppNode(app.package, picked.isEmpty ? null : picked);
  }

  Future<String?> _pickNode(_AppInfo app) {
    final s = AppState.instance;
    return showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('${app.label} 走哪个节点'),
              subtitle: const Text('内网地址始终直连，不受此设置影响'),
            ),
            if (s.nodes.isEmpty)
              const ListTile(title: Text('尚未添加节点，先到「代理」页添加')),
            for (final n in s.nodes)
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(n.name),
                trailing: s.perAppNode[app.package] == n.name
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, n.name),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.instance;
    final pinned = s.perAppNode.entries.toList()
      ..sort((a, b) => (_apps[a.key]?.label ?? a.key).compareTo(
        _apps[b.key]?.label ?? b.key,
      ));
    final distinctNodes = s.perAppNode.values.toSet().length;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header after the dashboard cards (分流策略): bold title left,
          // small action right, no leading icon.
          Row(
            children: [
              const Text(
                '应用单独节点',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _add,
                style: TextButton.styleFrom(
                  foregroundColor: YamabikoColors.green,
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('添加'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '指定应用走单独一条隧道，其余跟随默认节点。内网地址始终直连。',
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: YamabikoColors.muted(context),
            ),
          ),
          if (pinned.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '还没有指定的应用。点「添加」选一个应用，再选它走的节点，'
                '比如让 Edge 走香港、其余走默认。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: YamabikoColors.muted(context),
                ),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            for (final e in pinned)
              _PinnedRow(
                app: _apps[e.key] ?? _AppInfo(e.key, e.key, ''),
                node: e.value,
                onTap: () =>
                    _change(_apps[e.key] ?? _AppInfo(e.key, e.key, '')),
                onDelete: () => s.setPerAppNode(e.key, null),
              ),
          ],
          if (distinctNodes > 5)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '已指定 $distinctNodes 个不同节点，并发隧道较多，可能费电。',
                style: const TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.orange,
                ),
              ),
            ),
          if (s.isConnected && pinned.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '改动在重新连接后生效。',
                style: TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PinnedRow extends StatelessWidget {
  final _AppInfo app;
  final String node;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const _PinnedRow({
    required this.app,
    required this.node,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            _icon(dark),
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
                      fontSize: 12,
                      color: YamabikoColors.muted(context),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            // Node pill after the status card's feature tags (QUIC 伪装):
            // soft accent fill, accent text, fully round.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: YamabikoColors.green.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                node,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: YamabikoColors.green,
                ),
              ),
            ),
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.close, size: 20),
              tooltip: '取消指定',
              color: YamabikoColors.muted(context),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            ),
          ],
        ),
      ),
    );
  }

  Widget _icon(bool dark) {
    if (app.icon.isNotEmpty) {
      final f = File(app.icon);
      if (f.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(f, width: 36, height: 36, fit: BoxFit.cover),
        );
      }
    }
    final letter = app.label.isEmpty ? '?' : app.label.substring(0, 1);
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        letter,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// 选应用: installed apps with search, same enumeration as 分应用代理.
/// Already pinned apps show their node and can be re-picked.
class _PickAppPage extends StatefulWidget {
  const _PickAppPage();

  @override
  State<_PickAppPage> createState() => _PickAppPageState();
}

class _PickAppPageState extends State<_PickAppPage> {
  List<_AppInfo> _apps = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadApps().then((list) {
      if (!mounted) return;
      setState(() {
        _apps = list;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppState.instance;
    final q = _query.trim().toLowerCase();
    final visible = _apps
        .where(
          (a) =>
              q.isEmpty ||
              a.label.toLowerCase().contains(q) ||
              a.package.toLowerCase().contains(q),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('选应用')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: '搜索应用',
                prefixIcon: Icon(Icons.search, size: 20),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                ? Center(
                    child: Text(
                      '没有匹配的应用',
                      style: TextStyle(color: YamabikoColors.muted(context)),
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom + 24,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final a = visible[i];
                      final node = s.perAppNode[a.package];
                      return ListTile(
                        title: Text(a.label),
                        subtitle: Text(a.package),
                        trailing: node == null
                            ? null
                            : Text(
                                node,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: YamabikoColors.green,
                                ),
                              ),
                        onTap: () => Navigator.pop(context, a),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

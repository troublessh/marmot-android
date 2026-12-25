// Yamabiko Android client — the 节点 (nodes) page.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../geo.dart';
import '../theme.dart';
import '../widgets.dart';
import 'import_page.dart';
import 'node_edit_page.dart';
import 'subscription_page.dart';

class NodesPage extends StatefulWidget {
  const NodesPage({super.key});

  @override
  State<NodesPage> createState() => _NodesPageState();
}

class _NodesPageState extends State<NodesPage> {
  String _query = '';
  bool _seen = false;

  // 直连 / 中继 tabs: 0 = direct nodes, 1 = relay-chain nodes (via set).
  // Opens on 直连, unless the selected node is a relay node.
  int _tab = 0;
  bool _tabChosen = false;

  // Probe every node's latency each time the tab comes on screen: the shell
  // turns TickerMode off for hidden tabs, so this fires again on the next
  // visit and the numbers stay fresh.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.of(context);
    if (active && !_seen) {
      _seen = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppState.instance.probeLatencies(),
      );
    } else if (!active) {
      _seen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final q = _query.trim().toLowerCase();
        if (!_tabChosen) {
          _tabChosen = true;
          if ((s.activeNode?.via ?? '').isNotEmpty) _tab = 1;
        }
        final shown = <int>[
          for (var i = 0; i < s.nodes.length; i++)
            if ((s.nodes[i].via.isNotEmpty) == (_tab == 1) &&
                (q.isEmpty ||
                    s.nodes[i].name.toLowerCase().contains(q) ||
                    s.nodes[i].server.toLowerCase().contains(q)))
              i,
        ];
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: '代理',
                trailing: PopupMenuButton<String>(
                  icon: Icon(Icons.add, color: YamabikoColors.green, size: 26),
                  tooltip: '',
                  onSelected: (v) {
                    if (v == 'import') {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ImportNodePage(),
                        ),
                      );
                    } else if (v == 'sub') {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SubscriptionPage(),
                        ),
                      );
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NodeEditPage(),
                        ),
                      );
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'import',
                      child: Text('导入 tsubasa:// 链接'),
                    ),
                    PopupMenuItem(value: 'sub', child: Text('订阅链接…')),
                    PopupMenuItem(value: 'manual', child: Text('手动添加节点')),
                  ],
                ),
              ),
              if (s.nodes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      hintText: '搜索节点',
                      prefixIcon: Icon(Icons.search, size: 20),
                      isDense: true,
                    ),
                  ),
                ),
              if (s.nodes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: _NodeTabs(
                    tab: _tab,
                    onChanged: (v) => setState(() => _tab = v),
                  ),
                ),
              Expanded(
                child: s.nodes.isEmpty
                    ? const _EmptyNodes()
                    : RefreshIndicator(
                        onRefresh: () => AppState.instance.probeLatencies(),
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.only(
                            bottom: MediaQuery.paddingOf(context).bottom + 104,
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(22, 4, 22, 6),
                              child: Text(
                                q.isEmpty
                                    ? '${_tab == 1 ? '中继' : '直连'}节点（${shown.length}）'
                                    : '${_tab == 1 ? '中继' : '直连'}节点 · 匹配 ${shown.length}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                            if (shown.isEmpty)
                              Padding(
                                padding: EdgeInsets.fromLTRB(22, 16, 22, 0),
                                child: Text(
                                  q.isEmpty
                                      ? (_tab == 1 ? '暂无中继节点' : '暂无直连节点')
                                      : '没有匹配的节点',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: YamabikoColors.muted(context),
                                  ),
                                ),
                              )
                            else
                              AppCard(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Column(
                                  children: [
                                    for (var k = 0; k < shown.length; k++) ...[
                                      if (k > 0)
                                        const Divider(
                                          height: 1,
                                          indent: 16,
                                          endIndent: 16,
                                        ),
                                      _NodeRow(s: s, index: shown[k]),
                                    ],
                                  ],
                                ),
                              ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(22, 12, 22, 0),
                              child: Text(
                                '轻点选择节点，左滑可删除（已连接或被应用指定的节点需先断开 / 取消指定），'
                                '或点击操作按钮复制分享链接与编辑参数。',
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
            ],
          ),
        );
      },
    );
  }
}

class _EmptyNodes extends StatelessWidget {
  const _EmptyNodes();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.dns_outlined,
            size: 44,
            color: YamabikoColors.muted(context),
          ),
          SizedBox(height: 12),
          Text(
            '尚未添加节点',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 6),
          Text(
            '导入链接或手动添加',
            style: TextStyle(color: YamabikoColors.muted(context)),
          ),
        ],
      ),
    );
  }
}

/// Why a node cannot be deleted yet, as a dialog. Deletion is blocked
/// (not silently rerouted) for the connected default node and for nodes
/// apps are pinned to; AppState.removeNode checks again on its side.
void _showRemovalBlocked(BuildContext context, String reason) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('不能删除这个节点'),
      content: Text(reason),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(
            '知道了',
            // Palette accent (blue by default), despite the name.
            style: TextStyle(color: YamabikoColors.green),
          ),
        ),
      ],
    ),
  );
}

class _NodeRow extends StatelessWidget {
  final AppState s;
  final int index;
  const _NodeRow({required this.s, required this.index});

  @override
  Widget build(BuildContext context) {
    final n = s.nodes[index];
    final active = index == s.activeIndex;
    final pinnedCount = s.perAppNode.values.where((v) => v == n.name).length;
    final connectedHere =
        active &&
        (s.conn == ConnState.connected || s.conn == ConnState.starting);
    final tag = n.look.isNotEmpty
        ? 'Chrome'
        : (n.obfsPrefix == 'tls' ? 'TLS' : 'QUIC');
    final relay = n.via.isNotEmpty;
    final flag = nodeFlag(relay ? _relayExitName(n.name) : n.name);
    final latency = s.latency[n.server];
    return Dismissible(
      key: ValueKey('node-$index-${n.server}-${n.name}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: YamabikoColors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        // The list may have changed under this row; only delete the
        // node this row still shows.
        if (index >= s.nodes.length || s.nodes[index].name != n.name) {
          return false;
        }
        final blocked = s.nodeRemovalBlockReason(index);
        if (blocked != null) {
          _showRemovalBlocked(context, blocked);
          return false;
        }
        return true;
      },
      onDismissed: (_) async {
        // Checked again in AppState; a block here (state changed during
        // the swipe) is reported instead of deleting.
        final reason = await s.removeNode(index);
        if (reason.isNotEmpty && context.mounted) {
          _showRemovalBlocked(context, reason);
        }
      },
      child: InkWell(
        onTap: () => s.setActive(index),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  active ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 20,
                  color: active
                      ? YamabikoColors.green
                      : YamabikoColors.muted(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Name gets the full width and may wrap — never
                    // truncated; latency sits at the right of the same
                    // line as a badge so it is always fully visible.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            '$flag ${n.name}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                            softWrap: true,
                          ),
                        ),
                        if (s.latency.containsKey(n.server)) ...[
                          const SizedBox(width: 8),
                          _LatencyChip(ms: latency),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    // Second line: relay chain route, or the address
                    // (may ellipsize; least important text here).
                    Text(
                      relay
                          ? _relaySubtitle(n.name, n.server)
                          : _displayServer(n.server),
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: relay ? null : 'monospace',
                        color: YamabikoColors.muted(context),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (relay) const _LookTag('中继链'),
                        _LookTag(tag),
                        if (n.paths > 1) _LookTag('${n.paths}路'),
                        if (n.hop.isNotEmpty) _LookTag('端口 ${n.hop}'),
                        if (connectedHere) const _LookTag('已连接'),
                        if (pinnedCount > 0)
                          _LookTag('应用指定 ×$pinnedCount'),
                      ],
                    ),
                  ],
                ),
              ),
              // Compact actions: 36px touch targets instead of the
              // default 48, giving the name/address room to breathe.
              IconButton(
                tooltip: '复制节点链接',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: Icon(
                  Icons.copy,
                  size: 18,
                  color: YamabikoColors.muted(context),
                ),
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: n.toLink())),
              ),
              IconButton(
                tooltip: '编辑参数',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: Icon(
                  Icons.tune,
                  size: 18,
                  color: YamabikoColors.muted(context),
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NodeEditPage(index: index, existing: n),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Server address for display only: IPv6 literals lose their brackets
/// ([2605:...]:46566 -> 2605:... · 46566) so the row reads cleaner.
/// Storage, links and probing keep the original bracketed form.
String _displayServer(String server) {
  final m = RegExp(r'^\[(.+)\]:(\d+)$').firstMatch(server);
  if (m != null) return '${m.group(1)} · ${m.group(2)}';
  return server.replaceAll('[', '').replaceAll(']', '');
}

/// The look tag (Chrome/TLS/QUIC), shrunk to sit on the address line
/// without crowding the node name.
class _LookTag extends StatelessWidget {
  final String tag;
  const _LookTag(this.tag);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: YamabikoColors.greenSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        tag,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: YamabikoColors.green,
        ),
      ),
    );
  }
}

/// The round trip to a node, from [AppState.latency]: green under 120 ms,
/// orange under 300, red beyond. A pill badge so the number stays fully
/// visible at the right of the name line.
class _LatencyChip extends StatelessWidget {
  final int? ms;
  const _LatencyChip({required this.ms});

  @override
  Widget build(BuildContext context) {
    final ms = this.ms;
    final color = ms == null
        ? YamabikoColors.muted(context)
        : (ms < 120
              ? YamabikoColors.green
              : (ms < 300 ? YamabikoColors.orange : YamabikoColors.red));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        ms == null ? '超时' : '$ms ms',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// The 直连 / 中继 segmented tabs above the node list, in the app's
/// accent (deep blue by default).
class _NodeTabs extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onChanged;
  const _NodeTabs({required this.tab, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget seg(int v, String label) {
      final on = tab == v;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(v),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: on ? YamabikoColors.green : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: on
                    ? Colors.white
                    : YamabikoColors.muted(context),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: dark ? YamabikoColors.cardDark : YamabikoColors.field,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: YamabikoColors.muted(context).withValues(alpha: 0.25),
        ),
      ),
      child: Row(children: [seg(0, '直连'), seg(1, '中继')]),
    );
  }
}

/// Splits a relay node name at its via marker: "xhosts-UK-via-HK" is
/// exit "xhosts-UK" through relay "HK". Null when the name carries no
/// via marker to read the route from.
(String, String)? _relayParts(String name) {
  final m = RegExp(
    r'^(.*?)[-_ ]via[-_ ](.+)$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  if (m == null) return null;
  return (m.group(1)!, m.group(2)!);
}

/// The exit half of a relay name (for its flag), or the whole name.
String _relayExitName(String name) => _relayParts(name)?.$1 ?? name;

/// 「🇭🇰 香港中继 → 🇬🇧 英国出口」 from the name; when the route does
/// not read out of the name, the relay address stands in.
String _relaySubtitle(String name, String server) {
  final parts = _relayParts(name);
  if (parts != null) {
    final relay = nodeCountryLabel(parts.$2);
    final exit = nodeCountryLabel(parts.$1);
    if (relay != null && exit != null) return '$relay中继 → $exit出口';
  }
  return '中继 ${_displayServer(server)}';
}

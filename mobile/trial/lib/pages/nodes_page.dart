// Yamabiko Android client — the 节点 (nodes) page.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../geo.dart';
import '../models.dart';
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
              const PageHeader(title: '节点'),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: _HeaderButton(
                        icon: Icons.link,
                        label: '导入链接',
                        filled: true,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ImportNodePage(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _HeaderButton(
                        icon: Icons.add,
                        label: '手动添加',
                        filled: false,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const NodeEditPage(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Subscription import keeps its own small entry so the
                    // two main actions stay as designed.
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SubscriptionPage(),
                        ),
                      ),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: YamabikoColors.muted(
                              context,
                            ).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(
                          Icons.rss_feed,
                          size: 20,
                          color: YamabikoColors.green,
                        ),
                      ),
                    ),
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
                    directCount: s.nodes.where((n) => n.via.isEmpty).length,
                    relayCount: s.nodes.where((n) => n.via.isNotEmpty).length,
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
                                '轻点选择节点，点 ⋯ 复制链接、编辑或删除，左滑也可删除'
                                '（已连接或被应用指定的节点需先断开 / 取消指定）。',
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

/// Pill action under the 节点 title: filled accent for 导入链接,
/// outlined accent text for 手动添加.
class _HeaderButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback onTap;
  const _HeaderButton({
    required this.icon,
    required this.label,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = filled ? Colors.white : YamabikoColors.green;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: filled ? YamabikoColors.green : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: filled
              ? null
              : Border.all(
                  color: YamabikoColors.muted(
                    context,
                  ).withValues(alpha: 0.35),
                ),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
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
    final relay = n.via.isNotEmpty;
    final flag = nodeFlag(relay ? _relayExitName(n.name) : n.name);
    final latency = s.latency[n.server];
    final probed = s.latency.containsKey(n.server);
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
          padding: const EdgeInsets.fromLTRB(14, 10, 2, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // First line, top-aligned: select circle, flag, name
              // (one line, ellipsised), pinned capsule, latency, menu.
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    active
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: active
                        ? YamabikoColors.green
                        : YamabikoColors.muted(context),
                  ),
                  const SizedBox(width: 10),
                  Text(flag, style: const TextStyle(fontSize: 17)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      n.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (pinnedCount > 0) ...[
                    const SizedBox(width: 6),
                    _PinnedTag(pinnedCount),
                  ],
                  const SizedBox(width: 8),
                  _LatencyText(ms: latency, probed: probed),
                  PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_horiz,
                      size: 20,
                      color: YamabikoColors.muted(context),
                    ),
                    tooltip: '',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    onSelected: (v) async {
                      if (v == 'copy') {
                        await Clipboard.setData(
                          ClipboardData(text: n.toLink()),
                        );
                      } else if (v == 'edit') {
                        if (!context.mounted) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                NodeEditPage(index: index, existing: n),
                          ),
                        );
                      } else if (v == 'delete') {
                        if (index >= s.nodes.length ||
                            s.nodes[index].name != n.name) {
                          return;
                        }
                        final blocked = s.nodeRemovalBlockReason(index);
                        if (blocked != null) {
                          if (context.mounted) {
                            _showRemovalBlocked(context, blocked);
                          }
                          return;
                        }
                        if (!context.mounted) return;
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('删除这个节点？'),
                            content: Text(n.name),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                child: const Text('取消'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(true),
                                child: Text(
                                  '删除',
                                  style: TextStyle(
                                    color: YamabikoColors.red,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        final reason = await s.removeNode(index);
                        if (reason.isNotEmpty && context.mounted) {
                          _showRemovalBlocked(context, reason);
                        }
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'copy', child: Text('复制链接')),
                      PopupMenuItem(value: 'edit', child: Text('编辑')),
                      PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
                ],
              ),
              // Subtitle, indented under the name: the address for a
              // direct node; for a relay node two lines, relay node
              // above exit node, no labels or arrows.
              Padding(
                padding: const EdgeInsets.only(left: 62, top: 3),
                child: relay
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SubtitleLine(_relayLine(s, n)),
                          const SizedBox(height: 2),
                          _SubtitleLine(_exitLine(s, n)),
                        ],
                      )
                    : _SubtitleLine(_displayServer(n.server), mono: true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubtitleLine extends StatelessWidget {
  final String text;
  final bool mono;
  const _SubtitleLine(this.text, {this.mono = false});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontFamily: mono ? 'monospace' : null,
        color: YamabikoColors.muted(context),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// 「指定 ×N」 — how many apps are pinned to this node.
class _PinnedTag extends StatelessWidget {
  final int count;
  const _PinnedTag(this.count);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: YamabikoColors.greenSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '指定 ×$count',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: YamabikoColors.green,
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

/// The round trip to a node, from [AppState.latency]: green under
/// 120 ms, orange under 300, red beyond; — before the first probe,
/// 超时 when probed and silent. Plain coloured text, top-aligned
/// with the name line.
class _LatencyText extends StatelessWidget {
  final int? ms;
  final bool probed;
  const _LatencyText({required this.ms, required this.probed});

  @override
  Widget build(BuildContext context) {
    final ms = this.ms;
    final color = !probed || ms == null
        ? YamabikoColors.muted(context)
        : (ms < 120
              ? YamabikoColors.green
              : (ms < 300 ? YamabikoColors.orange : YamabikoColors.red));
    return Text(
      !probed ? '—' : (ms == null ? '超时' : '${ms}ms'),
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color),
    );
  }
}

/// The 直连 / 中继 segmented tabs above the node list, in the app's
/// accent (deep blue by default).
class _NodeTabs extends StatelessWidget {
  final int tab;
  final int directCount;
  final int relayCount;
  final ValueChanged<int> onChanged;
  const _NodeTabs({
    required this.tab,
    required this.directCount,
    required this.relayCount,
    required this.onChanged,
  });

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
      child: Row(
        children: [seg(0, '直连 ($directCount)'), seg(1, '中继 ($relayCount)')],
      ),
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

/// The host part of a host:port server (IPv6 brackets kept).
String _hostOf(String server) {
  final i = server.lastIndexOf(':');
  return i <= 0 ? server : server.substring(0, i);
}

/// Upper subtitle line of a relay row: the relay node, matched to a
/// saved direct node by host (the relay listens on another port of
/// the same host); flag + that node's name, else flag + address.
String _relayLine(AppState s, NodeConfig n) {
  final host = _hostOf(n.server).toLowerCase();
  for (final m in s.nodes) {
    if (m.via.isEmpty && _hostOf(m.server).toLowerCase() == host) {
      return '${nodeFlag(m.name)} ${m.name}';
    }
  }
  final parts = _relayParts(n.name);
  final flag = parts == null ? '🌐' : nodeFlag(parts.$2);
  return '$flag ${_displayServer(n.server)}';
}

/// Lower subtitle line of a relay row: the exit node, matched to a
/// saved direct node by the exit half of the relay name; flag + that
/// node's name, else flag + the exit half itself.
String _exitLine(AppState s, NodeConfig n) {
  final exit = _relayExitName(n.name);
  for (final m in s.nodes) {
    if (m.via.isEmpty && m.name == exit) {
      return '${nodeFlag(m.name)} ${m.name}';
    }
  }
  return '${nodeFlag(exit)} $exit';
}

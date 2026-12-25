// Yamabiko Android client — the 节点 (nodes) page.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../geo.dart';
import '../models.dart';
import '../relay_match.dart';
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
                padding: const EdgeInsets.fromLTRB(
                  16,
                  kPageHeaderContentGap,
                  16,
                  10,
                ),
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
                    decoration: InputDecoration(
                      hintText: '搜索节点',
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
                      // Same capsule track as the 直连 / 中继 tabs below:
                      // card tone in dark, field tone in light, muted rim.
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
                          color: YamabikoColors.green.withValues(alpha: 0.7),
                        ),
                      ),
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
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                                child: Column(
                                  children: [
                                    for (final i in shown)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 10,
                                        ),
                                        child: _NodeRow(s: s, index: i),
                                      ),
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
    final flag = nodeFlag(relay ? relayExitName(n.name) : n.name);
    final latency = s.latencyOf(n);
    return Dismissible(
      key: ValueKey('node-$index-${n.server}-${n.name}'),
      direction: DismissDirection.endToStart,
      background: Container(
        decoration: BoxDecoration(
          color: YamabikoColors.red,
          borderRadius: BorderRadius.circular(18),
        ),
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
      // Each node is its own card; the selected one gets a green
      // frame instead of a radio circle. Tapping the card selects it.
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? YamabikoColors.cardDark
              : YamabikoColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active
                ? const Color(0xFF35D07F)
                : YamabikoColors.muted(context).withValues(alpha: 0.25),
            width: active ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: () => s.setActive(index),
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(flag, style: const TextStyle(fontSize: 17)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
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
                        ],
                      ),
                      const SizedBox(height: 2),
                      if (relay) ...[
                        _SubtitleLine(relaySubtitleLine(s.nodes, n)),
                        const SizedBox(height: 2),
                        _SubtitleLine(exitSubtitleLine(s.nodes, n)),
                      ] else
                        _SubtitleLine(
                          abbreviatedServer(n.server),
                          mono: true,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _LatencyText(reading: latency),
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
                    // Surface/radius/rim come from popupMenuTheme; the
                    // destructive entry is red, the rest inherit the
                    // theme text style.
                    offset: const Offset(0, 6),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'copy',
                        height: 44,
                        padding: EdgeInsets.symmetric(horizontal: 18),
                        child: Text('复制链接'),
                      ),
                      PopupMenuItem(
                        value: 'edit',
                        height: 44,
                        padding: EdgeInsets.symmetric(horizontal: 18),
                        child: Text('编辑'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        height: 44,
                        padding: EdgeInsets.symmetric(horizontal: 18),
                        child: Text(
                          '删除',
                          style: TextStyle(color: YamabikoColors.red),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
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
        color: YamabikoColors.green.withValues(alpha: 0.16),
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

/// The round trip to a node, from [AppState.latencyOf]: green under
/// 120 ms, orange under 300, red beyond; — before the first probe,
/// 超时 when probed and silent. A relay node's probe only reaches its
/// first relay, so it is labelled 中转 and left muted — colouring it
/// green would rank it against direct exits it never measured. The
/// connected relay node instead shows the tunnel's end-to-end RTT,
/// labelled 出口. Same-colour translucent capsule, top-aligned
/// with the name line.
class _LatencyText extends StatelessWidget {
  final LatencyReading reading;
  const _LatencyText({required this.reading});

  @override
  Widget build(BuildContext context) {
    final ms = reading.ms;
    final hop = reading.kind == LatencyKind.relayHop;
    final color = !reading.probed || ms == null || hop
        ? YamabikoColors.muted(context)
        : (ms < 120
              ? const Color(0xFF35D07F)
              : (ms < 300 ? YamabikoColors.orange : YamabikoColors.red));
    final String text;
    if (!reading.probed) {
      text = '—';
    } else if (ms == null) {
      text = hop ? '中转超时' : '超时';
    } else {
      text = switch (reading.kind) {
        LatencyKind.direct => '${ms}ms',
        LatencyKind.relayHop => '中转 ${ms}ms',
        LatencyKind.endToEnd => '出口 ${ms}ms',
      };
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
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

// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// 「节点 → 组网」视图：涵盖 MVP（本机状态卡、设备列表、粘贴邀请加入、创建网络、
// 邀请设备、离开网络）与二期规划（细粒度端口/地址共享授权、扫码与深链引导）。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:yamabiko_core/yamabiko_core.dart';

import '../app_state.dart';
import '../mesh_models.dart';
import '../theme.dart';
import '../widgets.dart';

class MeshSection extends StatefulWidget {
  final AppState state;
  const MeshSection({super.key, required this.state});

  @override
  State<MeshSection> createState() => _MeshSectionState();
}

class _MeshSectionState extends State<MeshSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.state.refreshMesh();
    });
  }

  void _copyWithToast(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制$label')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final mesh = s.meshState;
    final accent = YamabikoColors.accentFor(context);

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: s.refreshMesh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              MediaQuery.paddingOf(context).bottom + 104,
            ),
            children: [
              if (!s.meshSupported)
                _UnsupportedCoreCard(
                  error: s.meshError,
                  onJoinPreview: () => _openJoinSheet(context, s),
                )
              else if (!mesh.joined)
                _UnjoinedCard(
                  busy: s.meshBusy,
                  error: s.meshError.isNotEmpty ? s.meshError : mesh.error,
                  onJoin: () => _openJoinSheet(context, s),
                  onCreate: () => _openCreateSheet(context, s),
                  onScanHint: () => _openScanHintDialog(context),
                )
              else ...[
                _SelfDeviceCard(
                  mesh: mesh,
                  busy: s.meshBusy,
                  onCopyIp: (ip) => _copyWithToast(ip, '本机内网 IP'),
                  onInvite: () => _openInviteSheet(context, s),
                  onShare: () {
                    final self = mesh.here;
                    if (self != null) {
                      _openShareSheet(context, s, mesh, self);
                    }
                  },
                  onCleanup: () => _openCleanupSheet(context, s, mesh),
                  onRename: () {
                    final self = mesh.here;
                    if (self != null) _openRenameDialog(context, s, self);
                  },
                  onLeave: () => _confirmLeave(context, s),
                ),
                const SizedBox(height: 12),
                _SectionHeader(
                  title: '网络设备',
                  trailing: '${mesh.peers.length} 台',
                  actionLabel: mesh.staleItemCount > 0
                      ? '清除无用 (${mesh.staleItemCount})'
                      : null,
                  onAction: mesh.staleItemCount > 0
                      ? () => _openCleanupSheet(context, s, mesh)
                      : null,
                ),
                const SizedBox(height: 6),
                if (mesh.peers.isEmpty)
                  AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '暂无其他设备。点击右上角「⋯ → 邀请设备」生成票据，让电脑、NAS 或路由器加入。',
                      style: TextStyle(
                        fontSize: 13,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  )
                else
                  AppCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < mesh.peers.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 64, endIndent: 16),
                          _PeerRow(
                            mesh: mesh,
                            peer: mesh.peers[i],
                            onTap: () => _openShareSheet(
                              context,
                              s,
                              mesh,
                              mesh.peers[i],
                            ),
                            onCopyIp: (ip) => _copyWithToast(ip, '设备 IP'),
                            onRemove: mesh.there.contains(mesh.peers[i].id)
                                ? null
                                : () => _confirmRemoveMachine(
                                      context,
                                      s,
                                      mesh.peers[i],
                                    ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (mesh.guests.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _SectionHeader(
                    title: '访客与已共享',
                    trailing: '${mesh.guests.length}',
                  ),
                  const SizedBox(height: 6),
                  AppCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < mesh.guests.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 64, endIndent: 16),
                          _GuestRow(
                            guest: mesh.guests[i],
                            online: mesh.there.contains(mesh.guests[i].id),
                            onRemove: mesh.there.contains(mesh.guests[i].id)
                                ? null
                                : () => _confirmRemoveMachine(
                                      context,
                                      s,
                                      mesh.guests[i],
                                    ),
                            onEditGrants: () {
                              final host = mesh.here;
                              if (host != null) {
                                _openShareSheet(
                                  context,
                                  s,
                                  mesh,
                                  host,
                                  initialGuest: mesh.guests[i],
                                );
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (mesh.shared.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _SectionHeader(
                    title: '他人共享给本机',
                    trailing: '${mesh.shared.length}',
                  ),
                  const SizedBox(height: 6),
                  AppCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < mesh.shared.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 16, endIndent: 16),
                          _SharedNetworkRow(
                            share: mesh.shared[i],
                            onDrop: () => _confirmLeave(
                              context,
                              s,
                              sharedId: mesh.shared[i].id,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (mesh.invitations.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _SectionHeader(
                    title: '待使用邀请',
                    trailing: '${mesh.invitations.length}',
                  ),
                  const SizedBox(height: 6),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        for (final inv in mesh.invitations)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Icon(
                                  inv.guest
                                      ? Icons.share_outlined
                                      : Icons.mail_outline_rounded,
                                  size: 18,
                                  color: accent,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    inv.guest
                                        ? '访客共享 · ${inv.only.map((g) => grantWords(g.what)).join(' / ')}'
                                        : '成员邀请 · ${inv.can.isEmpty ? '普通设备' : inv.can.join(', ')}',
                                    style: const TextStyle(fontSize: 13),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (inv.until != null)
                                  Text(
                                    '${inv.until!.month}/${inv.until!.day}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: YamabikoColors.muted(context),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.dns_outlined,
                        size: 18,
                        color: YamabikoColors.late(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '若 .internal 域名无法解析：核心已拦截 853 端口（DoT）以回退至隧道 DNS；如仍失败，请在系统设置关闭「私人 DNS」，并在浏览器关闭「安全 DNS / DoH」。',
                          style: TextStyle(
                            fontSize: 12,
                            color: YamabikoColors.muted(context),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.battery_saver_outlined,
                        size: 18,
                        color: YamabikoColors.muted(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '如需其他设备随时访问这台手机，请在系统设置中将 Zbasa 的电池优化设为「无限制」。',
                          style: TextStyle(
                            fontSize: 12,
                            color: YamabikoColors.muted(context),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (s.meshRouteUpdating)
          Positioned(
            top: 8,
            left: 20,
            right: 20,
            child: IgnorePointer(
              child: Center(
                child: Material(
                  color: YamabikoColors.accentFor(context),
                  borderRadius: BorderRadius.circular(999),
                  elevation: 4,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 8),
                        Text(
                          '正在更新组网路由…',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String trailing;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _SectionHeader({
    required this.title,
    required this.trailing,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: YamabikoColors.muted(context),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            trailing,
            style: TextStyle(
              fontSize: 12,
              color: YamabikoColors.muted(context),
            ),
          ),
          const Spacer(),
          if (actionLabel != null && onAction != null)
            TextButton.icon(
              onPressed: onAction,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                foregroundColor: YamabikoColors.stopped(context),
              ),
              icon: const Icon(Icons.cleaning_services_outlined, size: 15),
              label: Text(
                actionLabel!,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

class _UnsupportedCoreCard extends StatelessWidget {
  final String error;
  final VoidCallback onJoinPreview;
  const _UnsupportedCoreCard({required this.error, required this.onJoinPreview});

  @override
  Widget build(BuildContext context) {
    final accent = YamabikoColors.accentFor(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.hub_outlined, color: accent, size: 22),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  '组网核心尚未就绪',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '当前隧道未暴露 /mesh 接口（可能未启动 VPN，或 Go 核心尚未移植上游 313.43 的 meshes.go / meshexit.go / meshnode.go 并重编 AAR）。',
            style: TextStyle(
              fontSize: 13,
              color: YamabikoColors.muted(context),
              height: 1.45,
            ),
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              error,
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.late(context),
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onJoinPreview,
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text('导入邀请票据'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UnjoinedCard extends StatelessWidget {
  final bool busy;
  final String error;
  final VoidCallback onJoin;
  final VoidCallback onCreate;
  final VoidCallback onScanHint;
  const _UnjoinedCard({
    required this.busy,
    required this.error,
    required this.onJoin,
    required this.onCreate,
    required this.onScanHint,
  });

  @override
  Widget build(BuildContext context) {
    final accent = YamabikoColors.accentFor(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.hub_outlined, color: accent, size: 22),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  '我的组网设备',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '把手机、电脑、NAS 和 OpenWrt 路由器连成私有加密网络，直连互通或按端口细粒度共享。',
            style: TextStyle(
              fontSize: 13,
              color: YamabikoColors.muted(context),
              height: 1.45,
            ),
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              friendlyMeshError(error),
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.stopped(context),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : onJoin,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  child: const Text(
                    '粘贴邀请加入',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : onCreate,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  child: const Text(
                    '创建新网络',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              onPressed: onScanHint,
              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
              label: const Text('扫码 / 链接唤醒说明'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelfDeviceCard extends StatelessWidget {
  final MeshState mesh;
  final bool busy;
  final ValueChanged<String> onCopyIp;
  final VoidCallback onInvite;
  final VoidCallback onShare;
  final VoidCallback onCleanup;
  final VoidCallback onRename;
  final VoidCallback onLeave;

  const _SelfDeviceCard({
    required this.mesh,
    required this.busy,
    required this.onCopyIp,
    required this.onInvite,
    required this.onShare,
    required this.onCleanup,
    required this.onRename,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    final self = mesh.here;
    final hostIp = self == null ? '' : meshHostOnly(self.inside);
    final (statusLabel, statusColor) = switch (mesh.state) {
      'in' => ('在线', YamabikoColors.running(context)),
      'coming' => ('连接中', YamabikoColors.accentFor(context)),
      'late' => ('连接较慢', YamabikoColors.late(context)),
      _ => ('离线', YamabikoColors.stopped(context)),
    };

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _AvatarBadge(text: self?.monogram ?? 'PH', highlight: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            self?.name ?? '本机设备',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    InkWell(
                      onTap: hostIp.isEmpty ? null : () => onCopyIp(hostIp),
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            hostIp.isEmpty ? '等待分配内网 IP' : hostIp,
                            style: TextStyle(
                              fontSize: 13,
                              fontFamily: hostIp.isEmpty ? null : 'monospace',
                              color: YamabikoColors.muted(context),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (hostIp.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: YamabikoColors.muted(context),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                enabled: !busy,
                icon: Icon(
                  Icons.more_horiz,
                  color: YamabikoColors.muted(context),
                ),
                onSelected: (v) {
                  switch (v) {
                    case 'invite':
                      onInvite();
                    case 'share':
                      onShare();
                    case 'cleanup':
                      onCleanup();
                    case 'rename':
                      onRename();
                    case 'leave':
                      onLeave();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'invite', child: Text('邀请新设备')),
                  PopupMenuItem(value: 'share', child: Text('共享端口 / 服务')),
                  PopupMenuItem(value: 'cleanup', child: Text('清除无用节点')),
                  PopupMenuItem(value: 'rename', child: Text('重命名本机')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'leave', child: Text('离开网络')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                FeatureTag('网络 ${mesh.totalNetworkCount}'),
                if (mesh.admits) FeatureTag('可邀请'),
                if (self?.relay == true) FeatureTag('中继'),
                if (self?.exit == true) FeatureTag('出口'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PeerRow extends StatelessWidget {
  final MeshState mesh;
  final MeshMachine peer;
  final VoidCallback onTap;
  final ValueChanged<String> onCopyIp;
  final VoidCallback? onRemove;

  const _PeerRow({
    required this.mesh,
    required this.peer,
    required this.onTap,
    required this.onCopyIp,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final online = mesh.there.contains(peer.id);
    final way = mesh.wayTo(peer);
    final hostIp = meshHostOnly(peer.inside);
    final subParts = <String>[
      if (hostIp.isNotEmpty) hostIp,
      if (online && way != null && way.via && way.by.isNotEmpty)
        '经 ${mesh.all.where((m) => m.id == way.by).firstOrNull?.name ?? way.by}'
      else if (online)
        '直连'
      else
        '离线',
    ];
    final rttText = online && way != null && way.rttMs > 0
        ? '${way.rttMs.round()} ms'
        : '离线';
    final rttColor = !online
        ? YamabikoColors.stopped(context)
        : (way != null && way.rttMs >= 120
            ? YamabikoColors.late(context)
            : YamabikoColors.running(context));

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      onTap: onTap,
      onLongPress: hostIp.isEmpty ? null : () => onCopyIp(hostIp),
      leading: _AvatarBadge(text: peer.monogram, highlight: false),
      title: Row(
        children: [
          Flexible(
            child: Text(
              peer.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (peer.exit) ...[
            const SizedBox(width: 6),
            FeatureTag('出口'),
          ],
          if (peer.relay) ...[
            const SizedBox(width: 6),
            FeatureTag('中继'),
          ],
        ],
      ),
      subtitle: Text(
        subParts.join(' · '),
        style: TextStyle(
          fontSize: 12,
          fontFamily: hostIp.isNotEmpty ? 'monospace' : null,
          color: YamabikoColors.muted(context),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: rttColor.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
            child: Text(
              rttText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: rttColor,
              ),
            ),
          ),
          if (onRemove != null)
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (_) => onRemove!(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'remove', child: Text('移除此设备')),
              ],
            ),
        ],
      ),
    );
  }
}

class _GuestRow extends StatelessWidget {
  final MeshMachine guest;
  final bool online;
  final VoidCallback onEditGrants;
  final VoidCallback? onRemove;

  const _GuestRow({
    required this.guest,
    required this.online,
    required this.onEditGrants,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final summary = guest.only.isEmpty
        ? '未分配权限'
        : guest.only.map((g) => '${g.of} ${grantWords(g.what)}').join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      onTap: onEditGrants,
      leading: _AvatarBadge(text: '访', highlight: false),
      title: Text(
        guest.name,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        summary,
        style: TextStyle(fontSize: 12, color: YamabikoColors.muted(context)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.edit_outlined,
            size: 18,
            color: online
                ? YamabikoColors.running(context)
                : YamabikoColors.muted(context),
          ),
          if (onRemove != null)
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (_) => onRemove!(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'remove', child: Text('移除此设备')),
              ],
            ),
        ],
      ),
    );
  }
}

class _SharedNetworkRow extends StatelessWidget {
  final MeshShare share;
  final VoidCallback onDrop;

  const _SharedNetworkRow({required this.share, required this.onDrop});

  @override
  Widget build(BuildContext context) {
    final names = share.machines.map((m) => m.name).join('、');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Icon(
        Icons.share_location_rounded,
        color: YamabikoColors.accentFor(context),
        size: 22,
      ),
      title: Text(
        names.isEmpty ? '外部共享网络' : names,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        share.error.isNotEmpty
            ? friendlyMeshError(share.error)
            : '状态：${share.state == 'in' ? '已连接' : share.state}',
        style: TextStyle(fontSize: 12, color: YamabikoColors.muted(context)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: TextButton(
        onPressed: onDrop,
        child: const Text('移除'),
      ),
    );
  }
}

class _AvatarBadge extends StatelessWidget {
  final String text;
  final bool highlight;
  const _AvatarBadge({required this.text, required this.highlight});

  @override
  Widget build(BuildContext context) {
    final accent = YamabikoColors.accentFor(context);
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlight
            ? accent.withValues(alpha: 0.16)
            : YamabikoColors.muted(context).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: highlight ? accent : Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

Future<String> _defaultMeshName() async {
  try {
    final name = meshNameOfModel(await YamabikoCore.deviceModel());
    if (name.isNotEmpty) return name;
  } catch (_) {}
  return 'android-phone';
}

Future<void> _openJoinSheet(BuildContext context, AppState s) async {
  final lineCtrl = TextEditingController();
  final nameCtrl = TextEditingController(text: await _defaultMeshName());
  final clip = await Clipboard.getData(Clipboard.kTextPlain);
  if (clip?.text != null && clip!.text!.trim().isNotEmpty) {
    lineCtrl.text = clip.text!.trim();
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _JoinMeshSheet(
      state: s,
      lineCtrl: lineCtrl,
      nameCtrl: nameCtrl,
    ),
  );
}

class _JoinMeshSheet extends StatefulWidget {
  final AppState state;
  final TextEditingController lineCtrl;
  final TextEditingController nameCtrl;
  const _JoinMeshSheet({
    required this.state,
    required this.lineCtrl,
    required this.nameCtrl,
  });

  @override
  State<_JoinMeshSheet> createState() => _JoinMeshSheetState();
}

class _JoinMeshSheetState extends State<_JoinMeshSheet> {
  String _error = '';
  bool _busy = false;

  Future<void> _submit() async {
    final line = widget.lineCtrl.text.trim();
    if (line.isEmpty) {
      setState(() => _error = '请先粘贴邀请链接或票据');
      return;
    }
    if (meshNameOfModel(widget.nameCtrl.text).isEmpty) {
      setState(() => _error = '请输入本机名称（小写字母、数字和 -）');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final err = await widget.state.joinMeshNetwork(
      line,
      meshNameOfModel(widget.nameCtrl.text),
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已提交加入组网请求')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '粘贴邀请加入组网',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: widget.lineCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '邀请链接 / 票据',
              hintText: 'tsubasa://… 或组网邀请字符串',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: widget.nameCtrl,
            decoration: const InputDecoration(
              labelText: '本机名称',
              hintText: '例如：android-phone',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _error,
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.stopped(context),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? '正在加入…' : '加入网络'),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _openCreateSheet(BuildContext context, AppState s) async {
  final nameCtrl = TextEditingController(text: await _defaultMeshName());
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _CreateMeshSheet(state: s, nameCtrl: nameCtrl),
  );
}

class _CreateMeshSheet extends StatefulWidget {
  final AppState state;
  final TextEditingController nameCtrl;
  const _CreateMeshSheet({required this.state, required this.nameCtrl});

  @override
  State<_CreateMeshSheet> createState() => _CreateMeshSheetState();
}

class _CreateMeshSheetState extends State<_CreateMeshSheet> {
  String _error = '';
  String _createdKey = '';
  bool _busy = false;

  Future<void> _submit() async {
    final name = widget.nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入本机名称');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final (key, err) = await widget.state.beginMeshNetwork(name);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    setState(() {
      _busy = false;
      _createdKey = key;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '创建新网络',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          if (_createdKey.isEmpty) ...[
            TextField(
              controller: widget.nameCtrl,
              decoration: const InputDecoration(
                labelText: '本机名称',
                hintText: '例如：home-phone',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                _error,
                style: TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.stopped(context),
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? '创建中…' : '创建并生成主密钥'),
              ),
            ),
          ] else ...[
            Text(
              '请立即复制并离线保存下方主密钥（核心不会落盘保存此密钥）：',
              style: TextStyle(
                fontSize: 13,
                color: YamabikoColors.late(context),
              ),
            ),
            const SizedBox(height: 10),
            SelectableText(
              _createdKey,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _createdKey));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制网络主密钥')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('复制主密钥'),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('完成'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> _openInviteSheet(BuildContext context, AppState s) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _InviteMeshSheet(state: s),
  );
}

class _InviteMeshSheet extends StatefulWidget {
  final AppState state;
  const _InviteMeshSheet({required this.state});

  @override
  State<_InviteMeshSheet> createState() => _InviteMeshSheetState();
}

class _InviteMeshSheetState extends State<_InviteMeshSheet> {
  String _can = 'relay';
  final _atCtrl = TextEditingController();
  String _line = '';
  String _error = '';
  bool _busy = false;

  @override
  void dispose() {
    _atCtrl.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    final (line, err) = await widget.state.inviteMesh(
      _can,
      at: _atCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _line = line;
      _error = err ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '邀请新设备',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('普通成员'),
                selected: _can == '',
                onSelected: (_) => setState(() => _can = ''),
              ),
              ChoiceChip(
                label: const Text('可中继'),
                selected: _can == 'relay',
                onSelected: (_) => setState(() => _can = 'relay'),
              ),
              ChoiceChip(
                label: const Text('中继 + 出口'),
                selected: _can == 'relay,exit',
                onSelected: (_) => setState(() => _can = 'relay,exit'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _atCtrl,
            decoration: const InputDecoration(
              labelText: '目标公网地址（可选）',
              hintText: '例如：home.example.com:15300',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _error,
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.stopped(context),
              ),
            ),
          ],
          if (_line.isNotEmpty) ...[
            const SizedBox(height: 12),
            SelectableText(
              _line,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: _line.isEmpty
                ? FilledButton(
                    onPressed: _busy ? null : _generate,
                    child: Text(_busy ? '生成中…' : '生成邀请票据'),
                  )
                : FilledButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _line));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制邀请票据')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('复制票据'),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Phase 2: fine-grained port/address/exit sharing dialog mirroring sharing.dart.
Future<void> _openShareSheet(
  BuildContext context,
  AppState s,
  MeshState mesh,
  MeshMachine target, {
  MeshMachine? initialGuest,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _MeshShareSheet(
      state: s,
      mesh: mesh,
      target: target,
      initialGuest: initialGuest,
    ),
  );
}

class _MeshShareSheet extends StatefulWidget {
  final AppState state;
  final MeshState mesh;
  final MeshMachine target;
  final MeshMachine? initialGuest;
  const _MeshShareSheet({
    required this.state,
    required this.mesh,
    required this.target,
    this.initialGuest,
  });

  @override
  State<_MeshShareSheet> createState() => _MeshShareSheetState();
}

class _MeshShareSheetState extends State<_MeshShareSheet> {
  final Set<String> _picked = {};
  final _customCtrl = TextEditingController();
  MeshMachine? _guest;
  String _line = '';
  String _error = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _guest = widget.initialGuest;
    if (_guest != null) {
      for (final g in _guest!.only) {
        if (g.of == widget.target.name) _picked.add(g.what);
      }
    }
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final items = <MeshGrant>{
      if (_guest != null)
        for (final g in _guest!.only)
          if (g.of != widget.target.name) g,
      for (final what in _picked)
        MeshGrant(of: widget.target.name, what: what),
    };
    final customRaw = _customCtrl.text.trim();
    if (customRaw.isNotEmpty) {
      for (final piece in customRaw.split(RegExp(r'[,，\s]+'))) {
        if (piece.isEmpty) continue;
        final parsed = grantOf(piece);
        if (parsed == null) {
          setState(() => _error = '无效的端口或地址：$piece');
          return;
        }
        items.add(MeshGrant(of: widget.target.name, what: parsed));
      }
    }
    if (items.isEmpty) {
      setState(() => _error = '请至少选择或输入一项共享权限');
      return;
    }

    setState(() {
      _busy = true;
      _error = '';
    });
    if (_guest != null) {
      final err = await widget.state.regrantMesh(_guest!.id, items.toList());
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _busy = false;
          _error = err;
        });
        return;
      }
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已更新共享权限')),
      );
      return;
    }

    final (line, err) = await widget.state.shareMesh(items.toList());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _line = line;
      _error = err ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '共享来自 ${widget.target.name}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final preset in const [':80', ':443', ':445', ':8080', '*'])
                FilterChip(
                  label: Text(grantWords(preset)),
                  selected: _picked.contains(preset),
                  onSelected: (v) => setState(() {
                    if (v) {
                      _picked.add(preset);
                    } else {
                      _picked.remove(preset);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _customCtrl,
            decoration: const InputDecoration(
              labelText: '自定义端口或内网地址（空格或逗号分隔）',
              hintText: '8080  udp:5353  192.168.1.5:445',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _error,
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.stopped(context),
              ),
            ),
          ],
          if (_line.isNotEmpty) ...[
            const SizedBox(height: 12),
            SelectableText(
              _line,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: _line.isNotEmpty
                ? FilledButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _line));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制共享票据')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('复制共享票据'),
                  )
                : FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _busy
                          ? '提交中…'
                          : (_guest != null ? '保存权限变更' : '生成共享票据'),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

Future<void> _openRenameDialog(
  BuildContext context,
  AppState s,
  MeshMachine self,
) async {
  final ctrl = TextEditingController(text: self.name);
  final next = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('重命名本机'),
      content: TextField(
        controller: ctrl,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  if (next == null || next.isEmpty || next == self.name) return;
  final err = await s.renameMeshMachine(self.id, next);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(err ?? '已重命名为 $next')),
  );
}

Future<void> _confirmRemoveMachine(
  BuildContext context,
  AppState s,
  MeshMachine machine,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('移除 ${machine.name}'),
      content: const Text('将此设备移出组网。旧身份残留移除后不再显示；真机重新加入需新邀请。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('移除'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final err = await s.removeMeshMachine(machine.id);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(err ?? '已移除 ${machine.name}')),
  );
}

Future<void> _confirmLeave(
  BuildContext context,
  AppState s, {
  String sharedId = '',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(sharedId.isEmpty ? '离开网络' : '移除共享网络'),
      content: Text(
        sharedId.isEmpty
            ? '离开后需重新凭邀请票据加入当前组网。'
            : '移除后将不再访问对方共享的设备与端口。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('确认'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final err = await s.leaveMeshNetwork(sharedId: sharedId);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(err ?? (sharedId.isEmpty ? '已离开网络' : '已移除共享'))),
  );
}

Future<void> _openScanHintDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('扫码与深链唤醒'),
      content: const Text(
        '已在 AndroidManifest.xml 注册 tsubasa:// 协议唤醒。点击系统或聊天中的邀请链接可直达 Zbasa。\n\n如需应用内相机扫码，可在 pubspec.yaml 接入 mobile_scanner 后直接将识别结果传入「粘贴邀请加入」。',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}

Future<void> _openCleanupSheet(
  BuildContext context,
  AppState s,
  MeshState mesh,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _CleanupMeshSheet(state: s, mesh: mesh),
  );
}

class _CleanupCandidate {
  final String id;
  final String title;
  final String subtitle;
  final bool needsOwnerKey;
  const _CleanupCandidate({
    required this.id,
    required this.title,
    required this.subtitle,
    this.needsOwnerKey = false,
  });
}

class _CleanupMeshSheet extends StatefulWidget {
  final AppState state;
  final MeshState mesh;
  const _CleanupMeshSheet({required this.state, required this.mesh});

  @override
  State<_CleanupMeshSheet> createState() => _CleanupMeshSheetState();
}

class _CleanupMeshSheetState extends State<_CleanupMeshSheet> {
  late final List<_CleanupCandidate> _items;
  late final Set<String> _selected;
  final _keyCtrl = TextEditingController();
  bool _busy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final m = widget.mesh;
    final selfRank = m.here?.rank ?? 0;
    bool needsKey(MeshMachine machine) =>
        selfRank > 0 && machine.rank <= selfRank;
    _items = [
      for (final p in m.peers)
        if (!m.there.contains(p.id))
          _CleanupCandidate(
            id: p.id,
            title: p.name,
            subtitle: '离线设备 · ${meshHostOnly(p.inside)}',
            needsOwnerKey: needsKey(p),
          ),
      for (final g in m.guests)
        if (!m.there.contains(g.id))
          _CleanupCandidate(
            id: g.id,
            title: g.name,
            subtitle: '离线访客',
            needsOwnerKey: needsKey(g),
          ),
      for (final inv in m.invitations)
        _CleanupCandidate(
          id: inv.id,
          title: inv.guest ? '未使用的访客共享' : '未使用的成员邀请',
          subtitle: inv.until != null
              ? '有效期至 ${inv.until!.month}/${inv.until!.day}'
              : '待使用票据',
        ),
    ];
    _selected = {for (final item in _items) item.id};
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  bool get _needsKey =>
      _items.any((i) => _selected.contains(i.id) && i.needsOwnerKey);

  Future<void> _submit() async {
    if (_selected.isEmpty) {
      setState(() => _error = '请至少选择一项');
      return;
    }
    if (_needsKey && _keyCtrl.text.trim().isEmpty) {
      setState(() => _error = '移出更早加入的设备需要填写网络主密钥');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = '';
    });
    final (removed, err) = await widget.state.cleanupUnusedMeshNodes(
      _selected.toList(),
      key: _keyCtrl.text.trim(),
    );
    if (!mounted) return;
    if (removed == 0 && err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          err == null
              ? '已清除 $removed 个无用节点/邀请'
              : '已清除 $removed 项，部分失败：$err',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '清除无用节点',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            if (_items.isEmpty) ...[
              Text(
                '当前没有离线设备、离线访客或待使用邀请。',
                style: TextStyle(
                  fontSize: 13,
                  color: YamabikoColors.muted(context),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('知道了'),
                ),
              ),
            ] else ...[
              Text(
                '勾选要移出网络的离线设备或撤销未使用的邀请票据。未勾选的关联设备会保留。',
                style: TextStyle(
                  fontSize: 13,
                  color: YamabikoColors.muted(context),
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in _items)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _selected.contains(item.id),
                        onChanged: _busy
                            ? null
                            : (checked) => setState(() {
                                  if (checked == true) {
                                    _selected.add(item.id);
                                  } else {
                                    _selected.remove(item.id);
                                  }
                                }),
                        title: Text(
                          item.title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          item.needsOwnerKey
                              ? '${item.subtitle}（需主密钥）'
                              : item.subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: YamabikoColors.muted(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              if (_needsKey) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _keyCtrl,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: '网络主密钥（移出更早加入的设备时必填）',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _error,
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.stopped(context),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: YamabikoColors.stopped(context),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _busy ? null : _submit,
                  child: Text(
                    _busy ? '清理中…' : '移出已选 (${_selected.length})',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// Data models for Zbasa mesh networking, matching the upstream yamabiko
// GET /mesh JSON contract (313.42 / 313.43).

import 'dart:math';

/// A mesh machine name from a device model: lowercase a-z, 0-9 and '-',
/// at most 63 chars, no leading/trailing '-'. Empty when nothing usable.
String meshNameOfModel(String model) {
  var s = model.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  s = s.replaceAll(RegExp(r'^-+|-+$'), '');
  if (s.length > 63) s = s.substring(0, 63).replaceAll(RegExp(r'-+$'), '');
  return s;
}

/// Suffix used when a mesh machine is exposed as a selectable exit.
const kMeshInsideSuffix = '.internal';

/// One granted target on a machine: ':PORT', 'udp::PORT', 'ADDR:PORT', or '*'.
class MeshGrant {
  final String of;
  final String what;
  const MeshGrant({required this.of, required this.what});

  factory MeshGrant.fromJson(Map<String, dynamic> j) => MeshGrant(
        of: '${j['of'] ?? ''}',
        what: '${j['what'] ?? ''}',
      );

  Map<String, String> toJson() => {'of': of, 'what': what};

  @override
  bool operator ==(Object other) =>
      other is MeshGrant && other.of == of && other.what == what;

  @override
  int get hashCode => Object.hash(of, what);
}

/// Parses user input like '8080', ':8080', 'udp:5353', '192.168.1.5:445',
/// or '*' into canonical grant format. Returns null when invalid.
String? grantOf(String typed) {
  final t = typed.trim().toLowerCase();
  if (t.isEmpty) return null;
  if (t == '*') return '*';

  bool isPort(String s) {
    final n = int.tryParse(s);
    return n != null && n > 0 && n < 65536;
  }

  final bare = t.startsWith(':') ? t.substring(1) : t;
  if (isPort(bare)) return ':$bare';

  if (t.startsWith('udp:')) {
    final rest = t.substring(4).replaceFirst(':', '');
    return isPort(rest) ? 'udp::$rest' : null;
  }

  final sep = t.lastIndexOf(':');
  if (sep > 0 && sep < t.length - 1) {
    final host = t.substring(0, sep).trim();
    final port = t.substring(sep + 1).trim();
    if (host.isNotEmpty && isPort(port)) return '$host:$port';
  }
  return null;
}

/// Human-readable Chinese label for a canonical grant string.
String grantWords(String what) {
  if (what == '*') return '允许作为出口';
  if (what.startsWith('udp::')) return 'UDP ${what.substring(5)}';
  if (what.startsWith(':')) return 'TCP ${what.substring(1)}';
  return what;
}

/// Returns only the host/IP portion of an address (strips brackets and port).
String meshHostOnly(String addr) {
  final s = addr.trim();
  if (s.startsWith('[')) {
    final close = s.indexOf(']');
    if (close > 0) return s.substring(1, close);
  }
  final slash = s.indexOf('/');
  final noCidr = slash > 0 ? s.substring(0, slash) : s;
  final firstColon = noCidr.indexOf(':');
  final lastColon = noCidr.lastIndexOf(':');
  if (firstColon >= 0 && firstColon == lastColon) {
    final port = int.tryParse(noCidr.substring(lastColon + 1));
    if (port != null && port > 0 && port < 65536) {
      return noCidr.substring(0, lastColon);
    }
  }
  return noCidr;
}

/// One measured link between two mesh machines.
class MeshWay {
  final double rttMs;
  final double loss;
  final bool via;
  final String by;
  const MeshWay(this.rttMs, this.loss, this.via, this.by);
}

/// One machine in the owner's mesh (or a guest let into selected targets).
class MeshMachine {
  final String id;
  final String name;
  final String inside;
  final Set<String> can;
  final List<String> behind;
  final List<String> at;
  final String runs;
  final int rank;
  final String by;
  final bool guest;
  final List<MeshGrant> only;
  final Map<String, MeshWay> ways;

  const MeshMachine(
    this.id,
    this.name, {
    this.inside = '',
    this.can = const {},
    this.behind = const [],
    this.at = const [],
    this.runs = '',
    this.rank = 0,
    this.by = '',
    this.guest = false,
    this.only = const [],
    this.ways = const {},
  });

  static List<String> _strList(Object? raw) => [
        for (final v in (raw as List?) ?? const []) '$v',
      ];

  factory MeshMachine.fromJson(Map<String, dynamic> j) => MeshMachine(
        '${j['id'] ?? ''}',
        '${j['name'] ?? ''}',
        inside: '${j['inside'] ?? ''}',
        can: '${j['can'] ?? ''}'
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet(),
        behind: _strList(j['behind']),
        at: _strList(j['signed_at']),
        runs: '${j['runs'] ?? ''}',
        rank: (j['rank'] as num?)?.toInt() ?? 0,
        by: '${j['by'] ?? ''}',
        guest: j['guest'] == true,
        only: [
          for (final g in (j['only'] as List?) ?? const [])
            if (g is Map) MeshGrant.fromJson(g.cast<String, dynamic>()),
        ],
        ways: {
          for (final l in (j['links'] as List?) ?? const [])
            if (l is Map)
              '${l['to']}': MeshWay(
                (l['rtt_ms'] as num?)?.toDouble() ?? 0,
                (l['loss'] as num?)?.toDouble() ?? 0,
                l['via'] == true,
                '${l['by'] ?? ''}',
              ),
        },
      );

  bool get relay => can.contains('relay');
  bool get exit => can.contains('exit');
  bool get admits => can.contains('admit');

  /// Short monogram for list avatar tiles (up to 3 chars).
  String get monogram {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    final upper = trimmed.toUpperCase();
    if (upper.contains('NAS')) return 'NAS';
    if (upper.contains('OPENWRT') || upper.contains('ROUTER')) return 'R';
    if (upper.contains('PC') || upper.contains('WIN') || upper.contains('DESK')) {
      return 'PC';
    }
    if (upper.contains('MAC')) return 'MAC';
    if (upper.contains('PHONE') || upper.contains('ANDROID') || upper.contains('PIXEL')) {
      return 'PH';
    }
    return trimmed.length <= 2 ? upper : upper.substring(0, 2);
  }
}

/// One machine in another owner's network shared with this device.
class MeshSharedMachine {
  final String name;
  final List<String> only;
  final double rttMs;
  const MeshSharedMachine(this.name, this.only, this.rttMs);

  bool get exit => only.contains('*');
}

/// A share received from somebody else's network.
class MeshShare {
  final String id;
  final String state; // coming | in | late | out | off
  final String error;
  final List<MeshSharedMachine> machines;
  const MeshShare(this.id, this.state, this.error, this.machines);

  factory MeshShare.fromJson(Map<String, dynamic> j) => MeshShare(
        '${j['id'] ?? ''}',
        '${j['state'] ?? ''}',
        '${j['error'] ?? ''}',
        [
          for (final m in (j['machines'] as List?) ?? const [])
            if (m is Map)
              MeshSharedMachine(
                '${m['name'] ?? ''}',
                MeshMachine._strList(m['only']),
                (m['rtt_ms'] as num?)?.toDouble() ?? 0,
              ),
        ],
      );
}

/// Pending invitation not yet redeemed by another device.
class MeshInvitation {
  final String id;
  final Set<String> can;
  final DateTime? until;
  final bool guest;
  final List<MeshGrant> only;
  const MeshInvitation(
    this.id,
    this.can,
    this.until, {
    this.guest = false,
    this.only = const [],
  });
}

/// Full snapshot returned by GET /mesh.
class MeshState {
  /// 'none' | 'off' | 'coming' | 'late' | 'in' | 'out'
  final String state;
  final String self;
  final String error;
  final List<MeshMachine> all;
  final Set<String> there;
  final List<MeshMachine> guests;
  final List<MeshInvitation> invitations;
  final List<MeshShare> shared;
  final String? since;

  const MeshState({
    required this.state,
    required this.self,
    this.error = '',
    this.all = const [],
    this.there = const {},
    this.guests = const [],
    this.invitations = const [],
    this.shared = const [],
    this.since,
  });

  factory MeshState.empty([String state = 'off']) =>
      MeshState(state: state, self: '');

  factory MeshState.fromJson(Map<String, dynamic> j) {
    final self = '${j['self'] ?? ''}';
    final all = <MeshMachine>[
      for (final n in (j['nodes'] as List?) ?? const [])
        if (n is Map && n['can'] != 'out')
          MeshMachine.fromJson(n.cast<String, dynamic>()),
    ];

    final byId = {for (final m in all) m.id: m};
    final there = <String>{if (byId.containsKey(self)) self};
    final queue = <String>[...there];
    while (queue.isNotEmpty) {
      final cur = byId[queue.removeLast()];
      if (cur == null) continue;
      for (final peerId in cur.ways.keys) {
        if (byId.containsKey(peerId) && there.add(peerId)) {
          queue.add(peerId);
        }
      }
    }

    final guests = [
      for (final m in all)
        if (m.guest) m,
    ];
    all.removeWhere((m) => m.guest);

    double distance(MeshMachine m) {
      if (m.id == self) return -1;
      if (!there.contains(m.id)) return double.infinity;
      return _between(byId[self], m)?.rttMs ?? 1e6;
    }

    all.sort((a, b) {
      final c = distance(a).compareTo(distance(b));
      return c != 0 ? c : a.name.compareTo(b.name);
    });

    return MeshState(
      state: '${j['state'] ?? 'off'}',
      self: self,
      error: '${j['error'] ?? ''}',
      all: all,
      there: there,
      guests: guests,
      invitations: [
        for (final i in (j['invitations'] as List?) ?? const [])
          if (i is Map)
            MeshInvitation(
              '${i['id'] ?? ''}',
              '${i['can'] ?? ''}'
                  .split(',')
                  .map((e) => e.trim())
                  .where((e) => e.isNotEmpty)
                  .toSet(),
              DateTime.tryParse('${i['until'] ?? ''}'),
              guest: i['guest'] == true,
              only: [
                for (final g in (i['only'] as List?) ?? const [])
                  if (g is Map) MeshGrant.fromJson(g.cast<String, dynamic>()),
              ],
            ),
      ],
      shared: [
        for (final s in (j['shared'] as List?) ?? const [])
          if (s is Map) MeshShare.fromJson(s.cast<String, dynamic>()),
      ],
      since: j['since'] as String?,
    );
  }

  bool get joined => state == 'in' || state == 'coming' || state == 'late';
  MeshMachine? get here => all.where((m) => m.id == self).firstOrNull;
  List<MeshMachine> get peers => all.where((m) => m.id != self).toList();

  /// Offline members/guests plus invitations that have not been redeemed.
  int get staleItemCount =>
      peers.where((m) => !there.contains(m.id)).length +
      guests.where((m) => !there.contains(m.id)).length +
      invitations.length;

  bool get admits => here?.admits ?? false;
  bool canChange(MeshMachine m) => admits && here != null && m.rank > here!.rank;
  int get totalNetworkCount => (joined ? 1 : 0) + shared.length;

  MeshMachine? named(String name) =>
      all.where((m) => m.name == name).firstOrNull;

  static MeshWay? _between(MeshMachine? a, MeshMachine b) {
    final to = a?.ways[b.id];
    final back = b.ways[a?.id];
    if (to == null || back == null) return to ?? back;
    return MeshWay(
      max(to.rttMs, back.rttMs),
      max(to.loss, back.loss),
      to.via || back.via,
      to.by.isEmpty ? back.by : to.by,
    );
  }

  MeshWay? wayTo(MeshMachine peer) {
    if (here == null) return null;
    if (!there.contains(here!.id) || !there.contains(peer.id)) return null;
    return _between(here, peer);
  }
}

/// Dependent machines to keep when putting one out: everything that would
/// leave with it except machines the user also selected for removal.
List<String> meshCleanupStayIds(
  Iterable<String> withIds,
  Set<String> selectedIds,
) => [
      for (final id in withIds)
        if (!selectedIds.contains(id)) id,
    ];

/// Converts raw Go core / HTTP errors into concise Chinese messages.
String friendlyMeshError(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '操作失败，请稍后重试';
  final lower = s.toLowerCase();
  if (lower.contains('expired')) return '邀请票据已过期，请重新生成';
  if (lower.contains('clock') || lower.contains('skew')) {
    return '设备时间偏差过大，请开启自动校准时间';
  }
  if (lower.contains('name') && (lower.contains('taken') || lower.contains('exists'))) {
    return '设备名称已被占用，请换一个名称';
  }
  if (lower.contains('not found') || lower.contains('404') || lower.contains('501')) {
    return '当前 Go 核心尚未启用 /mesh 组网接口，需同步核心并重编 AAR';
  }
  if (lower.contains('key')) return '主密钥无效或权限不足';
  if (lower.contains('timeout') || lower.contains('deadline')) {
    return '握手超时，请检查网络连接或邀请地址';
  }
  return s;
}

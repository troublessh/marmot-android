// Yamabiko Android client — application state.
//
// One ChangeNotifier the whole UI listens to. It owns the node list (persisted
// with shared_preferences), the connection lifecycle (the VPN service starts
// the Go core in its adapter mode through the yamabiko_core plugin), the
// chnRoute rule book, and a poller that asks the running tunnel's in-process
// control plane (/status) for the stats that drive the run page's figures.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import 'config.dart';
import 'custom_rule_sets.dart';
import 'mesh_api.dart';
import 'mesh_models.dart';
import 'models.dart';
import 'theme.dart';
import 'update.dart';

/// One sample of the throughput curve the run page draws.
class SpeedPoint {
  final double t; // seconds since epoch
  final double downKbps;
  final double upKbps;
  const SpeedPoint(this.t, this.downKbps, this.upKbps);
}

/// One sample of the anti-loss counters, kept for the 60-second window.
class LossSample {
  final DateTime at;
  final int recovered;
  final int delivered;
  const LossSample(this.at, this.recovered, this.delivered);
}

/// How much [cur] adds on [prev]; a counter below the last reading is a new
/// client's counter (an exit move), so it starts from zero.
int _delta(int cur, int prev) => cur >= prev ? cur - prev : cur;

enum ConnState { stopped, starting, connected, error }

/// What a latency figure actually measured. The list probe is a bare TCP
/// connect to the node's server address: for a direct node that address
/// is the exit itself, but for a relay-chain node (via) it is only the
/// first relay, so the figure is the hop to the relay and says nothing
/// about the relay→exit leg — the exit's address is not in the link at
/// all (only the relay's host:port and the chain key), so no client-side
/// probe can reach it without opening a carried session, which the core
/// exposes no probe for. The one end-to-end figure available is the
/// running tunnel's own session RTT while that relay node is connected:
/// the carried session's peer is the exit, so its RTT crosses the chain.
enum LatencyKind { direct, relayHop, endToEnd }

/// One node's latency as the UI should present it: [ms] null with
/// [probed] set means the probe got no answer.
class LatencyReading {
  final int? ms;
  final bool probed;
  final LatencyKind kind;
  const LatencyReading(this.ms, {required this.probed, required this.kind});
}

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState instance = AppState._();

  // ---- persisted user state ----
  List<NodeConfig> nodes = [];
  int activeIndex = 0;
  SplitMode split = SplitMode.rule;
  String themeMode = 'auto'; // auto | light | dark
  String palette = 'nozomi';
  bool ipLookup = true; // name the network behind addresses without a DNS name
  /// 省电模式是可选开关（默认关）：打开后会强制单路径/关 FEC/不跳端口并停
  /// 归属查询，会降速，所以正常默认保持满血。后台只停界面轮询，不停端口跳跃
  /// 这类主要功能，也不改数据面参数。
  bool batterySaver = false;

  /// UDP 走 streams（streams.udp）：默认关。旧服务端可能不收 datagram
  /// streams，开之前先确认出口已升 312；关着时 UDP 走隧道包、吃 FEC。
  bool streamsUdp = false;

  // ---- 节点测速 (latency, ms, per node server) ----
  // Missing = not probed yet; null = the probe got no answer. For a
  // relay-chain node this is only the hop to its first relay (see
  // [LatencyKind]); present it through [latencyOf], never bare.
  final Map<String, int?> latency = {};
  final Set<String> _probing = {};

  /// Probes every saved node in parallel; results land in [latency].
  Future<void> probeLatencies() async {
    await Future.wait([for (final n in nodes) _probeLatency(n)]);
  }

  Future<void> _probeLatency(NodeConfig node) async {
    final server = node.server;
    if (server.isEmpty || _probing.contains(server)) return;
    _probing.add(server);
    // The server's own address first, then its further ways (also=): a
    // node whose main address is down but whose other way answers is up.
    // A via node has no also, so its figure stays the relay hop's.
    var ms = await _rttMs(server);
    for (final addr in node.alsoProbeAddrs) {
      if (ms != null) break;
      ms = await _rttMs(addr);
    }
    _probing.remove(server);
    // A null result (timeout) must still be recorded: latency[server]
    // reads null both when missing and when probed-with-no-answer, so
    // comparing values alone would leave failed probes unrecorded and
    // the row would show no latency at all instead of 超时.
    if (!latency.containsKey(server) || latency[server] != ms) {
      latency[server] = ms;
      notifyListeners();
    }
  }

  /// The latency to show for [n], labelled by what it measured. A relay
  /// node that is the connected main node shows the tunnel session's
  /// RTT (end to end, through the chain to the exit — the same figure
  /// the run page calls 当前延迟); any other relay node shows its
  /// relay-hop probe, which must be labelled 中转 so it is not read as
  /// the exit latency. Until the first stats sample lands (rttMs 0) the
  /// connected relay node still shows the labelled hop probe.
  LatencyReading latencyOf(NodeConfig n) {
    if (n.via.isNotEmpty) {
      final active = activeNode;
      final rtt = stats?.rttMs ?? 0;
      if (isConnected &&
          active != null &&
          active.name == n.name &&
          active.server == n.server &&
          active.via == n.via &&
          rtt > 0) {
        return LatencyReading(
          rtt.round(),
          probed: true,
          kind: LatencyKind.endToEnd,
        );
      }
      return LatencyReading(
        latency[n.server],
        probed: latency.containsKey(n.server),
        kind: LatencyKind.relayHop,
      );
    }
    return LatencyReading(
      latency[n.server],
      probed: latency.containsKey(n.server),
      kind: LatencyKind.direct,
    );
  }

  /// Sort key for "fastest first": only figures that reach the exit may
  /// rank. A relay-hop probe is not comparable with a direct node's
  /// exit latency (it omits the relay→exit leg), so an unconnected
  /// relay node ranks with the unmeasured, however quick its relay is.
  int latencyRank(NodeConfig n) {
    final r = latencyOf(n);
    if (r.kind == LatencyKind.relayHop) return 1 << 30;
    return r.ms ?? (1 << 30);
  }

  /// TCP connect time to the node's host. The tunnel port is UDP only: a
  /// refused reset connect still costs one round trip — but on many paths
  /// that answer is filtered away, so sshd's port (same host, one round
  /// trip) is asked first and the tunnel port stands in when there is none.
  static Future<int?> _rttMs(String server) async {
    final i = server.lastIndexOf(':');
    // IPv6 nodes are stored bracketed ("[2605:...]:46566"); the brackets
    // are link syntax, not part of the address — Socket.connect would
    // try to resolve "[2605:...]" as a hostname and fail, so every IPv6
    // node probed as unreachable. Strip them (models.dart does the same
    // when building links).
    final host = (i > 0 ? server.substring(0, i) : server)
        .replaceAll('[', '')
        .replaceAll(']', '');
    final port = i > 0 ? int.tryParse(server.substring(i + 1)) ?? 15300 : 15300;
    final ssh = await _connectMs(host, 22);
    if (ssh != null) return ssh;
    return _connectMs(host, port);
  }

  static Future<int?> _connectMs(String host, int port) async {
    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 3),
      );
      sock.destroy();
      return sw.elapsedMilliseconds;
    } on SocketException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('refused') || m.contains('reset')) {
        return sw.elapsedMilliseconds;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ---- 节点测速 (throughput, Mbit/s, through the running tunnel) ----
  double? speedMbps;
  int speedTtfbMs = 0;
  bool speedTesting = false;
  String speedError = '';

  /// GET /speed: the core downloads 10 MiB through the tunnel and answers
  /// with the rate it saw. The app's own sockets are outside the VPN, so
  /// this is the only way to measure the tunnel from inside the app.
  Future<void> runSpeedTest() async {
    if (speedTesting) return;
    speedTesting = true;
    speedError = '';
    notifyListeners();
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/speed', '');
      final w = jsonDecode(raw);
      final status = w is Map ? (w['status'] as num?)?.toInt() ?? 0 : 0;
      final body = w is Map ? '${w['body'] ?? ''}' : '';
      Map<String, dynamic>? m;
      try {
        final d = jsonDecode(body);
        if (d is Map) m = d.cast<String, dynamic>();
      } catch (_) {}
      if (status == 200 && m != null && m['ok'] == true) {
        speedMbps = (m['mbps'] as num?)?.toDouble();
        speedTtfbMs = (m['ttfb_ms'] as num?)?.toInt() ?? 0;
      } else {
        final msg = m?['error'];
        speedError = msg == null || '$msg'.isEmpty
            ? '测速失败（${status == 0 ? '未连接' : status}）'
            : '测速失败：$msg';
      }
    } catch (e) {
      speedError = '测速失败：$e';
    } finally {
      speedTesting = false;
      notifyListeners();
    }
  }

  // ---- per-app routing ----
  String perAppMode = 'off'; // off | allow | block
  List<String> perApp = []; // package names (used by allow / block)
  // 指定应用走单独节点: package name → node name. The core gets one lane
  // per node named here (app-<folded node>); the VPN service says whose
  // packet each is (getConnectionOwnerUid) and the core routes it by that
  // lane. Private networks stay direct whatever this says (core-side).
  //
  // Priority 0, above 分应用代理 (priority 1): a pinned app is always in
  // the TUN (allow mode auto-ticks it, block mode auto-unticks it from the
  // exclusion list), and only when it has no pin do the per-app list and
  // the default node decide. A pin whose node is gone (subscription
  // refresh) or whose lane is still coming up falls back to that same
  // priority-1 path; the pin itself is kept.
  //
  // Insertion order is the order apps were pinned in, and the UI relies
  // on it (groups by first-pinned node, apps in pin order inside a
  // group). Dart's default Map is insertion-ordered, jsonEncode writes
  // it in that order and jsonDecode reads it back in document order, so
  // the order survives persistence as long as nothing sorts or rebuilds
  // this map from a set. Re-pinning an app to another node keeps its
  // original position; only unpin + pin again moves it to the end.
  Map<String, String> perAppNode = {};

  // 应用单独节点 hot-update state, for the dashboard card: a sync is in
  // flight, or the last one failed and pinned apps are on the fallback
  // (per-app rules + default node) until it succeeds. The pin is never
  // rolled back on failure.
  bool perAppNodeSyncing = false;
  String perAppNodeNotice = '';

  // Hot syncs run one at a time, in pin-change order, so a slow earlier
  // POST /app-lanes can never overwrite a newer lane set.
  Future<void> _appNodeSyncChain = Future<void>.value();
  // A pin changed while the tunnel was still starting: the config being
  // raised may predate it, so sync (or, when TUN membership changed,
  // rebuild) once it is up instead of asking the user to reconnect.
  bool _appNodeSyncPending = false;
  bool _appNodeRestartPending = false;

  // ---- 分流: name rules, lanes and the subscription ----
  List<NameRule> nameRules = [];
  late final CustomRuleSetStore customSets = CustomRuleSetStore(
    format: RuleFormat.clash,
    filesDir: YamabikoCore.filesDir,
    notify: notifyListeners,
    onChanged: () async {
      await _syncPackRules();
      if (isConnected) await restart();
    },
  );
  Map<String, String> lanes = {}; // lane name → node name
  String subUrl = '';
  List<String> subNodes = []; // the node names the subscription last gave
  String subUpdated = '';

  // ---- 分流: what the running tunnel reports ----
  NamesReport? namesReport; // GET /names: counters and recent decisions
  List<LaneView> lanesLive = const []; // the lanes of the last /status
  List<FlowRow> flows = const []; // GET /flows: the live connections
  bool watchFlows = false; // the 连接 view is on screen: poll the flows
  int _namesTick = 0;

  // ---- rule book ----
  String chnrouteDate = '';
  int chnrouteCount = 0;

  // ---- live connection state ----
  ConnState conn = ConnState.stopped;
  String lastError = '';
  String errorLogs = ''; // what the core logged while the last start failed
  String listening = ''; // e.g. "127.0.0.1:31980"
  String version = '';
  String logBuf = ''; // 诊断日志 accumulated from the core's ring
  String switchingTo = ''; // node name while a 正在切换 banner is up
  DateTime? connectedAt;
  final List<LossSample> lossHistory = []; // last 60s of loss counters

  // ---- metrics ----
  StatsSnapshot? stats;

  /// The default lane's transport as the core reports it: "udp" since 312
  /// (the TCP channel is gone). Empty: unknown.
  String wireTransport = '';
  List<PathStat> paths = const []; // multi-path session paths (control /status)
  // The 流量 page's span: 1 (今日) / 7 (近一周) / 30 (近一月). A new span is
  // fetched at once while connected; each span keeps its last ledger, so
  // switching back shows what was already read.
  int trafficRangeDays = 1;
  final Map<int, TrafficSnapshot?> _trafficSpans = {};
  TrafficSnapshot? get traffic => _trafficSpans[trafficRangeDays];
  set traffic(TrafficSnapshot? s) => _trafficSpans[trafficRangeDays] = s;
  int _trafficTick = 0;
  double downKbps = 0;
  double upKbps = 0;
  final List<SpeedPoint> speedHistory = [];
  static const int _historyMax = 90; // ~3 minutes at a 2s poll

  Timer? _pollTimer;
  Timer? _hopTimer;
  List<String> _hopNames = const [];
  int _hopIndex = 0;
  bool _vpnExpected = false;
  int _lastBytesUp = 0;
  int _lastBytesDown = 0;
  // The run page's 累计 counters come from these totals rather than the
  // snapshot: an exit move (端口跳跃) builds a new client in the core and its
  // counters start from zero again (see MetricTotals).
  final MetricTotals totals = MetricTotals();
  int get totalBytesUp => totals.bytesUp;
  int get totalBytesDown => totals.bytesDown;
  int get totalDelivered => totals.delivered;
  int get totalRecovered => totals.recovered;
  DateTime? _lastSample;
  String? _lastActive; // the exit or node in use, from the status body
  bool _polling = false;

  // ---- app update ----
  UpdateInfo? updateAvailable; // a newer build than this one
  bool updateChecking = false;
  String updatePhase = ''; // '' | 'downloading' | 'ready'
  int updateGot = 0;
  int updateTotal = 0;
  String updateError = '';
  String updatePath = ''; // the downloaded package, when ready

  NodeConfig? get activeNode => (activeIndex >= 0 && activeIndex < nodes.length)
      ? nodes[activeIndex]
      : null;

  bool get isConnected => conn == ConnState.connected;
  bool get isBusy => conn == ConnState.starting;

  /// How long the current connection has been up.
  Duration get uptime => connectedAt == null
      ? Duration.zero
      : DateTime.now().difference(connectedAt!);

  // ---------------------------------------------------------------- lifecycle

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('nodes');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        nodes = list
            .map((e) => NodeConfig.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        nodes = <NodeConfig>[];
      }
    } else {
      nodes = <NodeConfig>[];
    }
    activeIndex = sp.getInt('active') ?? 0;
    if (activeIndex >= nodes.length) activeIndex = 0;
    split = (sp.getString('split') ?? 'rule') == 'global'
        ? SplitMode.global
        : SplitMode.rule;
    themeMode = sp.getString('theme') ?? 'auto';
    palette = sp.getString('palette') ?? 'nozomi';
    // 2.3.0 moved the default palette from Yamabiko green to Nozomi navy (the
    // ClashMetaForAndroid look). _persist writes the palette on every save, so
    // an install that never picked one has 'yamabiko' stored: treat it as
    // unpicked once, then remember we did.
    if (!(sp.getBool('paletteNozomi') ?? false)) {
      if (palette == 'yamabiko') palette = 'nozomi';
      await sp.setBool('paletteNozomi', true);
    }
    ipLookup = sp.getBool('ipLookup') ?? true;
    batterySaver = sp.getBool('batterySaver') ?? false;
    streamsUdp = sp.getBool('streamsUdp') ?? false;
    perAppMode = sp.getString('perAppMode') ?? 'off';
    perApp = sp.getStringList('perApp') ?? [];
    try {
      final rawAppNode = sp.getString('perAppNode');
      if (rawAppNode != null && rawAppNode.isNotEmpty) {
        final m = jsonDecode(rawAppNode);
        if (m is Map) {
          // Built entry by entry so the stored pin order is kept as-is.
          perAppNode = <String, String>{
            for (final e in m.entries) '${e.key}': '${e.value}',
          };
        }
      }
    } catch (_) {
      perAppNode = {};
    }
    // Older state may predate the priority-0 membership rule (or the
    // mode/list was edited around a pin): pinned apps belong in the TUN.
    perApp = _withPinnedMembership(perApp, perAppMode);
    try {
      final rawRules = sp.getString('nameRules');
      if (rawRules != null && rawRules.isNotEmpty) {
        nameRules = (jsonDecode(rawRules) as List)
            .map(NameRule.fromJson)
            .whereType<NameRule>()
            .toList();
      }
    } catch (_) {
      nameRules = [];
    }
    // A list rule names a file in this app's private files: an install that
    // was cleared (or restored from a backup) has the rule but not the file,
    // and the core refuses the whole config. Drop such rules on load.
    nameRules = [
      for (final r in nameRules)
        if (!r.isList || File(r.value).existsSync()) r,
    ];
    try {
      final rawLanes = sp.getString('lanes');
      if (rawLanes != null && rawLanes.isNotEmpty) {
        final m = jsonDecode(rawLanes);
        if (m is Map) {
          lanes = m.map((k, v) => MapEntry('$k', '$v'));
        }
      }
    } catch (_) {
      lanes = {};
    }
    subUrl = sp.getString('subUrl') ?? '';
    subNodes = sp.getStringList('subNodes') ?? [];
    subUpdated = sp.getString('subUpdated') ?? '';
    rulesPackVersion = sp.getString('rulesPackVersion') ?? '';
    try {
      final c = jsonDecode(sp.getString('rulesPackCounts') ?? '{}');
      if (c is Map) {
        rulesPackCounts = c.map((k, v) => MapEntry('$k', (v as num).toInt()));
      }
    } catch (_) {}
    await _loadRuleBook();
    _autoRefreshRuleBook();
    await customSets.load();
    unawaited(customSets.autoRefresh());
    await _syncPackRules();
    _autoRefreshRulesPack();
    notifyListeners();
    try {
      version = await YamabikoCore.version();
    } catch (_) {
      version = '';
    }
    // A newer build, looked up quietly in the background (the state keeps the
    // last answer for a while: see checkUpdate).
    unawaited(checkUpdate());
    unawaited(_adoptRunningVpn());
  }

  /// The Quick Settings tile can start the VPN while Flutter is not running.
  /// When the UI opens, adopt that tunnel instead of showing "stopped".
  Future<void> _adoptRunningVpn() async {
    if (conn == ConnState.connected) return;
    try {
      if (!await YamabikoCore.vpnActive()) return;
      if (conn == ConnState.starting) return;
      _vpnExpected = true;
      conn = ConnState.connected;
      connectedAt = DateTime.now();
      _startPolling();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persist([SharedPreferences? sp]) async {
    sp ??= await SharedPreferences.getInstance();
    await sp.setString(
      'nodes',
      jsonEncode(nodes.map((n) => n.toJson()).toList()),
    );
    await sp.setInt('active', activeIndex);
    await sp.setString('split', split == SplitMode.global ? 'global' : 'rule');
    await sp.setString('theme', themeMode);
    await sp.setString('palette', palette);
    await sp.setBool('ipLookup', ipLookup);
    await sp.setBool('batterySaver', batterySaver);
    await sp.setBool('streamsUdp', streamsUdp);
    await sp.setString('perAppMode', perAppMode);
    await sp.setStringList('perApp', perApp);
    // jsonEncode keeps map iteration order: pin order is stored as-is.
    await sp.setString('perAppNode', jsonEncode(perAppNode));
    await sp.setString(
      'nameRules',
      jsonEncode(nameRules.map((r) => r.toJson()).toList()),
    );
    await sp.setString('lanes', jsonEncode(lanes));
    await sp.setString('subUrl', subUrl);
    await sp.setStringList('subNodes', subNodes);
    await sp.setString('subUpdated', subUpdated);
  }

  /// Keeps the Quick Settings tile's copy of the config current. The tile
  /// runs outside Flutter, so it reads the last TOML plus the per-app
  /// mode/list/pins from shared preferences; a pin change must refresh
  /// all of them (the TOML carries the app lanes), or a tile-started
  /// tunnel would map apps onto lanes its config never declared.
  /// Returns the TOML for [node] ('' when there is no node to build one
  /// for; the per-app keys are still synced).
  /// Server and further-way (also=) names, resolved before the tunnel
  /// is built: fresh where DNS answers, last-known (persisted) where it
  /// does not, so a reconnect never needs DNS through the half-open
  /// tunnel for the server itself. The app is outside its own VPN, and
  /// the core does the same on its side; this keeps the tile's stored
  /// config addressed too.
  Future<Map<String, List<String>>> _resolveHosts() async {
    final sp = await SharedPreferences.getInstance();
    var cache = <String, List<String>>{};
    try {
      final raw = sp.getString('hostIpCache');
      if (raw != null) {
        cache = (jsonDecode(raw) as Map).map(
          (k, v) => MapEntry(k as String, (v as List).cast<String>()),
        );
      }
    } catch (_) {}
    final hosts = <String>{};
    for (final n in nodes) {
      final h = hostOf(n.server).toLowerCase();
      if (isHostname(h)) hosts.add(h);
      final norm = normalizeAlso(n.also);
      if (norm != null && norm.isNotEmpty) {
        for (final e in norm.split(',')) {
          final eh = hostOf(e).toLowerCase();
          if (isHostname(eh)) hosts.add(eh);
        }
      }
    }
    var changed = false;
    await Future.wait([
      for (final h in hosts)
        () async {
          try {
            final addrs = await InternetAddress.lookup(
              h,
            ).timeout(const Duration(seconds: 3));
            if (addrs.isNotEmpty) {
              // IPv4 first: the server address takes the first entry.
              final ips = [
                for (final a in addrs)
                  if (a.type == InternetAddressType.IPv4) a.address,
                for (final a in addrs)
                  if (a.type != InternetAddressType.IPv4) a.address,
              ];
              cache[h] = ips;
              changed = true;
            }
          } catch (_) {
            // Last-known stands.
          }
        }(),
    ]);
    if (changed) await sp.setString('hostIpCache', jsonEncode(cache));
    return cache;
  }

  Future<String> _syncTileConfig(NodeConfig? node) async {
    final sp = await SharedPreferences.getInstance();
    var toml = '';
    if (node != null) {
      toml = buildConfig(
        node,
        split: split,
        ipLookup: ipLookup,
        batterySaver: batterySaver,
        streamsUdp: streamsUdp,
        nameRules: nameRules,
        lanes: {...lanes, ...appLanes},
        nodes: nodes,
        resolvedHosts: await _resolveHosts(),
      );
      await sp.setString('tileToml', toml);
    } else {
      await sp.remove('tileToml');
    }
    await _syncTilePerApp();
    return toml;
  }

  /// The tile's per-app keys only (mode, list, pins in pin order), for
  /// edits that do not change the TOML's lanes.
  Future<void> _syncTilePerApp() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('tilePerAppMode', perAppMode == 'off' ? '' : perAppMode);
    await sp.setString('tilePerAppJson', jsonEncode(perApp));
    // Pin order is preserved in the JSON object, as in _persist.
    await sp.setString('tilePerAppNodeJson', jsonEncode(perAppNode));
  }

  Future<void> start() async {
    final node = activeNode;
    if (node == null) return;
    if (conn == ConnState.starting || conn == ConnState.connected) return;
    conn = ConnState.starting;
    lastError = '';
    errorLogs = '';
    notifyListeners();
    // 端口跳跃: with a range the exit port is drawn at random from it, and a
    // timed-out attempt is tried once more with a fresh port — the path may
    // drop just the port that was tried.
    final tries = node.hopRange == null ? 1 : 2;
    try {
      var up = false;
      for (var i = 0; i < tries; i++) {
        final toml = await _syncTileConfig(node);
        // A failed attempt may have left the system VPN up: the service
        // raises the tunnel itself, so the old adapter must be down first.
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        try {
          up = await YamabikoCore.startVpn(
            toml,
            perAppMode: perAppMode == 'off' ? '' : perAppMode,
            perApp: perApp,
            perAppNode: perAppNode,
          );
          break;
        } catch (e) {
          final msg = _cleanError(e.toString());
          final timedOut = msg.contains('did not come up');
          if (!timedOut || i == tries - 1) rethrow;
        }
      }
      if (up) {
        _vpnExpected = true;
        conn = ConnState.connected;
        connectedAt = DateTime.now();
        final sp = await SharedPreferences.getInstance();
        await sp.setBool('tileAuthorized', true);
        _resetMetrics();
        _startPolling();
        _startHop(node);
        // A pin changed mid-start: apply it now, in the background.
        if (_appNodeSyncPending || _appNodeRestartPending) {
          final rebuild = _appNodeRestartPending;
          _appNodeSyncPending = false;
          _appNodeRestartPending = false;
          unawaited(_applyPendingAppNode(rebuild));
        } else {
          perAppNodeNotice = '';
        }
      } else {
        _vpnExpected = false;
        conn = ConnState.error;
        lastError = '系统 VPN 未获授权（或另一 VPN 正在运行）—— 再点「连接」并在弹窗里允许';
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        try {
          errorLogs = await YamabikoCore.logs();
        } catch (_) {
          errorLogs = '';
        }
      }
    } catch (e) {
      _vpnExpected = false;
      _stopHop();
      conn = ConnState.error;
      lastError = _cleanError(e.toString());
      // Keep what the core logged up to the failure (handshake retries and
      // the reason it gave up): the error box opens it for reading back.
      try {
        errorLogs = await YamabikoCore.logs();
      } catch (_) {
        errorLogs = '';
      }
      try {
        await YamabikoCore.stopVpn();
      } catch (_) {}
    }
    if (conn != ConnState.connected) {
      // The pin is persisted; the next connection builds from it.
      _appNodeSyncPending = false;
      _appNodeRestartPending = false;
    }
    switchingTo = '';
    notifyListeners();
  }

  Future<void> stop() async {
    _stopPolling();
    _stopHop();
    _vpnExpected = false;
    try {
      await YamabikoCore.stopVpn();
    } catch (_) {}
    _settleStopped();
    notifyListeners();
  }

  /// A tunnel lowered on purpose (the app's button or the notification's 断开
  /// action): everything back to what it was before connecting, no error kept.
  void _settleStopped() {
    conn = ConnState.stopped;
    connectedAt = null;
    lastError = '';
    errorLogs = '';
    listening = '';
    stats = null;
    paths = const [];
    lanesLive = const [];
    perAppNodeSyncing = false;
    perAppNodeNotice = '';
    _appNodeSyncPending = false;
    _appNodeRestartPending = false;
    namesReport = null;
    flows = const [];
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
  }

  Future<void> restart() async {
    if (conn == ConnState.connected || conn == ConnState.starting) {
      await stop();
      await start();
    }
  }

  // ---------------------------------------------------------------- node edits

  Future<void> addNode(NodeConfig n) async {
    nodes.add(n);
    if (nodes.length == 1) activeIndex = 0;
    await _persist();
    notifyListeners();
  }

  Future<void> updateNode(int index, NodeConfig n) async {
    if (index < 0 || index >= nodes.length) return;
    final oldName = nodes[index].name;
    nodes[index] = n;
    // A rename must not strand the references that name this node (app
    // pins, 分流 lanes): they follow it. Only when the old name was
    // unique — with duplicate names there is no telling whose reference
    // it was, and those stay as they are.
    var pinsMoved = false;
    if (n.name != oldName &&
        nodes.where((x) => x.name == oldName).isEmpty &&
        nodes.where((x) => x.name == n.name).length == 1) {
      if (perAppNode.values.contains(oldName)) {
        // Values change, keys and their pin order do not.
        perAppNode = <String, String>{
          for (final e in perAppNode.entries)
            e.key: e.value == oldName ? n.name : e.value,
        };
        pinsMoved = true;
      }
      if (lanes.values.contains(oldName)) {
        lanes = <String, String>{
          for (final e in lanes.entries)
            e.key: e.value == oldName ? n.name : e.value,
        };
      }
    }
    await _persist();
    await _syncTileConfig(activeNode);
    notifyListeners();
    if (index == activeIndex && conn == ConnState.connected) {
      restart();
    } else if (pinsMoved && conn == ConnState.connected) {
      // The renamed node's app lane is a new lane name: hot-sync it.
      unawaited(_queueAppNodeSync());
    }
  }

  /// Why the node at [index] may not be deleted right now, or null when
  /// it may. A connected default node and a node apps are pinned to are
  /// both load-bearing: deleting either would silently reroute traffic,
  /// so the user disconnects / unpins first. (A subscription refresh is
  /// not a deletion the user asked for: pins to vanished nodes are kept
  /// and fall back to the default node until the node returns.)
  String? nodeRemovalBlockReason(int index) {
    if (index < 0 || index >= nodes.length) return '节点不存在';
    final name = nodes[index].name;
    final reasons = <String>[];
    if ((conn == ConnState.connected || conn == ConnState.starting) &&
        index == activeIndex) {
      reasons.add('「$name」是当前已连接的默认节点，请先断开连接再删除');
    }
    final pinned = perAppNode.values.where((v) => v == name).length;
    if (pinned > 0) {
      reasons.add(
        '「$name」被 $pinned 个应用指定为单独节点，'
        '请先在首页取消这些应用的指定再删除',
      );
    }
    return reasons.isEmpty ? null : '${reasons.join('；')}。';
  }

  /// Deletes the node at [index]; returns '' when deleted, else why not
  /// (see [nodeRemovalBlockReason]) and nothing is removed.
  Future<String> removeNode(int index) async {
    final blocked = nodeRemovalBlockReason(index);
    if (blocked != null) return blocked;
    nodes.removeAt(index);
    if (index < activeIndex) activeIndex--;
    if (activeIndex >= nodes.length) {
      activeIndex = nodes.isEmpty ? 0 : nodes.length - 1;
    }
    // Notify before persisting: a dismissed Dismissible must leave the
    // tree on the next frame, not after the writes finish.
    notifyListeners();
    await _persist();
    await _syncTileConfig(activeNode);
    return '';
  }

  void setActive(int index) {
    if (index < 0 || index >= nodes.length || index == activeIndex) return;
    activeIndex = index;
    _persist();
    if (conn == ConnState.connected) {
      switchingTo = nodes[index].name;
      restart();
    }
    notifyListeners();
  }

  // ------------------------------------------------------------- preferences

  void setSplit(SplitMode mode) {
    if (mode == split) return;
    split = mode;
    _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  // ------------------------------------------------------------- app update

  /// Looks for a newer build than this one. Without [manual] the last answer
  /// is kept six hours before the network is asked again.
  Future<void> checkUpdate({bool manual = false}) async {
    if (updateChecking) return;
    if (!manual) {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt('updateCheckedAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - last < 6 * 3600 * 1000) return;
    }
    updateChecking = true;
    updateError = '';
    notifyListeners();
    try {
      final info = await fetchUpdateInfo();
      if (info == null) {
        updateError = '检查更新失败，请检查网络';
      } else {
        updateAvailable = compareVersions(info.version, kAppVersion) > 0
            ? info
            : null;
        if (updateAvailable == null) {
          updatePhase = '';
          updatePath = '';
        }
        final sp = await SharedPreferences.getInstance();
        await sp.setInt(
          'updateCheckedAt',
          DateTime.now().millisecondsSinceEpoch,
        );
      }
    } catch (_) {
      updateError = '检查更新失败，请检查网络';
    } finally {
      updateChecking = false;
      notifyListeners();
    }
  }

  /// Downloads the newer build's package for this device's ABI into the
  /// app's cache, checking its SHA-256, and leaves the path in [updatePath].
  Future<String> downloadUpdate() async {
    final info = updateAvailable;
    if (info == null) throw StateError('没有可用的更新');
    if (updatePhase == 'downloading') return updatePath;
    updatePhase = 'downloading';
    updateGot = 0;
    updateTotal = 0;
    updateError = '';
    notifyListeners();
    try {
      final abi = await YamabikoCore.abi();
      final path = await downloadUpdatePackage(
        info,
        abi,
        onProgress: (got, total) {
          updateGot = got;
          updateTotal = total;
          notifyListeners();
        },
      );
      updatePath = path;
      updatePhase = 'ready';
      notifyListeners();
      return path;
    } catch (e) {
      updatePhase = '';
      updateError = _cleanError(e.toString());
      notifyListeners();
      rethrow;
    }
  }

  /// Hands the downloaded package to the system installer. False when the
  /// system first has to be told that this app may install packages: that
  /// switch's screen was opened, and the answer is to tap 安装 again.
  Future<bool> installUpdate() async {
    if (updatePath.isEmpty) return false;
    if (!await YamabikoCore.canInstall()) {
      await YamabikoCore.openInstallSettings();
      return false;
    }
    return YamabikoCore.installApk(updatePath);
  }

  void setThemeMode(String v) {
    if (themeMode == v) return;
    themeMode = v;
    _persist();
    notifyListeners();
  }

  void setPalette(String v) {
    if (palette == v) return;
    palette = v;
    _persist();
    notifyListeners();
  }

  // ------------------------------------------------------------ per-app routing

  void setPerAppMode(String v) {
    if (perAppMode == v) return;
    perAppMode = v;
    // Priority 0 holds in every mode: switching to allow ticks pinned
    // apps in, switching to block unticks them from the exclusions.
    // (Like other per-app edits this reaches a running TUN on the next
    // connection; pin changes themselves hot-update, see setPerAppNode.)
    perApp = _withPinnedMembership(perApp, perAppMode);
    _persist();
    unawaited(_syncTilePerApp());
    notifyListeners();
  }

  void setPerApp(List<String> packages) {
    // A pinned app cannot be unticked out of the TUN (allow) or ticked
    // into the exclusions (block) from the 分应用代理 page either.
    perApp = _withPinnedMembership(packages, perAppMode);
    _persist();
    unawaited(_syncTilePerApp());
    notifyListeners();
  }

  /// [list] adjusted so every pinned app is inside the TUN under [mode]:
  /// allow gains the pinned packages, block loses them, off (everything
  /// is in anyway) keeps the list untouched for the next mode switch.
  List<String> _withPinnedMembership(List<String> list, String mode) {
    if (mode == 'allow') {
      final out = List<String>.from(list);
      for (final pkg in perAppNode.keys) {
        if (!out.contains(pkg)) out.add(pkg);
      }
      return out;
    }
    if (mode == 'block') {
      return [
        for (final pkg in list)
          if (!perAppNode.containsKey(pkg)) pkg,
      ];
    }
    return List<String>.from(list);
  }

  /// Whether the per-app list alone (priority 1) puts [pkg] in the TUN.
  bool _inTunByList(String pkg) => switch (perAppMode) {
    'allow' => perApp.contains(pkg),
    'block' => !perApp.contains(pkg),
    _ => true, // off: everything enters
  };

  /// Whether [pkg] effectively enters the TUN: a pin (priority 0) always
  /// does, otherwise the per-app list decides.
  bool _effectivelyInTun(String pkg) =>
      perAppNode.containsKey(pkg) || _inTunByList(pkg);

  /// Lane name for a node an application is pinned to. Lane names are
  /// lower-case [a-z0-9-]; node names may not be, so they are folded.
  static String appLaneName(String node) =>
      'app-${node.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}';

  /// The lanes perAppNode needs: lane name → node name, one per distinct
  /// node, in the order nodes were first pinned to (toSet keeps first
  /// occurrences, in pin order).
  Map<String, String> get appLanes => {
    for (final node in perAppNode.values.toSet()) appLaneName(node): node,
  };

  /// Pins [pkg] to [node] (null/empty: unpin, back to priority 1).
  ///
  /// The pin is priority 0: pinning auto-ticks the app in allow mode and
  /// auto-unticks it from the exclusions in block mode, so it always
  /// enters the TUN. Unpinning deliberately does not touch the per-app
  /// list — whatever the list says (including the tick pinning added)
  /// is the user's priority-1 setting from then on.
  ///
  /// While connected this applies without a manual reconnect: when TUN
  /// membership is unchanged the new lanes and the Kotlin package→node
  /// mapping are hot-synced (the node connects in the background, apps
  /// fall back to the default node until its lane is up); when
  /// membership changed (pinning an app that was outside the TUN, or
  /// unpinning one the list keeps outside) the TUN is rebuilt in the
  /// background instead. Returns '' or a notice for the UI; a failure
  /// never rolls the pin back.
  Future<String> setPerAppNode(String pkg, String? node) async {
    final pinning = node != null && node.isNotEmpty;
    // No same-node early return: re-picking the same node re-runs the
    // hot sync, which is the retry path after a failed one.
    final wasInTun = _effectivelyInTun(pkg);
    // Spread keeps pin order; assigning an existing key keeps its
    // position, a new key appends (the app's pin order), removing one
    // leaves the rest untouched.
    perAppNode = {...perAppNode};
    if (pinning) {
      perAppNode[pkg] = node;
      perApp = _withPinnedMembership(perApp, perAppMode);
    } else {
      perAppNode.remove(pkg);
    }
    final membershipChanged = wasInTun != _effectivelyInTun(pkg);
    await _persist();
    await _syncTileConfig(activeNode);
    notifyListeners();
    if (conn == ConnState.starting) {
      _appNodeSyncPending = true;
      _appNodeRestartPending = _appNodeRestartPending || membershipChanged;
      perAppNodeNotice = '正在连接，指定会在连接建立后自动应用。';
      notifyListeners();
      return perAppNodeNotice;
    }
    if (!isConnected) return '';
    if (membershipChanged) {
      unawaited(_restartForAppNode());
      return '分应用名单变化，正在后台重建连接…';
    }
    return _queueAppNodeSync();
  }

  int _appNodeSyncQueued = 0;

  /// Queues one hot sync behind any already running, so lane sets are
  /// applied in pin-change order. Each sync reads the current state
  /// when it runs, so a queued one always sends the latest pins.
  Future<String> _queueAppNodeSync() {
    _appNodeSyncQueued++;
    perAppNodeSyncing = true;
    notifyListeners();
    final task = _appNodeSyncChain.then((_) async {
      try {
        return await _hotSyncAppNode();
      } finally {
        _appNodeSyncQueued--;
        perAppNodeSyncing = _appNodeSyncQueued > 0;
        notifyListeners();
      }
    });
    _appNodeSyncChain = task.then<void>((_) {}, onError: (_) {});
    return task;
  }

  /// Applies the current pins to the running tunnel. Lanes first
  /// (POST /app-lanes: the core brings new app lanes up in the
  /// background, falling back to the default node until they answer),
  /// then the Kotlin package→node mapping — so a packet is never
  /// judged onto a lane the core has not been told about yet. The
  /// mapping is updated even when the lane POST fails: pinned apps
  /// then ride the fallback instead of silently keeping the old node.
  Future<String> _hotSyncAppNode() async {
    if (!isConnected) return ''; // next connection builds from state
    final problems = <String>[];
    try {
      final raw = await YamabikoCore.tunnelControl(
        'POST',
        '/app-lanes',
        jsonEncode({'lanes': appLanes}),
      );
      final w = jsonDecode(raw);
      final status = w is Map ? (w['status'] as num?)?.toInt() ?? 0 : 0;
      final body = w is Map ? '${w['body'] ?? ''}' : '';
      if (status == 200) {
        final live = LaneView.listFromStatus(body);
        if (live.isNotEmpty) lanesLive = live;
      } else {
        final msg = body.trim();
        problems.add(msg.isEmpty ? '节点通道下发失败（$status）' : msg);
      }
    } catch (e) {
      problems.add('节点通道下发失败：${_cleanError('$e')}');
    }
    try {
      final applied = await YamabikoCore.updatePerAppNode(
        Map<String, String>.from(perAppNode),
      );
      if (!applied) problems.add('应用映射更新失败：VPN 服务未在运行');
    } catch (e) {
      problems.add('应用映射更新失败：${_cleanError('$e')}');
    }
    if (!isConnected) return ''; // stopped mid-sync; state is saved
    if (problems.isEmpty) {
      perAppNodeNotice = '';
      notifyListeners();
      return '';
    }
    perAppNodeNotice =
        '指定已保存，热更新未完全生效（${problems.join('；')}），'
        '期间先按分应用规则走默认节点兜底。';
    notifyListeners();
    return perAppNodeNotice;
  }

  /// Rebuilds the TUN in the background after a pin changed who is in
  /// it. start() re-reads the pins, lanes and list, so no separate hot
  /// sync is needed on this path.
  Future<void> _restartForAppNode() async {
    await stop();
    perAppNodeNotice = '分应用名单变化，正在后台重建连接…';
    notifyListeners();
    await start();
    if (conn != ConnState.connected) {
      perAppNodeNotice = '后台重建连接失败，指定已保存，重新连接后生效。';
      notifyListeners();
    }
    // On success start() cleared the notice (or a pin made during the
    // rebuild is being applied and owns it now).
  }

  /// A pin changed while starting, now that the tunnel is up.
  Future<void> _applyPendingAppNode(bool rebuild) async {
    if (!isConnected) return;
    if (rebuild) {
      await _restartForAppNode();
    } else {
      await _queueAppNodeSync();
    }
  }

  void setIpLookup(bool v) {
    if (ipLookup == v) return;
    ipLookup = v;
    _persist();
    notifyListeners();
  }

  /// 省电模式: one path, no FEC, no port hop, no ip-api lookups. Those cost a
  /// handshake every 30 s, keepalive trains on idle paths and a 25 ms FEC
  /// tick — what drains the battery while the screen is off.
  void setBatterySaver(bool v) {
    if (batterySaver == v) return;
    batterySaver = v;
    _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  void setStreamsUdp(bool v) {
    if (streamsUdp == v) return;
    streamsUdp = v;
    _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  // ------------------------------------------------------------- 分流: names

  /// Replaces the name rules; a running tunnel picks them up on a restart.
  Future<void> setNameRules(List<NameRule> rules) async {
    nameRules = rules;
    await _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  // ---- 规则包（9 个域名列表，自动下载，每天检查更新） ----

  /// Where the pack and its manifest live: our own mirror of the upstream
  /// pack, same manifest format and file names.
  static const rulesPackBase = 'https://abraced.com/rules';

  /// The manifest's version (its date) and how many entries its lists hold.
  String rulesPackVersion = '';
  Map<String, int> rulesPackCounts = const {};
  bool rulesPackBusy = false;

  int get rulesPackTotal => rulesPackCounts.values.fold(0, (a, b) => a + b);

  /// Fetches manifest.json, downloads the lists the phone does not have in
  /// that exact form (first run: all of them), then points the list rules
  /// at files/lists/*. Returns "" or why it failed.
  Future<String> refreshRulesPack() async {
    if (rulesPackBusy) return '正在更新中';
    rulesPackBusy = true;
    notifyListeners();
    try {
      final dir = await YamabikoCore.filesDir();
      if (dir.isEmpty) return '取不到应用目录';
      final folder = Directory('$dir/lists');
      await folder.create(recursive: true);
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15)
        ..userAgent = 'yamabiko';
      try {
        final mRaw = await _packFetch(client, '$rulesPackBase/manifest.json');
        final m = jsonDecode(utf8.decode(mRaw));
        if (m is! Map) return '规则包清单格式不对';
        final lists = m['lists'] is List ? m['lists'] as List : const [];
        final counts = <String, int>{};
        final expected = {for (final l in kRuleLists) l.file: l.count};
        for (final e in lists) {
          if (e is! Map) continue;
          final file = '${e['file'] ?? ''}';
          final sha = '${e['sha256'] ?? ''}';
          if (file.isEmpty || sha.isEmpty) continue;
          // Only the lists this build uses; anything else in the manifest
          // (a list we dropped, say) is neither downloaded nor counted.
          final want = expected[file];
          if (want == null) continue;
          final count = (e['count'] as num?)?.toInt() ?? 0;
          if (count * 2 < want) {
            // The upstream list came out empty or gutted (greatfire went
            // to 0 entries on 2026-12-27 and took every node down with
            // it): keep the copy on disk and its old count, download
            // nothing. _syncPackRules also skips an empty file, so even
            // a phone that already took the empty copy stays connectable.
            counts[file] = rulesPackCounts[file] ?? want;
            continue;
          }
          counts[file] = count;
          final f = File('${folder.path}/$file');
          if (f.existsSync() && _shaOf(f) == sha && _listFileHasEntries(f)) {
            continue;
          }
          try {
            final bytes = await _packFetch(client, '$rulesPackBase/$file');
            if (bytes.isEmpty) continue;
            if (sha256.convert(bytes).toString() != sha) continue;
            // The manifest count can lie about a body whose sha matches:
            // count the entries that actually arrived before writing.
            if (_countListEntries(bytes) * 2 < want) continue;
            final tmp = File('${f.path}.tmp');
            await tmp.writeAsBytes(bytes, flush: true);
            await tmp.rename(f.path);
          } catch (_) {
            // One list failing keeps the old copy; next refresh picks it up.
          }
        }
        rulesPackVersion = '${m['version'] ?? ''}';
        if (counts.isNotEmpty) rulesPackCounts = counts;
        await _syncPackRules();
        final sp = await SharedPreferences.getInstance();
        await sp.setInt(
          'rulesPackCheckedAt',
          DateTime.now().millisecondsSinceEpoch,
        );
        await sp.setString('rulesPackVersion', rulesPackVersion);
        await sp.setString('rulesPackCounts', jsonEncode(rulesPackCounts));
        return '';
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      return _cleanError('$e');
    } finally {
      rulesPackBusy = false;
      notifyListeners();
    }
  }

  Future<List<int>> _packFetch(HttpClient c, String url) async {
    final req = await c
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 20));
    final resp = await req.close().timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      await resp.drain<void>();
      throw HttpException('HTTP ${resp.statusCode}');
    }
    final out = <int>[];
    await for (final chunk in resp.timeout(const Duration(seconds: 60))) {
      out.addAll(chunk);
    }
    return out;
  }

  static String _shaOf(File f) {
    try {
      return sha256.convert(f.readAsBytesSync()).toString();
    } catch (_) {
      return '';
    }
  }

  /// Whether one line of a list file is an entry, rather than blank, a
  /// comment, or the YAML `payload:` header. A list published empty is
  /// just that header (9 bytes), so byte length alone cannot tell.
  static bool _isListEntry(String raw) {
    final line = raw.trim();
    return line.isNotEmpty &&
        line != 'payload:' &&
        !line.startsWith('#') &&
        !line.startsWith('//') &&
        !line.startsWith(';');
  }

  /// How many entries a downloaded list body actually holds.
  static int _countListEntries(List<int> bytes) {
    var n = 0;
    final text = utf8.decode(bytes, allowMalformed: true);
    for (final raw in const LineSplitter().convert(text)) {
      if (_isListEntry(raw)) n++;
    }
    return n;
  }

  /// Whether the list file on disk holds any entry at all. Reads in
  /// chunks and stops at the first entry, so a healthy multi-megabyte
  /// list costs one chunk; only an empty or header-only file reads on.
  static bool _listFileHasEntries(File f) {
    RandomAccessFile? raf;
    try {
      raf = f.openSync();
      final len = raf.lengthSync();
      var read = 0;
      var carry = '';
      while (read < len) {
        final chunk = raf.readSync(65536);
        if (chunk.isEmpty) break;
        read += chunk.length;
        final lines = (carry + utf8.decode(chunk, allowMalformed: true)).split(
          '\n',
        );
        // The last piece may be a line split across chunks; hold it back
        // unless this was the end of the file.
        carry = read < len ? lines.removeLast() : '';
        for (final raw in lines) {
          if (_isListEntry(raw)) return true;
        }
      }
      return _isListEntry(carry);
    } catch (_) {
      return false;
    } finally {
      raf?.closeSync();
    }
  }

  /// Makes the list rules match the pack: one `list,<path>,<verdict>` per
  /// list on disk, in [kRuleLists] order (later wins), keeping the
  /// hand-written rules as they are. A list file with no entries gets no
  /// rule: the core refuses the whole config over an empty list, which
  /// once made every node unconnectable. Writes nothing when already
  /// right.
  Future<void> _syncPackRules() async {
    final dir = await YamabikoCore.filesDir();
    if (dir.isEmpty) return;
    final manual = [
      for (final r in nameRules)
        if (!r.isList) r,
    ];
    final want = <NameRule>[
      for (final l in kRuleLists)
        if (_listFileHasEntries(File('$dir/lists/${l.file}')))
          NameRule(NameRule.listKind, '$dir/lists/${l.file}', l.verdict),
    ];
    final custom = <NameRule>[
      for (final f in customSets.files)
        if (_listFileHasEntries(File(f.path)))
          NameRule(NameRule.listKind, f.path, f.verdict),
    ];
    final next = [...manual, ...want, ...custom];
    var same = next.length == nameRules.length;
    if (same) {
      for (var i = 0; i < next.length; i++) {
        final a = next[i], b = nameRules[i];
        if (a.kind != b.kind || a.value != b.value || a.verdict != b.verdict) {
          same = false;
          break;
        }
      }
    }
    if (same) return;
    await setNameRules(next);
  }

  /// The pack is checked at most once a day, quietly, when the app opens.
  Future<void> _autoRefreshRulesPack() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt('rulesPackCheckedAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (last != 0 && now - last < const Duration(days: 1).inMilliseconds) {
        return;
      }
      await refreshRulesPack();
    } catch (_) {}
  }

  /// GET /names/try?name=N — which way a name would go and why.
  Future<(String, String)> tryName(String name) async {
    final raw = await YamabikoCore.tunnelControl(
      'GET',
      '/names/try?name=${Uri.encodeQueryComponent(name)}',
      '',
    );
    final w = jsonDecode(raw);
    if (w is Map && w['status'] == 200) {
      final m = jsonDecode('${w['body'] ?? ''}');
      if (m is Map) return ('${m['verdict'] ?? ''}', '${m['by'] ?? ''}');
    }
    throw StateError('查询失败');
  }

  // ------------------------------------------------------------ 分流: lanes

  /// Adds or replaces a lane; a running tunnel picks it up on a restart.
  Future<void> setLane(String lane, String node) async {
    lanes = {...lanes, lane: node};
    await _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  Future<void> removeLane(String lane) async {
    if (!lanes.containsKey(lane)) return;
    lanes = {...lanes}..remove(lane);
    await _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  /// POST /switch?exit=NODE&lane=LANE — moves one lane to another node while
  /// the tunnel runs (the new node is reached beside the one in use). Returns
  /// "" on success, else the reason. The lane's choice is kept either way.
  Future<String> moveLane(String lane, String node) async {
    final raw = await YamabikoCore.tunnelControl(
      'POST',
      '/switch?exit=${Uri.encodeQueryComponent(node)}&lane=${Uri.encodeQueryComponent(lane)}',
      '',
    );
    final w = jsonDecode(raw);
    final status = w is Map ? (w['status'] as num?)?.toInt() ?? 0 : 0;
    final body = w is Map ? '${w['body'] ?? ''}' : '';
    if (status != 200) {
      final msg = body.trim();
      return msg.isEmpty ? '切换失败（$status）' : msg;
    }
    final live = LaneView.listFromStatus(body);
    if (live.isNotEmpty) lanesLive = live;
    lanes = {...lanes, lane: node};
    await _persist();
    notifyListeners();
    return '';
  }

  // ------------------------------------------------------ 分流: subscription

  /// Fetches [url] (the saved one when empty), parses its tsubasa:// links
  /// and replaces the nodes the last subscription gave. Returns "" on
  /// success, else the reason.
  Future<String> updateSubscription([String? url]) async {
    final u = (url ?? subUrl).trim();
    if (u.isEmpty) return '订阅链接为空';
    final Uri uri;
    try {
      uri = Uri.parse(u);
    } catch (_) {
      return '订阅链接无效';
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return '订阅链接需要 http(s)://';
    }
    String text;
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 20));
        req.headers.set('User-Agent', 'yamabiko');
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (resp.statusCode != 200) {
          return '订阅服务器返回 ${resp.statusCode}';
        }
        text = await resp
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 20));
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      return '订阅更新失败：${_cleanError('$e')}';
    }

    final parsed = parseSubscriptionText(text);
    if (parsed.isEmpty) return '订阅里没有 tsubasa:// 节点';

    final fresh = <NodeConfig>[];
    final seen = <String>{};
    for (final n in parsed) {
      if (seen.add(n.name)) fresh.add(n);
    }
    final oldNames = subNodes.toSet();
    // perAppNode is deliberately untouched: a pin whose node vanished
    // from the subscription is kept and falls back to the per-app rules
    // + default node until a node of that name returns. (Manual deletion
    // of a pinned-to node is blocked instead, see removeNode.)
    nodes = [
      for (final n in nodes)
        if (!oldNames.contains(n.name)) n,
      ...fresh,
    ];
    if (nodes.length > 0 && activeIndex >= nodes.length) activeIndex = 0;
    subNodes = fresh.map((n) => n.name).toList();
    subUrl = u;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    subUpdated =
        '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
    await _persist();
    await _syncTileConfig(activeNode);
    notifyListeners();
    if (conn == ConnState.connected) restart();
    return '';
  }

  /// The nodes a subscription body holds: plain or base64-wrapped tsubasa://
  /// links, one per line; other lines are skipped.
  static List<NodeConfig> parseSubscriptionText(String text) {
    var body = text.trim();
    if (!body.contains('tsubasa://')) {
      try {
        final dec = utf8.decode(
          base64Decode(body.replaceAll(RegExp(r'\s+'), '')),
        );
        if (dec.contains('tsubasa://')) body = dec;
      } catch (_) {}
    }
    final out = <NodeConfig>[];
    for (final line in body.split(RegExp(r'\r?\n'))) {
      final t = line.trim();
      if (!t.startsWith('tsubasa://')) continue;
      final n = NodeConfig.fromLink(t);
      if (n != null) out.add(n);
    }
    return out;
  }

  // --------------------------------------------------------------- rule book

  Future<void> _loadRuleBook() async {
    try {
      final info = await YamabikoCore.chnrouteInfo(); // "date|count"
      final p = info.split('|');
      chnrouteDate = p.isNotEmpty ? p[0] : '';
      chnrouteCount = p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0;
    } catch (_) {
      chnrouteDate = '';
      chnrouteCount = 0;
    }
  }

  /// Fetch a fresh China IPv4 list from Loyalsoldier/geoip's cn.txt (the
  /// iOS client's source). Returns "" on success, else the reason it failed.
  Future<String> refreshRuleBook() async {
    try {
      await YamabikoCore.updateChnroute();
    } catch (e) {
      return _cleanError(e.toString());
    }
    await _loadRuleBook();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt('ruleCheckedAt', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
    notifyListeners();
    return '';
  }

  /// The rule book refreshes itself every 7 days: when a launch finds the
  /// last successful fetch older than that, pull a new list quietly.
  Future<void> _autoRefreshRuleBook() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt('ruleCheckedAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (last != 0 && now - last < const Duration(days: 7).inMilliseconds) {
        return;
      }
      // A failed refresh stays silent and is retried on the next launch.
      await refreshRuleBook();
    } catch (_) {}
  }

  // ---------------------------------------------------------------- 端口跳跃

  /// Arm the hop timer: every hopInterval seconds the core is switched to the
  /// next exit of the spread through the control plane (relay.Client's
  /// SwitchTo is make-before-break: the TUN and routes never drop).
  void _startHop(NodeConfig node) {
    _stopHop();
    if (batterySaver) return;
    // With lanes the config lists the nodes themselves (the exits' spread is
    // not there to switch between), so there is nothing to hop over.
    if (lanes.isNotEmpty) return;
    // A relay-chain node is listed as itself (no exits spread), same reason.
    if (node.via.isNotEmpty) return;
    _hopNames = hopExitNames(node);
    _hopIndex = 0;
    if (_hopNames.length < 2) return;
    final secs = node.hopInterval < 1 ? 1 : node.hopInterval;
    _hopTimer = Timer.periodic(Duration(seconds: secs), (_) => _hop());
  }

  void _stopHop() {
    _hopTimer?.cancel();
    _hopTimer = null;
    _hopNames = const [];
    _hopIndex = 0;
  }

  Future<void> _hop() async {
    if (_hopNames.length < 2) return;
    _hopIndex = (_hopIndex + 1) % _hopNames.length;
    final name = _hopNames[_hopIndex];
    try {
      await YamabikoCore.tunnelControl(
        'POST',
        '/switch?exit=${Uri.encodeQueryComponent(name)}',
        '',
      );
    } catch (_) {}
  }

  // ---------------------------------------------------------------- log book

  /// Pulls what the core logged since the last call into [logBuf], the
  /// buffer the 诊断日志 page shows.
  Future<String> pullLogs() async {
    try {
      final fresh = await YamabikoCore.logs();
      if (fresh.trim().isNotEmpty) {
        final joined = logBuf.isEmpty ? fresh : '$logBuf\n$fresh';
        final lines = joined.split('\n');
        logBuf = lines.length <= 500
            ? joined
            : lines.sublist(lines.length - 500).join('\n');
      }
    } catch (_) {}
    notifyListeners();
    return logBuf;
  }

  // ------------------------------------------------------------------ metrics

  bool _foreground = true;

  /// Told by the app's lifecycle when it leaves or returns to the screen.
  /// Only the Flutter-side polling stops off screen; the tunnel, port hopping
  /// and every data-plane path keep running at full speed in the background.
  void setForeground(bool v) {
    if (_foreground == v) return;
    _foreground = v;
    if (v) {
      if (conn == ConnState.connected) {
        _startPolling();
      } else {
        unawaited(_adoptRunningVpn());
      }
    } else {
      _stopPolling();
    }
  }

  void _startPolling() {
    _stopPolling();
    _polling = true;
    _pollTimer = Timer.periodic(
      _foreground ? const Duration(seconds: 1) : const Duration(seconds: 15),
      (_) => _poll(),
    );
    _poll(); // first sample immediately
  }

  void _stopPolling() {
    _polling = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  bool _pollBusy = false;

  /// One poll at a time: the control plane is in-process and a slow answer
  /// (the speed test holds it for up to thirty seconds) must not let the
  /// timer stack a second poll on top of the first.
  Future<void> _poll() async {
    if (_pollBusy) return;
    _pollBusy = true;
    try {
      await _pollOnce();
    } finally {
      _pollBusy = false;
    }
  }

  Future<void> _pollOnce() async {
    if (!_polling) return;
    // Detect the tunnel having ended on its own (the core's last path gone).
    try {
      final running = await YamabikoCore.tunnelRunning();
      if (!running) {
        var err = '';
        try {
          err = await YamabikoCore.lastError();
        } catch (_) {}
        // The notification's 断开 action lowers the tunnel without the app
        // knowing: take that as a stop by the user, not as a tunnel failure.
        var byUser = false;
        try {
          byUser = await YamabikoCore.takeUserStop();
        } catch (_) {}
        _stopPolling();
        _stopHop();
        _vpnExpected = false;
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        if (byUser) {
          _settleStopped();
          notifyListeners();
          return;
        }
        conn = ConnState.error;
        paths = const [];
        lastError = err.isNotEmpty ? _cleanError(err) : '连接已断开';
        notifyListeners();
        return;
      }
    } catch (_) {}

    // The system can take the VPN down under us (revoked, another VPN
    // raised): stop saying connected when the interface is gone.
    if (_vpnExpected) {
      try {
        final v = await YamabikoCore.vpnActive();
        if (!v) {
          // The notification's 断开 action also lands here, between the
          // adapter coming down and the core reporting it: a stop, not a fault.
          var byUser = false;
          try {
            byUser = await YamabikoCore.takeUserStop();
          } catch (_) {}
          _stopPolling();
          _stopHop();
          _vpnExpected = false;
          try {
            await YamabikoCore.stopVpn();
          } catch (_) {}
          if (byUser) {
            _settleStopped();
            notifyListeners();
            return;
          }
          conn = ConnState.error;
          paths = const [];
          lastError = '系统 VPN 已断开 —— 再点「连接」重试';
          notifyListeners();
          return;
        }
      } catch (_) {}
    }

    // The tunnel's control plane, in process (no port is open): the status
    // body carries both the stats and the per-path table (multi-path
    // sessions only).
    StatsSnapshot? s;
    String? activeNow;
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/status', '');
      if (raw.isNotEmpty) {
        final w = jsonDecode(raw);
        if (w is Map && w['status'] == 200) {
          final body = (w['body'] as String?) ?? '';
          paths = PathStat.listFromStatus(body);
          lanesLive = LaneView.listFromStatus(body);
          try {
            final m = jsonDecode(body);
            if (m is Map) {
              activeNow = m['active'] as String?;
              if (m['transport'] is String) {
                wireTransport = m['transport'] as String;
              }
              final streamsFlag = m['streams'] is bool ? m['streams'] as bool : null;
              final streamsOpen = (m['streams_open'] as num?)?.toInt();
              if (m['stats'] is Map) {
                final rawStats = StatsSnapshot.tryDecode(jsonEncode(m['stats']));
                s = rawStats?.withStatus(
                  wireTransport: wireTransport,
                  streamsAvailable: streamsFlag,
                  streamsOpen: streamsOpen,
                );
              }
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    // The day's ledger (hosts, hours, direct vs proxy) every fourth poll; a
    // multi-day span (7 / 30 days of detail) is heavier to build and to read,
    // so it refreshes every twentieth poll instead (a span is fetched at once
    // when it is chosen).
    _trafficTick++;
    final span = trafficRangeDays;
    if (traffic == null || _trafficTick % (span == 1 ? 4 : 20) == 0) {
      await _pollTraffic();
    }

    // The names desk (counters, recent decisions) every other poll, and the
    // live connections while the 连接 view is on screen.
    _namesTick++;
    if (namesReport == null || _namesTick % 2 == 0) {
      await _pollNames();
    }
    if (watchFlows) await _pollFlows();

    if (s == null) {
      notifyListeners();
      return;
    }

    final now = DateTime.now();
    // Fold the snapshot into the running totals. A counter below the last
    // reading is a fresh client in the core (an exit move through /switch),
    // whose value is what it has counted so far -- not a counter running
    // backwards. When the status names another exit than last time, the move
    // is plain: the snapshot is a new client's counters whatever their size.
    final moved =
        activeNow != null && _lastActive != null && activeNow != _lastActive;
    if (moved) {
      totals.startClient(s);
    } else {
      totals.fold(s);
    }
    _lastActive = activeNow ?? _lastActive;
    if (_lastSample != null) {
      final dt = now.difference(_lastSample!).inMilliseconds / 1000.0;
      if (dt > 0.2) {
        final dUp = _delta(s.bytesUp, _lastBytesUp).clamp(0, 1 << 40);
        final dDown = _delta(s.bytesDown, _lastBytesDown).clamp(0, 1 << 40);
        // smooth toward the new instant value rather than jumping
        final newUp = dUp * 8 / 1000 / dt;
        final newDown = dDown * 8 / 1000 / dt;
        upKbps = upKbps * 0.4 + newUp * 0.6;
        downKbps = downKbps * 0.4 + newDown * 0.6;
        speedHistory.add(
          SpeedPoint(now.millisecondsSinceEpoch / 1000, downKbps, upKbps),
        );
        if (speedHistory.length > _historyMax) {
          speedHistory.removeRange(0, speedHistory.length - _historyMax);
        }
      }
    }
    _lastBytesUp = s.bytesUp;
    _lastBytesDown = s.bytesDown;
    _lastSample = now;
    stats = s;
    lossHistory.add(LossSample(now, totalRecovered, totalDelivered));
    lossHistory.removeWhere(
      (e) => now.difference(e.at) > const Duration(seconds: 61),
    );
    notifyListeners();
  }

  Future<void> _pollNames() async {
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/names', '');
      if (raw.isEmpty) return;
      final w = jsonDecode(raw);
      if (w is Map && w['status'] == 200) {
        final rep = NamesReport.tryDecode('${w['body'] ?? ''}');
        if (rep != null) namesReport = rep;
      }
    } catch (_) {}
  }

  Future<void> _pollFlows() async {
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/flows', '');
      if (raw.isEmpty) return;
      final w = jsonDecode(raw);
      if (w is Map && w['status'] == 200) {
        flows = FlowRow.listFrom('${w['body'] ?? ''}');
      }
    } catch (_) {}
  }

  Future<void> _pollTraffic() async {
    final days = trafficRangeDays;
    try {
      final raw = await YamabikoCore.tunnelControl(
        'GET',
        days == 1 ? '/traffic' : '/traffic?days=$days',
        '',
      );
      if (raw.isEmpty) return;
      final w = jsonDecode(raw);
      if (w is Map && w['status'] == 200) {
        final snap = TrafficSnapshot.tryDecode((w['body'] as String?) ?? '');
        if (snap != null) {
          _trafficSpans[days] = snap;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  void setTrafficRangeDays(int v) {
    if (trafficRangeDays == v) return;
    trafficRangeDays = v;
    notifyListeners();
    if (conn == ConnState.connected) unawaited(_pollTraffic());
  }

  void _resetMetrics() {
    lossHistory.clear();
    _lastBytesUp = 0;
    _lastBytesDown = 0;
    totals.reset();
    _lastSample = null;
    _lastActive = null;
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
  }

  String _cleanError(String e) {
    e = e.replaceAll(RegExp(r'^PlatformException[^:]*:\s*'), '');
    e = e.replaceAll(RegExp(r'\[yamabiko_core\]\s*'), '');
    e = e.trim();
    if (e.contains('UDP timed out') ||
        e.contains('no answer to the handshake')) {
      e = '$e\n提示：节点没有回应——节点的连接密钥可能已更换（重新导入节点链接），或当前网络不通 UDP。';
    }
    return e;
  }

  // ---- 组网 (mesh) state & actions (MVP + Phase 2) ----
  MeshState meshState = MeshState.empty();
  bool meshSupported = true;
  bool meshBusy = false;
  bool meshRouteUpdating = false;
  String meshError = '';

  String get meshSummaryLine {
    if (!meshSupported) return '待同步核心支持 /mesh';
    if (!meshState.joined) return '未加入组网 · 轻点配置';
    return '已加入 · ${meshState.peers.length} 台对端设备';
  }

  Future<void> refreshMesh() async {
    final res = await MeshApi.fetch();
    meshSupported = res.supported;
    meshState = res.state;
    meshError = res.error;
    notifyListeners();
  }

  Future<(String, String?)> beginMeshNetwork(String name) async {
    meshBusy = true;
    meshError = '';
    notifyListeners();
    try {
      final key = await MeshApi.begin(name);
      await refreshMesh();
      return (key, null);
    } catch (e) {
      final msg = friendlyMeshError('$e');
      meshError = msg;
      return ('', msg);
    } finally {
      meshBusy = false;
      notifyListeners();
    }
  }

  Future<String?> joinMeshNetwork(String line, String name) async {
    meshBusy = true;
    meshRouteUpdating = true;
    meshError = '';
    notifyListeners();
    try {
      await MeshApi.join(line, name);
      await refreshMesh();
      return null;
    } catch (e) {
      final msg = friendlyMeshError('$e');
      meshError = msg;
      return msg;
    } finally {
      meshBusy = false;
      meshRouteUpdating = false;
      notifyListeners();
    }
  }

  Future<String?> leaveMeshNetwork({String sharedId = ''}) async {
    meshBusy = true;
    meshRouteUpdating = true;
    meshError = '';
    notifyListeners();
    try {
      await MeshApi.leave(sharedId: sharedId);
      await refreshMesh();
      return null;
    } catch (e) {
      final msg = friendlyMeshError('$e');
      meshError = msg;
      return msg;
    } finally {
      meshBusy = false;
      meshRouteUpdating = false;
      notifyListeners();
    }
  }

  Future<(String, String?)> inviteMesh(String can, {String at = ''}) async {
    meshBusy = true;
    notifyListeners();
    try {
      final line = await MeshApi.invite(can, at: at);
      await refreshMesh();
      return (line, null);
    } catch (e) {
      return ('', friendlyMeshError('$e'));
    } finally {
      meshBusy = false;
      notifyListeners();
    }
  }

  Future<(String, String?)> shareMesh(List<MeshGrant> only) async {
    meshBusy = true;
    notifyListeners();
    try {
      final line = await MeshApi.share(only);
      await refreshMesh();
      return (line, null);
    } catch (e) {
      return ('', friendlyMeshError('$e'));
    } finally {
      meshBusy = false;
      notifyListeners();
    }
  }

  Future<String?> regrantMesh(String whoId, List<MeshGrant> only) async {
    meshBusy = true;
    notifyListeners();
    try {
      await MeshApi.regrant(whoId, only);
      await refreshMesh();
      return null;
    } catch (e) {
      return friendlyMeshError('$e');
    } finally {
      meshBusy = false;
      notifyListeners();
    }
  }

  Future<String?> removeMeshMachine(String whoId) async {
    meshBusy = true;
    notifyListeners();
    try {
      // Keep machines that joined by this one's word alone: removing one
      // stale identity must not cascade into removing its dependents.
      final stay = await MeshApi.withMachine(whoId);
      await MeshApi.removeMachine(whoId, stay: stay);
      await refreshMesh();
      return null;
    } catch (e) {
      return friendlyMeshError('$e');
    } finally {
      meshBusy = false;
      notifyListeners();
    }
  }

  /// Removes selected stale/offline peers, guests, or pending invitations.
  /// Dependents that were not selected are kept (`stay`); selected
  /// dependents removed by cascade are counted once. Returns
  /// `(removedCount, firstError)`.
  Future<(int, String?)> cleanupUnusedMeshNodes(
    List<String> ids, {
    String key = '',
  }) async {
    meshBusy = true;
    notifyListeners();
    final selected = ids.toSet();
    final removedIds = <String>{};
    String? firstErr;
    try {
      for (final id in ids) {
        if (removedIds.contains(id)) continue;
        try {
          final withIds = await MeshApi.withMachine(id);
          await MeshApi.removeMachine(
            id,
            stay: meshCleanupStayIds(withIds, selected),
            key: key.trim(),
          );
          removedIds.add(id);
          removedIds.addAll(withIds.where(selected.contains));
        } catch (e) {
          firstErr ??= friendlyMeshError('$e');
        }
      }
      await refreshMesh();
      return (removedIds.length, firstErr);
    } finally {
      meshBusy = false;
      notifyListeners();
    }
  }

  Future<String?> renameMeshMachine(String whoId, String newName) async {
    meshBusy = true;
    notifyListeners();
    try {
      await MeshApi.rename(whoId, newName);
      await refreshMesh();
      return null;
    } catch (e) {
      return friendlyMeshError('$e');
    } finally {
      meshBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stopPolling();
    super.dispose();
  }
}

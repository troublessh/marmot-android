// Yamabiko Android client — 应用单独节点 (per-app pinned node), dashboard.
//
// 指定某个应用走单独一条隧道: the app is pinned to one saved node while
// everything else follows 分应用代理 + the default node. A pin is
// priority 0, above the per-app list (priority 1): AppState keeps pinned
// apps inside the TUN and hot-updates lane/mapping changes while
// connected, so this card never asks for a manual reconnect. The core
// runs one app-<folded node> lane per distinct node (apps sharing a
// node share the session), so the cost is in distinct nodes, not in
// pinned apps. LAN addresses always go direct and are not affected.
//
// Display order is pin order: groups appear in the order their node was
// first pinned to, apps inside a group in the order they were pinned.
// AppState.perAppNode is insertion-ordered and persisted as-is; this
// card must not sort it.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

// The palette accent (Nozomi blue by default). YamabikoColors.green is
// that accent despite the name; never hard-code a green here.
Color get _accent => YamabikoColors.green;

/// Country of a node, from what its name says. Kept in this file (not
/// geo.dart) so the card can group by country without touching the
/// shared nodeFlag() the node/run pages use; the table is a superset
/// of geo.dart's codes, so the two never disagree on a flag.
class _Country {
  final String code; // ISO alpha-2, '' for 其他
  final String name; // 中文国家名
  final List<String> keywords; // place / country words, lower-case
  const _Country(this.code, this.name, this.keywords);

  String get flag {
    if (code.length != 2) return '🌐';
    return String.fromCharCodes([
      0x1F1E6 + code.codeUnitAt(0) - 0x41,
      0x1F1E6 + code.codeUnitAt(1) - 0x41,
    ]);
  }
}

const _otherCountry = _Country('', '其他', []);

const List<_Country> _countries = [
  _Country('HK', '香港', ['香港', 'hong kong', 'hongkong']),
  _Country('US', '美国', ['美国', 'usa', 'united states', 'lax', 'sfo', 'los angeles', 'san francisco', '洛杉矶', '圣何塞', '硅谷', '纽约', '西雅图', '芝加哥', '达拉斯']),
  _Country('JP', '日本', ['日本', 'osaka', 'tokyo', 'japan', '东京', '大阪']),
  _Country('GB', '英国', ['英国', 'uk', 'london', 'united kingdom', 'britain', 'england', '伦敦']),
  _Country('DE', '德国', ['德国', 'germany', 'frankfurt', 'berlin', '法兰克福', '柏林']),
  _Country('KR', '韩国', ['韩国', 'seoul', 'korea', '首尔']),
  _Country('SG', '新加坡', ['新加坡', 'singapore', '狮城']),
  _Country('IN', '印度', ['印度', 'india', 'mumbai', '孟买']),
  _Country('FR', '法国', ['法国', 'france', 'paris', '巴黎']),
  _Country('NL', '荷兰', ['荷兰', 'netherlands', 'amsterdam', 'holland', '阿姆斯特丹']),
  _Country('IT', '意大利', ['意大利', 'italy', 'milan', '米兰']),
  _Country('TW', '台湾', ['台湾', 'taiwan', 'taipei', '台北']),
  _Country('CA', '加拿大', ['加拿大', 'canada', 'toronto', 'vancouver', '多伦多', '温哥华']),
  _Country('AU', '澳大利亚', ['澳大利亚', 'australia', 'sydney', '澳洲', '悉尼']),
  _Country('CH', '瑞士', ['瑞士', 'switzerland', 'zurich', '苏黎世']),
  _Country('SE', '瑞典', ['瑞典', 'sweden', 'stockholm', '斯德哥尔摩']),
  _Country('FI', '芬兰', ['芬兰', 'finland', 'helsinki', '赫尔辛基']),
  _Country('ES', '西班牙', ['西班牙', 'spain', 'madrid', '马德里']),
  _Country('PL', '波兰', ['波兰', 'poland', 'warsaw', '华沙']),
  _Country('TR', '土耳其', ['土耳其', 'turkey', 'turkiye', 'türkiye', 'istanbul', '伊斯坦布尔']),
  _Country('AE', '阿联酋', ['阿联酋', 'uae', 'dubai', '迪拜']),
  _Country('TH', '泰国', ['泰国', 'thailand', 'bangkok', '曼谷']),
  _Country('VN', '越南', ['越南', 'vietnam', 'viet nam', '胡志明', '河内']),
  _Country('MY', '马来西亚', ['马来西亚', 'malaysia', '吉隆坡']),
  _Country('ID', '印度尼西亚', ['印度尼西亚', 'indonesia', '印尼', '雅加达']),
  _Country('PH', '菲律宾', ['菲律宾', 'philippines', 'manila', '马尼拉']),
  _Country('BR', '巴西', ['巴西', 'brazil', '圣保罗']),
  _Country('MX', '墨西哥', ['墨西哥', 'mexico']),
  _Country('ZA', '南非', ['南非', 'south africa']),
  _Country('RU', '俄罗斯', ['俄罗斯', 'russia', 'moscow', '莫斯科']),
  _Country('UA', '乌克兰', ['乌克兰', 'ukraine', 'kyiv', 'kiev', '基辅']),
  _Country('IE', '爱尔兰', ['爱尔兰', 'ireland', 'dublin', '都柏林']),
  _Country('NO', '挪威', ['挪威', 'norway', 'oslo', '奥斯陆']),
  _Country('DK', '丹麦', ['丹麦', 'denmark', 'copenhagen', '哥本哈根']),
  _Country('AT', '奥地利', ['奥地利', 'austria', 'vienna', '维也纳']),
  _Country('BE', '比利时', ['比利时', 'belgium', 'brussels', '布鲁塞尔']),
  _Country('CZ', '捷克', ['捷克', 'czech', 'czechia', 'prague', '布拉格']),
  _Country('RO', '罗马尼亚', ['罗马尼亚', 'romania', 'bucharest', '布加勒斯特']),
  _Country('BG', '保加利亚', ['保加利亚', 'bulgaria', 'sofia', '索非亚']),
  _Country('HR', '克罗地亚', ['克罗地亚', 'croatia', 'zagreb', '萨格勒布']),
  _Country('LT', '立陶宛', ['立陶宛', 'lithuania', 'vilnius', '维尔纽斯']),
  _Country('LV', '拉脱维亚', ['拉脱维亚', 'latvia', 'riga', '里加']),
  _Country('EE', '爱沙尼亚', ['爱沙尼亚', 'estonia', 'tallinn', '塔林']),
  _Country('IS', '冰岛', ['冰岛', 'iceland', 'reykjavik', '雷克雅未克']),
  _Country('PT', '葡萄牙', ['葡萄牙', 'portugal', 'lisbon', '里斯本']),
  _Country('GR', '希腊', ['希腊', 'greece', 'athens', '雅典']),
  _Country('HU', '匈牙利', ['匈牙利', 'hungary', 'budapest', '布达佩斯']),
  _Country('SK', '斯洛伐克', ['斯洛伐克', 'slovakia', 'bratislava']),
  _Country('SI', '斯洛文尼亚', ['斯洛文尼亚', 'slovenia', 'ljubljana']),
  _Country('NZ', '新西兰', ['新西兰', 'new zealand', 'auckland', '奥克兰']),
  _Country('AR', '阿根廷', ['阿根廷', 'argentina', '布宜诺斯艾利斯']),
  _Country('CL', '智利', ['智利', 'chile', 'santiago', '圣地亚哥']),
  _Country('CO', '哥伦比亚', ['哥伦比亚', 'colombia', 'bogota', '波哥大']),
  _Country('PE', '秘鲁', ['秘鲁', 'peru', 'lima', '利马']),
  _Country('EG', '埃及', ['埃及', 'egypt', 'cairo', '开罗']),
  _Country('NG', '尼日利亚', ['尼日利亚', 'nigeria', 'lagos']),
  _Country('KE', '肯尼亚', ['肯尼亚', 'kenya', 'nairobi', '内罗毕']),
  _Country('IL', '以色列', ['以色列', 'israel', 'tel aviv', '特拉维夫']),
  _Country('SA', '沙特', ['沙特', 'saudi', '沙特阿拉伯', '利雅得']),
  _Country('QA', '卡塔尔', ['卡塔尔', 'qatar', 'doha', '多哈']),
  _Country('KW', '科威特', ['科威特', 'kuwait']),
  _Country('PK', '巴基斯坦', ['巴基斯坦', 'pakistan', '卡拉奇']),
  _Country('BD', '孟加拉', ['孟加拉', 'bangladesh', 'dhaka', '孟加拉国', '达卡']),
  _Country('LK', '斯里兰卡', ['斯里兰卡', 'sri lanka', '科伦坡']),
  _Country('NP', '尼泊尔', ['尼泊尔', 'nepal', 'kathmandu', '加德满都']),
  _Country('KH', '柬埔寨', ['柬埔寨', 'cambodia', 'phnom penh', '金边']),
  _Country('MM', '缅甸', ['缅甸', 'myanmar', 'burma', '仰光']),
  _Country('LA', '老挝', ['老挝', 'laos', 'vientiane', '万象']),
  _Country('MN', '蒙古', ['蒙古', 'mongolia', 'ulaanbaatar', '乌兰巴托']),
  _Country('KZ', '哈萨克斯坦', ['哈萨克斯坦', 'kazakhstan', 'almaty', '阿拉木图']),
  _Country('CN', '中国', ['中国', 'china', 'beijing', 'shanghai', '北京', '上海', '广州', '深圳', '内蒙古']),
  _Country('MO', '澳门', ['澳门', 'macau', 'macao']),
  _Country('RS', '塞尔维亚', ['塞尔维亚', 'serbia', 'belgrade', '贝尔格莱德']),
];

/// Two/three-letter tokens that are also plain English words: only read
/// as a country when shouted (IN/US/IT…), leading the name, or carrying
/// a digit (in-01), never mid-sentence ("made in …").
const Set<String> _ambiguousCodes = {'in', 'us', 'it', 'at', 'be', 'no', 'my', 'id'};

final Map<String, _Country> _countryCache = {};

_Country _countryOf(String nodeName) {
  final cached = _countryCache[nodeName];
  if (cached != null) return cached;
  final found = _detectCountry(nodeName);
  _countryCache[nodeName] = found;
  return found;
}

_Country _detectCountry(String nodeName) {
  // A relay name ("Serverhost-LAX-via-Oracle-A1-Osaka") groups by its
  // exit, so only the half before the via marker is read; the whole
  // name lets the relay half's longer place word (osaka) outrank the
  // exit's (lax) and the node lands in the relay's country group.
  // geo.dart's _detectCode does the same; keep the two in step.
  final via = RegExp(
    r'^(.*?)[-_ ]via[-_ ](.+)$',
    caseSensitive: false,
  ).firstMatch(nodeName.trim());
  final name = (via?.group(1) ?? nodeName).trim();
  if (name.isEmpty) return _otherCountry;
  final lower = name.toLowerCase();

  // 1) Place/country words first, longest match wins: 印度尼西亚 beats
  //    the 印度 inside it, 内蒙古 beats 蒙古, and "Russia"/"India" are
  //    settled here before any two-letter code is even looked at.
  //    English words need letter boundaries on both sides, so the
  //    "us" in Russia / "in" in India can never fire.
  _Country? best;
  var bestLen = -1;
  var bestAt = 1 << 30;
  for (final c in _countries) {
    for (final kw in c.keywords) {
      int at;
      if (RegExp(r'^[a-z]').hasMatch(kw)) {
        final pattern = kw
            .split(' ')
            .map(RegExp.escape)
            .join(r'[\s_-]+');
        final m = RegExp(
          '(^|[^a-z])$pattern(?![a-z])',
        ).firstMatch(lower);
        if (m == null) continue;
        at = m.start + (m.group(1)?.length ?? 0);
      } else {
        at = lower.indexOf(kw);
        if (at < 0) continue;
      }
      if (kw.length > bestLen || (kw.length == bestLen && at < bestAt)) {
        best = c;
        bestLen = kw.length;
        bestAt = at;
      }
    }
  }
  if (best != null) return best;

  // 2) Bare country-code tokens (HK, US-01, hk01, node_JP, UK…),
  //    delimited by non-letters; first one in the name wins.
  final byCode = {for (final c in _countries) c.code.toLowerCase(): c};
  byCode['uk'] = byCode['gb']!;
  var first = true;
  for (final m in RegExp(r'[A-Za-z]+[0-9]*').allMatches(name)) {
    final token = m.group(0)!;
    final letters = RegExp(r'^[A-Za-z]+').firstMatch(token)!.group(0)!;
    final hasDigit = token.length > letters.length;
    // A code glued to more letters (HKcloudx) is not a code; a code
    // carrying digits (HK01) is.
    if (letters.length <= 3) {
      final c = byCode[letters.toLowerCase()];
      if (c != null) {
        final shouted = letters == letters.toUpperCase();
        final ambiguous = _ambiguousCodes.contains(letters.toLowerCase());
        if (shouted || hasDigit || first || !ambiguous) return c;
      }
    }
    first = false;
  }

  // 3) Oracle's A1 shape (Oracle-A1, a1-osaka): the user's A1 lives in
  //    Osaka, but a bare "a1" says nothing on its own, so it only
  //    counts next to oracle/osaka. Last, so an explicit place or code
  //    in the name (Oracle-A1-HK) still wins. geo.dart has the same
  //    rule; keep the two in step.
  final tokens = {
    for (final m in RegExp(r'[a-z]+[0-9]*').allMatches(lower)) m.group(0)!,
  };
  if (tokens.contains('a1') &&
      (tokens.contains('oracle') || tokens.contains('osaka'))) {
    return _countries.firstWhere((c) => c.code == 'JP');
  }
  return _otherCountry;
}

String _flagOf(String nodeName) => _countryOf(nodeName).flag;

/// Connection status of one pinned-node group, for its header dot.
enum _GroupStatus { ok, warn, off }

({ _GroupStatus status, String label }) _groupStatus(
  AppState s, {
  required String node,
  required bool missing,
  required LaneView? lane,
}) {
  if (missing) return (status: _GroupStatus.warn, label: '异常 · 兜底中');
  if (!s.isConnected) return (status: _GroupStatus.off, label: '断开');
  if (lane == null) return (status: _GroupStatus.warn, label: '连接中');
  if (lane.closed ||
      lane.starting ||
      lane.problem.isNotEmpty ||
      (lane.exit.isNotEmpty && lane.exit != node)) {
    return (status: _GroupStatus.warn, label: '异常 · 兜底中');
  }
  return (status: _GroupStatus.ok, label: '正常');
}

Color _statusColor(BuildContext context, _GroupStatus status) =>
    switch (status) {
      _GroupStatus.ok => const Color(0xFF2E9E5B),
      _GroupStatus.warn => YamabikoColors.orange,
      _GroupStatus.off => YamabikoColors.muted(context),
    };

class _StatusDot extends StatelessWidget {
  final Color color;
  const _StatusDot(this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Latency text for the node picker: measured ms, 超时 for a probe that
/// got no answer, 未测 when never probed. Both unmeasured forms sort
/// last. A relay node's probe only reaches its first relay, so it is
/// labelled 中转 (and sorts with the unmeasured — see
/// [AppState.latencyRank]); the connected relay node shows the
/// tunnel's end-to-end RTT, labelled 出口.
String _latencyText(AppState s, NodeConfig n) {
  final r = s.latencyOf(n);
  if (!r.probed) return '未测';
  final ms = r.ms;
  if (ms == null) {
    return r.kind == LatencyKind.relayHop ? '中转超时' : '超时';
  }
  return switch (r.kind) {
    LatencyKind.direct => '$ms ms',
    LatencyKind.relayHop => '中转 $ms ms',
    LatencyKind.endToEnd => '出口 $ms ms',
  };
}

Color _latencyColor(BuildContext context, AppState s, NodeConfig n) {
  final r = s.latencyOf(n);
  final ms = r.ms;
  // A relay-hop figure is not an exit latency; never colour it as one.
  if (ms == null || r.kind == LatencyKind.relayHop) {
    return YamabikoColors.muted(context);
  }
  if (ms < 120) return const Color(0xFF2E9E5B);
  if (ms < 300) return YamabikoColors.orange;
  return YamabikoColors.red;
}

class _AppInfo {
  final String package;
  final String label;
  final String icon;
  const _AppInfo(this.package, this.label, this.icon);
}

/// Installed apps, loaded once per process and kept resident: the
/// dashboard card is recycled by its ListView, and re-running the async
/// enumeration on every rebuild left _apps empty for ~1s, flashing the
/// letter placeholder over every pinned icon. The card and the 选应用
/// sheet share this cache; once it is warm both seed synchronously.
List<_AppInfo>? _appsCache;
Map<String, _AppInfo>? _appsByPackageCache;
Future<List<_AppInfo>>? _appsFuture;

Future<List<_AppInfo>> _loadApps() {
  final cached = _appsCache;
  if (cached != null) return Future.value(cached);
  return _appsFuture ??= _fetchApps().then((list) {
    if (list.isNotEmpty) {
      _appsCache = list;
      _appsByPackageCache = {for (final a in list) a.package: a};
    } else {
      // A failed/empty enumeration is not cached, so the next open
      // retries instead of showing placeholders for the whole session.
      _appsFuture = null;
    }
    return list;
  });
}

/// Loads installed apps the same way 分应用代理 does (package/label/icon,
/// de-duplicated by package).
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
    final seen = <String>{};
    list.retainWhere((a) => seen.add(a.package));
    return list;
  } catch (_) {
    return [];
  }
}

/// The one bottom-sheet style both pickers use: card-coloured surface
/// (dark card in dark theme), large top radius, accent inside. Height
/// is capped at 70% of the screen however many apps/nodes there are;
/// the list inside scrolls, title/search/cancel stay fixed.
Future<T?> _showSheet<T>(BuildContext context, WidgetBuilder builder) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.70,
    ),
    backgroundColor: dark ? YamabikoColors.cardDark : YamabikoColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: builder,
  );
}

class _SheetShell extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  const _SheetShell({required this.title, this.subtitle, required this.child});

  @override
  Widget build(BuildContext context) {
    final bottom =
        MediaQuery.viewInsetsOf(context).bottom +
        MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: YamabikoColors.muted(context).withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Fixed header: capped lines so a long app name cannot push
          // the sheet past its height limit.
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: YamabikoColors.muted(context),
              ),
            ),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _AppIcon extends StatelessWidget {
  final _AppInfo app;
  final double size;
  const _AppIcon(this.app, {this.size = 36});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Letter placeholder, only for an app with no icon file (or one
    // that fails to load) — never while the real icon is on its way.
    Widget letterTile() {
      final letter = app.label.isEmpty ? '?' : app.label.substring(0, 1);
      return Container(
        width: size,
        height: size,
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

    if (app.icon.isEmpty) return letterTile();
    // No existsSync in build (a stat per icon per rebuild); a missing
    // file falls back through errorBuilder instead. cacheWidth pins
    // the decode to the displayed size, so a recycled tile reuses the
    // exact ImageCache entry and gaplessPlayback keeps the old frame
    // up until the new one is ready — no placeholder flash.
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.file(
        File(app.icon),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: px,
        cacheHeight: px,
        errorBuilder: (context, error, stackTrace) => letterTile(),
      ),
    );
  }
}

/// Node-name capsule: soft accent fill, accent text, fully round.
class _NodeCapsule extends StatelessWidget {
  final String text;
  const _NodeCapsule(this.text);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: dark ? 0.22 : 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: _accent,
        ),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class AppNodeCard extends StatefulWidget {
  const AppNodeCard({super.key});

  @override
  State<AppNodeCard> createState() => _AppNodeCardState();
}

class _AppNodeCardState extends State<AppNodeCard> {
  // package → app, for labels/icons of pinned rows. Seeded from the
  // process-wide cache so a ListView-recycled card paints real icons
  // on its first frame instead of letter placeholders.
  Map<String, _AppInfo> _apps = _appsByPackageCache ?? {};

  // Many pinned apps fold instead of stretching the dashboard (a nested
  // scroll area inside the page's ListView would trap the gesture):
  // collapsed shows the first [_collapsedPins] apps in pin order across
  // groups, one tap expands to all.
  static const int _collapsedPins = 10; // two grid rows of five
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    if (_appsByPackageCache != null) return; // warm cache, already seeded
    _loadApps().then((list) {
      if (!mounted) return;
      setState(() => _apps = {for (final a in list) a.package: a});
    });
  }

  _AppInfo _infoOf(String pkg) => _apps[pkg] ?? _AppInfo(pkg, pkg, '');

  // 添加: pick an app first, then the node it goes by. Pinning hot-updates
  // a running tunnel (AppState.setPerAppNode); no manual reconnect.
  Future<void> _add() async {
    final s = AppState.instance;
    if (s.nodes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('尚未添加节点，先到「节点」页添加'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final app = await _showSheet<_AppInfo>(
      context,
      (_) => const _PickAppSheet(),
    );
    if (app == null || !mounted) return;
    setState(() => _apps = {..._apps, app.package: app});
    final node = await _pickNode(
      app,
      allowClear: s.perAppNode.containsKey(app.package),
    );
    if (node == null || !mounted) return;
    await s.setPerAppNode(app.package, node.isEmpty ? null : node);
  }

  // Change the node of an already pinned app (tap its row).
  Future<void> _change(_AppInfo app) async {
    final picked = await _pickNode(app, allowClear: true);
    if (picked == null || !mounted) return;
    await AppState.instance.setPerAppNode(
      app.package,
      picked.isEmpty ? null : picked,
    );
  }

  // Tap (or long-press) a grid icon: name, package, current node, and
  // the two actions. The grid itself shows icons only.
  Future<void> _detail(_AppInfo app, String node) async {
    final action = await _showSheet<String>(
      context,
      (_) => _SheetShell(
        title: app.label.isEmpty ? app.package : app.label,
        subtitle: '${app.package}\n当前节点：${_flagOf(node)} $node',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.alt_route, color: _accent),
              title: const Text('改节点'),
              onTap: () => Navigator.pop(context, 'change'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.close, color: YamabikoColors.orange),
              title: const Text('取消指定'),
              onTap: () => Navigator.pop(context, 'clear'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'change') {
      await _change(app);
    } else {
      await AppState.instance.setPerAppNode(app.package, null);
    }
  }

  /// Node picker sheet. Returns the node name, '' for 取消指定, or null
  /// when dismissed without choosing.
  Future<String?> _pickNode(_AppInfo app, {required bool allowClear}) {
    return _showSheet<String>(
      context,
      (_) => _PickNodeSheet(app: app, allowClear: allowClear),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Listen here as well as in the dashboard: this card must rebuild
    // when pins change even if an ancestor hands it down as const.
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        // Group by node in pin order: the map keeps groups in the order
        // their node first appears, each list in pin order. No sorting.
        final groups = <String, List<String>>{};
        for (final e in s.perAppNode.entries) {
          groups.putIfAbsent(e.value, () => []).add(e.key);
        }
        final distinctNodes = groups.length;
        final savedNodes = {for (final n in s.nodes) n.name};
        final laneByName = {for (final l in s.lanesLive) l.name: l};
        // Folded view: first [_collapsedPins] apps in pin order across
        // groups (a group may be shown partially; its header still
        // counts all its apps). Expanded shows everything.
        final totalPins = s.perAppNode.length;
        var budget = _expanded ? totalPins : _collapsedPins;
        final visibleGroups = <MapEntry<String, List<String>>>[];
        for (final g in groups.entries) {
          if (budget <= 0) break;
          final take = g.value.length < budget ? g.value.length : budget;
          visibleGroups.add(MapEntry(g.key, g.value.sublist(0, take)));
          budget -= take;
        }
        return AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                      foregroundColor: _accent,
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
                '指定应用走单独节点，其余按分应用规则。内网始终直连。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: YamabikoColors.muted(context),
                ),
              ),
              if (groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    '还没有指定应用。点「添加」开始。',
                    style: TextStyle(
                      fontSize: 13,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                )
              else
                for (final group in visibleGroups) ...[
                  const SizedBox(height: 14),
                  _groupHeader(
                    context,
                    s,
                    node: group.key,
                    count: groups[group.key]!.length,
                    missing: !savedNodes.contains(group.key),
                    lane: laneByName[AppState.appLaneName(group.key)],
                  ),
                  const SizedBox(height: 10),
                  _PinnedGrid(
                    apps: [for (final pkg in group.value) _infoOf(pkg)],
                    onTap: (app) => _detail(app, group.key),
                    onDelete: (app) => s.setPerAppNode(app.package, null),
                  ),
                ],
              if (totalPins > _collapsedPins)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    style: TextButton.styleFrom(
                      foregroundColor: _accent,
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                    ),
                    label: Text(
                      _expanded
                          ? '收起'
                          : '展开全部 $totalPins 个应用'
                                '（还有 ${totalPins - _collapsedPins} 个未显示）',
                    ),
                  ),
                ),
              if (distinctNodes > 5)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '已指定 $distinctNodes 个节点，可能费电。',
                    style: const TextStyle(
                      fontSize: 12,
                      color: YamabikoColors.orange,
                    ),
                  ),
                ),
              ..._footer(context, s, hasPins: groups.isNotEmpty),
            ],
          ),
        );
      },
    );
  }

  Widget _groupHeader(
    BuildContext context,
    AppState s, {
    required String node,
    required int count,
    required bool missing,
    required LaneView? lane,
  }) {
    final st = _groupStatus(s, node: node, missing: missing, lane: lane);
    final color = _statusColor(context, st.status);
    return Row(
      children: [
        Text(_flagOf(node), style: const TextStyle(fontSize: 18)),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  node,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$count 个应用',
                style: TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _StatusDot(color),
        const SizedBox(width: 6),
        Text(
          st.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  List<Widget> _footer(
    BuildContext context,
    AppState s, {
    required bool hasPins,
  }) {
    final muted = TextStyle(
      fontSize: 12,
      height: 1.35,
      color: YamabikoColors.muted(context),
    );
    if (s.perAppNodeSyncing) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text('正在连接新节点，期间先走默认。', style: muted),
              ),
            ],
          ),
        ),
      ];
    }
    if (s.perAppNodeNotice.isNotEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            s.perAppNodeNotice,
            style: const TextStyle(
              fontSize: 12,
              height: 1.35,
              color: YamabikoColors.orange,
            ),
          ),
        ),
      ];
    }
    if (!hasPins) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          s.isConnected
              ? '改动自动生效，不用手动重连。'
              : '连接后生效。',
          style: muted,
        ),
      ),
    ];
  }
}

/// Pinned apps of one node as a five-column icon grid: icon only, a
/// small × badge at the top-right corner unpins, tapping (or
/// long-pressing) the icon opens the detail sheet (name/package/
/// change node/unpin). Five per row however wide the card is.
class _PinnedGrid extends StatelessWidget {
  final List<_AppInfo> apps;
  final void Function(_AppInfo) onTap;
  final void Function(_AppInfo) onDelete;
  const _PinnedGrid({
    required this.apps,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    const columns = 5;
    const spacing = 10.0;
    return LayoutBuilder(
      builder: (context, c) {
        final cell = (c.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final app in apps)
              SizedBox(
                width: cell,
                child: _PinnedTile(
                  app: app,
                  onTap: () => onTap(app),
                  onDelete: () => onDelete(app),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PinnedTile extends StatelessWidget {
  final _AppInfo app;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const _PinnedTile({
    required this.app,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: app.label.isEmpty ? app.package : app.label,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          InkWell(
            onTap: onTap,
            onLongPress: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: (dark ? Colors.white : Colors.black).withValues(
                  alpha: 0.05,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: _AppIcon(app, size: 44),
            ),
          ),
          // Delete badge: small × at the icon's top-right corner.
          Positioned(
            top: -5,
            right: -5,
            child: GestureDetector(
              onTap: onDelete,
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: 28,
                height: 28,
                padding: const EdgeInsets.all(4),
                child: Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF3A3F4A) : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: YamabikoColors.muted(context).withValues(alpha: 0.4),
                  ),
                ),
                child: Icon(
                  Icons.close,
                  size: 13,
                  color: YamabikoColors.muted(context),
                ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 选应用 sheet: installed apps with icons and search, same enumeration
/// as 分应用代理. Already pinned apps show their node capsule and can be
/// re-picked to change it.
class _PickAppSheet extends StatefulWidget {
  const _PickAppSheet();

  @override
  State<_PickAppSheet> createState() => _PickAppSheetState();
}

class _PickAppSheetState extends State<_PickAppSheet> {
  // Same shared cache as the card: a warm cache opens with the list
  // (and its icons) already there, no spinner round-trip.
  List<_AppInfo> _apps = _appsCache ?? [];
  bool _loading = _appsCache == null;
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (_appsCache != null) return;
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final q = _query.trim().toLowerCase();
    final visible = _apps
        .where(
          (a) =>
              q.isEmpty ||
              a.label.toLowerCase().contains(q) ||
              a.package.toLowerCase().contains(q),
        )
        .toList();
    // Exactly the 70% cap: title + search fixed, app list scrolls.
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.70,
      child: _SheetShell(
        title: '选应用',
        child: Expanded(
          child: Column(
            children: [
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: '搜索应用',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  isDense: true,
                  filled: true,
                  fillColor: dark
                      ? YamabikoColors.tileDark
                      : YamabikoColors.tile,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(color: _accent),
                      )
                    : visible.isEmpty
                    ? Center(
                        child: Text(
                          '没有匹配的应用',
                          style: TextStyle(
                            color: YamabikoColors.muted(context),
                          ),
                        ),
                      )
                    : LiveBuilder(
                        listenable: AppState.instance,
                        builder: (context, _) {
                          final s = AppState.instance;
                          return ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (context, i) {
                              final a = visible[i];
                              final node = s.perAppNode[a.package];
                              return InkWell(
                                onTap: () => Navigator.pop(context, a),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      _AppIcon(a, size: 40),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              a.label,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              a.package,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: YamabikoColors.muted(
                                                  context,
                                                ),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (node != null) ...[
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: _NodeCapsule(
                                            '${_flagOf(node)} $node',
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 选节点 sheet, shared by 添加 and 改节点. Nodes are grouped by the
/// country their name says; each country row shows its best (lowest
/// latency) node and expands to all its nodes, fastest first.
/// Pops the node name, '' for 取消指定, or null when dismissed.
class _PickNodeSheet extends StatefulWidget {
  final _AppInfo app;
  final bool allowClear;
  const _PickNodeSheet({required this.app, required this.allowClear});

  @override
  State<_PickNodeSheet> createState() => _PickNodeSheetState();
}

class _CountryGroup {
  final _Country country;
  final List<NodeConfig> nodes; // fastest first, unmeasured last
  final int firstIndex; // earliest saved position, stable tie-break
  const _CountryGroup(this.country, this.nodes, this.firstIndex);

  NodeConfig get best => nodes.first;
}

class _PickNodeSheetState extends State<_PickNodeSheet> {
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    // Default: expand the country of the current pick, else the
    // fastest country, so the likely choice is already open.
    final s = AppState.instance;
    final current = s.perAppNode[widget.app.package];
    if (current != null && s.nodes.any((n) => n.name == current)) {
      _expanded.add(_countryOf(current).code);
    } else {
      final groups = _groups(s);
      if (groups.isNotEmpty) _expanded.add(groups.first.country.code);
    }
  }

  // Countries ordered by their best latency (unmeasured countries
  // last); nodes inside a country likewise. Ties keep saved order.
  List<_CountryGroup> _groups(AppState s) {
    final byCode = <String, List<(int, NodeConfig)>>{};
    final countryOf = <String, _Country>{};
    for (var i = 0; i < s.nodes.length; i++) {
      final n = s.nodes[i];
      final c = _countryOf(n.name);
      countryOf[c.code] = c;
      byCode.putIfAbsent(c.code, () => []).add((i, n));
    }
    // Relay-hop probes do not rank: they omit the relay→exit leg, so
    // ranking them against direct exits would crown the nearest relay.
    int rank(NodeConfig n) => s.latencyRank(n);
    final groups = <_CountryGroup>[];
    for (final e in byCode.entries) {
      final rows = [...e.value]
        ..sort((a, b) {
          final d = rank(a.$2).compareTo(rank(b.$2));
          return d != 0 ? d : a.$1.compareTo(b.$1);
        });
      groups.add(
        _CountryGroup(
          countryOf[e.key]!,
          [for (final r in rows) r.$2],
          e.value.first.$1,
        ),
      );
    }
    groups.sort((a, b) {
      final d = rank(a.best).compareTo(rank(b.best));
      return d != 0 ? d : a.firstIndex.compareTo(b.firstIndex);
    });
    return groups;
  }

  // Status dot for one node row: green while it is carrying traffic
  // (the main node, or a healthy app lane), orange for an app lane
  // that is down / not up yet, grey otherwise (idle or disconnected).
  Color _nodeDotColor(BuildContext context, AppState s, NodeConfig n) {
    if (!s.isConnected) return YamabikoColors.muted(context);
    if (n.name == s.activeNode?.name) return const Color(0xFF2E9E5B);
    final laneName = AppState.appLaneName(n.name);
    LaneView? lane;
    for (final l in s.lanesLive) {
      if (l.name == laneName) lane = l;
    }
    if (lane == null) {
      return s.perAppNode.values.contains(n.name)
          ? YamabikoColors.orange
          : YamabikoColors.muted(context);
    }
    final bad =
        lane.closed ||
        lane.starting ||
        lane.problem.isNotEmpty ||
        (lane.exit.isNotEmpty && lane.exit != n.name);
    return bad ? YamabikoColors.orange : const Color(0xFF2E9E5B);
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final current = s.perAppNode[widget.app.package];
        final currentMissing =
            current != null && !s.nodes.any((n) => n.name == current);
        final groups = _groups(s);
        // Flat rows for the builder: (group, null) is a country row,
        // (group, node) an expanded node row under it.
        final rows = <(_CountryGroup, NodeConfig?)>[
          for (final g in groups) ...[
            (g, null),
            if (_expanded.contains(g.country.code))
              for (final n in g.nodes) (g, n),
          ],
        ];
        // Grow with the visible rows but never past 70% of the screen;
        // title and 取消指定 stay fixed outside the scrolling list.
        final screenH = MediaQuery.sizeOf(context).height;
        final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
        final desired =
            118 * scale +
            MediaQuery.paddingOf(context).bottom +
            (currentMissing ? 34 * scale : 0) +
            (widget.allowClear ? 46 : 0) +
            (s.nodes.isEmpty
                ? 44
                : rows.fold<double>(
                    0,
                    (h, r) => h + (r.$2 == null ? 54.0 : 44.0),
                  ));
        return SizedBox(
          height: desired.clamp(0.0, screenH * 0.70),
          child: _SheetShell(
            title: '${widget.app.label} 走哪个节点',
            subtitle: '内网始终直连',
            child: Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (currentMissing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '当前指定「${_flagOf(current)} $current」不存在，暂走默认。',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: YamabikoColors.orange,
                        ),
                      ),
                    ),
                  if (s.nodes.isEmpty)
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('尚未添加节点，先到「节点」页添加'),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final (g, n) = rows[i];
                          return n == null
                              ? _countryRow(context, s, g, current)
                              : _nodeRow(context, s, n, current);
                        },
                      ),
                    ),
                  if (widget.allowClear)
                    InkWell(
                      onTap: () => Navigator.pop(context, ''),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        child: Row(
                          children: [
                            Icon(
                              Icons.alt_route,
                              size: 20,
                              color: YamabikoColors.muted(context),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                '取消指定（按分应用规则走默认）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _countryRow(
    BuildContext context,
    AppState s,
    _CountryGroup g,
    String? current,
  ) {
    final open = _expanded.contains(g.country.code);
    final hasCurrent =
        current != null && g.nodes.any((n) => n.name == current);
    // A group whose best figure is only a relay hop has no measured
    // fastest exit; naming it 最优 would claim one.
    final bestIsHop = s.latencyOf(g.best).kind == LatencyKind.relayHop;
    return InkWell(
      onTap: () => setState(() {
        if (open) {
          _expanded.remove(g.country.code);
        } else {
          _expanded.add(g.country.code);
        }
      }),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Text(g.country.flag, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g.country.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${bestIsHop ? '中继' : '最优'} ${g.best.name} · ${_latencyText(s, g.best)}'
                    ' · 共 ${g.nodes.length} 个节点',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                ],
              ),
            ),
            if (hasCurrent) ...[
              const SizedBox(width: 8),
              Icon(Icons.check_circle, size: 18, color: _accent),
            ],
            const SizedBox(width: 4),
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 22,
              color: YamabikoColors.muted(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nodeRow(
    BuildContext context,
    AppState s,
    NodeConfig n,
    String? current,
  ) {
    final selected = current == n.name;
    return InkWell(
      onTap: () => Navigator.pop(context, n.name),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 8, 0, 8),
        child: Row(
          children: [
            _StatusDot(_nodeDotColor(context, s, n)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                n.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _latencyText(s, n),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _latencyColor(context, s, n),
              ),
            ),
            if (n.name == s.activeNode?.name) ...[
              const SizedBox(width: 8),
              const _NodeCapsule('主节点'),
            ],
            if (selected) ...[
              const SizedBox(width: 8),
              Icon(Icons.check_circle, size: 22, color: _accent),
            ],
          ],
        ),
      ),
    );
  }
}

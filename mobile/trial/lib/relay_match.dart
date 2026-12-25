// Yamabiko Android client — naming the hops of a relay-chain node.
//
// A relay row shows two subtitle lines, relay above exit, each as
// flag + node name when the hop can be tied to a saved direct node.
// The exit is read from the relay name ("Serverhost-LAX-via-Oracle-A1"
// exits at Serverhost-LAX through Oracle-A1). The relay hop used to be
// matched by exact host string only, which fails whenever the same
// machine is saved under a different address form — most often the
// direct node carries its IPv4 while the relay link carries its IPv6
// (Oracle-A1 saved as 129.225.138.45, relayed via
// [2603:c023:1d:8601:0:f784:dbc2:65d6]), or the IPv6 is written
// bracketed on one side and bare / compressed / zero-padded on the
// other. The row then fell back to the raw address, truncated.
//
// Matching, strongest signal first, and every tier must land on
// exactly one direct node or it does not count (an ambiguous hop
// shows the via label plus an abbreviated address rather than
// guessing a name):
//
//  1. Canonical host equality, port ignored: brackets, case, IPv6
//     compression and leading zeros, IPv4 leading zeros, a trailing
//     dot on a hostname and an IPv6 zone id are all normalised away,
//     and an IPv4-mapped IPv6 (::ffff:1.2.3.4) equals the IPv4.
//     A plain IPv4 and a plain IPv6 of one dual-stack machine still
//     cannot be equated from the addresses alone — that is what the
//     name tiers below are for.
//  2. The via half of the relay name equals a direct node's name
//     (case and -/_/space differences ignored).
//  3. The via half is a short label inside one direct node's name
//     (via-A1 -> Oracle-A1), or that node's whole name sits inside a
//     longer via half (via-Oracle-A1-Osaka -> Oracle-A1).
//  4. The via half is purely a place (via-JP, via-Osaka, via-HK) and
//     exactly one direct node reads as that country. A label with a
//     digit (via-JP-01) names a specific machine, so it never takes
//     this tier.

import 'geo.dart';
import 'models.dart';

/// Splits a relay node name at its via marker: "xhosts-UK-via-HK" is
/// exit "xhosts-UK" through relay "HK". Null when the name carries no
/// via marker to read the route from.
(String, String)? relayNameParts(String name) {
  final m = RegExp(
    r'^(.*?)[-_ ]via[-_ ](.+)$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  if (m == null) return null;
  return (m.group(1)!.trim(), m.group(2)!.trim());
}

/// The exit half of a relay name (for its flag), or the whole name.
String relayExitName(String name) => relayNameParts(name)?.$1 ?? name;

/// Upper subtitle line of a relay row: flag + the matched direct
/// node's name, else flag + the via label and an abbreviated address
/// (head and tail kept, so the port and the distinguishing ends of a
/// long IPv6 survive instead of being ellipsised away).
String relaySubtitleLine(List<NodeConfig> nodes, NodeConfig n) {
  final matched = matchRelayNode(nodes, n);
  if (matched != null) return '${nodeFlag(matched.name)} ${matched.name}';
  final label = relayNameParts(n.name)?.$2;
  final flag = label == null || label.isEmpty ? '🌐' : nodeFlag(label);
  final addr = abbreviatedServer(n.server);
  if (label == null || label.isEmpty) return '$flag $addr';
  return '$flag $label · $addr';
}

/// Lower subtitle line of a relay row: the exit node, matched to a
/// saved direct node by the exit half of the relay name; flag + that
/// node's name, else flag + the exit half itself.
String exitSubtitleLine(List<NodeConfig> nodes, NodeConfig n) {
  final exit = relayExitName(n.name);
  final matched = _uniqueByName(
    nodes.where((m) => m.via.isEmpty),
    exit,
  );
  if (matched != null) return '${nodeFlag(matched.name)} ${matched.name}';
  return '${nodeFlag(exit)} $exit';
}

/// The saved direct node [relay]'s first hop runs on, or null when no
/// tier of the matching described at the top of this file lands on
/// exactly one node.
NodeConfig? matchRelayNode(List<NodeConfig> nodes, NodeConfig relay) {
  final direct = nodes.where((m) => m.via.isEmpty).toList();
  final parts = relayNameParts(relay.name);
  final label = parts?.$2 ?? '';
  final exit = parts?.$1 ?? '';

  // 1. Canonical host. Several direct nodes on one host (same machine,
  // different ports) are told apart by the via label; if that still
  // leaves more than one name, the hop is ambiguous — the name tiers
  // must not overrule the address and pick a node on another host.
  final key = canonicalHostKey(relay.server);
  if (key.isNotEmpty) {
    final byHost = direct
        .where((m) => canonicalHostKey(m.server) == key)
        .toList();
    if (byHost.length == 1) return byHost.single;
    if (byHost.length > 1) {
      if (_allSameName(byHost)) return byHost.first;
      return _uniqueByName(byHost, label);
    }
  }

  if (label.isEmpty) return null;
  // The exit node itself is never its own relay hop for the label
  // tiers: via-HK on a "V6VPS-HK-via-HK" row must not resolve to the
  // exit just because its name carries the label.
  final pool = direct
      .where((m) => _normName(m.name) != _normName(exit))
      .toList();

  // 2. Exact name.
  final exact = pool.where((m) => _normName(m.name) == _normName(label));
  final exactHit = _singleOrSameName(exact.toList());
  if (exactHit != null || exact.isNotEmpty) return exactHit;

  // 3. Label inside the node's name, or the node's name inside a
  // longer label. A one-character label is too weak to read into a
  // name, so it does not take this tier.
  final labelTokens = _nameTokens(label);
  if (labelTokens.join().length >= 2) {
    final inside = pool.where((m) {
      final tokens = _nameTokens(m.name);
      return _isSubsequence(labelTokens, tokens) ||
          _isSubsequence(tokens, labelTokens);
    }).toList();
    final insideHit = _singleOrSameName(inside);
    if (insideHit != null || inside.isNotEmpty) return insideHit;
  }

  // 4. Pure place label, one direct node in that country.
  final code = nodeCountryCode(label);
  if (code != null &&
      labelTokens.length <= 2 &&
      !labelTokens.any((t) => t.contains(RegExp(r'[0-9]')))) {
    final byCountry = pool
        .where((m) => nodeCountryCode(m.name) == code)
        .toList();
    return _singleOrSameName(byCountry);
  }
  return null;
}

/// A comparison key for a server's host: the port dropped, the address
/// canonicalised as described at the top of this file. '' when the
/// server carries no host at all.
String canonicalHostKey(String server) {
  var host = _hostPart(server).trim();
  if (host.isEmpty) return '';
  // An IPv6 zone id (%eth0) names the interface, not another machine.
  final zone = host.indexOf('%');
  if (zone > 0) host = host.substring(0, zone);
  final v4 = _parseIpv4(host);
  if (v4 != null) return 'v4:${v4.join('.')}';
  final v6 = _parseIpv6(host);
  if (v6 != null) {
    // ::ffff:a.b.c.d is the IPv4 wearing an IPv6 coat.
    if (v6.sublist(0, 5).every((g) => g == 0) && v6[5] == 0xffff) {
      return 'v4:${v6[6] >> 8}.${v6[6] & 0xff}.${v6[7] >> 8}.${v6[7] & 0xff}';
    }
    return 'v6:${v6.map((g) => g.toRadixString(16)).join(':')}';
  }
  var name = host.toLowerCase();
  while (name.endsWith('.')) {
    name = name.substring(0, name.length - 1);
  }
  return name.isEmpty ? '' : 'host:$name';
}

/// A server address shortened for a one-line subtitle: brackets gone,
/// IPv6 compressed, and an address still too long keeps its head and
/// tail around an ellipsis instead of losing its end (and port) to
/// the row's own truncation. Display only — storage, links and
/// probing keep the original form.
String abbreviatedServer(String server) {
  final host = _hostPart(server).trim();
  final port = _portPart(server);
  final suffix = port == null ? '' : ' · $port';
  final v6 = _parseIpv6(host.split('%').first);
  if (v6 != null) {
    final compressed = _compressIpv6(v6);
    if (compressed.length <= 26) return '$compressed$suffix';
    final head = '${v6[0].toRadixString(16)}:${v6[1].toRadixString(16)}';
    return '$head:…:${v6[7].toRadixString(16)}$suffix';
  }
  if (host.length > 30) {
    return '${host.substring(0, 18)}…${host.substring(host.length - 8)}'
        '$suffix';
  }
  return '$host$suffix';
}

/// The host part of a host:port server. Bracketed IPv6 keeps what is
/// inside the brackets; a bare IPv6 is recognised whole (no port) or
/// with a trailing :port, whichever parses.
String _hostPart(String server) {
  final s = server.trim();
  if (s.startsWith('[')) {
    final close = s.indexOf(']');
    if (close > 0) return s.substring(1, close);
  }
  if (_parseIpv6(s.split('%').first) != null) return s;
  final port = _portPart(s);
  if (port != null) return s.substring(0, s.length - port.length - 1);
  return s;
}

/// The port part of a host:port server, or null when there is none.
/// A bare IPv6 has no port to take: its last group is part of the
/// address, which is why this checks the bracketed form and the
/// whole-address parse before trusting the last colon.
String? _portPart(String server) {
  final s = server.trim();
  if (s.startsWith('[')) {
    final close = s.indexOf(']');
    if (close > 0 && close + 1 < s.length && s[close + 1] == ':') {
      final rest = s.substring(close + 2);
      if (RegExp(r'^\d+$').hasMatch(rest)) return rest;
    }
    return null;
  }
  if (_parseIpv6(s.split('%').first) != null) return null;
  final i = s.lastIndexOf(':');
  if (i <= 0) return null;
  final rest = s.substring(i + 1);
  return RegExp(r'^\d+$').hasMatch(rest) ? rest : null;
}

/// Four decimal octets, leading zeros allowed, or null.
List<int>? _parseIpv4(String s) {
  final parts = s.split('.');
  if (parts.length != 4) return null;
  final out = <int>[];
  for (final p in parts) {
    if (!RegExp(r'^\d{1,3}$').hasMatch(p)) return null;
    final v = int.parse(p);
    if (v > 255) return null;
    out.add(v);
  }
  return out;
}

/// An IPv6 literal as its eight 16-bit groups: :: compression,
/// leading zeros, either case and an embedded IPv4 tail
/// (::ffff:1.2.3.4) all read the same. Null when [s] is not one.
List<int>? _parseIpv6(String s) {
  var text = s.trim().toLowerCase();
  if (!text.contains(':')) return null;
  if (text.contains('.')) {
    final i = text.lastIndexOf(':');
    final v4 = _parseIpv4(text.substring(i + 1));
    if (v4 == null) return null;
    final hi = ((v4[0] << 8) | v4[1]).toRadixString(16);
    final lo = ((v4[2] << 8) | v4[3]).toRadixString(16);
    text = '${text.substring(0, i)}:$hi:$lo';
  }
  List<int>? groups(String part) {
    if (part.isEmpty) return const [];
    final out = <int>[];
    for (final g in part.split(':')) {
      if (!RegExp(r'^[0-9a-f]{1,4}$').hasMatch(g)) return null;
      out.add(int.parse(g, radix: 16));
    }
    return out;
  }

  final dc = text.indexOf('::');
  if (dc >= 0) {
    if (text.indexOf('::', dc + 2) >= 0) return null;
    final left = groups(text.substring(0, dc));
    final right = groups(text.substring(dc + 2));
    if (left == null || right == null) return null;
    final missing = 8 - left.length - right.length;
    if (missing < 1) return null;
    return [...left, ...List.filled(missing, 0), ...right];
  }
  final all = groups(text);
  return (all != null && all.length == 8) ? all : null;
}

/// RFC 5952-style compression: lowercase, no leading zeros, the
/// longest run of two or more zero groups (the first, on a tie)
/// written as ::.
String _compressIpv6(List<int> g) {
  var bestStart = -1;
  var bestLen = 0;
  var runStart = -1;
  var runLen = 0;
  for (var i = 0; i < 8; i++) {
    if (g[i] == 0) {
      if (runStart < 0) runStart = i;
      runLen++;
      if (runLen > bestLen) {
        bestLen = runLen;
        bestStart = runStart;
      }
    } else {
      runStart = -1;
      runLen = 0;
    }
  }
  final hex = g.map((v) => v.toRadixString(16)).toList();
  if (bestLen < 2) return hex.join(':');
  final left = hex.sublist(0, bestStart).join(':');
  final right = hex.sublist(bestStart + bestLen).join(':');
  return '$left::$right';
}

/// A node name reduced for comparison: lowercase alphanumeric (and
/// CJK) tokens joined by '-', so "Oracle A1", "oracle_a1" and
/// "Oracle-A1" are one name.
String _normName(String name) => _nameTokens(name).join('-');

List<String> _nameTokens(String name) {
  return name
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9一-鿿]+'))
      .where((t) => t.isNotEmpty)
      .toList();
}

/// Whether [needle] appears in [haystack] as a contiguous run.
bool _isSubsequence(List<String> needle, List<String> haystack) {
  if (needle.isEmpty || needle.length > haystack.length) return false;
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

bool _allSameName(List<NodeConfig> nodes) {
  final first = _normName(nodes.first.name);
  return nodes.every((m) => _normName(m.name) == first);
}

/// The one node in [candidates], or the first when they are duplicates
/// of one name (the line would read the same either way); null when
/// they are several different nodes or none.
NodeConfig? _singleOrSameName(List<NodeConfig> candidates) {
  if (candidates.isEmpty) return null;
  if (candidates.length == 1 || _allSameName(candidates)) {
    return candidates.first;
  }
  return null;
}

/// The direct node in [pool] named [name] (normalised), under the
/// same one-or-duplicates rule as [_singleOrSameName].
NodeConfig? _uniqueByName(Iterable<NodeConfig> pool, String name) {
  if (name.isEmpty) return null;
  return _singleOrSameName(
    pool.where((m) => _normName(m.name) == _normName(name)).toList(),
  );
}

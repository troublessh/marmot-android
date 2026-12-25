import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/geo.dart';
import 'package:yamabiko_trial/models.dart';
import 'package:yamabiko_trial/relay_match.dart';

NodeConfig node(String name, String server, {bool relay = false}) {
  return NodeConfig(
    name: name,
    server: server,
    password: 'key',
    via: relay ? 'chain-key' : '',
  );
}

void main() {
  // The reported row: the relay hop is Oracle-A1 reached over its
  // IPv6, while the saved direct Oracle-A1 node carries its IPv4.
  final a1v4 = node('Oracle-A1', '129.225.138.45:52000');
  final lax = node('Serverhost-LAX', '104.168.229.200:52000');
  const a1v6 = '2603:c023:1d:8601:0:f784:dbc2:65d6';

  group('canonicalHostKey', () {
    test('IPv6 brackets, compression, padding, case and port wash out', () {
      final key = canonicalHostKey('[$a1v6]:52001');
      expect(canonicalHostKey('$a1v6:52000'), key);
      expect(
        canonicalHostKey('[2603:C023:001D:8601:0000:F784:DBC2:65D6]:1'),
        key,
      );
      expect(canonicalHostKey('[2001:db8:0:0:0:0:0:1]:52000'),
          canonicalHostKey('2001:db8::1:52000'));
      expect(canonicalHostKey('2001:db8::1'), isNot(key));
    });

    test('IPv4-mapped IPv6 equals the IPv4, leading zeros wash out', () {
      expect(
        canonicalHostKey('[::ffff:129.225.138.45]:52000'),
        canonicalHostKey('129.225.138.45:52001'),
      );
      expect(
        canonicalHostKey('129.225.138.045:52000'),
        canonicalHostKey('129.225.138.45:52000'),
      );
    });

    test('hostname case and trailing dot wash out, port ignored', () {
      expect(
        canonicalHostKey('Node.Example.COM.:52000'),
        canonicalHostKey('node.example.com:52001'),
      );
    });

    test('a bare IPv6 keeps its last group, it is not a port', () {
      expect(canonicalHostKey(a1v6), canonicalHostKey('[$a1v6]:52000'));
      expect(
        canonicalHostKey('2603:c023:1d:8601:0:f784:dbc2:9999'),
        isNot(canonicalHostKey(a1v6)),
      );
    });
  });

  group('matchRelayNode', () {
    test('cross-family: via name matches the IPv4 direct node', () {
      final relay = node(
        'Serverhost-LAX-via-Oracle-A1',
        '[$a1v6]:52001',
        relay: true,
      );
      expect(matchRelayNode([a1v4, lax, relay], relay), same(a1v4));
      expect(
        relaySubtitleLine([a1v4, lax, relay], relay),
        '${nodeFlag('Oracle-A1')} Oracle-A1',
      );
      expect(
        exitSubtitleLine([a1v4, lax, relay], relay),
        '${nodeFlag('Serverhost-LAX')} Serverhost-LAX',
      );
    });

    test('same host in another IPv6 spelling matches by address', () {
      final a1v6Node = node(
        'Oracle-A1',
        '[2603:c023:001d:8601:0000:f784:dbc2:65d6]:52000',
      );
      final relay = node('Serverhost-LAX-via-JP', '[$a1v6]:52001',
          relay: true);
      expect(matchRelayNode([a1v6Node, lax, relay], relay), same(a1v6Node));
    });

    test('short label inside one name matches (via-A1, via-HK)', () {
      final relay = node('Serverhost-LAX-via-A1', '[$a1v6]:52001',
          relay: true);
      expect(matchRelayNode([a1v4, lax, relay], relay), same(a1v4));
      final hk = node('V6VPS-HK-Micro', '2404:3881:101:5::1:52000');
      final viaHk = node('xhosts-UK-via-HK', '[2404:3881:999::9]:52001',
          relay: true);
      expect(matchRelayNode([hk, viaHk], viaHk), same(hk));
    });

    test('pure place label matches the one node in that country', () {
      final relay = node('Serverhost-LAX-via-JP', '[$a1v6]:52001',
          relay: true);
      expect(matchRelayNode([a1v4, lax, relay], relay), same(a1v4));
    });

    test('ambiguous label does not guess', () {
      final hk1 = node('V6VPS-HK-Micro', '2404:3881:101:5::1:52000');
      final hk2 = node('HKcloudx-HK', '203.0.113.8:52000');
      final relay = node('xhosts-UK-via-HK', '[2404:3881:999::9]:52001',
          relay: true);
      expect(matchRelayNode([hk1, hk2, relay], relay), isNull);
      final line = relaySubtitleLine([hk1, hk2, relay], relay);
      expect(line, contains('HK · 2404:3881:999::9 · 52001'));
      expect(line, isNot(contains('V6VPS')));
      expect(line, isNot(contains('HKcloudx')));
    });

    test('a digit label never takes the country tier', () {
      final relay = node('Serverhost-LAX-via-JP-01', '[$a1v6]:52001',
          relay: true);
      expect(matchRelayNode([a1v4, lax, relay], relay), isNull);
    });

    test('address match wins over a label pointing elsewhere', () {
      final other = node('Other-JP', '198.51.100.7:52000');
      final relay = node(
        'Serverhost-LAX-via-Other-JP',
        '129.225.138.45:52001',
        relay: true,
      );
      expect(matchRelayNode([a1v4, other, lax, relay], relay), same(a1v4));
    });

    test('several names on one host: label picks, else no guess', () {
      final twin = node('A1-twin', '129.225.138.45:52002');
      final labelled = node(
        'Serverhost-LAX-via-Oracle-A1',
        '129.225.138.45:52001',
        relay: true,
      );
      expect(
        matchRelayNode([a1v4, twin, lax, labelled], labelled),
        same(a1v4),
      );
      final unlabelled = node(
        'Serverhost-LAX-via-JP',
        '129.225.138.45:52001',
        relay: true,
      );
      expect(matchRelayNode([a1v4, twin, lax, unlabelled], unlabelled),
          isNull);
    });

    test('the exit node is not its own relay hop', () {
      final hkExit = node('V6VPS-HK', '2404:3881:101:5::1:52000');
      final relay = node('V6VPS-HK-via-HK', '[2404:3881:999::9]:52001',
          relay: true);
      expect(matchRelayNode([hkExit, relay], relay), isNull);
    });

    test('no via label and no address match falls back abbreviated', () {
      final relay = node('mystery', '[$a1v6]:52001', relay: true);
      expect(matchRelayNode([a1v4, lax, relay], relay), isNull);
      expect(
        relaySubtitleLine([a1v4, lax, relay], relay),
        '🌐 2603:c023:…:65d6 · 52001',
      );
    });
  });

  group('abbreviatedServer', () {
    test('long IPv6 keeps head, tail and port', () {
      expect(abbreviatedServer('[$a1v6]:52001'), '2603:c023:…:65d6 · 52001');
    });

    test('short and compressible addresses stay whole', () {
      expect(abbreviatedServer('129.225.138.45:52000'),
          '129.225.138.45 · 52000');
      expect(abbreviatedServer('[2001:db8:0:0:0:0:0:1]:52000'),
          '2001:db8::1 · 52000');
      expect(abbreviatedServer('node.example.com:52000'),
          'node.example.com · 52000');
    });
  });

  group('relay country reads the exit half only', () {
    test('script-built name groups by exit, not the relay place', () {
      // osaka (5) outranks lax (3) on longest-keyword wins, so the
      // whole name read as Japan and the node missed the US group.
      expect(nodeCountryCode('Serverhost-LAX-via-Oracle-A1-Osaka'), 'us');
      expect(nodeFlag('Serverhost-LAX-via-Oracle-A1-Osaka'), '🇺🇸');
    });

    test('manual relay name keeps grouping by exit', () {
      expect(nodeCountryCode('xhosts-UK-via-HK'), 'gb');
      expect(nodeCountryCode('xhosts-UK-via-V6VPS-HK-V4'), 'gb');
    });

    test('direct names are untouched', () {
      expect(nodeCountryCode('Oracle-A1-Osaka'), 'jp');
      expect(nodeCountryCode('Serverhost-LAX'), 'us');
    });
  });
}

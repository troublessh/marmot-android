import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/mesh_models.dart';

void main() {
  group('grantOf', () {
    test('parses ports, udp, addresses, and exit wildcard', () {
      expect(grantOf('8080'), ':8080');
      expect(grantOf(':443'), ':443');
      expect(grantOf('udp:5353'), 'udp::5353');
      expect(grantOf('udp::53'), 'udp::53');
      expect(grantOf('192.168.1.5:445'), '192.168.1.5:445');
      expect(grantOf('*'), '*');
      expect(grantOf('0'), isNull);
      expect(grantOf('99999'), isNull);
      expect(grantOf(''), isNull);
    });
  });

  group('meshHostOnly', () {
    test('strips brackets, CIDR, and ports cleanly', () {
      expect(meshHostOnly('10.9.0.12/24'), '10.9.0.12');
      expect(meshHostOnly('10.9.0.12:8080'), '10.9.0.12');
      expect(meshHostOnly('[2001:db8::1]:443'), '2001:db8::1');
      expect(meshHostOnly('2001:db8::1'), '2001:db8::1');
    });
  });

  group('MeshState.fromJson', () {
    test('computes reachability and sorts peers by RTT', () {
      final state = MeshState.fromJson({
        'state': 'in',
        'self': 'me',
        'nodes': [
          {
            'id': 'me',
            'name': 'pixel',
            'inside': '10.9.0.2/24',
            'can': 'admit',
            'rank': 2,
            'links': [
              {'to': 'nas', 'rtt_ms': 64.0, 'loss': 0.0, 'via': true, 'by': 'pc'},
              {'to': 'pc', 'rtt_ms': 28.0, 'loss': 0.0, 'via': false},
            ],
          },
          {
            'id': 'pc',
            'name': 'home-pc',
            'inside': '10.9.0.12/24',
            'can': 'exit,relay',
            'rank': 1,
            'links': [
              {'to': 'me', 'rtt_ms': 26.0, 'loss': 0.0, 'via': false},
            ],
          },
          {
            'id': 'nas',
            'name': 'office-nas',
            'inside': '10.9.0.15/24',
            'can': '',
            'rank': 3,
          },
          {
            'id': 'guest1',
            'name': 'friend',
            'guest': true,
            'only': [
              {'of': 'home-pc', 'what': ':8080'},
            ],
          },
          {
            'id': 'gone',
            'name': 'old-laptop',
            'inside': '10.9.0.99/24',
            'can': '',
            'rank': 4,
          },
        ],
      });

      expect(state.joined, isTrue);
      expect(state.here?.name, 'pixel');
      expect(state.peers.map((m) => m.name).toList(), [
        'home-pc',
        'office-nas',
        'old-laptop',
      ]);
      expect(state.there.contains('pc'), isTrue);
      expect(state.there.contains('nas'), isTrue);
      expect(state.there.contains('gone'), isFalse);
      expect(state.guests.length, 1);
      expect(state.guests.first.only.first.what, ':8080');
      expect(state.wayTo(state.named('home-pc')!)?.rttMs, 28.0);
    });
  });

  group('mesh cleanup', () {
    test('counts offline peers, guests, and pending invitations', () {
      final state = MeshState.fromJson({
        'state': 'in',
        'self': 'me',
        'nodes': [
          {
            'id': 'me',
            'name': 'phone',
            'links': [
              {'to': 'online', 'rtt_ms': 20.0},
            ],
          },
          {'id': 'online', 'name': 'a1'},
          {'id': 'offline', 'name': 'old-phone'},
          {'id': 'guest-offline', 'name': 'guest', 'guest': true},
        ],
        'invitations': [
          {'id': 'invite-1'},
        ],
      });

      expect(state.staleItemCount, 3);
    });

    test('keeps dependents that were not selected for removal', () {
      expect(
        meshCleanupStayIds(['keep', 'remove-too'], {'remove-too'}),
        ['keep'],
      );
    });
  });

  group('friendlyMeshError', () {
    test('translates common errors to Chinese', () {
      expect(friendlyMeshError('invitation expired'), contains('过期'));
      expect(friendlyMeshError('clock skew too large'), contains('时间'));
      expect(friendlyMeshError('404 not found'), contains('/mesh'));
    });
  });

  group('meshNameOfModel', () {
    test('sanitizes device model to a mesh name', () {
      expect(meshNameOfModel('Meizu SM-S9110'), 'meizu-sm-s9110');
      expect(meshNameOfModel('Google Pixel 8 Pro'), 'google-pixel-8-pro');
      expect(meshNameOfModel('  --weird__name-- '), 'weird-name');
      expect(meshNameOfModel(''), '');
    });
  });
}

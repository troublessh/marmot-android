import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/update.dart';

void main() {
  group('compareVersions', () {
    test('orders dotted versions', () {
      expect(compareVersions('2.9.4', '2.9.3'), greaterThan(0));
      expect(compareVersions('2.9.3', '2.9.4'), lessThan(0));
      expect(compareVersions('2.9.3', '2.9.3'), 0);
      expect(compareVersions('2.9.9', '2.9.10'), lessThan(0));
    });
  });

  group('parseGithubRelease', () {
    test('reads the version from the zbasa asset name', () {
      final rel = {
        'tag_name': 'zbasa-20261223-1200',
        'body': 'notes from github',
        'assets': [
          {
            'name': 'zbasa-2.9.4-android-arm64.apk',
            'browser_download_url': 'https://github.test/a.apk',
            'size': 1,
            'digest': 'sha256:cd',
          },
          {
            'name': 'SHA256SUMS.txt',
            'browser_download_url': 'https://github.test/sums.txt',
            'size': 10,
          },
        ],
      };
      final info = parseGithubRelease(jsonEncode(rel));
      expect(info, isNotNull);
      expect(info!.version, '2.9.4');
      expect(info.notes, 'notes from github');
      expect(info.apks.keys, ['arm64-v8a']);
      expect(info.apks['arm64-v8a']!.url, 'https://github.test/a.apk');
      expect(info.apks['arm64-v8a']!.sha256, 'cd');
    });

    test('rejects a release without matching assets', () {
      expect(parseGithubRelease('{}'), isNull);
      expect(
        parseGithubRelease(jsonEncode({'tag_name': 'zbasa-x', 'assets': []})),
        isNull,
      );
    });
  });
}

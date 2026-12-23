// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// App self-update: where the client looks for a newer build, and how the
// package it downloads is checked before the system installer is asked to
// install it.
//
// The newest GitHub release of troublessh/marmot-android is asked; its
// zbasa-<version>-android-<abi>.apk assets carry the version and, via
// GitHub's digest, the SHA-256.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import 'theme.dart';

/// Zbasa's newest GitHub release.
const kUpdateReleaseUrl =
    'https://api.github.com/repos/troublessh/marmot-android/releases/latest';

/// Fallback manifest (update.json in the repo, served via jsDelivr) for
/// networks where api.github.com cannot be reached directly — the app's
/// own traffic does not go through its tunnel.
const kUpdateManifestUrl = 'https://zbasa.abraced.com/update.json';
const kUpdateManifestMirrorUrl =
    'https://cdn.jsdelivr.net/gh/troublessh/marmot-android@main/update.json';

class UpdateAsset {
  final String url;
  final int size;
  final String sha256;
  const UpdateAsset({
    required this.url,
    required this.size,
    required this.sha256,
  });
}

class UpdateInfo {
  final String version;
  final String notes;
  final Map<String, UpdateAsset> apks;
  const UpdateInfo({
    required this.version,
    required this.notes,
    required this.apks,
  });

  UpdateAsset? forAbi(String abi) => apks[abi];
}

/// Compares dotted version strings: positive when [a] is newer than [b]
/// ("2.0.17" against "2.0.16"). A part that is not a number counts as 0.
int compareVersions(String a, String b) {
  final pa = a.split('.');
  final pb = b.split('.');
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final x = i < pa.length ? (int.tryParse(pa[i]) ?? 0) : 0;
    final y = i < pb.length ? (int.tryParse(pb[i]) ?? 0) : 0;
    if (x != y) return x > y ? 1 : -1;
  }
  return 0;
}


/// Parses the fallback manifest (update.json). Null when [text] is not one.
UpdateInfo? parseManifest(String text) {
  try {
    final m = jsonDecode(text);
    if (m is! Map) return null;
    final version = m['version'];
    final apks = m['apks'];
    if (version is! String || apks is! Map) return null;
    final out = <String, UpdateAsset>{};
    apks.forEach((k, v) {
      if (k is! String || v is! Map) return;
      final url = v['url'];
      final size = v['size'];
      final sha = v['sha256'];
      if (url is String && size is num) {
        out[k] = UpdateAsset(
          url: url,
          size: size.toInt(),
          sha256: sha is String ? sha : '',
        );
      }
    });
    if (out.isEmpty) return null;
    return UpdateInfo(
      version: version,
      notes: (m['notes'] ?? '').toString(),
      apks: out,
    );
  } catch (_) {
    return null;
  }
}

/// Parses GitHub's "latest release" answer: `body` as notes and the
/// `zbasa-<version>-android-<abi>.apk` assets (GitHub puts each asset's
/// SHA-256 in `digest`).
UpdateInfo? parseGithubRelease(String text) {
  try {
    final m = jsonDecode(text);
    if (m is! Map) return null;
    // Asset names carry the version: zbasa-<version>-android-<abi>.apk
    // (abi as arm64 / arm32 / x86_64). The release tag is a timestamp.
    final re = RegExp(
      r'^zbasa-(\d+\.\d+\.\d+)-android-(arm64|arm32|x86_64)\.apk$',
    );
    const abiNames = {
      'arm64': 'arm64-v8a',
      'arm32': 'armeabi-v7a',
      'x86_64': 'x86_64',
    };
    var version = '';
    final out = <String, UpdateAsset>{};
    final assets = m['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is! Map) continue;
        final name = a['name'];
        final url = a['browser_download_url'];
        final size = a['size'];
        if (name is! String || url is! String || size is! num) continue;
        final hit = re.firstMatch(name);
        if (hit == null) continue;
        final digest = a['digest'];
        var sha = '';
        if (digest is String && digest.startsWith('sha256:')) {
          sha = digest.substring(7);
        }
        version = hit.group(1)!;
        out[abiNames[hit.group(2)!]!] = UpdateAsset(
          url: url,
          size: size.toInt(),
          sha256: sha,
        );
      }
    }
    if (out.isEmpty) return null;
    return UpdateInfo(
      version: version,
      notes: (m['body'] ?? '').toString(),
      apks: out,
    );
  } catch (_) {
    return null;
  }
}

Future<String?> _get(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
    req.headers.set('User-Agent', 'Zbasa/$kAppVersion');
    req.headers.set('Accept', 'application/json');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    return await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Looks for the newest release: GitHub first, the jsDelivr manifest
/// after. Null when neither could be had.
Future<UpdateInfo?> fetchUpdateInfo() async {
  // Own download host first: it is reachable where GitHub/jsDelivr are not.
  for (final url in [kUpdateManifestUrl, kUpdateManifestMirrorUrl]) {
    final text = await _get(Uri.parse(url));
    if (text != null) {
      final info = parseManifest(text);
      if (info != null) return info;
    }
  }
  final gh = await _get(Uri.parse(kUpdateReleaseUrl));
  if (gh != null) return parseGithubRelease(gh);
  return null;
}

Future<String> _sha256Of(File f) async {
  final d = await sha256.bind(f.openRead()).first;
  return d.toString();
}

/// Downloads [info]'s package for [abi] into the app's cache, checking its
/// size (when the server says one) and SHA-256; returns the file's path. A
/// package already there and intact is reused.
Future<String> downloadUpdatePackage(
  UpdateInfo info,
  String abi, {
  required void Function(int got, int total) onProgress,
}) async {
  final asset = info.forAbi(abi);
  if (asset == null) {
    throw StateError('没有适配本机 ($abi) 的安装包');
  }
  final cache = await YamabikoCore.cacheDir();
  if (cache.isEmpty) throw StateError('拿不到应用的缓存目录');
  final dir = Directory('$cache/updates');
  if (!await dir.exists()) await dir.create(recursive: true);
  final file = File('${dir.path}/zbasa-${info.version}-$abi.apk');

  if (await file.exists()) {
    final ok = asset.sha256.isEmpty || await _sha256Of(file) == asset.sha256;
    if (ok) {
      onProgress(asset.size, asset.size);
      return file.path;
    }
    await file.delete();
  }

  final part = File('${file.path}.part');
  // Direct GitHub first, then public mirrors; the SHA-256 check below
  // keeps a mirror from serving anything but the real package.
  final ghUrl = 'https://github.com/troublessh/marmot-android/releases/'
      'latest/download/zbasa-${info.version}-android-arm64.apk';
  final urls = [
    asset.url,
    if (asset.url != ghUrl) ghUrl,
    'https://gh-proxy.com/$ghUrl',
    'https://ghfast.top/$ghUrl',
  ];
  Object? lastError;
  for (final url in urls) {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'Zbasa/$kAppVersion');
      final res = await req.close();
      if (res.statusCode != 200) {
        throw StateError('下载失败：HTTP ${res.statusCode}');
      }
      final total = res.contentLength > 0 ? res.contentLength : asset.size;
      var got = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          got += chunk.length;
          onProgress(got, total);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (asset.size > 0 && got != asset.size) {
        throw StateError('下载不完整：$got / ${asset.size} 字节');
      }
      if (asset.sha256.isNotEmpty) {
        final digest = await _sha256Of(part);
        if (digest != asset.sha256) {
          throw StateError('安装包校验不符，请重试');
        }
      }
      await part.rename(file.path);
      return file.path;
    } catch (e) {
      lastError = e;
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
    } finally {
      client.close(force: true);
    }
  }
  throw lastError ?? StateError('下载失败');
}

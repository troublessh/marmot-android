// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// Thin client over YamabikoCore.tunnelControl for the upstream /mesh endpoints.

import 'dart:convert';

import 'package:yamabiko_core/yamabiko_core.dart';

import 'mesh_models.dart';

class MeshFetchResult {
  final bool supported;
  final MeshState state;
  final String error;
  const MeshFetchResult({
    required this.supported,
    required this.state,
    this.error = '',
  });
}

class MeshApiException implements Exception {
  final int statusCode;
  final String message;
  const MeshApiException(this.statusCode, this.message);

  @override
  String toString() => friendlyMeshError(message);
}

class MeshApi {
  static Future<(int, String)> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final encoded = body == null ? '' : jsonEncode(body);
    final raw = await YamabikoCore.tunnelControl(method, path, encoded);
    if (raw.isEmpty) return (501, 'empty response');
    final w = jsonDecode(raw);
    if (w is! Map) return (500, 'invalid response');
    final code = (w['status'] as num?)?.toInt() ?? 500;
    final respBody = '${w['body'] ?? ''}';
    return (code, respBody);
  }

  static Future<Map<String, dynamic>> _post(
    String suffix,
    Map<String, Object?> ask, {
    String key = '',
  }) async {
    final (code, said) = await _send(
      'POST',
      '/mesh$suffix',
      body: {...ask, if (key.isNotEmpty) 'key': key},
    );
    if (code != 200) throw MeshApiException(code, said);
    if (said.trim().isEmpty) return const {};
    final decoded = jsonDecode(said);
    return decoded is Map ? decoded.cast<String, dynamic>() : const {};
  }

  static Future<MeshFetchResult> fetch() async {
    try {
      final (code, body) = await _send('GET', '/mesh');
      if (code == 404 || code == 405 || code == 501) {
        return MeshFetchResult(
          supported: false,
          state: MeshState.empty('none'),
        );
      }
      if (code != 200) {
        return MeshFetchResult(
          supported: true,
          state: MeshState.empty('off'),
          error: friendlyMeshError(body),
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        return MeshFetchResult(
          supported: true,
          state: MeshState.empty('off'),
        );
      }
      return MeshFetchResult(
        supported: true,
        state: MeshState.fromJson(decoded.cast<String, dynamic>()),
      );
    } catch (e) {
      return MeshFetchResult(
        supported: false,
        state: MeshState.empty('none'),
        error: friendlyMeshError('$e'),
      );
    }
  }

  /// Creates a new mesh network and returns its one-time master key.
  static Future<String> begin(String name) async {
    final res = await _post('/new', {'name': name.trim()});
    return '${res['key'] ?? ''}';
  }

  /// Joins a mesh network using an invitation ticket/line.
  static Future<void> join(String line, String name) async {
    await _post('/join', {
      'line': line.trim(),
      if (name.trim().isNotEmpty) 'name': name.trim(),
    });
  }

  /// Leaves the owner's mesh, or drops a shared network when [sharedId] is set.
  static Future<void> leave({String sharedId = ''}) async {
    await _post('/leave', {
      if (sharedId.isNotEmpty) 'shared': sharedId,
    });
  }

  /// Creates an invitation ticket for one device of the owner's network.
  static Future<String> invite(String can, {String at = ''}) async {
    final res = await _post('', {
      'do': 'invite',
      'can': can,
      if (at.trim().isNotEmpty) 'at': [at.trim()],
    });
    return '${res['Line'] ?? res['line'] ?? ''}';
  }

  /// Creates a scoped share ticket granting only [only] targets.
  static Future<String> share(List<MeshGrant> only) async {
    final res = await _post('', {
      'do': 'share',
      'only': [for (final g in only) g.toJson()],
    });
    return '${res['Line'] ?? res['line'] ?? ''}';
  }

  /// Updates grants for an existing guest machine.
  static Future<void> regrant(String whoId, List<MeshGrant> only) async {
    await _post('', {
      'do': 'change',
      'who': whoId,
      'only': [for (final g in only) g.toJson()],
    });
  }

  /// Machines that would also leave if [whoId] were put out, because they
  /// joined by its word alone. Callers pass the ones to keep as `stay`.
  static Future<List<String>> withMachine(String whoId) async {
    final res = await _post('', {'do': 'with', 'who': whoId});
    final raw = res['With'] ?? res['with'];
    return [
      for (final item in (raw as List?) ?? const [])
        if (item is Map) '${item['ID'] ?? item['id'] ?? ''}',
    ].where((id) => id.isNotEmpty).toList();
  }

  /// Puts a machine out of the network, or revokes an unused invitation.
  /// [stay] keeps dependent machines that would otherwise leave with it;
  /// removing a machine that came before this one requires the owner [key].
  static Future<void> removeMachine(
    String whoId, {
    List<String> stay = const [],
    String key = '',
  }) async {
    await _post(
      '',
      {
        'do': 'out',
        'who': whoId,
        if (stay.isNotEmpty) 'stay': stay,
      },
      key: key,
    );
  }

  /// Updates a machine's display name.
  static Future<void> rename(
    String whoId,
    String newName, {
    String key = '',
  }) async {
    await _post(
      '',
      {'do': 'change', 'who': whoId, 'name': newName.trim()},
      key: key,
    );
  }
}

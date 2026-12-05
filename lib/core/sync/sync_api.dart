import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sync_models.dart';
import 'sync_registry.dart';
import 'sync_values.dart';

/// Compile-time endpoint. Override in Codespaces or on a device with:
///
/// ```bash
/// flutter run --dart-define=API_BASE_URL=https://api.example.com
/// ```
const String defaultApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://localhost:8080',
);

const int maxPushRecords = 500;
const int pullPageSize = 500;

/// Thin HTTP client for the three sync endpoints. It does no database work and
/// no retry logic; the worker owns orchestration and backoff.
class SyncApi {
  SyncApi({required String baseUrl, http.Client? client})
      : _base = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _client = client ?? http.Client();

  final String _base;
  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 30);

  String get baseUrl => _base;

  Future<EnrolledDevice> enroll(Map<String, dynamic> payload) async {
    final response = await _client
        .post(
          Uri.parse('$_base/api/v1/auth/device-enroll'),
          headers: const <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(_timeout);
    final body = _decodeObject(response);

    final device = body['device'];
    if (device is! Map) {
      throw const SyncApiException(
        statusCode: 500,
        code: 'invalid_response',
        message: 'The server did not return a device token.',
      );
    }
    final token = device['token'];
    final deviceId = device['id'];
    if (token is! String || deviceId is! String) {
      throw const SyncApiException(
        statusCode: 500,
        code: 'invalid_response',
        message: 'The server did not return a device token.',
      );
    }

    var tenantId = '';
    var tenantName = '';
    final session = body['session'];
    if (session is Map) {
      final tenant = session['tenant'];
      if (tenant is Map) {
        final id = tenant['id'];
        final name = tenant['name'];
        if (id is String) tenantId = id;
        if (name is String) tenantName = name;
      }
    }

    return EnrolledDevice(
      deviceId: deviceId,
      token: token,
      tenantId: tenantId,
      tenantName: tenantName.isEmpty ? null : tenantName,
    );
  }

  Future<PushOutcome> push({
    required String token,
    required List<Map<String, dynamic>> records,
  }) async {
    final response = await _client
        .post(
          Uri.parse('$_base/api/v1/sync/push'),
          headers: <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'X-Device-Token': token,
          },
          body: jsonEncode(<String, dynamic>{'records': records}),
        )
        .timeout(_timeout);
    final body = _decodeObject(response);

    final results = <PushRecordResult>[];
    final rawResults = body['results'];
    if (rawResults is List) {
      for (final raw in rawResults) {
        if (raw is! Map) continue;
        final table = raw['table'];
        final id = raw['id'];
        final status = raw['status'];
        if (table is! String || id is! String || status is! String) continue;
        final record = raw['record'];
        results.add(
          PushRecordResult(
            table: table,
            id: id,
            status: status,
            revision: _int(raw['revision']) ?? 0,
            message: raw['message'] is String ? raw['message'] as String : null,
            record: record is Map
                ? Map<String, dynamic>.from(record)
                : null,
          ),
        );
      }
    }

    return PushOutcome(
      results: results,
      applied: _int(body['applied']) ?? 0,
      duplicates: _int(body['duplicates']) ?? 0,
      stale: _int(body['stale']) ?? 0,
      rejected: _int(body['rejected']) ?? 0,
    );
  }

  Future<PullOutcome> pull({
    required String token,
    required Map<String, SyncCursor> cursors,
    int limit = pullPageSize,
  }) async {
    final tables = <String>[
      for (final table in syncTables)
        if (table.pullable) table.name,
    ];
    final uri = Uri.parse('$_base/api/v1/sync/pull').replace(
      queryParameters: <String, String>{
        'cursors': encodeCursors(cursors),
        'tables': tables.join(','),
        'limit': '$limit',
      },
    );

    final response = await _client
        .get(
          uri,
          headers: <String, String>{
            'Accept': 'application/json',
            'X-Device-Token': token,
          },
        )
        .timeout(_timeout);
    final body = _decodeObject(response);

    final rawCursors = body['cursors'];
    final cursorMap = <String, SyncCursor>{};
    if (rawCursors is Map) {
      for (final entry in rawCursors.entries) {
        final cursor = SyncCursor.fromJson(entry.value);
        if (cursor != null) cursorMap['${entry.key}'] = cursor;
      }
    }

    final rawChanges = body['changes'];
    final changes = <String, List<Map<String, dynamic>>>{};
    if (rawChanges is Map) {
      for (final entry in rawChanges.entries) {
        final rows = entry.value;
        if (rows is! List) continue;
        final parsed = <Map<String, dynamic>>[];
        for (final row in rows) {
          if (row is Map) parsed.add(Map<String, dynamic>.from(row));
        }
        if (parsed.isNotEmpty) changes['${entry.key}'] = parsed;
      }
    }

    return PullOutcome(
      cursors: cursorMap,
      changes: changes,
      hasMore: body['has_more'] == true,
      count: _int(body['count']) ?? 0,
    );
  }

  void close() => _client.close();

  Map<String, dynamic> _decodeObject(http.Response response) {
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) body = decoded;
    } on FormatException {
      body = null;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = body?['error'];
      if (error is Map) {
        final fields = <String, String>{};
        final rawFields = error['fields'];
        if (rawFields is Map) {
          for (final entry in rawFields.entries) {
            fields['${entry.key}'] = '${entry.value}';
          }
        }
        throw SyncApiException(
          statusCode: response.statusCode,
          code: '${error['code'] ?? 'error'}',
          message: '${error['message'] ?? 'The request failed.'}',
          fields: fields,
        );
      }
      throw SyncApiException(
        statusCode: response.statusCode,
        code: 'http_error',
        message: response.statusCode >= 500
            ? 'The server could not complete the request. Please retry.'
            : 'The request was rejected. Please retry.',
      );
    }

    if (body == null) {
      throw const SyncApiException(
        statusCode: 500,
        code: 'invalid_response',
        message: 'The server returned an unreadable response.',
      );
    }
    return body;
  }
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

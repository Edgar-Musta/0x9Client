/// Pure conversions between the Drift storage shape and the sync wire shape.
///
/// Drift stores `DateTime` as Unix **seconds** and `bool` as `0`/`1` by
/// default, and raw `customSelect` rows therefore come back as `int`. These
/// helpers normalise both directions so the rest of the worker never has to
/// think about it. Money stays `int`; quantities stay `double`.
library;

import 'dart:convert';

import 'sync_models.dart';
import 'sync_registry.dart';

/// Convert a raw Drift value into a JSON value the Go API accepts.
dynamic encodeSyncValue(SyncColumn column, Object? raw) {
  if (raw == null) return null;
  switch (column.kind) {
    case SyncColumnKind.text:
    case SyncColumnKind.uuid:
      return raw is String ? raw : raw.toString();
    case SyncColumnKind.bigint:
    case SyncColumnKind.integer:
      return raw is num ? raw.toInt() : int.tryParse(raw.toString());
    case SyncColumnKind.numeric:
      return raw is num ? raw.toDouble() : double.tryParse(raw.toString());
    case SyncColumnKind.boolean:
      return raw == true || raw == 1 || raw == '1' || raw == 'true';
    case SyncColumnKind.timestamptz:
      final value = asUtcDateTime(raw);
      return value?.toIso8601String();
    case SyncColumnKind.date:
      final value = asUtcDateTime(raw);
      return value == null ? null : formatIsoDate(value);
    case SyncColumnKind.jsonb:
      return raw is String ? raw : jsonEncode(raw);
  }
}

/// Convert a JSON value from the server into a value Drift's raw statements
/// store: `int` seconds for dates, `int` 0/1 for booleans, text for JSON.
dynamic decodeSyncValue(SyncColumn column, Object? raw) {
  if (raw == null) return null;
  switch (column.kind) {
    case SyncColumnKind.text:
    case SyncColumnKind.uuid:
      return raw is String ? raw : raw.toString();
    case SyncColumnKind.bigint:
    case SyncColumnKind.integer:
      if (raw is num) return raw.toInt();
      return int.tryParse(raw.toString());
    case SyncColumnKind.numeric:
      if (raw is num) return raw.toDouble();
      return double.tryParse(raw.toString());
    case SyncColumnKind.boolean:
      if (raw is bool) return raw ? 1 : 0;
      return raw == 1 || raw == '1' || raw == 'true' ? 1 : 0;
    case SyncColumnKind.timestamptz:
    case SyncColumnKind.date:
      return asEpochSeconds(raw);
    case SyncColumnKind.jsonb:
      return raw is String ? raw : jsonEncode(raw);
  }
}

/// Build one `push.records[]` entry. Returns null when the row lacks the
/// identity fields the protocol requires.
Map<String, dynamic>? buildPushRecord(
  SyncTable table,
  Map<String, dynamic> row,
) {
  final id = row['id'];
  final revision = row['revision'];
  if (id is! String || revision is! num) return null;

  final data = <String, dynamic>{};
  for (final column in table.columns) {
    if (!row.containsKey(column.name)) continue;
    data[column.name] = encodeSyncValue(column, row[column.name]);
  }

  return <String, dynamic>{
    'table': table.name,
    'id': id,
    'revision': revision.toInt(),
    'data': data,
  };
}

/// Interpret a Drift date/time value, which may be seconds, millis or text.
DateTime? asUtcDateTime(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toUtc();
  if (raw is num) {
    final value = raw.toInt();
    // Drift's default is seconds; accept milliseconds defensively.
    if (value.abs() > 100000000000) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    return DateTime.fromMillisecondsSinceEpoch(value * 1000, isUtc: true);
  }
  final parsed = DateTime.tryParse(raw.toString());
  return parsed?.toUtc();
}

/// Seconds since the Unix epoch, the representation Drift persists.
int? asEpochSeconds(Object? raw) {
  final value = asUtcDateTime(raw);
  return value?.millisecondsSinceEpoch ~/ 1000;
}

/// `YYYY-MM-DD` in UTC, matching PostgreSQL `date`.
String formatIsoDate(DateTime value) {
  final utc = value.toUtc();
  final year = utc.year.toString().padLeft(4, '0');
  final month = utc.month.toString().padLeft(2, '0');
  final day = utc.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// Decode a `cursors` entry from `sync_state`.
String encodeCursors(Map<String, SyncCursor> cursors) {
  final map = <String, Map<String, String>>{};
  for (final entry in cursors.entries) {
    if (entry.value.isEmpty) continue;
    map[entry.key] = entry.value.toJson();
  }
  return jsonEncode(map);
}

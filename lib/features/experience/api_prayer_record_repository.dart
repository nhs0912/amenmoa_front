import 'dart:convert';

import 'package:http/http.dart' as http;

import 'prayer_record.dart';

class ApiPrayerRecordRepository implements PrayerRecordRepository {
  const ApiPrayerRecordRepository({
    required this.origin,
    required this.accessToken,
  });

  final Uri origin;
  final Future<String?> Function() accessToken;
  static const _path = '/api/v1/prayer-records';
  static const _networkFailure = PrayerRecordFailure(
    '기도 기록 서버에 연결하지 못했어요. 연결을 확인하고 다시 시도해 주세요.',
  );

  Future<http.Response> _request(
    String method,
    String suffix, {
    Object? body,
  }) async {
    try {
      final token = await accessToken();
      if (token == null || token.isEmpty) {
        throw const PrayerRecordFailure('다시 로그인한 뒤 기도 기록을 확인해 주세요.');
      }
      final prefix = origin.path.replaceFirst(RegExp(r'/$'), '');
      final response = await _send(
        http.Request(method, origin.replace(path: '$prefix$_path$suffix'))
          ..headers['Authorization'] = 'Bearer $token'
          ..headers['Accept'] = 'application/json',
        body,
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const PrayerRecordFailure('다시 로그인한 뒤 기도 기록을 확인해 주세요.');
      }
      if (response.statusCode >= 400 && response.statusCode < 500) {
        throw PrayerRecordFailure(
          '기도 기록의 날짜와 내용을 확인해 주세요.',
          statusCode: response.statusCode,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _networkFailure;
      }
      return response;
    } on PrayerRecordFailure {
      rethrow;
    } catch (_) {
      throw _networkFailure;
    }
  }

  Future<http.Response> _send(http.Request request, Object? body) async {
    final client = http.Client();
    try {
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.body = jsonEncode(body);
      }
      return await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
    } finally {
      client.close();
    }
  }

  @override
  Future<List<PrayerEntry>> load() async {
    final response = await _request('GET', '');
    try {
      final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      return rows
          .map((row) => PrayerEntry.fromJson(row as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const PrayerRecordFailure('서버의 기도 기록을 읽지 못했어요. 다시 시도해 주세요.');
    }
  }

  @override
  Future<void> importEntries(List<PrayerEntry> entries) async {
    const maxEntries = 100;
    // Leave room below the reverse proxy's 1 MiB request limit.
    const maxBytes = 900 * 1024;
    final batch = <Map<String, dynamic>>[];
    var batchBytes = 2;
    for (final entry in entries) {
      final value = entry.toJson();
      final entryBytes = utf8.encode(jsonEncode(value)).length + 1;
      if (batch.isNotEmpty &&
          (batch.length == maxEntries || batchBytes + entryBytes > maxBytes)) {
        await _request('POST', '/import', body: batch);
        batch.clear();
        batchBytes = 2;
      }
      batch.add(value);
      batchBytes += entryBytes;
    }
    if (batch.isNotEmpty) await _request('POST', '/import', body: batch);
  }

  @override
  Future<void> create(PrayerEntry entry) async {
    await _request('POST', '', body: entry.toJson());
  }

  @override
  Future<void> delete(String id) async {
    await _request('DELETE', '/${Uri.encodeComponent(id)}');
  }
}

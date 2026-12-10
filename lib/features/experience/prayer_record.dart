class PrayerEntry {
  PrayerEntry(
    this.id,
    this.title,
    this.seconds,
    this.date,
    this.note,
    this.kind, {
    this.topicId,
  });
  final String id, title, note, kind;
  final String? topicId;
  final int seconds;
  final DateTime date;
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'seconds': seconds,
    'date': date.toUtc().toIso8601String(),
    'note': note,
    'kind': kind,
    if (topicId != null) 'topicId': topicId,
  };
  factory PrayerEntry.fromJson(Map<String, dynamic> v) => PrayerEntry(
    v['id'] as String,
    v['title'] as String,
    v['seconds'] as int,
    DateTime.parse(v['date'] as String),
    v['note'] as String,
    v['kind'] as String,
    topicId: v['topicId']?.toString(),
  );
}

abstract interface class PrayerRecordRepository {
  Future<List<PrayerEntry>> load();
  Future<void> importEntries(List<PrayerEntry> entries);
  Future<void> create(PrayerEntry entry);
  Future<void> delete(String id);
}

class PrayerRecordFailure implements Exception {
  const PrayerRecordFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
}

class UnavailablePrayerRecordRepository implements PrayerRecordRepository {
  const UnavailablePrayerRecordRepository();
  static const _failure = PrayerRecordFailure('기도 기록 서버 연결 설정을 확인해 주세요.');

  @override
  Future<List<PrayerEntry>> load() async => throw _failure;

  @override
  Future<void> importEntries(List<PrayerEntry> entries) async => throw _failure;

  @override
  Future<void> create(PrayerEntry entry) async => throw _failure;

  @override
  Future<void> delete(String id) async => throw _failure;
}

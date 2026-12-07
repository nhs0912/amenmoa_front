class PrayerPerson {
  const PrayerPerson({this.userId, required this.name});

  final String? userId;
  final String name;

  String get key => userId ?? 'name:${name.trim().toLowerCase()}';

  Map<String, dynamic> toJson() => {'userId': userId, 'name': name};

  factory PrayerPerson.fromJson(Map<String, dynamic> data) => PrayerPerson(
    userId: data['userId'] as String?,
    name: data['name'] as String? ?? '',
  );
}

class PrayerTopic {
  const PrayerTopic(
    this.title, {
    this.id,
    this.body = '',
    this.visibility = '비공개(나만)',
    this.kind = '일반',
    this.dDay,
    this.dDayLabel = '',
    this.start,
    this.end,
    this.weekdays = const {1, 2, 3, 4, 5, 6, 7},
    this.scheduleNote = '',
    this.allFriends = true,
    this.companions = const [],
    this.targets = const [],
  });

  final String? id;
  final String title, body, visibility, kind;
  final DateTime? dDay, start, end;
  final String dDayLabel, scheduleNote;
  final Set<int> weekdays;
  final bool allFriends;
  final List<PrayerPerson> companions, targets;

  static String day(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String get dateLabel {
    if (start != null && end != null) return '${day(start!)} ~ ${day(end!)}';
    if (dDay != null) return 'D-day ${day(dDay!)}';
    return '';
  }

  /// Counts selected weekdays inclusively using UTC calendar days, avoiding DST.
  int get prayerDayCount {
    if (start == null || end == null) return 0;
    var cursor = DateTime.utc(start!.year, start!.month, start!.day);
    final last = DateTime.utc(end!.year, end!.month, end!.day);
    var count = 0;
    while (!cursor.isAfter(last)) {
      if (weekdays.contains(cursor.weekday)) count++;
      cursor = cursor.add(const Duration(days: 1));
    }
    return count;
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': 2,
    'id': id,
    'title': title,
    'body': body,
    'visibility': visibility,
    'kind': kind,
    'dDay': dDay == null ? null : day(dDay!),
    'dDayLabel': dDayLabel,
    'start': start == null ? null : day(start!),
    'end': end == null ? null : day(end!),
    'weekdays': weekdays.toList()..sort(),
    'scheduleNote': scheduleNote,
    'allFriends': allFriends,
    'companions': companions.map((person) => person.toJson()).toList(),
    'targets': targets.map((person) => person.toJson()).toList(),
  };

  factory PrayerTopic.fromJson(Map<String, dynamic> data) {
    final start = DateTime.tryParse(data['start'] as String? ?? '');
    final end = DateTime.tryParse(data['end'] as String? ?? '');
    // Earlier versions stored a D-day in start with no end date.
    final legacyDay = data['schemaVersion'] == null && end == null
        ? start
        : null;
    return PrayerTopic(
      data['title'] as String? ?? '',
      id: data['id'] as String?,
      body: data['body'] as String? ?? '',
      visibility: data['visibility'] as String? ?? '비공개(나만)',
      kind: data['kind'] as String? ?? '일반',
      dDay: DateTime.tryParse(data['dDay'] as String? ?? '') ?? legacyDay,
      dDayLabel: data['dDayLabel'] as String? ?? '',
      start: legacyDay == null ? start : null,
      end: end,
      weekdays: (data['weekdays'] as List? ?? [1, 2, 3, 4, 5, 6, 7])
          .cast<int>()
          .toSet(),
      scheduleNote: data['scheduleNote'] as String? ?? '',
      allFriends: data['allFriends'] as bool? ?? true,
      companions: (data['companions'] as List? ?? [])
          .map(
            (value) => PrayerPerson.fromJson(Map<String, dynamic>.from(value)),
          )
          .toList(),
      targets: (data['targets'] as List? ?? [])
          .map(
            (value) => PrayerPerson.fromJson(Map<String, dynamic>.from(value)),
          )
          .toList(),
    );
  }
}

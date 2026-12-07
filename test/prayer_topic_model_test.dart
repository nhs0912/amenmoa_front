import 'package:flutter_test/flutter_test.dart';

import 'package:amenmoa_front/features/prayer_topics/domain/prayer_topic.dart';

void main() {
  test('important event day is separate from the actual prayer period', () {
    final topic = PrayerTopic(
      '시험을 위한 기도',
      dDay: DateTime(2026, 11, 26),
      dDayLabel: '시험',
      start: DateTime(2026, 11, 2),
      end: DateTime(2026, 11, 22),
      weekdays: {1, 2, 3, 4, 5},
    );
    expect(topic.prayerDayCount, 15);
    final restored = PrayerTopic.fromJson(topic.toJson());
    expect(restored.dDay, DateTime(2026, 11, 26));
    expect(restored.start, DateTime(2026, 11, 2));
    expect(restored.end, DateTime(2026, 11, 22));
    expect(restored.weekdays, {1, 2, 3, 4, 5});
    expect(restored.prayerDayCount, 15);
  });

  test('period counts include both boundary days and skip chosen weekdays', () {
    final allDays = PrayerTopic(
      '기도',
      start: DateTime(2026, 11, 2),
      end: DateTime(2026, 11, 22),
    );
    final exceptSunday = PrayerTopic(
      '기도',
      start: allDays.start,
      end: allDays.end,
      weekdays: {1, 2, 3, 4, 5, 6},
    );
    final sundayOnly = PrayerTopic(
      '기도',
      start: allDays.start,
      end: allDays.end,
      weekdays: {7},
    );
    expect(allDays.prayerDayCount, 21);
    expect(exceptSunday.prayerDayCount, 18);
    expect(sundayOnly.prayerDayCount, 3);
    expect(
      PrayerTopic(
        '하루',
        start: DateTime(2026, 11, 2),
        end: DateTime(2026, 11, 2),
      ).prayerDayCount,
      1,
    );
    expect(const PrayerTopic('날짜 없음').prayerDayCount, 0);
  });

  test('legacy D-day data migrates without becoming a prayer period', () {
    final topic = PrayerTopic.fromJson({
      'title': '수술',
      'start': '2026-11-20T00:00:00.000',
      'end': null,
    });
    expect(topic.dDay, DateTime(2026, 11, 20));
    expect(topic.start, isNull);
    expect(topic.end, isNull);
    expect(topic.dateLabel, 'D-day 2026-11-20');
    expect(PrayerTopic.fromJson(topic.toJson()).dDay, topic.dDay);
  });

  test(
    'member and free-text targets and companions round-trip independently',
    () {
      const topic = PrayerTopic(
        '가족의 평안',
        visibility: '친구만 공개',
        allFriends: false,
        companions: [PrayerPerson(userId: 'friend-1', name: '민수')],
        targets: [
          PrayerPerson(userId: 'member-2', name: '지연'),
          PrayerPerson(name: '할머니'),
        ],
        scheduleNote: '월수금 저녁 예배 후',
      );
      final restored = PrayerTopic.fromJson(topic.toJson());
      expect(restored.toJson(), topic.toJson());
      expect(restored.companions.single.userId, 'friend-1');
      expect(restored.targets.last.userId, isNull);
      expect(restored.targets.last.name, '할머니');
    },
  );
}

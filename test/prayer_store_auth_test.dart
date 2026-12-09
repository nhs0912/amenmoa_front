import 'package:amenmoa_front/features/experience/experience.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'signed-in records import legacy entries and persist on the server',
    () async {
      SharedPreferences.setMockInitialValues({});
      final legacyStore = PrayerStore(userId: 'member');
      final guest = PrayerStore();
      final date = DateTime.utc(2026, 12, 8);
      final legacy = PrayerEntry('legacy', '기존 기도', 60, date, '', '개인 기도');
      final fresh = PrayerEntry('fresh', '새 기도', 120, date, '감사', '개인 기도');
      await legacyStore.add(legacy);
      await guest.add(PrayerEntry('guest', '둘러보기', 30, date, '', '개인 기도'));
      legacyStore.dispose();
      guest.dispose();

      final preferences = await SharedPreferences.getInstance();
      final remote = _RecordRepository()..failImport = true;
      final store = PrayerStore(userId: 'member', recordRepository: remote);
      await store.load();
      expect(store.recordError, isNotNull);
      expect(preferences.getString('account:member:entries'), isNotNull);

      remote.failImport = false;
      await store.refreshRecords();
      expect(store.entries.single.id, 'legacy');
      expect(store.recordError, isNull);
      expect(preferences.getString('account:member:entries'), isNull);
      expect(preferences.getString('entries'), isNotNull);

      remote.failCreate = true;
      expect(await store.add(fresh), isFalse);
      expect(store.entries.single.id, 'legacy');
      remote.failCreate = false;
      await store.refreshRecords();
      expect(
        store.entries.map((entry) => entry.id),
        containsAll(['legacy', 'fresh']),
      );
      await store.save();
      expect(preferences.getString('account:member:entries'), isNull);
      store.dispose();

      final anotherDevice = PrayerStore(
        userId: 'member',
        recordRepository: remote,
      );
      await anotherDevice.load();
      expect(anotherDevice.totalSeconds, 180);
      expect(await anotherDevice.remove('legacy'), isTrue);
      expect(remote.entries.keys, ['fresh']);
      anotherDevice.dispose();
    },
  );

  test(
    'Korea midnight determines the daily count and region stays per account',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = PrayerStore(userId: 'seoul');
      await store.load();
      store.prayerDayBasis = PrayerDayBasis.korea;
      store.currentRegion = '서울';
      store.dailyPrayerGoalMinutes = 20;
      await store.add(
        PrayerEntry(
          'before',
          '기도',
          60,
          DateTime.utc(2026, 12, 8, 14, 59),
          '',
          '개인 기도',
        ),
      );
      await store.add(
        PrayerEntry(
          'after',
          '기도',
          120,
          DateTime.utc(2026, 12, 8, 15),
          '',
          '개인 기도',
        ),
      );
      store.dispose();

      final restored = PrayerStore(userId: 'seoul');
      await restored.load();
      expect(restored.currentRegion, '서울');
      expect(restored.dailyPrayerGoalMinutes, 20);
      expect(restored.secondsOn(DateTime.utc(2026, 12, 8, 15, 5)), 120);
      expect(restored.secondsOn(DateTime.utc(2026, 12, 8, 14, 58)), 60);
      restored.dispose();
    },
  );

  test(
    'each account restores only its own records and guest data stays separate',
    () async {
      SharedPreferences.setMockInitialValues({});
      final accountA = PrayerStore(userId: 'account-a');
      await accountA.load();
      await accountA.add(
        PrayerEntry('prayer-a', 'A의 기도', 120, DateTime.now(), 'A의 메모', '개인 기도'),
      );
      accountA.dispose();

      final accountB = PrayerStore(userId: 'account-b');
      await accountB.load();
      expect(accountB.entries, isEmpty);
      await accountB.add(
        PrayerEntry('prayer-b', 'B의 기도', 60, DateTime.now(), 'B의 메모', '개인 기도'),
      );
      accountB.dispose();

      final guest = PrayerStore();
      await guest.load();
      expect(guest.entries, isEmpty);
      await guest.add(
        PrayerEntry(
          'prayer-guest',
          '기기 저장 기도',
          180,
          DateTime.now(),
          '',
          '개인 기도',
        ),
      );
      guest.dispose();

      final returnedA = PrayerStore(userId: 'account-a');
      await returnedA.load();
      expect(returnedA.entries.single.id, 'prayer-a');
      expect(returnedA.entries.single.note, 'A의 메모');
      expect(returnedA.totalSeconds, 120);
      returnedA.dispose();

      final returnedB = PrayerStore(userId: 'account-b');
      await returnedB.load();
      expect(returnedB.entries.single.id, 'prayer-b');
      returnedB.dispose();

      final returnedGuest = PrayerStore();
      await returnedGuest.load();
      expect(returnedGuest.entries.single.id, 'prayer-guest');
      returnedGuest.dispose();
    },
  );
}

class _RecordRepository implements PrayerRecordRepository {
  final entries = <String, PrayerEntry>{};
  bool failImport = false;
  bool failCreate = false;

  @override
  Future<List<PrayerEntry>> load() async => entries.values.toList();

  @override
  Future<void> importEntries(List<PrayerEntry> entries) async {
    if (failImport) throw const PrayerRecordFailure('연결을 확인해 주세요.');
    for (final entry in entries) {
      this.entries.putIfAbsent(entry.id, () => entry);
    }
  }

  @override
  Future<void> create(PrayerEntry entry) async {
    if (failCreate) throw const PrayerRecordFailure('연결을 확인해 주세요.');
    entries.putIfAbsent(entry.id, () => entry);
  }

  @override
  Future<void> delete(String id) async {
    entries.remove(id);
  }
}

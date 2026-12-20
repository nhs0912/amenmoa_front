import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_language.dart';
import '../prayer_topics/data/prayer_topic_repository.dart';
import 'prayer_feed.dart';

class ProfileSearchPrivacy extends StatefulWidget {
  const ProfileSearchPrivacy({super.key, required this.repository});
  final ApiPrayerTopicRepository repository;

  @override
  State<ProfileSearchPrivacy> createState() => _ProfileSearchPrivacyState();
}

class _ProfileSearchPrivacyState extends State<ProfileSearchPrivacy> {
  late Future<FeedMember> _profile = widget.repository.loadMember(null);
  bool _saving = false;

  Future<void> _update(bool value) async {
    setState(() => _saving = true);
    try {
      final member = await widget.repository.setProfilePrivacy(value);
      if (mounted) setState(() => _profile = Future.value(member));
    } on PrayerTopicFailure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: UiErrorText(failure.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _profile,
    builder: (context, snapshot) {
      final member = snapshot.data;
      if (snapshot.hasError) {
        return ListTile(
          title: const UiText('계정 검색 공개 범위'),
          subtitle: const UiText('다시 시도'),
          onTap: () =>
              setState(() => _profile = widget.repository.loadMember(null)),
        );
      }
      if (member == null) {
        return const ListTile(title: UiText('계정 검색 공개 범위'));
      }
      return SwitchListTile(
        secondary: Icon(
          member.privateProfile ? Icons.lock_outline : Icons.public,
        ),
        title: UiText(member.privateProfile ? '비공개 계정' : '공개 계정'),
        subtitle: UiText(
          member.privateProfile
              ? '정확한 @userName으로만 검색할 수 있어요.'
              : '이름 또는 userName으로 검색할 수 있어요.',
        ),
        value: member.privateProfile,
        onChanged: _saving ? null : _update,
      );
    },
  );
}

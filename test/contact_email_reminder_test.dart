import 'package:amenmoa_front/features/auth/data/supabase_email_auth_repository.dart';
import 'package:amenmoa_front/features/auth/presentation/social_contact_email.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Account extends Fake implements SupabaseEmailAuthRepository {
  String? sent, saved;
  @override
  bool needsContactEmail(String userId) => saved == null;
  @override
  Future<void> requestContactEmail(String userId, String email) async {
    sent = email;
  }

  @override
  Future<void> verifyContactEmail(
    String userId,
    String email,
    String code,
  ) async {
    expect(code, '01234567');
    expect(email, sent);
    saved = email;
  }
}

void main() {
  testWidgets('contact registration saves only after code verification', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final account = _Account();
    await tester.pumpWidget(
      MaterialApp(
        home: ContactEmailReminder(
          repository: account,
          userId: 'a',
          child: const Scaffold(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('이메일 등록하기');
    await tester.enterText(find.byType(TextFormField), 'contact@example.com');
    await tap('인증 메일 보내기');
    expect(account.sent, 'contact@example.com');
    expect(account.saved, isNull);
    await tester.enterText(find.byType(TextFormField), '01234567');
    await tap('인증하고 저장');
    expect(account.saved, 'contact@example.com');
    expect(find.text('이메일 인증과 등록을 완료했어요.'), findsOneWidget);
  });
}

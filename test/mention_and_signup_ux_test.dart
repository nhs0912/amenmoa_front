import 'package:amenmoa_front/features/auth/domain/email_availability.dart';
import 'package:amenmoa_front/features/auth/domain/session_repository.dart';
import 'package:amenmoa_front/features/auth/presentation/email_auth_pages.dart';
import 'package:amenmoa_front/features/prayer_feed/feed_text_input.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'MentionText highlights @userName in brand green and triggers tap callback',
    (tester) async {
      String? tapped;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MentionText(
              '함께 기도해요 @주님만 감사해요',
              style: const TextStyle(color: Colors.black, fontSize: 16),
              onTapMention: (userName) => tapped = userName,
            ),
          ),
        ),
      );

      final richText = tester.widget<RichText>(find.byType(RichText));
      TextSpan? mentionSpan;
      richText.text.visitChildren((span) {
        if (span is TextSpan && span.text == '@주님만') {
          mentionSpan = span;
          return false;
        }
        return true;
      });

      expect(mentionSpan, isNotNull);
      expect(mentionSpan!.style?.color, mentionHighlightColor);
      expect(mentionSpan!.style?.fontWeight, FontWeight.w800);
      expect(mentionSpan!.recognizer, isA<TapGestureRecognizer>());

      (mentionSpan!.recognizer! as TapGestureRecognizer).onTap!();
      expect(tapped, '주님만');
    },
  );

  testWidgets(
    'EmailSignUpPage places password checklist between email and password fields',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: EmailSignUpPage(
            repository: const UnconfiguredSessionRepository(),
            availabilityChecker: const UnconfiguredEmailAvailabilityChecker(),
            onAuthenticated: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final emailY = tester
          .getTopLeft(find.byKey(const ValueKey('email-signup-email')))
          .dy;
      final rulesY = tester.getTopLeft(find.text('비밀번호 조건')).dy;
      final passwordY = tester
          .getTopLeft(find.byKey(const ValueKey('email-signup-password')))
          .dy;

      expect(emailY, lessThan(rulesY));
      expect(rulesY, lessThan(passwordY));
    },
  );
}

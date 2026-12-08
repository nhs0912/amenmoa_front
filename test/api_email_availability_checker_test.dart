import 'dart:convert';

import 'package:amenmoa_front/features/auth/data/api_email_availability_checker.dart';
import 'package:amenmoa_front/features/auth/domain/email_availability.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('checks the current email using the backend response', () async {
    final checker = ApiEmailAvailabilityChecker(
      origin: Uri.parse('https://example.test'),
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/email-availability');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'available': body['email'] == 'new@example.test'}),
          200,
        );
      }),
    );
    expect(
      await checker.check(' new@example.test '),
      EmailAvailability.available,
    );
    expect(await checker.check('used@example.test'), EmailAvailability.taken);
  });

  test('an unavailable service never marks an email as available', () async {
    final checker = ApiEmailAvailabilityChecker(
      origin: Uri.parse('https://example.test'),
      client: MockClient((_) async => http.Response('{"available":true}', 503)),
    );
    expect(
      await checker.check('new@example.test'),
      EmailAvailability.unavailable,
    );
  });
}

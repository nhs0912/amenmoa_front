import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/email_availability.dart';

class ApiEmailAvailabilityChecker implements EmailAvailabilityChecker {
  ApiEmailAvailabilityChecker({required this.origin, http.Client? client})
    : _client = client ?? http.Client();

  final Uri origin;
  final http.Client _client;

  @override
  bool get isConfigured => true;

  @override
  Future<EmailAvailability> check(String email) async {
    final request =
        http.Request('POST', origin.resolve('/api/v1/auth/email-availability'))
          ..followRedirects = false
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode({'email': email.trim()});
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return EmailAvailability.unavailable;
    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic>) return EmailAvailability.unavailable;
    return switch (body['available']) {
      true => EmailAvailability.available,
      false when body['pendingVerification'] == true =>
        EmailAvailability.pendingVerification,
      false => EmailAvailability.taken,
      _ => EmailAvailability.unavailable,
    };
  }
}

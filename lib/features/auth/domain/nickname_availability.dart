/// The backend enforces uniqueness when saving a nickname. This check is advisory.
enum NicknameAvailability { available, taken, unavailable }

/// The caller trims the nickname. The backend owns normalization rules and
/// identifies the current user from authentication when excluding their own name.
abstract interface class NicknameAvailabilityChecker {
  bool get isConfigured;
  Future<NicknameAvailability> check(String nickname);
}

/// Used when the app has no authenticated nickname API.
class UnconfiguredNicknameAvailabilityChecker
    implements NicknameAvailabilityChecker {
  const UnconfiguredNicknameAvailabilityChecker();

  @override
  bool get isConfigured => false;

  @override
  Future<NicknameAvailability> check(String nickname) async =>
      NicknameAvailability.unavailable;
}

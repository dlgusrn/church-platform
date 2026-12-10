import 'package:shared_preferences/shared_preferences.dart';

/// A navigation preference only. Membership and permissions come from the API.
class LastChurchStore {
  const LastChurchStore(this.server);
  final String server;

  String _key(String userId) => 'last_church.v1/$server/$userId';

  Future<String?> read(String userId) async {
    try {
      return (await SharedPreferences.getInstance()).getString(_key(userId));
    } catch (_) {
      return null;
    }
  }

  Future<void> remember(String userId, String churchId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(userId), churchId);
    } catch (_) {
      // The church picker remains available when preferences are unavailable.
    }
  }
}

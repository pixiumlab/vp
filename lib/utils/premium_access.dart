import 'package:shared_preferences/shared_preferences.dart';

class PremiumAccess {
  static const purchasedKey = 'iap_purchased';
  static const premiumUserKey = 'is_premium_user';
  static const userStatusKey = 'user_status';
  static const cancelledKey = 'iap_locally_cancelled';

  static Future<void> grant() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(purchasedKey, true);
    await prefs.setBool(premiumUserKey, true);
    await prefs.setInt(userStatusKey, 1);
    await prefs.setBool(cancelledKey, false);
  }

  static Future<void> revoke({bool markCancelled = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(purchasedKey, false);
    await prefs.setBool(premiumUserKey, false);
    await prefs.setInt(userStatusKey, 0);
    if (markCancelled) {
      await prefs.setBool(cancelledKey, true);
    }
  }

  static Future<bool> wasCancelledLocally() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(cancelledKey) ?? false;
  }

  static Future<bool> isLocallyPremium() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(premiumUserKey) ?? false;
  }

  static int parseStatus(dynamic data) {
    if (data == null) return 0;
    if (data is bool) return data ? 1 : 0;
    if (data is num) return data.toInt() == 1 ? 1 : 0;
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed == 'true') return 1;
      return int.tryParse(trimmed) == 1 ? 1 : 0;
    }
    if (data is Map) {
      final nested = data['data'];
      final value = data['user_status'] ??
          data['isPremium'] ??
          (nested is Map
              ? (nested['user_status'] ?? nested['isPremium'])
              : nested);
      return parseStatus(value);
    }
    return 0;
  }
}

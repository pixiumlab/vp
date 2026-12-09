import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_strings.dart';

/// Reads auth token from secure storage with SharedPreferences fallback (desktop-safe).
Future<String> readStoredAuthToken(FlutterSecureStorage secureStorage) async {
  try {
    final fromSecure = await secureStorage.read(key: AppStrings.tokenKey);
    if (fromSecure != null && fromSecure.isNotEmpty) {
      return fromSecure;
    }
  } catch (_) {}
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(AppStrings.tokenKey) ?? '';
}
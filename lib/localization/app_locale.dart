import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppLocale {
  static const storageKey = 'app_language';
  static const en = Locale('en', 'US');
  static const zh = Locale('zh', 'CN');

  static Future<Locale> saved() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(storageKey);
    if (code == 'zh') return zh;
    if (code == 'en') return en;
    final device = WidgetsBinding.instance.platformDispatcher.locale;
    if (device.languageCode.toLowerCase() == 'zh') return zh;
    return en;
  }

  static Future<void> use(Locale locale) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, locale.languageCode);
    await Get.updateLocale(locale);
  }
}

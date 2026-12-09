import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../localization/app_locale.dart';
import '../../utils/app_colors.dart';

class LanguageScreen extends StatelessWidget {
  const LanguageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final code = Get.locale?.languageCode ?? 'en';
    return Scaffold(
      backgroundColor: AppColors.appBgColor,
      appBar: AppBar(
        backgroundColor: AppColors.appBgColor,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Language'.tr,
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 16),
        ),
      ),
      body: ListView(
        children: [
          _tile(
            selected: code == 'en',
            title: 'English'.tr,
            subtitle: 'English'.tr,
            onTap: () => AppLocale.use(AppLocale.en),
          ),
          _tile(
            selected: code == 'zh',
            title: 'Chinese'.tr,
            subtitle: '中文',
            onTap: () => AppLocale.use(AppLocale.zh),
          ),
        ],
      ),
    );
  }

  Widget _tile({
    required bool selected,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected ? AppColors.appPrimaryColor : Colors.black45,
      ),
      title: Text(title, style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: GoogleFonts.poppins(fontSize: 13, color: Colors.white70)),
    );
  }
}

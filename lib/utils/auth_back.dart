import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:iyfvpn/utils/app_colors.dart';
import 'package:iyfvpn/utils/app_platform.dart';
import 'package:iyfvpn/utils/desktop_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../screen/home/open_vpn_home_screen.dart';
import '../screen/home/v2_home_screen.dart';
import '../screen/home/wg_home_screen.dart';
import '../screen/setting/language_screen.dart';

PreferredSizeWidget authBackAppBar(BuildContext context) {
  return AppBar(
    backgroundColor: AppColors.appBgColor,
    elevation: 0,
    scrolledUnderElevation: 0,
    leading: IconButton(
      icon: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
      onPressed: () => goBackFromAuth(context),
    ),
    actions: [
      IconButton(
        tooltip: 'Language'.tr,
        icon: const Icon(Icons.language, color: Colors.white),
        onPressed: () => Get.to(() => const LanguageScreen(), transition: Transition.rightToLeft),
      ),
    ],
  );
}

Future<void> goBackFromAuth(BuildContext context) async {
  if (Navigator.of(context).canPop()) {
    Navigator.of(context).pop();
    return;
  }
  if (Get.key.currentState?.canPop() ?? false) {
    Get.back();
    return;
  }

  if (AppPlatform.isDesktop) {
    await navigateToVpnHome(replaceAll: true);
    return;
  }
  final prefs = await SharedPreferences.getInstance();
  switch ((prefs.getString('selected_vpn_protocol') ?? '').toLowerCase()) {
    case 'openvpn':
      Get.offAll(() => const OpenVpnHomeScreen(), transition: Transition.leftToRight);
      return;
    case 'wireguard':
      Get.offAll(() => const WGHomeScreen(), transition: Transition.leftToRight);
      return;
    default:
      Get.offAll(() => const V2HomeScreen(), transition: Transition.leftToRight);
  }
}

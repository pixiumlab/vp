import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screen/home/v2_home_screen.dart';
import 'app_platform.dart';

/// Persists V2Ray as the only protocol on Windows/macOS.
Future<void> ensureDesktopV2RayOnly() async {
  if (!AppPlatform.isDesktop) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('selected_vpn_protocol', 'v2ray');
}

/// Desktop builds only support V2Ray via [flutter_v2ray_client_desktop].
Future<void> navigateToVpnHome({bool replaceAll = false}) async {
  await ensureDesktopV2RayOnly();
  const home = V2HomeScreen();
  if (replaceAll) {
    Get.offAll(() => home, transition: Transition.fade);
  } else {
    Get.off(() => home, transition: Transition.fade);
  }
}
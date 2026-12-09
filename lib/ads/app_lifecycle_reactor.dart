// ignore_for_file: public_member_api_docs
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:iyfvpn/ads/home_ad_footer.dart';
import 'package:iyfvpn/controller/profile_controller.dart';
import 'package:iyfvpn/data/repository/vpn_session_repo.dart';
import 'package:iyfvpn/utils/app_platform.dart';

/// Listens for app foreground events and runs subscription checks.
class AppLifecycleReactor {
  void listenToAppStateChanges() {
    if (AppPlatform.isDesktop) {
      return;
    }
    AppStateEventNotifier.startListening();
    AppStateEventNotifier.appStateStream
        .forEach((state) => _onAppStateChanged(state));
  }

  void _onAppStateChanged(AppState appState) {
    debugPrint('New AppState state: $appState');
    if (appState == AppState.background) {
      AppOpenAdManager.instance.onBackground();
    }
    if (appState == AppState.foreground) {
      AppOpenAdManager.instance.preload();
      AppOpenAdManager.instance.onForeground();
      if (Get.isRegistered<VpnSessionRepo>()) {
        Get.find<VpnSessionRepo>().heartbeat();
      }
      if (Get.isRegistered<ProfileController>()) {
        Get.find<ProfileController>().cancelIfTrialExpired(
          refreshProfile: true,
          notifyUser: true,
        );
      }
    }
  }
}

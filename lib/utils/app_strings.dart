import 'package:flutter/foundation.dart';

class AppStrings{

  // Debug builds talk to php artisan serve. An Android emulator reaches
  // the computer at 10.0.2.2; the iOS simulator uses 127.0.0.1.
  static String get baseUrl {
    if (kDebugMode) {
      final host = defaultTargetPlatform == TargetPlatform.android
          ? '10.0.2.2'
          : '127.0.0.1';
      return 'http://$host:8000';
    }
    return 'https://admin.iyfvpn.com';
  }

  static const String tokenKey = 'auth_token';

  //API ENDPOINTS
  static const String v2rayUrl = "/api/v2ray/list";
  static const String wireGuardVpUrl = "/api/wireguard/list";
  static const String openVpnUrl = "/api/openvpn/list";
  static const String loginUrl = "/api/auth/user/login";
  static const String registerUrl = "/api/auth/user/register";
  static const String forgetPasswordUrl = "/api/user/forgot-password";
  static const String resetPasswordUrl = "/api/user/reset-password";
  static const String profileUrl = "/api/user/show-profile";
  static const String subscriptionUrl = "/api/user/subscription";
  static const String userStatusUrl = "/api/user/status";
  static const String subscriptionCancelUrl = "/api/user/subscription/cancel";
  static const String appUpdateUrl = "/api/popup-setting";
  static const String appContactUrl = "/api/contact-setting";
  static const String appGeneralSettingUrl = "/api/general-setting";
  static const String appSettingUrl = "/api/app-setting";
  static const String admobUrl = "/api/admob-setting";
  static const String browserShortcutsUrl = "/api/browser-shortcuts";
  static const String wireGuardClientGenerate = "/api/vpn/generate";
  static const String wireGuardClientRemove = "/api/vpn/remove-client";
  static const String serverConnectUrl = "/api/server-connect";
  static const String serverDisconnectUrl = "/api/server-disconnect";
  static const String serverSelectUrl = "/api/server-select";
  static const String serverUnselectUrl = "/api/server-unselect";
  static const String appHeartbeatUrl = "/api/app-heartbeat";

}

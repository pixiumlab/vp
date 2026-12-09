import 'dart:developer';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/model/base_model/api_response.dart';
import '../data/repository/app_setting_repo.dart';
import '../di_container.dart';
import '../utils/app_platform.dart';
import '../utils/premium_access.dart';
import 'user_status_controller.dart';

class AppSettingController extends GetxController {
  final SettingRepo settingRepo;

  AppSettingController({required this.settingRepo});

  void _notify() {
    if (isClosed) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    final building = phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks;
    if (building) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!isClosed) update();
      });
      return;
    }
    update();
  }

  // Google sample IDs. Live IDs from the admin panel replace these after the API loads.
  static const String _androidAppId = 'ca-app-pub-3940256099942544~3347511713';
  static const String _androidBannerId = 'ca-app-pub-3940256099942544/6300978111';
  static const String _androidInterstitialId = 'ca-app-pub-3940256099942544/1033173712';
  static const String _androidRewardedId = 'ca-app-pub-3940256099942544/5224354917';
  static const String _androidNativeId = 'ca-app-pub-3940256099942544/2247696110';
  static const String _androidOpenId = 'ca-app-pub-3940256099942544/9257395921';
  static const String _iosAppId = 'ca-app-pub-3940256099942544~1458002511';
  static const String _iosBannerId = 'ca-app-pub-3940256099942544/2934735716';
  static const String _iosInterstitialId = 'ca-app-pub-3940256099942544/4411468910';
  static const String _iosRewardedId = 'ca-app-pub-3940256099942544/1712485313';
  static const String _iosNativeId = 'ca-app-pub-3940256099942544/3986624511';
  static const String _iosOpenId = 'ca-app-pub-3940256099942544/5575463023';

  static bool get _ios => !kIsWeb && Platform.isIOS;
  static String get _fallbackAppId => _ios ? _iosAppId : _androidAppId;
  static String get _fallbackBannerId => _ios ? _iosBannerId : _androidBannerId;
  static String get _fallbackInterstitialId => _ios ? _iosInterstitialId : _androidInterstitialId;
  static String get _fallbackRewardedId => _ios ? _iosRewardedId : _androidRewardedId;
  static String get _fallbackNativeId => _ios ? _iosNativeId : _androidNativeId;
  static String get _fallbackOpenId => _ios ? _iosOpenId : _androidOpenId;

  @override
  void onInit() {
    super.onInit();
    admobAppId = _fallbackAppId;
    admobBannerAd = _fallbackBannerId;
    admobInterstitialAd = _fallbackInterstitialId;
    admobRewardedAd = _fallbackRewardedId;
    admobNativeAd = _fallbackNativeId;
    admobOpenAd = _fallbackOpenId;
    _loadPersistedAdmobConfig();
    // Check if user is premium in background and update
    _checkPremiumStatus();
  }

  // Check if user is premium to decide whether to show ads
  Future<void> _checkPremiumStatus() async {
    try {
      // Check if user is logged in first
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('auth_token');

      log(' Checking premium status... Auth token exists: ${authToken != null && authToken.isNotEmpty}');

      if (authToken != null && authToken.isNotEmpty) {
        // User is logged in, check their status
        try {
          // Ensure UserStatusController is initialized
          if (!Get.isRegistered<UserStatusController>()) {
            log(' UserStatusController not registered yet, initializing...');
            Get.lazyPut(() => UserStatusController(userStatusRepo: sl()), fenix: true);
          }

          final userStatusController = Get.find<UserStatusController>();
          await userStatusController.getUserStatus();

          // Check if user status is 1 (premium) or 0 (free)
          if (userStatusController.userStatusData != null) {
            final data = userStatusController.userStatusData;
            final userStatus = PremiumAccess.parseStatus(data);
            _isPremiumUser = userStatus == 1;

            log(' Premium status updated: $_isPremiumUser (user_status: $userStatus)');

            if (_isPremiumUser) {
              await PremiumAccess.grant();
            } else {
              await PremiumAccess.revoke(markCancelled: false);
            }

            applyLocalPremium(_isPremiumUser);
          } else {
            log(' User status data is null');
          }
        } catch (e) {
          log(' Error fetching user status: $e');
          // Keep the persisted value on error
        }
      } else {
        await PremiumAccess.revoke(markCancelled: false);
        applyLocalPremium(false);
        log(' User not logged in, showing ads');
      }
    } catch (e) {
      log(' Error checking premium status: $e');
      _isPremiumUser = false; // Default to free user on error
      _notify();
    }
  }

  // Call this method after user logs in
  Future<void> updatePremiumStatus() async {
    log('🔄 Manually updating premium status...');
    await _checkPremiumStatus();
    log('✅ Premium status update complete: $_isPremiumUser');
  }

  void applyLocalPremium(bool isPremium) {
    _isPremiumUser = isPremium;
    _notify();
  }

  // Debug method to check current ad status
  void debugAdStatus() {
    log('═══════════ AD STATUS DEBUG ═══════════');
    log('isPremiumUser: $_isPremiumUser');
    log('isAnyAdEnabled: $isAnyAdEnabled');
    log('shouldShowBanner: $shouldShowBanner');
    log('shouldShowNative: $shouldShowNative');
    log('shouldShowInterstitial: $shouldShowInterstitial');
    log('════════════════════════════════════════');
  }

  // Manual override for testing (DEBUG ONLY)
  Future<void> setTestPremiumStatus(bool isPremium) async {
    _isPremiumUser = isPremium;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_premium_user', isPremium);
    _notify();
    log('🧪 TEST: Premium status manually set to: $isPremium');
    debugAdStatus();
  }

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isLoadingAdmob = false;
  bool get isLoadingAdmob => _isLoadingAdmob;

  // Premium user status - 0 = free, 1 = premium
  bool _isPremiumUser = false;
  bool get isPremiumUser => _isPremiumUser;

  dynamic appSettingData;
  dynamic admobData;

  // Exposed admob fields for easy access - initialized with fallback values
  String admobAppId = _androidAppId;
  String admobNativeAd = _androidNativeId;
  bool admobNativeEnabled = true;
  String admobBannerAd = _androidBannerId;
  bool admobBannerEnabled = true;
  String admobInterstitialAd = _androidInterstitialId;
  bool admobInterstitialEnabled = true;
  String admobRewardedAd = _androidRewardedId;
  bool admobRewardedEnabled = true;
  String admobOpenAd = _androidOpenId;
  bool admobOpenEnabled = true;

  Future<void> getAppSettingData() async {
    _isLoading = true;
    _notify();

    ApiResponse apiResponse = await settingRepo.getAppSettingData();

    _isLoading = false;

    if (apiResponse.response != null &&
        apiResponse.response!.statusCode == 200 &&
        apiResponse.response!.data != null) {
      try {
        final raw = apiResponse.response!.data;
        appSettingData = raw is Map ? Map<String, dynamic>.from(raw) : raw;

        // Persist commonly used fields to SharedPreferences for easy access elsewhere
        try {
          final prefs = await SharedPreferences.getInstance();
          final settings = appSettingData is Map ? Map<String, dynamic>.from(appSettingData) : <String, dynamic>{};

          await prefs.setString('rate_app_url', (settings['rate_app_url'] ?? '').toString());
          await prefs.setString('about_us', (settings['about_us'] ?? '').toString());
          await prefs.setString('terms_conditions', (settings['terms_conditions'] ?? '').toString());
          await prefs.setString('privacy_policy', (settings['privacy_policy'] ?? '').toString());
          await prefs.setString('ads_setting', (settings['ads_setting'] ?? '').toString());

          // also keep raw data for debugging or complex use
          await prefs.setString('app_setting_data_raw', settings.toString());
          getAdmobData();
        } catch (e) {
          log('Failed to persist app_setting data to prefs: $e');
        }

      } catch (e) {
        log('Failed to parse: $e');
      }
    } else {
      log('Failed to load data. Status: ${apiResponse.response?.statusCode}');
    }

    _notify();
  }

  Future<void> getAdmobData() async {
    _isLoadingAdmob = true;
    _notify();

    ApiResponse apiResponse = await settingRepo.getAdmobData();

    _isLoadingAdmob = false;

    if (apiResponse.response != null &&
        apiResponse.response!.statusCode == 200 &&
        apiResponse.response!.data != null) {
      try {
        admobData = apiResponse.response!.data;

        // Parse fields safely and expose them as typed properties
        try {
          final data = admobData as Map<String, dynamic>;

          final platform = _ios ? 'ios' : 'android';
          String pick(String type, String legacy, String fallback) {
            final value = (data['admob_${platform}_$type'] ?? data[legacy] ?? '').toString().trim();
            return value.isEmpty ? fallback : value;
          }

          bool enabled(String type, String legacy, bool fallback) {
            final raw = data['admob_${platform}_${type}_enabled'] ?? data[legacy];
            if (raw == null || raw.toString().isEmpty) return fallback;
            return raw.toString() == '1' || raw == true;
          }

          admobAppId = pick('app_id', 'admob_app_id', _fallbackAppId);
          admobNativeAd = pick('native_ad', 'admob_native_ad', _fallbackNativeId);
          admobNativeEnabled = enabled('native', 'admob_native_enabled', true);
          admobBannerAd = pick('banner_ad', 'admob_banner_ad', _fallbackBannerId);
          admobBannerEnabled = enabled('banner', 'admob_banner_enabled', true);
          admobInterstitialAd = pick('interstitial_ad', 'admob_interstitial_ad', _fallbackInterstitialId);
          admobInterstitialEnabled = enabled('interstitial', 'admob_interstitial_enabled', true);
          admobRewardedAd = pick('rewarded_ad', 'admob_rewarded_ad', _fallbackRewardedId);
          admobRewardedEnabled = enabled('rewarded', 'admob_rewarded_enabled', true);
          admobOpenAd = pick('open_ad', 'admob_open_ad', _fallbackOpenId);
          admobOpenEnabled = enabled('open', 'admob_open_enabled', true);

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('admob_app_id', admobAppId);
          await prefs.setString('admob_native_ad', admobNativeAd);
          await prefs.setBool('admob_native_enabled', admobNativeEnabled);
          await prefs.setString('admob_banner_ad', admobBannerAd);
          await prefs.setBool('admob_banner_enabled', admobBannerEnabled);
          await prefs.setString('admob_interstitial_ad', admobInterstitialAd);
          await prefs.setBool('admob_interstitial_enabled', admobInterstitialEnabled);
          await prefs.setString('admob_rewarded_ad', admobRewardedAd);
          await prefs.setBool('admob_rewarded_enabled', admobRewardedEnabled);
          await prefs.setString('admob_open_ad', admobOpenAd);
          await prefs.setBool('admob_open_enabled', admobOpenEnabled);

          log('AdMob config loaded for $platform');
        } catch (e) {
          log('❌ Failed to parse admob fields: $e');
          _useFallbackAdIds();
        }

      } catch (e) {
        log('❌ Failed to parse admob data: $e');
        _useFallbackAdIds();
      }
    } else {
      log('❌ Failed to load AdMob data. Status: ${apiResponse.response?.statusCode}');
      log('⚠️ Using fallback ad IDs');
      _useFallbackAdIds();
    }

    _notify();
  }

  // Use fallback ad IDs when API fails
  void _useFallbackAdIds() async {
    admobAppId = _fallbackAppId;
    admobBannerAd = _fallbackBannerId;
    admobBannerEnabled = true;
    admobInterstitialAd = _fallbackInterstitialId;
    admobInterstitialEnabled = true;
    admobRewardedAd = _fallbackRewardedId;
    admobRewardedEnabled = true;
    admobNativeAd = _fallbackNativeId;
    admobNativeEnabled = true;
    admobOpenAd = _fallbackOpenId;
    admobOpenEnabled = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('admob_app_id', admobAppId);
      await prefs.setString('admob_banner_ad', admobBannerAd);
      await prefs.setBool('admob_banner_enabled', admobBannerEnabled);
      await prefs.setString('admob_interstitial_ad', admobInterstitialAd);
      await prefs.setBool('admob_interstitial_enabled', admobInterstitialEnabled);
      await prefs.setString('admob_rewarded_ad', admobRewardedAd);
      await prefs.setBool('admob_rewarded_enabled', admobRewardedEnabled);
      await prefs.setString('admob_native_ad', admobNativeAd);
      await prefs.setBool('admob_native_enabled', admobNativeEnabled);
      await prefs.setString('admob_open_ad', admobOpenAd);
      await prefs.setBool('admob_open_enabled', admobOpenEnabled);
    } catch (e) {
      log('Failed to persist fallback ad IDs: $e');
    }

    log('📌 Fallback Ad IDs activated:');
    log('  App ID: $admobAppId');
    log('  Banner: $admobBannerAd (Enabled: $admobBannerEnabled)');
    log('  Interstitial: $admobInterstitialAd (Enabled: $admobInterstitialEnabled)');
  }

  // Load from SharedPreferences so ad ids & flags are available immediately on app start
  Future<void> _loadPersistedAdmobConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Load premium status FIRST - this is critical to prevent ads from showing
      _isPremiumUser = prefs.getBool('is_premium_user') ?? false;
      log('Loaded persisted premium status: $_isPremiumUser');

      String keep(String? stored, String fallback) {
        if (stored == null || stored.isEmpty || stored.contains('4718280724338715')) {
          return fallback;
        }
        return stored;
      }

      admobAppId = keep(prefs.getString('admob_app_id'), admobAppId);
      admobNativeAd = keep(prefs.getString('admob_native_ad'), admobNativeAd);
      admobBannerAd = keep(prefs.getString('admob_banner_ad'), admobBannerAd);
      admobInterstitialAd = keep(prefs.getString('admob_interstitial_ad'), admobInterstitialAd);
      admobRewardedAd = keep(prefs.getString('admob_rewarded_ad'), admobRewardedAd);
      admobOpenAd = keep(prefs.getString('admob_open_ad'), admobOpenAd);

      void applyEnabled(String id, String flagKey, void Function(bool value) setFlag) {
        if (id.isEmpty || id.contains('3940256099942544')) return;
        final stored = prefs.getBool(flagKey);
        if (stored != null) setFlag(stored);
      }

      applyEnabled(admobNativeAd, 'admob_native_enabled', (value) => admobNativeEnabled = value);
      applyEnabled(admobBannerAd, 'admob_banner_enabled', (value) => admobBannerEnabled = value);
      applyEnabled(admobInterstitialAd, 'admob_interstitial_enabled', (value) => admobInterstitialEnabled = value);
      applyEnabled(admobRewardedAd, 'admob_rewarded_enabled', (value) => admobRewardedEnabled = value);
      applyEnabled(admobOpenAd, 'admob_open_enabled', (value) => admobOpenEnabled = value);

      // Trigger UI update
      _notify();
    } catch (e) {
      log('Failed to load persisted admob config: $e');
    }
  }

  // Convenience getters - don't show ads for premium users
  bool get isAnyAdEnabled =>
      !AppPlatform.isDesktop &&
      !_isPremiumUser &&
      (admobBannerEnabled || admobNativeEnabled || admobInterstitialEnabled || admobRewardedEnabled || admobOpenEnabled);

  String contentFor(String key) {
    if (appSettingData is Map) {
      return (appSettingData[key] ?? '').toString();
    }
    return '';
  }

  bool get shouldShowBanner => !_isPremiumUser && isAnyAdEnabled && admobBannerEnabled && admobBannerAd.isNotEmpty;
  bool get shouldShowNative => !_isPremiumUser && isAnyAdEnabled && admobNativeEnabled && admobNativeAd.isNotEmpty;
  bool get shouldShowInterstitial => !_isPremiumUser && isAnyAdEnabled && admobInterstitialEnabled && admobInterstitialAd.isNotEmpty;
  bool get shouldShowRewarded => !_isPremiumUser && isAnyAdEnabled && admobRewardedEnabled && admobRewardedAd.isNotEmpty;
  bool get shouldShowOpen => !_isPremiumUser && isAnyAdEnabled && admobOpenEnabled && admobOpenAd.isNotEmpty;
}

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../data/model/base_model/api_response.dart';
import '../data/repository/profile_repo.dart';
import '../utils/premium_access.dart';
import 'app_setting_controller.dart';

class ProfileController extends GetxController {
  final ProfileRepo profileRepo;

  ProfileController({required this.profileRepo});

  bool isLoading = false;
  bool isLoadingCancel = false;

  dynamic profileData;
  dynamic subscriptionCancelData;

  DateTime? _lastTrialNoticeAt;

  bool _isPremiumFlag(dynamic data) {
    final premium = data?['isPremium'];
    return premium == 1 || premium == '1' || premium == true;
  }

  DateTime? _expiryFromData(dynamic data) {
    final raw = data?['expired_date']?.toString();
    if (raw == null || raw.isEmpty || raw == 'null') return null;
    return DateTime.tryParse(raw);
  }

  bool isPremiumActive(dynamic data) {
    final isPremium = _isPremiumFlag(data);
    final expiry = _expiryFromData(data);
    if (!isPremium) return false;
    if (expiry == null) return true;
    return expiry.isAfter(DateTime.now());
  }

  Future<void> _applyLocalPremium(bool isPremium, {bool markCancelled = false}) async {
    if (isPremium) {
      await PremiumAccess.grant();
    } else {
      await PremiumAccess.revoke(markCancelled: markCancelled);
    }
    if (Get.isRegistered<AppSettingController>()) {
      Get.find<AppSettingController>().applyLocalPremium(isPremium);
    }
  }

  Future<void> _syncLocalPremiumFromProfile() async {
    if (profileData == null) return;
    await _applyLocalPremium(isPremiumActive(profileData));
  }

  Future<dynamic> getProfileData() async {
    isLoading = true;
    update();
    ApiResponse apiResponse = await profileRepo.getProfileData();

    if (apiResponse.response != null && apiResponse.response!.statusCode == 200) {
      isLoading = false;
      final data = apiResponse.response!.data;
      if (data is Map && data['error'] != null) {
        profileData = null;
      } else if (data != null) {
        profileData = data;
        await _syncLocalPremiumFromProfile();
      }
      update();
      return apiResponse.response!.statusCode;
    } else {
      isLoading = false;
      update();
      return apiResponse.response?.statusCode;
    }
  }

  Future<dynamic> cancelSubscriptionData({bool markCancelled = true}) async {
    isLoadingCancel = true;
    update();

    ApiResponse apiResponse = await profileRepo.cancelSubscription();

    if (apiResponse.response != null && apiResponse.response!.statusCode == 200) {
      final data = apiResponse.response!.data;
      final stillPremium = data is Map && (data['isPremium'] == 1 || data['isPremium'] == '1' || data['isPremium'] == true);
      await _applyLocalPremium(stillPremium, markCancelled: markCancelled && !stillPremium);
      if (data != null) {
        subscriptionCancelData = data;
      }
      if (profileData is Map) {
        profileData = Map<String, dynamic>.from(profileData as Map);
        profileData['isPremium'] = stillPremium ? 1 : 0;
        if (data is Map) {
          profileData['expired_date'] = data['expired_date'];
          profileData['pakage_name'] = data['pakage_name'];
          profileData['price'] = data['price'];
          profileData['validity'] = data['validity'];
          profileData['play_active'] = data['play_active'];
          profileData['manual_active'] = data['manual_active'];
          profileData['premium_source'] = data['premium_source'];
        } else if (!stillPremium) {
          profileData['expired_date'] = null;
          profileData['validity'] = null;
          profileData['pakage_name'] = null;
          profileData['price'] = null;
          profileData['subscription_id'] = null;
        }
      }
      isLoadingCancel = false;
      update();
      return apiResponse.response!.statusCode;
    }

    isLoadingCancel = false;
    update();
    return apiResponse.response?.statusCode;
  }

  Future<bool> cancelIfTrialExpired({
    bool refreshProfile = true,
    bool notifyUser = true,
  }) async {
    if (refreshProfile || profileData == null) {
      await getProfileData();
    }

    final data = profileData;
    if (data == null) return false;

    if (isPremiumActive(data)) {
      await _applyLocalPremium(true);
      return false;
    }

    final wasPremiumFlag = _isPremiumFlag(data);
    final expiry = _expiryFromData(data);
    final isExpired = wasPremiumFlag && expiry != null && !expiry.isAfter(DateTime.now());

    if (wasPremiumFlag || isExpired) {
      await cancelSubscriptionData(markCancelled: false);
    } else {
      await _applyLocalPremium(false);
    }

    if (notifyUser && isExpired) {
      final now = DateTime.now();
      if (_lastTrialNoticeAt == null || now.difference(_lastTrialNoticeAt!) > const Duration(seconds: 30)) {
        _lastTrialNoticeAt = now;
        Get.snackbar(
          'Subscription expired'.tr,
          'Your premium plan has ended. Please purchase premium to continue premium servers.'.tr,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.orange,
          colorText: Colors.white,
        );
      }
    }

    return true;
  }
}

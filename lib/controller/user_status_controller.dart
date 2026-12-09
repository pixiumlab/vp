import 'dart:developer';

import 'package:get/get.dart';
import '../data/model/base_model/api_response.dart';
import '../data/repository/user_status_repo.dart';
import '../utils/premium_access.dart';

class UserStatusController extends GetxController {
  final UserStatusRepo userStatusRepo;

  UserStatusController({required this.userStatusRepo});

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  dynamic userStatusData;
  int _userStatus = 0; // 0 = free, 1 = premium
  int get userStatus => _userStatus;
  bool get isPremium => _userStatus == 1;

  Future<dynamic> getUserStatus() async {
    _isLoading = true;
    update();
    ApiResponse apiResponse = await userStatusRepo.getUserStatus();

    if (apiResponse.response != null && apiResponse.response!.statusCode == 200) {
      _isLoading = false;
      update();
      if (apiResponse.response!.data != null) {
        userStatusData = apiResponse.response!.data;
        log("userStatusData: $userStatusData");

        try {
          _userStatus = PremiumAccess.parseStatus(userStatusData);

          if (_userStatus == 1) {
            await PremiumAccess.grant();
          } else {
            await PremiumAccess.revoke(markCancelled: false);
          }

          log("User status: $_userStatus (${_userStatus == 1 ? 'Premium' : 'Free'})");
        } catch (e) {
          log("Error parsing user status: $e");
        }
      }

    } else {
      _isLoading = false;
      update();
    }
  }


}


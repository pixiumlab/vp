import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../utils/app_strings.dart';
import '../../utils/auth_token_storage.dart';
import '../datasource/remote/dio/dio_client.dart';
import '../datasource/remote/exception/api_error_handler.dart';
import '../model/base_model/api_response.dart';

class ProfileRepo {
  final DioClient dioClient;
  final FlutterSecureStorage secureStorage;

  ProfileRepo({required this.dioClient, required this.secureStorage});

  Future<ApiResponse> getProfileData() async {
    try {
      final token = await readStoredAuthToken(secureStorage);
      if (token.isNotEmpty) {
        dioClient.updateHeader(token, '');
      }
      Response response = await dioClient.get(AppStrings.profileUrl);
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }

  cancelSubscription() async {
    try {
      final token = await readStoredAuthToken(secureStorage);
      if (token.isNotEmpty) {
        dioClient.updateHeader(token, '');
      }
      Response response = await dioClient.post(
        AppStrings.subscriptionCancelUrl,
      );
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }

}
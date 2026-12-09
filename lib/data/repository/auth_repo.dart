import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../utils/app_strings.dart';
import '../../utils/auth_token_storage.dart';
import '../datasource/remote/dio/dio_client.dart';
import '../datasource/remote/exception/api_error_handler.dart';
import '../model/base_model/api_response.dart';

class AuthRepo {
  final DioClient dioClient;
  final FlutterSecureStorage secureStorage;

  AuthRepo({
    required this.dioClient,
    required this.secureStorage,
  });

  // ===================== API ======================

  Future<ApiResponse> register({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      Response response = await dioClient.post(
        AppStrings.registerUrl,
        data: {
          "name": name,
          "email": email,
          "password": password,
        },
      );
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }

  Future<ApiResponse> login({
    required String email,
    required String password,
    required String deviceId,
  }) async {
    try {
      Response response = await dioClient.post(
        AppStrings.loginUrl,
        data: {
          "email": email,
          "password": password,
          "device_id": deviceId,
        },
      );
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }

  Future<ApiResponse> forgetPassword({dynamic email}) async {
    try {
      Response response = await dioClient.post(
        AppStrings.forgetPasswordUrl,
        data: {
          "email" : email,
        },
      );
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }

  Future<ApiResponse> resetPassword({dynamic email,dynamic token, dynamic password, dynamic confirmPassword}) async
  {
    try {
      Response response = await dioClient.post(
        AppStrings.resetPasswordUrl,
        data: {
          "token" : token,
          "email" : email,
          "password" : password,
          "password_confirmation" : confirmPassword,
        },
      );
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }

  // ===================== TOKEN ======================

  /// Save token securely and update Dio headers
  Future<void> saveUserToken(String token) async {
    dioClient.updateHeader(token, "");
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppStrings.tokenKey, token);
    try {
      await secureStorage.write(key: AppStrings.tokenKey, value: token);
    } catch (_) {
      // Keychain / secure storage can fail on some desktop builds; prefs + Dio still work.
    }
  }

  /// Get token securely
  Future<String> getUserToken() async {
    return readStoredAuthToken(secureStorage);
  }

  /// Remove token
  Future<void> removeUserToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppStrings.tokenKey);
    try {
      await secureStorage.delete(key: AppStrings.tokenKey);
    } catch (_) {}
  }

  /// Same as saveUserToken but sets Dio headers too
  Future<void> saveAuthToken(String token) async {
    dioClient.token = token;
    dioClient.dio?.options.headers = {
      'Content-Type': 'application/json; charset=UTF-8',
      'Authorization': 'Bearer $token',
    };
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppStrings.tokenKey, token);
    try {
      await secureStorage.write(key: AppStrings.tokenKey, value: token);
    } catch (_) {}
  }

  /// Get auth token for header
  Future<String> getAuthToken() async {
    return getUserToken();
  }
}

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../utils/app_strings.dart';
import '../../utils/auth_token_storage.dart';
import '../datasource/remote/dio/dio_client.dart';
import '../datasource/remote/exception/api_error_handler.dart';
import '../model/base_model/api_response.dart';

class UserStatusRepo {
  final DioClient dioClient;
  final FlutterSecureStorage secureStorage;

  UserStatusRepo({required this.dioClient, required this.secureStorage});

  Future<ApiResponse> getUserStatus() async {
    try {
      final token = await readStoredAuthToken(secureStorage);
      if (token.isNotEmpty) {
        dioClient.updateHeader(token, '');
      }
      Response response = await dioClient.get(AppStrings.userStatusUrl);
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }
}
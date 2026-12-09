import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../utils/app_strings.dart';
import '../../utils/auth_token_storage.dart';
import '../datasource/remote/dio/dio_client.dart';
import '../datasource/remote/exception/api_error_handler.dart';
import '../model/base_model/api_response.dart';

class SubscriptionRepo {
  final DioClient dioClient;
  final FlutterSecureStorage secureStorage;

  SubscriptionRepo({required this.dioClient, required this.secureStorage});

  Future<ApiResponse> purchaseSubscription({
    dynamic packageName,
    dynamic validity,
    dynamic price,
    dynamic productId,
  }) async {
    try {
      final token = await readStoredAuthToken(secureStorage);
      if (token.isNotEmpty) {
        dioClient.updateHeader(token, '');
      }
      final response = await dioClient.post(
        AppStrings.subscriptionUrl,
        data: {
          'product_id': productId,
          'package_name': packageName,
          'validity': validity,
          'price': price,
        },
      );
      return ApiResponse.withSuccess(response);
    } catch (e) {
      return ApiResponse.withError(ApiErrorHandler.getMessage(e));
    }
  }
}

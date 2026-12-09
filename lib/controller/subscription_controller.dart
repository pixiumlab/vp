import 'package:get/get.dart';
import '../data/model/base_model/api_response.dart';
import '../data/repository/subscription_repo.dart';

class SubscriptionController extends GetxController {
  final SubscriptionRepo subscriptionRepo;

  SubscriptionController({required this.subscriptionRepo});

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  dynamic subscribeData;

  Future<dynamic> purchaseSubscription({
    dynamic packageName,
    dynamic validity,
    dynamic price,
    dynamic productId,
  }) async {
    _isLoading = true;
    update();
    ApiResponse apiResponse = await subscriptionRepo.purchaseSubscription(
      packageName: packageName,
      price: price,
      validity: validity,
      productId: productId,
    );

    _isLoading = false;
    update();

    if (apiResponse.response != null && apiResponse.response!.statusCode == 200) {
      subscribeData = apiResponse.response!.data;
      if (subscribeData is Map && subscribeData['error'] != null) {
        return null;
      }
      return apiResponse.response!.statusCode;
    }
    return apiResponse.response?.statusCode;
  }


}
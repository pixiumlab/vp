import 'dart:developer';
import 'package:get/get.dart';
import 'package:iyfvpn/data/repository/v2ray_repo.dart';
import 'package:iyfvpn/model/v2ray_vpn_model.dart';
import 'package:iyfvpn/utils/server_load.dart';
import '../data/model/base_model/api_response.dart';

class V2rayVpnController extends GetxController {
  final V2rayVpnRepo v2rayVpnRepo;

  V2rayVpnController({required this.v2rayVpnRepo});

  bool _isLoadingV2rayVpn = false;
  bool get isLoadingV2rayVpn => _isLoadingV2rayVpn;

  List<V2rayVpnModel> _vpnServers = [];
  List<V2rayVpnModel> get vpnServers => _vpnServers;

  Future<void> getV2rayVpnData() async {
    _isLoadingV2rayVpn = true;
    update();

    ApiResponse apiResponse = await v2rayVpnRepo.getV2rayVpnData();

    _isLoadingV2rayVpn = false;

    if (apiResponse.response != null &&
        apiResponse.response!.statusCode == 200 &&
        apiResponse.response!.data != null) {
      try {
        final payload = apiResponse.response!.data;
        final List<dynamic> rawList = payload is Map
            ? (payload['data'] as List? ?? [])
            : (payload is List ? payload : []);
        _vpnServers = rawList
            .whereType<Map>()
            .map((e) => V2rayVpnModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        sortServersByLoad(_vpnServers);

      } catch (e) {
        _vpnServers = [];
        log('Failed to parse VPN server list: $e');
      }
    } else {
      _vpnServers = [];
      log('Failed to load VPN data. Status: ${apiResponse.response?.statusCode}');
    }

    update(); // Notify UI about data change
  }
}

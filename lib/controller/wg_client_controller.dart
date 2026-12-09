import 'dart:developer';
import 'package:get/get.dart';
import 'package:iyfvpn/data/repository/wg_client_repo.dart';
import 'package:iyfvpn/utils/vpn_config_codec.dart';
import '../data/model/base_model/api_response.dart';

class WgClientController extends GetxController {
  final WgClientRepo wgClientRepo;

  WgClientController({required this.wgClientRepo});

  bool _isLoadingGenerate = false;
  bool get isLoadingGenerate => _isLoadingGenerate;

  bool _isLoadingRemove = false;
  bool get isLoadingRemove => _isLoadingRemove;

  dynamic generateClientData;
  dynamic removeClientData;

  // Helper getters to safely extract config content and client name
  String? get configContent {
    if (generateClientData != null && generateClientData is Map) {
      return generateClientData['config_content']?.toString() ??
          generateClientData['config']?['content']?.toString();
    }
    return null;
  }

  String? get clientName {
    if (generateClientData != null && generateClientData is Map) {
      return generateClientData['client_name']?.toString();
    }
    return null;
  }

  bool get isGenerateSuccess {
    if (generateClientData != null && generateClientData is Map) {
      return generateClientData['success'] == true;
    }
    return false;
  }

  Future<void> generateClient(
      {
        dynamic clientName, dynamic serverId, dynamic protocol
      }
      ) async {
    _isLoadingGenerate = true;
    generateClientData = null;
    update();

    print('═══════════════════════════════════════════════════════');
    print('🔵 GENERATE CLIENT REQUEST');
    print('Client Name: $clientName');
    print('Server ID: $serverId');
    print('Protocol: $protocol');
    print('═══════════════════════════════════════════════════════');

    ApiResponse apiResponse = await wgClientRepo.generateClient(
        clientName: clientName,
        serverId: serverId,
        protocol: protocol
    );

    _isLoadingGenerate = false;

    print('═══════════════════════════════════════════════════════');
    print('📥 GENERATE CLIENT RESPONSE');
    print('Response is null: ${apiResponse.response == null}');
    if (apiResponse.response != null) {
      print('Status Code: ${apiResponse.response!.statusCode}');
      print('Data is null: ${apiResponse.response!.data == null}');
    }
    if (apiResponse.error != null) {
      print('❌ API Error: ${apiResponse.error}');
      print('Error Type: ${apiResponse.error.runtimeType}');
    }
    print('═══════════════════════════════════════════════════════');

    // Check if we have response data regardless of status code
    // Sometimes server returns 500 but still has valid data
    if (apiResponse.response != null && apiResponse.response!.data != null) {
      try {
        final data = apiResponse.response!.data;
        final statusCode = apiResponse.response!.statusCode;

        // Check if data has the expected structure
        if (data is Map &&
            (data['config_content'] != null ||
                (data['config'] is Map && data['config']['content'] != null))) {
          generateClientData = unwrapVpnPayload(Map<String, dynamic>.from(data));
          print('Generate client ready (status: $statusCode), config length: ${configContent?.length ?? 0}');
        } else if (statusCode == 200 || statusCode == 201) {
          // Success status but unexpected data format
          generateClientData = data is Map ? unwrapVpnPayload(Map<String, dynamic>.from(data)) : data;
          print('Generate client returned status $statusCode without a config field');
        } else {
          // Error status and no valid data
          print('Generate client failed, status $statusCode');
        }
      } catch (e, stackTrace) {
        print('❌ Failed to parse: $e');
        print('Stack trace: $stackTrace');
        log('Failed to parse: $e');
      }
    } else {
      print('Generate client failed, status ${apiResponse.response?.statusCode}');
      log('Failed to load data. Status: ${apiResponse.response?.statusCode}');
    }

    update();
  }

  Future<void> removeClient(
      {
        dynamic clientName, dynamic serverId, dynamic protocol
      }
      ) async {
    _isLoadingRemove = true;
    update();

    print('═══════════════════════════════════════════════════════');
    print('🔴 REMOVE CLIENT REQUEST');
    print('Client Name: $clientName');
    print('Server ID: $serverId');
    print('Protocol: $protocol');
    print('═══════════════════════════════════════════════════════');

    ApiResponse apiResponse = await wgClientRepo.removeClient(
        clientName: clientName,
        serverId: serverId,
        protocol: protocol
    );

    _isLoadingRemove = false;

    print('═══════════════════════════════════════════════════════');
    print('📥 REMOVE CLIENT RESPONSE');
    print('Response is null: ${apiResponse.response == null}');
    if (apiResponse.response != null) {
      print('Status Code: ${apiResponse.response!.statusCode}');
      print('Data is null: ${apiResponse.response!.data == null}');
    }
    if (apiResponse.error != null) {
      print('❌ API Error: ${apiResponse.error}');
    }
    print('═══════════════════════════════════════════════════════');

    if (apiResponse.response != null &&
        (apiResponse.response!.statusCode == 200 || apiResponse.response!.statusCode == 201) &&
        apiResponse.response!.data != null) {
      try {
        removeClientData = apiResponse.response!.data;
        print('✅ Remove Client Success!');
        print('Response Data: $removeClientData');

      } catch (e) {
        print('❌ Failed to parse: $e');
        log('Failed to parse: $e');
      }
    } else {
      print('❌ Failed to remove client');
      print('Status Code: ${apiResponse.response?.statusCode}');
      print('Response: ${apiResponse.response?.data}');
      print('Error: ${apiResponse.error}');
      log('Failed to load data. Status: ${apiResponse.response?.statusCode}');
    }

    update();
  }
}

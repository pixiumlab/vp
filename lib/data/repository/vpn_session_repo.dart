import 'dart:math';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../utils/app_strings.dart';
import '../datasource/remote/dio/dio_client.dart';

class VpnSessionRepo {
  final DioClient dioClient;

  static const sessionPrefKey = 'app_session_key';
  static const selectedProtocolKey = 'selected_protocol';

  VpnSessionRepo({required this.dioClient});

  Future<String> sessionKey() async {
    final prefs = await SharedPreferences.getInstance();
    var key = prefs.getString(sessionPrefKey) ?? '';
    if (key.isEmpty) {
      key = 'pt_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 32)}';
      await prefs.setString(sessionPrefKey, key);
    }
    return key;
  }

  Future<void> heartbeat({
    dynamic serverId,
    String? protocol,
    bool? connected,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final proto = protocol ?? prefs.getString(selectedProtocolKey);
    final hasProtocol = proto != null && proto.isNotEmpty;
    return _post(
      AppStrings.appHeartbeatUrl,
      hasProtocol ? (serverId ?? prefs.getInt('id')) : null,
      hasProtocol ? proto : null,
      connected: connected,
    );
  }

  Future<void> notifySelect({required dynamic serverId, required String protocol}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(selectedProtocolKey, protocol);
    final id = int.tryParse('$serverId');
    if (id != null && id > 0) {
      await prefs.setInt('id', id);
    }
    return _post(AppStrings.serverSelectUrl, serverId, protocol);
  }

  Future<void> notifyUnselect() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(selectedProtocolKey);
    await prefs.remove('id');
    return _post(AppStrings.serverUnselectUrl, null, null);
  }

  Future<void> notifyConnect({required dynamic serverId, required String protocol}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(selectedProtocolKey, protocol);
    return _post(AppStrings.serverConnectUrl, serverId, protocol, connected: true);
  }

  Future<void> notifyDisconnect({required dynamic serverId, required String protocol}) {
    return _post(AppStrings.serverDisconnectUrl, serverId, protocol, connected: false);
  }

  Future<void> _post(
    String url,
    dynamic serverId,
    String? protocol, {
    bool? connected,
  }) async {
    try {
      final key = await sessionKey();
      final id = int.tryParse('$serverId');
      await dioClient.post(
        url,
        data: {
          'session_key': key,
          if (id != null && id > 0) 'server_id': id,
          if (protocol != null && protocol.isNotEmpty) 'protocol': protocol,
          if (connected != null) 'connected': connected,
        },
        options: Options(
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          validateStatus: (_) => true,
        ),
      );
    } catch (_) {}
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter_v2ray_client/flutter_v2ray.dart' as mobile;
import 'package:flutter_v2ray_client_desktop/flutter_v2ray_client_desktop.dart'
    as desktop;
import 'package:iyfvpn/utils/app_platform.dart';

/// Mirrors mobile [mobile.V2RayStatus] `state` strings for shared UI code.
class V2RayStatusModel {
  final String state;

  const V2RayStatusModel({this.state = 'DISCONNECTED'});
}

class V2RayEngine {
  final void Function(V2RayStatusModel status) onStatusChanged;

  mobile.V2ray? _mobile;
  desktop.FlutterV2rayClientDesktop? _desktop;
  bool _connecting = false;

  V2RayEngine({required this.onStatusChanged});

  Future<void> initialize() async {
    if (AppPlatform.isDesktop) {
      _desktop = desktop.FlutterV2rayClientDesktop(
        logListener: (line) {
          if (kDebugMode) debugPrint('V2RayDesktop: $line');
        },
        statusListener: (status) {
          if (_connecting &&
              status.state == desktop.ConnectionState.disconnected) {
            return;
          }
          final mapped = status.state == desktop.ConnectionState.connected
              ? 'CONNECTED'
              : 'DISCONNECTED';
          onStatusChanged(V2RayStatusModel(state: mapped));
        },
      );
      return;
    }

    _mobile = mobile.V2ray(onStatusChanged: (status) {
      onStatusChanged(V2RayStatusModel(state: status.state));
    });
    await _mobile!.initialize(
      notificationIconResourceType: 'mipmap',
      notificationIconResourceName: 'ic_launcher',
    );
  }

  Future<bool> requestPermission() async {
    if (AppPlatform.isDesktop) return true;
    return _mobile!.requestPermission();
  }

  Future<void> startV2Ray({
    required String remark,
    required String config,
  }) async {
    if (AppPlatform.isDesktop) {
      _connecting = true;
      onStatusChanged(const V2RayStatusModel(state: 'CONNECTING'));
      try {
        await _desktop!.startV2Ray(
          config: config,
          connectionType: desktop.ConnectionType.systemProxy,
        );
      } finally {
        _connecting = false;
      }
      return;
    }
    await Future<void>.value(
      _mobile!.startV2Ray(
        remark: remark,
        config: config,
        proxyOnly: false,
        bypassSubnets: null,
        blockedApps: null,
      ),
    );
  }

  Future<void> stopV2Ray() async {
    _connecting = false;
    if (AppPlatform.isDesktop) {
      await _desktop?.stopV2Ray();
      onStatusChanged(const V2RayStatusModel(state: 'DISCONNECTED'));
      return;
    }
    await _mobile?.stopV2Ray();
  }

  static Future<String> fullConfigFromUrl(String link) async {
    final trimmed = link.trim();
    if (trimmed.startsWith('{')) return trimmed;
    if (AppPlatform.isDesktop) {
      final parser = desktop.V2rayParser();
      await parser.parse(trimmed);
      return parser.json();
    }
    return mobile.V2ray.parseFromURL(trimmed).getFullConfiguration();
  }
}
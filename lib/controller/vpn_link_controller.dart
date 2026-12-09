import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

enum VpnPhase { off, connecting, on }

/// Connection state that stays alive when the user leaves the home screen.
/// Screens must not stop the tunnel just because they are no longer visible.
class VpnLinkController extends GetxController {
  VpnPhase phase = VpnPhase.off;
  String protocol = '';
  String vpnIp = '';
  int _lookup = 0;

  static VpnLinkController get ensure {
    if (Get.isRegistered<VpnLinkController>()) {
      return Get.find<VpnLinkController>();
    }
    return Get.put(VpnLinkController(), permanent: true);
  }

  bool get connected => phase == VpnPhase.on;

  void note({required VpnPhase phase, String protocol = ''}) {
    final becameConnected = phase == VpnPhase.on && this.phase != VpnPhase.on;
    this.phase = phase;
    if (protocol.isNotEmpty) this.protocol = protocol;
    if (phase == VpnPhase.off) vpnIp = '';
    update();
    if (becameConnected || (phase == VpnPhase.on && vpnIp.isEmpty)) {
      refreshIp();
    }
  }

  void rememberIp(String ip) {
    final next = ip.trim();
    if (next.isEmpty || phase != VpnPhase.on) return;
    vpnIp = next;
    update();
  }

  Future<void> refreshIp() async {
    if (phase != VpnPhase.on) return;
    final token = ++_lookup;
    final ip = await _lookupIp();
    if (token != _lookup || phase != VpnPhase.on || ip == null) return;
    vpnIp = ip;
    update();
  }

  Future<String?> _lookupIp() async {
    try {
      final response = await http
          .get(Uri.parse('https://api.ipify.org?format=json'))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final ip = (data['ip'] ?? '').toString().trim();
        if (ip.isNotEmpty) return ip;
      }
    } catch (error) {
      if (kDebugMode) print('VPN IP lookup failed: $error');
    }
    try {
      final response = await http
          .get(Uri.parse('https://api.my-ip.io/ip'))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final ip = response.body.trim();
        if (ip.isNotEmpty) return ip;
      }
    } catch (_) {}
    return null;
  }
}

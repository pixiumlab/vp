import 'dart:convert';
import 'dart:io';

import 'package:flutter_v2ray_client_desktop/flutter_v2ray_client_desktop_platform_interface.dart';

/// Local SOCKS inbound used by system proxy / TUN (sing-box).
const int kDesktopSocksPort = 10808;

/// Synthetic private domain used to satisfy Xray 26.7+ VLESS/Trojan
/// "no TLS on public IP" validation while still dialing the real IP via hosts.
const String _privateDialDomain = 'xray-node.private.local';

String safeBase64Decode(String source) {
  final l = source.length % 4;
  if (l != 0) {
    source += '=' * (4 - l);
  }
  return utf8.decode(base64Decode(source));
}

Future<String?> geResPath() async {
  if (Platform.isMacOS) {
    return await FlutterV2rayClientDesktopPlatform.instance.geResPath();
  }
  // Windows app runs elevated (requireAdministrator), so the install folder
  // next to the exe is writable for config.json / tun.json.
  return File(Platform.resolvedExecutable).parent.path;
}

/// Sanitize JSON for current Xray core before load:
/// - strip removed `allowInsecure`
/// - migrate freedom `settings.domainStrategy` → `streamSettings.sockopt.domainStrategy`
/// - normalize SOCKS inbound to [kDesktopSocksPort] for TUN/system proxy
/// - rewrite public-IP VLESS/Trojan without TLS to a private.local + hosts mapping
String sanitizeXrayConfig(String config) {
  if (config.isEmpty) return config;
  try {
    final decoded = jsonDecode(config);
    var next = _stripAllowInsecure(decoded);
    next = _migrateFreedomDomainStrategy(next);
    next = _normalizeSocksInboundPort(next);
    next = _rewriteInsecurePublicVlessAddress(next);
    return jsonEncode(next);
  } catch (_) {
    return config;
  }
}

dynamic _stripAllowInsecure(dynamic node) {
  if (node is Map) {
    final map = <String, dynamic>{};
    node.forEach((key, value) {
      if (key == 'allowInsecure') return;
      map[key.toString()] = _stripAllowInsecure(value);
    });
    return map;
  }
  if (node is List) {
    return node.map(_stripAllowInsecure).toList();
  }
  return node;
}

dynamic _migrateFreedomDomainStrategy(dynamic node) {
  if (node is! Map) return node;
  final root = Map<String, dynamic>.from(
    node.map((k, v) => MapEntry(k.toString(), v)),
  );
  final outbounds = root['outbounds'];
  if (outbounds is! List) return root;

  root['outbounds'] = outbounds.map((item) {
    if (item is! Map) return item;
    final outbound = Map<String, dynamic>.from(
      item.map((k, v) => MapEntry(k.toString(), v)),
    );
    final protocol = outbound['protocol']?.toString().toLowerCase();
    if (protocol != 'freedom') return outbound;

    final settingsRaw = outbound['settings'];
    if (settingsRaw is! Map || !settingsRaw.containsKey('domainStrategy')) {
      return outbound;
    }
    final settings = Map<String, dynamic>.from(
      settingsRaw.map((k, v) => MapEntry(k.toString(), v)),
    );
    var strategy = settings.remove('domainStrategy')?.toString() ?? '';
    outbound['settings'] = settings;
    if (strategy.isEmpty) return outbound;
    if (strategy.toLowerCase() == 'useip') {
      strategy = 'UseIP';
    }

    final streamRaw = outbound['streamSettings'];
    final streamSettings = streamRaw is Map
        ? Map<String, dynamic>.from(
            streamRaw.map((k, v) => MapEntry(k.toString(), v)),
          )
        : <String, dynamic>{};
    final sockoptRaw = streamSettings['sockopt'];
    final sockopt = sockoptRaw is Map
        ? Map<String, dynamic>.from(
            sockoptRaw.map((k, v) => MapEntry(k.toString(), v)),
          )
        : <String, dynamic>{};
    sockopt.putIfAbsent('domainStrategy', () => strategy);
    streamSettings['sockopt'] = sockopt;
    outbound['streamSettings'] = streamSettings;
    return outbound;
  }).toList();

  return root;
}

/// Ensure SOCKS inbound matches TUN/system-proxy endpoint ([kDesktopSocksPort]).
dynamic _normalizeSocksInboundPort(dynamic node) {
  if (node is! Map) return node;
  final root = Map<String, dynamic>.from(
    node.map((k, v) => MapEntry(k.toString(), v)),
  );
  final inbounds = root['inbounds'];
  if (inbounds is! List) return root;

  root['inbounds'] = inbounds.map((item) {
    if (item is! Map) return item;
    final inbound = Map<String, dynamic>.from(
      item.map((k, v) => MapEntry(k.toString(), v)),
    );
    final protocol = inbound['protocol']?.toString().toLowerCase();
    if (protocol == 'socks' || protocol == 'http') {
      inbound['port'] = kDesktopSocksPort;
      inbound['listen'] = inbound['listen'] ?? '127.0.0.1';
    }
    return inbound;
  }).toList();

  return root;
}

bool _isPublicIp(String host) {
  final uriHost = host.trim();
  final ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');
  final match = ipv4.firstMatch(uriHost);
  if (match == null) return false;
  final parts = List.generate(4, (i) => int.tryParse(match.group(i + 1)!) ?? -1);
  if (parts.any((p) => p < 0 || p > 255)) return false;
  final a = parts[0];
  final b = parts[1];
  // RFC1918 + loopback + link-local
  if (a == 10) return false;
  if (a == 127) return false;
  if (a == 192 && b == 168) return false;
  if (a == 172 && b >= 16 && b <= 31) return false;
  if (a == 169 && b == 254) return false;
  if (a == 0) return false;
  return true;
}

String? _extractTransportHost(Map<String, dynamic> streamSettings) {
  for (final key in ['wsSettings', 'httpupgradeSettings', 'httpSettings', 'xhttpSettings']) {
    final section = streamSettings[key];
    if (section is! Map) continue;
    final headers = section['headers'];
    if (headers is Map) {
      final host = headers['Host'] ?? headers['host'];
      if (host is String && host.trim().isNotEmpty) return host.trim();
      if (host is List && host.isNotEmpty) return host.first.toString().trim();
    }
    final hostField = section['host'];
    if (hostField is String && hostField.trim().isNotEmpty) {
      return hostField.trim();
    }
    if (hostField is List && hostField.isNotEmpty) {
      return hostField.first.toString().trim();
    }
  }
  final tls = streamSettings['tlsSettings'];
  if (tls is Map) {
    final sni = tls['serverName']?.toString().trim();
    if (sni != null && sni.isNotEmpty) return sni;
  }
  final reality = streamSettings['realitySettings'];
  if (reality is Map) {
    final sni = reality['serverName']?.toString().trim();
    if (sni != null && sni.isNotEmpty) return sni;
  }
  return null;
}

/// Xray 26.7+ rejects VLESS/Trojan with security=none to a public IP.
/// Rewrite address to a private *.local domain and map it back via dns.hosts.
dynamic _rewriteInsecurePublicVlessAddress(dynamic node) {
  if (node is! Map) return node;
  final root = Map<String, dynamic>.from(
    node.map((k, v) => MapEntry(k.toString(), v)),
  );
  final outbounds = root['outbounds'];
  if (outbounds is! List) return root;

  final hostMappings = <String, String>{};
  var rewrittenIndex = 0;

  root['outbounds'] = outbounds.map((item) {
    if (item is! Map) return item;
    final outbound = Map<String, dynamic>.from(
      item.map((k, v) => MapEntry(k.toString(), v)),
    );
    final protocol = outbound['protocol']?.toString().toLowerCase();
    if (protocol != 'vless' && protocol != 'trojan') return outbound;

    final streamRaw = outbound['streamSettings'];
    final streamSettings = streamRaw is Map
        ? Map<String, dynamic>.from(
            streamRaw.map((k, v) => MapEntry(k.toString(), v)),
          )
        : <String, dynamic>{};
    final security = streamSettings['security']?.toString().toLowerCase() ?? '';
    if (security.isNotEmpty && security != 'none') return outbound;

    final settingsRaw = outbound['settings'];
    if (settingsRaw is! Map) return outbound;
    final settings = Map<String, dynamic>.from(
      settingsRaw.map((k, v) => MapEntry(k.toString(), v)),
    );

    String? originalAddress;
    void replaceAddress(Map<String, dynamic> target) {
      final address = target['address']?.toString();
      if (address == null || !_isPublicIp(address)) return;
      originalAddress = address;
      final dialHost = '$_privateDialDomain${rewrittenIndex == 0 ? '' : '.$rewrittenIndex'}';
      rewrittenIndex++;
      target['address'] = dialHost;
      hostMappings[dialHost] = address;

      // Keep CDN/WS Host header so Cloudflare still routes correctly.
      final transportHost = _extractTransportHost(streamSettings);
      if (transportHost == null || transportHost.isEmpty) {
        final ws = streamSettings['wsSettings'];
        if (ws is Map) {
          final wsMap = Map<String, dynamic>.from(
            ws.map((k, v) => MapEntry(k.toString(), v)),
          );
          final headersRaw = wsMap['headers'];
          final headers = headersRaw is Map
              ? Map<String, dynamic>.from(
                  headersRaw.map((k, v) => MapEntry(k.toString(), v)),
                )
              : <String, dynamic>{};
          headers.putIfAbsent('Host', () => address);
          wsMap['headers'] = headers;
          streamSettings['wsSettings'] = wsMap;
          outbound['streamSettings'] = streamSettings;
        }
      }
    }

    final vnext = settings['vnext'];
    if (vnext is List && vnext.isNotEmpty && vnext.first is Map) {
      final first = Map<String, dynamic>.from(
        (vnext.first as Map).map((k, v) => MapEntry(k.toString(), v)),
      );
      replaceAddress(first);
      settings['vnext'] = [first, ...vnext.skip(1)];
    } else if (settings.containsKey('address')) {
      replaceAddress(settings);
    } else {
      final servers = settings['servers'];
      if (servers is List && servers.isNotEmpty && servers.first is Map) {
        final first = Map<String, dynamic>.from(
          (servers.first as Map).map((k, v) => MapEntry(k.toString(), v)),
        );
        replaceAddress(first);
        settings['servers'] = [first, ...servers.skip(1)];
      }
    }

    if (originalAddress == null) return outbound;
    outbound['settings'] = settings;
    return outbound;
  }).toList();

  if (hostMappings.isEmpty) return root;

  final dnsRaw = root['dns'];
  final dns = dnsRaw is Map
      ? Map<String, dynamic>.from(
          dnsRaw.map((k, v) => MapEntry(k.toString(), v)),
        )
      : <String, dynamic>{};
  final hostsRaw = dns['hosts'];
  final hosts = hostsRaw is Map
      ? Map<String, dynamic>.from(
          hostsRaw.map((k, v) => MapEntry(k.toString(), v)),
        )
      : <String, dynamic>{};
  hosts.addAll(hostMappings);
  dns['hosts'] = hosts;
  root['dns'] = dns;
  return root;
}

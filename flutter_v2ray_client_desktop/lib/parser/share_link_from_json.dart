import 'dart:convert';

/// Reverse of plugin URL parsers: builds a share-link from a full Xray JSON config.
///
/// Mirrors the field mappings in:
/// - [VlessURL], [VmessURL], [TrojanURL]
/// - [ShadowSocksURL], [SocksURL], [HysteriaURL]
/// - [V2RayURL.populateTransportSettings] / [V2RayURL.populateTlsSettings]
String? shareLinkFromJsonConfig(String jsonConfig) {
  try {
    final root = jsonDecode(jsonConfig);
    if (root is! Map) return null;
    final map = Map<String, dynamic>.from(root);
    final outbound = _findProxyOutbound(map);
    if (outbound == null) return null;

    final protocol = outbound['protocol']?.toString().toLowerCase();
    final remark = map['remarks']?.toString() ?? '';

    switch (protocol) {
      case 'vless':
        return _vlessShareLink(outbound, remark);
      case 'vmess':
        return _vmessShareLink(outbound, remark);
      case 'trojan':
        return _trojanShareLink(outbound, remark);
      case 'shadowsocks':
        return _shadowsocksShareLink(outbound, remark);
      case 'socks':
        return _socksShareLink(outbound, remark);
      case 'hysteria':
        return _hysteriaShareLink(outbound, remark);
      default:
        return null;
    }
  } catch (_) {
    return null;
  }
}

const _supportedProtocols = {
  'vless',
  'vmess',
  'trojan',
  'shadowsocks',
  'socks',
  'hysteria',
};

Map<String, dynamic>? _findProxyOutbound(Map<String, dynamic> root) {
  final outbounds = root['outbounds'];
  if (outbounds is! List) return null;

  Map<String, dynamic>? fallback;
  for (final item in outbounds) {
    if (item is! Map) continue;
    final outbound = Map<String, dynamic>.from(item);
    final protocol = outbound['protocol']?.toString().toLowerCase();
    if (outbound['tag']?.toString() == 'proxy') {
      return outbound;
    }
    if (protocol != null && _supportedProtocols.contains(protocol)) {
      fallback ??= outbound;
    }
  }
  return fallback;
}

// ---------------------------------------------------------------------------
// VLESS  (inverse of VlessURL)
// ---------------------------------------------------------------------------

String? _vlessShareLink(Map<String, dynamic> outbound, String remark) {
  final endpoint = _vlessEndpoint(outbound);
  if (endpoint == null) return null;

  final address = endpoint['address']?.toString();
  final port = endpoint['port'];
  final id = endpoint['id']?.toString();
  if (address == null || address.isEmpty || port == null || id == null) {
    return null;
  }

  final query = <String, String>{
    'encryption': endpoint['encryption']?.toString() ?? 'none',
  };
  final flow = endpoint['flow']?.toString();
  if (flow != null && flow.isNotEmpty) {
    query['flow'] = flow;
  }

  _appendTransportAndTlsQuery(query, outbound);

  return _buildUriShareLink(
    scheme: 'vless',
    userInfo: id,
    host: address,
    port: int.tryParse(port.toString()) ?? 443,
    query: query,
    remark: remark,
  );
}

/// Supports classic `vnext[].users[]` and flat `settings` shapes.
Map<String, dynamic>? _vlessEndpoint(Map<String, dynamic> outbound) {
  final vnext = _firstVnext(outbound);
  if (vnext != null) {
    final user = _firstUser(vnext);
    if (user == null) return null;
    return {
      'address': vnext['address'],
      'port': vnext['port'],
      'id': user['id'],
      'encryption': user['encryption'],
      'flow': user['flow'],
    };
  }

  final settings = outbound['settings'];
  if (settings is! Map) return null;
  if (settings['id'] == null || settings['address'] == null) return null;
  return Map<String, dynamic>.from(settings);
}

// ---------------------------------------------------------------------------
// Trojan  (inverse of TrojanURL)
// ---------------------------------------------------------------------------

String? _trojanShareLink(Map<String, dynamic> outbound, String remark) {
  final server = _firstServer(outbound) ?? _flatServerSettings(outbound);
  if (server == null) return null;

  final address = server['address']?.toString();
  final port = server['port'];
  final password = server['password']?.toString();
  if (address == null || address.isEmpty || port == null || password == null) {
    return null;
  }

  final query = <String, String>{};
  final flow = server['flow']?.toString();
  if (flow != null && flow.isNotEmpty) {
    query['flow'] = flow;
  }

  _appendTransportAndTlsQuery(query, outbound);
  // TrojanURL defaults security to tls when query params exist.
  query.putIfAbsent('security', () => 'tls');

  return _buildUriShareLink(
    scheme: 'trojan',
    userInfo: password,
    host: address,
    port: int.tryParse(port.toString()) ?? 443,
    query: query,
    remark: remark,
  );
}

// ---------------------------------------------------------------------------
// VMess  (inverse of VmessURL)
// ---------------------------------------------------------------------------

String? _vmessShareLink(Map<String, dynamic> outbound, String remark) {
  final vnext = _firstVnext(outbound);
  if (vnext == null) return null;
  final user = _firstUser(vnext);
  if (user == null) return null;

  final address = vnext['address']?.toString();
  final port = vnext['port'];
  final id = user['id']?.toString();
  if (address == null || address.isEmpty || port == null || id == null) {
    return null;
  }

  final stream = _streamSettings(outbound);
  var network = stream['network']?.toString() ?? 'tcp';
  if (network == 'raw') network = 'tcp';
  final security = stream['security']?.toString() ?? '';

  final raw = <String, dynamic>{
    'v': '2',
    'ps': remark,
    'add': address,
    'port': port.toString(),
    'id': id,
    'aid': (user['alterId'] ?? 0).toString(),
    'scy': user['security']?.toString() ?? 'auto',
    'net': network,
    'type': 'none',
    'host': '',
    'path': '',
    'tls': security == 'none' ? '' : security,
    'sni': '',
    'alpn': '',
    'fp': '',
  };

  _fillVmessTransportFields(raw, stream);
  _fillVmessTlsFields(raw, stream);

  final encoded = base64Encode(utf8.encode(jsonEncode(raw)));
  return 'vmess://$encoded';
}

// ---------------------------------------------------------------------------
// Shadowsocks  (inverse of ShadowSocksURL)
// ss://base64(method:password)@host:port?query#remark
// ---------------------------------------------------------------------------

String? _shadowsocksShareLink(Map<String, dynamic> outbound, String remark) {
  final server = _firstServer(outbound) ?? _flatServerSettings(outbound);
  if (server == null) return null;

  final address = server['address']?.toString();
  final port = server['port'];
  final method = server['method']?.toString();
  final password = server['password']?.toString();
  if (address == null ||
      address.isEmpty ||
      port == null ||
      method == null ||
      method.isEmpty ||
      password == null) {
    return null;
  }

  final userInfo = base64Encode(utf8.encode('$method:$password'));
  final query = <String, String>{};
  _appendTransportAndTlsQuery(query, outbound);

  return _buildUriShareLink(
    scheme: 'ss',
    userInfo: userInfo,
    host: address,
    port: int.tryParse(port.toString()) ?? 443,
    query: query,
    remark: remark,
  );
}

// ---------------------------------------------------------------------------
// Socks  (inverse of SocksURL)
// socks://base64(user:pass)@host:port#remark
// ---------------------------------------------------------------------------

String? _socksShareLink(Map<String, dynamic> outbound, String remark) {
  final server = _firstServer(outbound) ?? _flatServerSettings(outbound);
  if (server == null) return null;

  final address = server['address']?.toString();
  final port = server['port'];
  if (address == null || address.isEmpty || port == null) {
    return null;
  }

  String? userInfo;
  final users = server['users'];
  if (users is List && users.isNotEmpty && users.first is Map) {
    final user = Map<String, dynamic>.from(users.first as Map);
    final username = user['user']?.toString();
    final password = user['pass']?.toString() ?? '';
    if (username != null && username.isNotEmpty) {
      userInfo = base64Encode(utf8.encode('$username:$password'));
    }
  }

  return _buildUriShareLink(
    scheme: 'socks',
    userInfo: userInfo,
    host: address,
    port: int.tryParse(port.toString()) ?? 1080,
    query: const {},
    remark: remark,
  );
}

// ---------------------------------------------------------------------------
// Hysteria  (inverse of HysteriaURL)
// hysteria:// / hy:// (v1)  |  hysteria2:// / hy2:// (v2)
// ---------------------------------------------------------------------------

String? _hysteriaShareLink(Map<String, dynamic> outbound, String remark) {
  final settings = outbound['settings'];
  final stream = _streamSettings(outbound);
  final hysteria = stream['hysteriaSettings'];

  String? address;
  dynamic port;
  int version = 2;
  String auth = '';

  if (settings is Map) {
    address = settings['address']?.toString();
    port = settings['port'];
    version = int.tryParse(settings['version']?.toString() ?? '') ?? version;
  }

  if (hysteria is Map) {
    version = int.tryParse(hysteria['version']?.toString() ?? '') ?? version;
    auth = hysteria['auth']?.toString() ?? auth;
  }

  // Flat fallback (auth/address may live only in stream/settings).
  if ((address == null || address.isEmpty) && settings is Map) {
    address = settings['address']?.toString();
  }
  if (address == null || address.isEmpty || port == null) {
    return null;
  }

  final query = <String, String>{};
  final security = stream['security']?.toString();
  if (security != null && security.isNotEmpty) {
    query['security'] = security;
  } else {
    query['security'] = 'tls';
  }

  final tls = stream['tlsSettings'];
  if (tls is Map) {
    final sni = tls['serverName']?.toString();
    if (sni != null && sni.isNotEmpty) query['sni'] = sni;
    final fp = tls['fingerprint']?.toString();
    if (fp != null && fp.isNotEmpty) query['fp'] = fp;
    final pcs = tls['pinnedPeerCertSha256']?.toString();
    if (pcs != null && pcs.isNotEmpty) query['pcs'] = pcs;
    final vcn = tls['verifyPeerCertByName']?.toString();
    if (vcn != null && vcn.isNotEmpty) query['vcn'] = vcn;
  }

  if (hysteria is Map) {
    final idle = hysteria['udpIdleTimeout'];
    if (idle != null) {
      query['udpIdleTimeout'] = idle.toString();
    }
    final masquerade = hysteria['masquerade'];
    if (masquerade != null) {
      query['masquerade'] =
          masquerade is String ? masquerade : jsonEncode(masquerade);
    }
  }

  final finalmask = stream['finalmask'];
  if (finalmask != null) {
    query['fm'] = finalmask is String ? finalmask : jsonEncode(finalmask);
  }

  final scheme = version == 1 ? 'hysteria' : 'hysteria2';
  return _buildUriShareLink(
    scheme: scheme,
    userInfo: auth.isEmpty ? null : auth,
    host: address,
    port: int.tryParse(port.toString()) ?? 443,
    query: query,
    remark: remark,
  );
}

// ---------------------------------------------------------------------------
// Transport / TLS query (inverse of populateTransportSettings / populateTlsSettings)
// ---------------------------------------------------------------------------

void _appendTransportAndTlsQuery(
  Map<String, String> query,
  Map<String, dynamic> outbound,
) {
  final stream = _streamSettings(outbound);
  // Xray renamed tcp -> raw; share links / xray-knife still use tcp.
  var network = stream['network']?.toString() ?? 'tcp';
  if (network == 'raw') network = 'tcp';
  // Hysteria uses its own network name and is handled separately.
  if (network == 'hysteria') return;

  query['type'] = network;

  if (network == 'tcp') {
    final tcp = stream['tcpSettings'];
    if (tcp is Map) {
      final header = tcp['header'];
      if (header is Map) {
        final headerType = header['type']?.toString();
        if (headerType != null && headerType.isNotEmpty) {
          query['headerType'] = headerType;
        }
        if (headerType == 'http') {
          final request = header['request'];
          if (request is Map) {
            final path = request['path'];
            if (path is List && path.isNotEmpty) {
              query['path'] = path.map((e) => e.toString()).join(',');
            } else if (path != null) {
              query['path'] = path.toString();
            }
            final headers = request['headers'];
            if (headers is Map) {
              final host = headers['Host'] ?? headers['host'];
              if (host is List && host.isNotEmpty) {
                query['host'] = host.map((e) => e.toString()).join(',');
              } else if (host != null && host.toString().isNotEmpty) {
                query['host'] = host.toString();
              }
            }
          }
        }
      }
    }
  } else if (network == 'kcp') {
    final kcp = stream['kcpSettings'];
    if (kcp is Map) {
      final header = kcp['header'];
      if (header is Map && header['type'] != null) {
        query['headerType'] = header['type'].toString();
      }
      final seed = kcp['seed']?.toString();
      if (seed != null && seed.isNotEmpty) query['seed'] = seed;
    }
  } else if (network == 'ws') {
    final ws = stream['wsSettings'];
    if (ws is Map) {
      final path = ws['path'];
      if (path != null) {
        query['path'] = path is List ? path.join(',') : path.toString();
      }
      final headers = ws['headers'];
      if (headers is Map) {
        final host = headers['Host'] ?? headers['host'];
        if (host != null && host.toString().isNotEmpty) {
          query['host'] = host.toString();
        }
      }
    }
  } else if (network == 'h2' || network == 'http') {
    final h2 = stream['h2Setting'] ?? stream['httpSettings'];
    if (h2 is Map) {
      final host = h2['host'];
      if (host is List && host.isNotEmpty) {
        query['host'] = host.map((e) => e.toString()).join(',');
      } else if (host != null && host.toString().isNotEmpty) {
        query['host'] = host.toString();
      }
      final path = h2['path'];
      if (path != null) {
        query['path'] = path is List ? path.join(',') : path.toString();
      }
    }
  } else if (network == 'quic') {
    final quic = stream['quicSettings'];
    if (quic is Map) {
      final quicSecurity = quic['security']?.toString();
      if (quicSecurity != null && quicSecurity.isNotEmpty) {
        query['quicSecurity'] = quicSecurity;
      }
      final key = quic['key']?.toString();
      if (key != null && key.isNotEmpty) query['key'] = key;
      final header = quic['header'];
      if (header is Map && header['type'] != null) {
        query['headerType'] = header['type'].toString();
      }
    }
  } else if (network == 'grpc') {
    final grpc = stream['grpcSettings'];
    if (grpc is Map) {
      final serviceName = grpc['serviceName']?.toString();
      if (serviceName != null && serviceName.isNotEmpty) {
        query['serviceName'] = serviceName;
      }
      if (grpc['multiMode'] == true) {
        query['mode'] = 'multi';
      }
    }
  } else if (network == 'xhttp' || network == 'splithttp') {
    final xhttp = stream['xhttpSettings'] ?? stream['splithttpSettings'];
    if (xhttp is Map) {
      final path = xhttp['path']?.toString();
      if (path != null && path.isNotEmpty) query['path'] = path;
      final host = xhttp['host']?.toString();
      if (host != null && host.isNotEmpty) query['host'] = host;
      final mode = xhttp['mode']?.toString();
      if (mode != null && mode.isNotEmpty) query['mode'] = mode;
      final extra = xhttp['extra'];
      if (extra != null) {
        query['extra'] = extra is String ? extra : jsonEncode(extra);
      }
    }
  }

  final security = stream['security']?.toString() ?? '';
  if (security.isNotEmpty) {
    query['security'] = security;
  }

  if (security == 'tls') {
    final tls = stream['tlsSettings'];
    if (tls is Map) {
      final sni = tls['serverName']?.toString();
      if (sni != null && sni.isNotEmpty) query['sni'] = sni;
      final fp = tls['fingerprint']?.toString();
      if (fp != null && fp.isNotEmpty) query['fp'] = fp;
      final alpn = tls['alpn'];
      if (alpn is List && alpn.isNotEmpty) {
        query['alpn'] = alpn.map((e) => e.toString()).join(',');
      } else if (alpn is String && alpn.isNotEmpty) {
        query['alpn'] = alpn;
      }
      final pcs = tls['pinnedPeerCertSha256']?.toString();
      if (pcs != null && pcs.isNotEmpty) query['pcs'] = pcs;
      final vcn = tls['verifyPeerCertByName']?.toString();
      if (vcn != null && vcn.isNotEmpty) query['vcn'] = vcn;
    }
  } else if (security == 'reality') {
    final reality = stream['realitySettings'];
    if (reality is Map) {
      final sni = reality['serverName']?.toString();
      if (sni != null && sni.isNotEmpty) query['sni'] = sni;
      final fp = reality['fingerprint']?.toString();
      if (fp != null && fp.isNotEmpty) query['fp'] = fp;
      final pbk = reality['publicKey']?.toString();
      if (pbk != null && pbk.isNotEmpty) query['pbk'] = pbk;
      final sid = reality['shortId']?.toString();
      if (sid != null && sid.isNotEmpty) query['sid'] = sid;
      final spx = reality['spiderX']?.toString();
      if (spx != null && spx.isNotEmpty) query['spx'] = spx;
    }
  }
}

void _fillVmessTransportFields(
  Map<String, dynamic> raw,
  Map<String, dynamic> stream,
) {
  var network = stream['network']?.toString() ?? 'tcp';
  if (network == 'raw') network = 'tcp';
  raw['net'] = network;

  if (network == 'tcp') {
    final tcp = stream['tcpSettings'];
    if (tcp is Map) {
      final header = tcp['header'];
      if (header is Map) {
        raw['type'] = header['type']?.toString() ?? 'none';
        if (header['type'] == 'http') {
          final request = header['request'];
          if (request is Map) {
            final path = request['path'];
            if (path is List && path.isNotEmpty) {
              raw['path'] = path.map((e) => e.toString()).join(',');
            }
            final headers = request['headers'];
            if (headers is Map) {
              final host = headers['Host'] ?? headers['host'];
              if (host is List && host.isNotEmpty) {
                raw['host'] = host.map((e) => e.toString()).join(',');
              }
            }
          }
        }
      }
    }
  } else if (network == 'ws') {
    final ws = stream['wsSettings'];
    if (ws is Map) {
      raw['path'] = (ws['path'] ?? '').toString();
      final headers = ws['headers'];
      if (headers is Map) {
        raw['host'] = (headers['Host'] ?? headers['host'] ?? '').toString();
      }
    }
  } else if (network == 'kcp') {
    final kcp = stream['kcpSettings'];
    if (kcp is Map) {
      final header = kcp['header'];
      if (header is Map) {
        raw['type'] = header['type']?.toString() ?? 'none';
      }
      raw['path'] = (kcp['seed'] ?? '').toString();
    }
  } else if (network == 'grpc') {
    final grpc = stream['grpcSettings'];
    if (grpc is Map) {
      raw['path'] = (grpc['serviceName'] ?? '').toString();
      raw['type'] = grpc['multiMode'] == true ? 'multi' : 'gun';
    }
  } else if (network == 'quic') {
    final quic = stream['quicSettings'];
    if (quic is Map) {
      raw['host'] = (quic['security'] ?? '').toString();
      raw['path'] = (quic['key'] ?? '').toString();
      final header = quic['header'];
      if (header is Map) {
        raw['type'] = header['type']?.toString() ?? 'none';
      }
    }
  } else if (network == 'h2' || network == 'http') {
    final h2 = stream['h2Setting'] ?? stream['httpSettings'];
    if (h2 is Map) {
      final host = h2['host'];
      if (host is List) {
        raw['host'] = host.map((e) => e.toString()).join(',');
      } else {
        raw['host'] = (host ?? '').toString();
      }
      raw['path'] = (h2['path'] ?? '').toString();
    }
  } else if (network == 'xhttp' || network == 'splithttp') {
    final xhttp = stream['xhttpSettings'] ?? stream['splithttpSettings'];
    if (xhttp is Map) {
      raw['path'] = (xhttp['path'] ?? '').toString();
      raw['host'] = (xhttp['host'] ?? '').toString();
      raw['type'] = (xhttp['mode'] ?? '').toString();
    }
  }
}

void _fillVmessTlsFields(
  Map<String, dynamic> raw,
  Map<String, dynamic> stream,
) {
  final security = stream['security']?.toString() ?? '';
  if (security == 'tls') {
    final tls = stream['tlsSettings'];
    if (tls is Map) {
      raw['sni'] = (tls['serverName'] ?? '').toString();
      raw['fp'] = (tls['fingerprint'] ?? '').toString();
      final alpn = tls['alpn'];
      if (alpn is List) {
        raw['alpn'] = alpn.map((e) => e.toString()).join(',');
      } else {
        raw['alpn'] = (alpn ?? '').toString();
      }
      final pcs = tls['pinnedPeerCertSha256']?.toString();
      if (pcs != null && pcs.isNotEmpty) raw['pcs'] = pcs;
      final vcn = tls['verifyPeerCertByName']?.toString();
      if (vcn != null && vcn.isNotEmpty) raw['vcn'] = vcn;
    }
  } else if (security == 'reality') {
    final reality = stream['realitySettings'];
    if (reality is Map) {
      raw['sni'] = (reality['serverName'] ?? '').toString();
      raw['fp'] = (reality['fingerprint'] ?? '').toString();
      // VMess share format has limited reality support; keep sni/fp.
    }
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Map<String, dynamic> _streamSettings(Map<String, dynamic> outbound) {
  final stream = outbound['streamSettings'];
  if (stream is Map) {
    return Map<String, dynamic>.from(stream);
  }
  return {};
}

Map<String, dynamic>? _firstVnext(Map<String, dynamic> outbound) {
  final settings = outbound['settings'];
  if (settings is! Map) return null;
  final vnext = settings['vnext'];
  if (vnext is! List || vnext.isEmpty || vnext.first is! Map) return null;
  return Map<String, dynamic>.from(vnext.first as Map);
}

Map<String, dynamic>? _firstUser(Map<String, dynamic> vnext) {
  final users = vnext['users'];
  if (users is! List || users.isEmpty || users.first is! Map) return null;
  return Map<String, dynamic>.from(users.first as Map);
}

Map<String, dynamic>? _firstServer(Map<String, dynamic> outbound) {
  final settings = outbound['settings'];
  if (settings is! Map) return null;
  final servers = settings['servers'];
  if (servers is! List || servers.isEmpty || servers.first is! Map) return null;
  return Map<String, dynamic>.from(servers.first as Map);
}

/// Flat `settings` without a `servers` array (address/port/password at top level).
Map<String, dynamic>? _flatServerSettings(Map<String, dynamic> outbound) {
  final settings = outbound['settings'];
  if (settings is! Map) return null;
  if (settings['address'] == null) return null;
  return Map<String, dynamic>.from(settings);
}

String _buildUriShareLink({
  required String scheme,
  String? userInfo,
  required String host,
  required int port,
  required Map<String, String> query,
  required String remark,
}) {
  final uri = Uri(
    scheme: scheme,
    userInfo: (userInfo == null || userInfo.isEmpty) ? null : userInfo,
    host: host,
    port: port,
    queryParameters: query.isEmpty ? null : query,
    fragment: remark.isEmpty ? null : remark,
  );
  return uri.toString();
}

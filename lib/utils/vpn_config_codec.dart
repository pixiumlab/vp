import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;

/// Must match VPN_PAYLOAD_KEY on the admin server.
const String vpnPayloadKey =
    'e8b080250c77daf77e5cc03813f37f82a8617adbd572f1cb17c4599c174bda97';

const String _appPrefix = 'pt1:';

bool isPremiumType(dynamic type) {
  if (type == true || type == 1) return true;
  return type?.toString() == '1';
}

String asOpenVpnProfile(dynamic config) {
  var raw = revealPayload(config?.toString().trim() ?? '');
  if (raw.isEmpty) return '';
  if (!_looksLikeOpenVpn(raw)) {
    try {
      final decoded = utf8.decode(base64.decode(raw.replaceAll(RegExp(r'\s+'), '')));
      raw = decoded.trim();
    } catch (_) {}
  }
  if (!_looksLikeOpenVpn(raw)) return '';
  return raw.endsWith('\n') ? raw : '$raw\n';
}

/// Decrypt an API value. Plaintext is returned unchanged.
String revealPayload(String value) {
  final trimmed = value.trim();
  if (!trimmed.startsWith(_appPrefix)) return value;
  try {
    return _decrypt(trimmed);
  } catch (_) {
    return '';
  }
}

/// Read a saved preference. Supports the encrypted form and older base64 text.
String revealStored(String? value) {
  if (value == null || value.isEmpty) return '';
  if (value.startsWith(_appPrefix)) return revealPayload(value);
  try {
    final decoded = utf8.decode(base64.decode(value));
    if (decoded.startsWith(_appPrefix)) return revealPayload(decoded);
    return decoded;
  } catch (_) {
    return value;
  }
}

/// Encrypt a config before it is written to local storage.
String protectStored(String value) {
  if (value.isEmpty) return '';
  if (value.startsWith(_appPrefix)) return value;
  return _encrypt(value);
}

/// Decrypt config fields on a generated-client response.
Map<String, dynamic> unwrapVpnPayload(Map data) {
  final map = Map<String, dynamic>.from(data);
  final content = map['config_content'];
  if (content is String) {
    map['config_content'] = revealPayload(content);
  }
  final config = map['config'];
  if (config is Map) {
    final inner = Map<String, dynamic>.from(config);
    for (final key in ['content', 'uri', 'username', 'password']) {
      final field = inner[key];
      if (field is String) {
        inner[key] = revealPayload(field);
      }
    }
    map['config'] = inner;
  }
  return map;
}

Uint8List _keyBytes() {
  return Uint8List.fromList(sha256.convert(utf8.encode(vpnPayloadKey)).bytes);
}

String _encrypt(String plain) {
  final keyBytes = _keyBytes();
  final key = enc.Key(keyBytes);
  final iv = enc.IV.fromSecureRandom(16);
  final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
  final cipher = encrypter.encrypt(plain, iv: iv).bytes;
  final mac = Hmac(sha256, keyBytes).convert(<int>[...iv.bytes, ...cipher]).bytes;
  return _appPrefix + base64Encode(<int>[...mac, ...iv.bytes, ...cipher]);
}

String _decrypt(String payload) {
  final raw = base64Decode(payload.substring(_appPrefix.length));
  if (raw.length < 49) return '';
  final mac = raw.sublist(0, 32);
  final iv = raw.sublist(32, 48);
  final cipher = raw.sublist(48);
  final keyBytes = _keyBytes();
  final expected = Hmac(sha256, keyBytes).convert(<int>[...iv, ...cipher]).bytes;
  if (!_sameBytes(mac, expected)) return '';
  final encrypter = enc.Encrypter(enc.AES(enc.Key(keyBytes), mode: enc.AESMode.cbc));
  return encrypter.decrypt(enc.Encrypted(Uint8List.fromList(cipher)), iv: enc.IV(Uint8List.fromList(iv)));
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

bool _looksLikeOpenVpn(String value) {
  final lower = value.toLowerCase();
  return lower.contains('client') &&
      (lower.contains('remote ') || lower.contains('\nremote') || lower.contains('dev tun'));
}

import 'dart:io';
import 'dart:math';

import 'package:android_id/android_id.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _desktopIdKey = 'desktop_device_id';

const _flutterSecureStorage = FlutterSecureStorage();

/// Call from login/register so device_id is always ready (desktop-safe).
Future<String> ensureDeviceIdForAuth() => resolveDeviceId();

/// Stable device identifier for login/register device limits.
Future<String> resolveDeviceId() async {
  if (kIsWeb) {
    return _loadOrCreatePersistedId();
  }
  if (Platform.isIOS) {
    try {
      final ios = await DeviceInfoPlugin().iosInfo;
      final id = ios.identifierForVendor?.trim();
      if (_isUsableDeviceId(id)) return id!;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('resolveDeviceId iOS failed: $e');
      }
    }
    return _loadOrCreatePersistedId();
  }
  if (Platform.isAndroid) {
    try {
      final id = await const AndroidId().getId();
      if (_isUsableDeviceId(id)) return id!.trim();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('resolveDeviceId Android failed: $e');
      }
    }
    return 'unknown_device';
  }
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    return _resolveDesktopDeviceId();
  }
  return _loadOrCreatePersistedId();
}

Future<String> _resolveDesktopDeviceId() async {
  final prefs = await SharedPreferences.getInstance();

  final fromPrefs = prefs.getString(_desktopIdKey);
  if (_isUsableDeviceId(fromPrefs)) {
    return fromPrefs!.trim();
  }

  try {
    final fromSecure = await _flutterSecureStorage.read(key: _desktopIdKey);
    if (_isUsableDeviceId(fromSecure)) {
      final id = fromSecure!.trim();
      await prefs.setString(_desktopIdKey, id);
      return id;
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('resolveDeviceId secure read failed: $e');
    }
  }

  String? hardwareId;
  try {
    hardwareId = await _readDesktopHardwareId();
  } catch (e) {
    if (kDebugMode) {
      debugPrint('device_info_plus desktop failed: $e');
    }
  }

  final id = _isUsableHardwareId(hardwareId)
      ? 'hw-${hardwareId!.trim()}'
      : _generateUuidV4();

  await _persistDesktopId(prefs, id);
  return id;
}

Future<String?> _readDesktopHardwareId() async {
  final plugin = DeviceInfoPlugin();
  if (Platform.isWindows) {
    final win = await plugin.windowsInfo;
    return _firstNonEmpty([
      win.deviceId,
      win.productId,
      win.computerName,
    ]);
  }
  if (Platform.isMacOS) {
    final mac = await plugin.macOsInfo;
    return _firstNonEmpty([
      mac.systemGUID,
      mac.hostName,
      mac.computerName,
    ]);
  }
  final linux = await plugin.linuxInfo;
  return _firstNonEmpty([
    linux.machineId,
    linux.id,
    linux.prettyName,
  ]);
}

Future<void> _persistDesktopId(SharedPreferences prefs, String id) async {
  await prefs.setString(_desktopIdKey, id);
  try {
    await _flutterSecureStorage.write(key: _desktopIdKey, value: id);
  } catch (e) {
    if (kDebugMode) {
      debugPrint('resolveDeviceId secure write failed: $e');
    }
  }
}

Future<String> _loadOrCreatePersistedId() async {
  final prefs = await SharedPreferences.getInstance();
  final cached = prefs.getString(_desktopIdKey);
  if (_isUsableDeviceId(cached)) {
    return cached!.trim();
  }
  final id = _generateUuidV4();
  await _persistDesktopId(prefs, id);
  return id;
}

String? _firstNonEmpty(List<String?> values) {
  for (final value in values) {
    final trimmed = value?.trim();
    if (_isUsableDeviceId(trimmed)) return trimmed;
  }
  return null;
}

bool _isUsableDeviceId(String? id) {
  if (id == null) return false;
  final value = id.trim();
  if (value.isEmpty) return false;
  final lower = value.toLowerCase();
  if (lower == 'unknown' ||
      lower == 'unknown_device' ||
      lower == 'null' ||
      lower == '00000000-0000-0000-0000-000000000000') {
    return false;
  }
  return true;
}

/// Prefer real hardware IDs; ignore short/generic names (e.g. "MacBook").
bool _isUsableHardwareId(String? id) {
  if (!_isUsableDeviceId(id)) return false;
  final value = id!.trim();
  if (value.length >= 16) return true;
  if (RegExp(r'^[0-9a-fA-F-]{32,36}$').hasMatch(value)) {
    return true;
  }
  return false;
}

String _generateUuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final chars = bytes.map(hex).toList();
  return '${chars.sublist(0, 4).join()}'
      '-${chars.sublist(4, 6).join()}'
      '-${chars.sublist(6, 8).join()}'
      '-${chars.sublist(8, 10).join()}'
      '-${chars.sublist(10, 16).join()}';
}
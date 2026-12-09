import 'dart:io';

import 'package:flutter/foundation.dart';

/// True on Windows and macOS desktop builds (not web).
bool get isDesktopPlatform {
  if (kIsWeb) return false;
  return Platform.isWindows || Platform.isMacOS;
}

bool get isMobilePlatform {
  if (kIsWeb) return false;
  return Platform.isAndroid || Platform.isIOS;
}

/// Layout breakpoint for two-column / sidebar layouts.
bool useDesktopLayout(double width) => isDesktopPlatform && width >= 900;

class AppPlatform {
  static bool get isDesktop => isDesktopPlatform;
  static bool get isMobile => isMobilePlatform;
}
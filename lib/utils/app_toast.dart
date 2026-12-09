import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:get/get.dart';

import 'app_platform.dart';

export 'package:fluttertoast/fluttertoast.dart' show Toast, ToastGravity;

/// Cross-platform toasts: [Fluttertoast] on mobile, overlay toast on desktop.
class AppToast {
  AppToast._();

  static OverlayEntry? _desktopEntry;
  static Timer? _desktopTimer;

  static void showToast({
    required String msg,
    Toast toastLength = Toast.LENGTH_SHORT,
    ToastGravity gravity = ToastGravity.BOTTOM,
    int timeInSecForIosWeb = 1,
    Color? backgroundColor,
    Color? textColor,
    double fontSize = 16.0,
  }) {
    final message = msg.trim();
    if (message.isEmpty) return;

    final bg = backgroundColor ?? const Color(0xFF0C2C4A);
    final fg = textColor ?? Colors.white;
    final duration = toastLength == Toast.LENGTH_LONG
        ? const Duration(seconds: 4)
        : Duration(seconds: timeInSecForIosWeb < 1 ? 2 : timeInSecForIosWeb);

    if (AppPlatform.isDesktop || kIsWeb) {
      _showDesktop(
        message: message,
        backgroundColor: bg,
        textColor: fg,
        fontSize: fontSize,
        duration: duration,
      );
      return;
    }

    Fluttertoast.showToast(
      msg: message,
      toastLength: toastLength,
      gravity: gravity,
      timeInSecForIosWeb: timeInSecForIosWeb,
      backgroundColor: bg,
      textColor: fg,
      fontSize: fontSize,
    );
  }

  static void _showDesktop({
    required String message,
    required Color backgroundColor,
    required Color textColor,
    required double fontSize,
    required Duration duration,
  }) {
    void present() {
      final overlay = Get.key.currentState?.overlay;
      if (overlay == null) {
        debugPrint('[AppToast] $message');
        return;
      }

      _dismissDesktop();

      final entry = OverlayEntry(
        builder: (context) => Positioned(
          left: 20,
          right: 20,
          bottom: 28,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: backgroundColor,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textColor,
                        fontSize: fontSize,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      _desktopEntry = entry;
      overlay.insert(entry);
      _desktopTimer = Timer(duration, _dismissDesktop);
    }

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle) {
      present();
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) => present());
    }
  }

  static void _dismissDesktop() {
    _desktopTimer?.cancel();
    _desktopTimer = null;
    _desktopEntry?.remove();
    _desktopEntry = null;
  }
}
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../utils/app_colors.dart';

class MobilePayScreen extends StatelessWidget {
  final String url;

  const MobilePayScreen({super.key, required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBgColor,
      appBar: AppBar(
        backgroundColor: AppColors.appBgColor,
        elevation: 0,
        foregroundColor: Colors.white,
        title: Text(
          'Payment'.tr,
          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: true),
            child: Text(
              'Done'.tr,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                color: AppColors.appPrimaryColor,
              ),
            ),
          ),
        ],
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(url)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          useShouldOverrideUrlLoading: false,
          mediaPlaybackRequiresUserGesture: false,
        ),
      ),
    );
  }
}

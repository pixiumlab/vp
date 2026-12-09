import '../../utils/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../controller/app_setting_controller.dart';
import '../../widget/app_gradient.dart';
import '../../widget/responsive_layout.dart';

class DynamicContentScreen extends StatefulWidget {
  final String title;
  final String prefKey;

  const DynamicContentScreen({super.key, required this.title, required this.prefKey});

  @override
  State<DynamicContentScreen> createState() => _DynamicContentScreenState();
}

class _DynamicContentScreenState extends State<DynamicContentScreen> {
  String _content = '';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadContent();
    });
  }

  Future<void> _loadContent() async {
    if (Get.isRegistered<AppSettingController>()) {
      await Get.find<AppSettingController>().getAppSettingData();
    }

    final prefs = await SharedPreferences.getInstance();
    var raw = prefs.getString(widget.prefKey) ?? '';
    if (raw.trim().isEmpty && Get.isRegistered<AppSettingController>()) {
      raw = Get.find<AppSettingController>().contentFor(widget.prefKey);
    }

    if (!mounted) return;
    setState(() {
      _content = _stripHtml(raw);
      _isLoading = false;
    });
  }

  String _stripHtml(String html) {
    if (html.trim().isEmpty) return '';

    var text = html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|h[1-6]|li|tr|blockquote)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<(p|div|h[1-6]|li|tr|blockquote)[^>]*>', caseSensitive: false), '\n');

    text = text.replaceAll(RegExp(r'<[^>]*>'), '');

    text = text
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&ndash;', '–')
        .replaceAll('&mdash;', '—')
        .replaceAll('&hellip;', '…')
        .replaceAll('&copy;', '©')
        .replaceAll('&reg;', '®')
        .replaceAll('&trade;', '™');

    text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      final code = int.tryParse(match.group(1) ?? '');
      return code != null ? String.fromCharCode(code) : '';
    });

    text = text
        .replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();

    return text;
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          widget.title.tr,
          style: GoogleFonts.poppins(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.appPrimaryColor))
          : _content.isEmpty
              ? Center(
                  child: Text(
                    'No content available.'.tr,
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      color: Colors.white70,
                    ),
                  ),
                )
              : ResponsiveBody(
                  maxWidth: 820,
                  child: Text(
                    _content,
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      color: const Color(0xFFE7F2FA),
                      height: 1.7,
                    ),
                  ),
                ),
    );
  }
}

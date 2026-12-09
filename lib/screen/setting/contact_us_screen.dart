import '../../utils/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../controller/contact_controller.dart';
import '../../widget/app_gradient.dart';
import '../../widget/responsive_layout.dart';

class ContactUsScreen extends StatefulWidget {
  const ContactUsScreen({super.key});

  @override
  State<ContactUsScreen> createState() => _ContactUsScreenState();
}

class _ContactUsScreenState extends State<ContactUsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => Get.find<ContactController>().getContactData());
  }

  String _readValue(dynamic data, List<String> keys) {
    if (data is Map) {
      for (final key in keys) {
        final value = data[key];
        if (value != null && value.toString().trim().isNotEmpty) {
          return value.toString().trim();
        }
      }
    }
    return '';
  }

  Widget _contactRow({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xCC0A2744),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.appPrimaryColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Color(0xFFD6E7F5), fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              Get.snackbar(
                'Copied'.tr,
                '@label copied to clipboard'.trParams({'label': label}),
                snackPosition: SnackPosition.BOTTOM,
                backgroundColor: const Color(0xFF0C2C4A),
                colorText: Colors.white,
              );
            },
            icon: const Icon(Icons.copy, size: 18, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      appBar: AppBar(
        title: Text(
          'Contact Us'.tr,
          style: GoogleFonts.openSans(fontWeight: FontWeight.w600),
        ),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: GetBuilder<ContactController>(
        builder: (controller) {
          if (controller.isLoading) {
            return const Center(child: CircularProgressIndicator(color: AppColors.appPrimaryColor));
          }

          final data = controller.appContactData;
          final email = _readValue(data, const ['contact_email', 'email']);
          final telegramRaw =
              _readValue(data, const ['telegram_username', 'telegram']);
          final telegram = telegramRaw.startsWith('@')
              ? telegramRaw
              : (telegramRaw.isNotEmpty ? '@$telegramRaw' : '');
          final phone = _readValue(data, const ['contact_phone', 'phone']);
          final whatsapp =
              _readValue(data, const ['contact_whatsapp', 'whatsapp']);

          if (email.isEmpty &&
              telegram.isEmpty &&
              phone.isEmpty &&
              whatsapp.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('No contact data available'.tr, style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: controller.getContactData,
                    child: Text('Retry'.tr),
                  ),
                ],
              ),
            );
          }

          return ResponsiveBody(
            maxWidth: 720,
            child: Column(
              children: [
                if (email.isNotEmpty)
                  _contactRow(icon: Icons.email_outlined, label: 'Email'.tr, value: email),
                if (telegram.isNotEmpty)
                  _contactRow(
                    icon: Icons.send_outlined,
                    label: 'Telegram'.tr,
                    value: telegram,
                  ),
                if (phone.isNotEmpty)
                  _contactRow(icon: Icons.phone_outlined, label: 'Phone'.tr, value: phone),
                if (whatsapp.isNotEmpty)
                  _contactRow(
                    icon: Icons.chat_bubble_outline,
                    label: 'WhatsApp'.tr,
                    value: whatsapp,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}


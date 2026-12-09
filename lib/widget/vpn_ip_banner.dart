import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controller/vpn_link_controller.dart';
import '../utils/app_colors.dart';

class VpnIpBanner extends StatelessWidget {
  const VpnIpBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return GetBuilder<VpnLinkController>(
      init: VpnLinkController.ensure,
      builder: (link) {
        final on = link.connected;
        final checking = on && link.vpnIp.isEmpty;
        final label = !on
            ? 'VPN is off'.tr
            : checking
                ? 'Checking VPN IP...'.tr
                : '${'VPN IP'.tr}: ${link.vpnIp}';
        final color = on ? AppColors.appPrimaryColor : const Color(0xFFB45309);
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(on ? Icons.verified_user_outlined : Icons.shield_outlined, color: color, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

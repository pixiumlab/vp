import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import '../data/repository/vpn_session_repo.dart';

int parseActiveCount(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}

int compareServersByLoad(dynamic a, dynamic b) {
  final aPremium = a.isPremium == true;
  final bPremium = b.isPremium == true;
  if (aPremium != bPremium) return aPremium ? 1 : -1;
  final countCmp = parseActiveCount(a.activeCount).compareTo(parseActiveCount(b.activeCount));
  if (countCmp != 0) return countCmp;
  return '${a.name}'.toLowerCase().compareTo('${b.name}'.toLowerCase());
}

void sortServersByLoad(List servers) {
  servers.sort(compareServersByLoad);
}

void notifyServerSelected({required dynamic serverId, required String protocol}) {
  if (Get.isRegistered<VpnSessionRepo>()) {
    Get.find<VpnSessionRepo>().notifySelect(serverId: serverId, protocol: protocol);
  }
}

class ServerLoadLabel extends StatelessWidget {
  final int count;

  const ServerLoadLabel({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    final color = count >= 20
        ? const Color(0xFFDC2626)
        : count >= 8
            ? const Color(0xFFF59E0B)
            : const Color(0xFF16A34A);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.people_alt_rounded, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          '$count',
          style: GoogleFonts.poppins(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

import '../utils/vpn_config_codec.dart';

class WGVpnServerModel {
  dynamic id;
  dynamic host;
  final String name;
  final String address;
  final String config;
  final bool isPremium;
  final String countryCode;
  final String cityName;
  final int activeCount;

  WGVpnServerModel({
    required this.id,
    required this.host,
    required this.name,
    required this.address,
    required this.config,
    required this.isPremium,
    required this.countryCode,
    required this.cityName,
    this.activeCount = 0,
  });

  factory WGVpnServerModel.fromJson(Map<String, dynamic> json) {
    return WGVpnServerModel(
      id: json['id'] ?? '',
      host: json['host'] ?? '',
      name: json['name'] ?? '',
      address: json['address'] ?? '',
      config: revealPayload('${json['link'] ?? ''}'),
      isPremium: isPremiumType(json['type']),
      countryCode: json['country_code'] ?? '',
      cityName: json['city_name'] ?? '',
      activeCount: _toCount(json['active_count']),
    );
  }

  static int _toCount(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'host': host,
      'name': name,
      'address': address,
      'config': config,
      'isPremium': isPremium,
      'country_code': countryCode,
      'city_name': cityName,
      'active_count': activeCount,
    };
  }
}

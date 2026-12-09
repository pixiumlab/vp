import '../utils/vpn_config_codec.dart';

class OpenVpnServerModel {
  dynamic id;
  final String name;
  final String config;
  final bool isPremium;
  final String countryCode;
  final String cityName;
  final String username;
  final String password;
  final int activeCount;

  OpenVpnServerModel({
    required this.id,
    required this.name,
    required this.config,
    required this.isPremium,
    required this.countryCode,
    required this.cityName,
    required this.username,
    required this.password,
    this.activeCount = 0,
  });

  factory OpenVpnServerModel.fromJson(Map<String, dynamic> json) {
    return OpenVpnServerModel(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      config: revealPayload('${json['link'] ?? ''}'),
      isPremium: isPremiumType(json['type']),
      countryCode: json['country_code'] ?? '',
      cityName: json['city_name'] ?? '',
      username: revealPayload('${json['username'] ?? ''}'),
      password: revealPayload('${json['password'] ?? ''}'),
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
      'name': name,
      'config': config,
      'isPremium': isPremium,
      'country_code': countryCode,
      'city_name': cityName,
      'username': username,
      'password': password,
      'active_count': activeCount,
    };
  }
}

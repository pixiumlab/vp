import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:iyfvpn/controller/app_setting_controller.dart';
import 'package:iyfvpn/controller/app_update_controller.dart';
import 'package:iyfvpn/controller/contact_controller.dart';
import 'package:iyfvpn/controller/general_setting_controller.dart';
import 'package:iyfvpn/controller/open_vpn_controller.dart';
import 'package:iyfvpn/controller/v2ray_vpn_controller.dart';
import 'package:iyfvpn/controller/wg_client_controller.dart';
import 'package:iyfvpn/controller/wireguard_vpn_controller.dart';
import 'package:iyfvpn/data/repository/app_setting_repo.dart';
import 'package:iyfvpn/data/repository/app_update_repo.dart';
import 'package:iyfvpn/data/repository/contact_repo.dart';
import 'package:iyfvpn/data/repository/genral_setting_repo.dart';
import 'package:iyfvpn/data/repository/open_vpn_repo.dart';
import 'package:iyfvpn/data/repository/v2ray_repo.dart';
import 'package:iyfvpn/data/repository/wg_client_repo.dart';
import 'package:iyfvpn/data/repository/vpn_session_repo.dart';
import 'package:iyfvpn/data/repository/wireguard_vpn_repo.dart';
import 'package:iyfvpn/utils/app_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'controller/auth_controller.dart';
import 'controller/profile_controller.dart';
import 'controller/subscription_controller.dart';
import 'controller/user_status_controller.dart';
import 'controller/vpn_link_controller.dart';
import 'data/datasource/remote/dio/dio_client.dart';
import 'data/datasource/remote/dio/logging_interceptor.dart';
import 'data/repository/auth_repo.dart';
import 'data/repository/profile_repo.dart';
import 'data/repository/subscription_repo.dart';
import 'data/repository/user_status_repo.dart';

final sl = GetIt.instance;
Future<void>? _initFuture;

Future<void> init() {
  return _initFuture ??= _doInit();
}

Future<void> _doInit() async {
  final sharedPreferences = await SharedPreferences.getInstance();
  sl.registerLazySingleton(() => sharedPreferences);
  sl.registerLazySingleton(() => Dio());
  sl.registerLazySingleton(() => LoggingInterceptor());

  /// Core
  sl.registerLazySingleton(() => DioClient(AppStrings.baseUrl, sl(), loggingInterceptor: sl(), sharedPreferences: sl()));

  ///Repository
  sl.registerLazySingleton<FlutterSecureStorage>(() => FlutterSecureStorage());
  sl.registerLazySingleton(() => AuthRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => V2rayVpnRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => OpenVpnRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => WireGuardVpnRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => ProfileRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => UserStatusRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => SubscriptionRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => AppUpdateRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => SettingRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => ContactRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => GeneralSettingRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => WgClientRepo(dioClient: sl(), secureStorage: sl()));
  sl.registerLazySingleton(() => VpnSessionRepo(dioClient: sl()));


  /// Controller
  Get.lazyPut(() => AuthController(authRepo: sl(), dioClient: sl()), fenix: true);
  Get.lazyPut(() => V2rayVpnController(v2rayVpnRepo: sl()), fenix: true);
  Get.lazyPut(() => OpenVpnController(openVpnRepo: sl()), fenix: true);
  Get.lazyPut(() => WireGuardVpnController(wireGuardVpnRepo: sl()), fenix: true);
  Get.lazyPut(() => ProfileController(profileRepo: sl()), fenix: true);
  Get.lazyPut(() => UserStatusController(userStatusRepo: sl()), fenix: true);
  Get.lazyPut(() => SubscriptionController(subscriptionRepo: sl()), fenix: true);
  Get.lazyPut(() => AppSettingController(settingRepo: sl()), fenix: true);
  Get.lazyPut(() => AppUpdateController(appUpdateRepo: sl()), fenix: true);
  Get.lazyPut(() => ContactController(contactRepo: sl()), fenix: true);
  Get.lazyPut(() => GeneralSettingController(generalSettingRepo: sl()), fenix: true);
  Get.lazyPut(() => WgClientController(wgClientRepo: sl()), fenix: true);
  Get.lazyPut(() => sl<VpnSessionRepo>(), fenix: true);
  Get.put(VpnLinkController(), permanent: true);
}

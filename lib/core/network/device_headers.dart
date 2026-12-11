import 'dart:io';
import 'dart:ui';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../storage/secure_store.dart';

/// Device headers sent on every request (docs/api/README.md "Device
/// headers", D-034). The server logs them with every action and never
/// trusts them for decisions. All are optional plain text, at most 255
/// characters, and never hold secrets.
abstract final class DeviceHeaderNames {
  static const appVersion = 'X-App-Version'; // 1.0.3
  static const appBuild = 'X-App-Build'; // 42
  static const platform = 'X-Platform'; // android | ios
  static const osVersion = 'X-OS-Version'; // 14
  static const deviceId = 'X-Device-Id'; // random, made at install
  static const deviceModel = 'X-Device-Model'; // SM-A155F
  static const deviceManufacturer = 'X-Device-Manufacturer'; // samsung
  static const networkType = 'X-Network-Type'; // wifi|cellular|ethernet|none
  static const timeZone = 'X-Timezone'; // IANA, e.g. Asia/Dhaka
  static const screen = 'X-Screen'; // 1080x2400

  static const networkCarrier = 'X-Network-Carrier'; // Grameenphone
}

class DeviceHeaders {
  DeviceHeaders(this._store);

  final SecureStore _store;
  Map<String, String> _static = const {};
  String _network = 'none';
  String? _timeZone;

  /// Collects the values that don't change while the app runs, and starts
  /// following the network type.
  Future<void> init() async {
    final pkg = await PackageInfo.fromPlatform();
    final info = DeviceInfoPlugin();
    String platform, os, model, maker;
    if (Platform.isAndroid) {
      final a = await info.androidInfo;
      platform = 'android';
      os = a.version.release;
      model = a.model;
      maker = a.manufacturer.toLowerCase();
    } else if (Platform.isIOS) {
      final i = await info.iosInfo;
      platform = 'ios';
      os = i.systemVersion;
      model = i.utsname.machine; // e.g. iPhone15,2
      maker = 'apple';
    } else {
      platform = Platform.operatingSystem;
      os = Platform.operatingSystemVersion;
      model = 'unknown';
      maker = 'unknown';
    }
    // Physical pixels, as in the docs' example (1080x2400). The tracking
    // service runs without a screen.
    final views = PlatformDispatcher.instance.views;
    final size = views.isEmpty ? null : views.first.physicalSize;
    String? carrier;
    try {
      // Android only (MainActivity); absent in the tracking service.
      carrier = await const MethodChannel(
        'velora/device',
      ).invokeMethod<String>('carrier');
    } catch (_) {
      carrier = null;
    }

    _static = {
      DeviceHeaderNames.appVersion: pkg.version,
      DeviceHeaderNames.appBuild: pkg.buildNumber,
      DeviceHeaderNames.platform: platform,
      DeviceHeaderNames.osVersion: os,
      DeviceHeaderNames.deviceId: await _store.installId(),
      DeviceHeaderNames.deviceModel: model,
      DeviceHeaderNames.deviceManufacturer: maker,
      DeviceHeaderNames.screen: ?(size == null
          ? null
          : '${size.width.round()}x${size.height.round()}'),
      DeviceHeaderNames.networkCarrier: ?carrier,
    };
    await refreshTimeZone();

    final c = Connectivity();
    _network = _describe(await c.checkConnectivity());
    c.onConnectivityChanged.listen((r) => _network = _describe(r));
  }

  /// The phone's IANA zone. Re-read on app foreground: the user may travel
  /// or change it.
  Future<void> refreshTimeZone() async {
    try {
      _timeZone = (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      _timeZone = null; // optional header: leave it out
    }
  }

  static String _describe(List<ConnectivityResult> r) {
    if (r.contains(ConnectivityResult.wifi)) return 'wifi';
    if (r.contains(ConnectivityResult.mobile)) return 'cellular';
    if (r.contains(ConnectivityResult.ethernet)) return 'ethernet';
    return 'none';
  }

  Map<String, String> get values => {
    ..._static,
    DeviceHeaderNames.networkType: _network,
    DeviceHeaderNames.timeZone: ?_timeZone,
  };
}

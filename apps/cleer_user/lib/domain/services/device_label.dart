import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

/// A short name for this phone, sent once right after signing in ("iPhone 15 · iOS 27.2", "Tecno Camon 20 ·
/// Android 14", "Chrome on iPhone"). The sign-in service records no name for a device, so the server files this one
/// under the device in the sign-in token (amplify/functions/shared/device-labels.ts) and the owner can tell their
/// phones apart on Signed-in devices and in the new sign-in alert. Null when the phone can't say.
Future<String?> deviceLabel([DeviceInfoPlugin? plugin]) async {
  final info = plugin ?? DeviceInfoPlugin();
  try {
    if (kIsWeb) {
      final web = await info.webBrowserInfo;
      final browser = switch (web.browserName) {
        BrowserName.chrome => 'Chrome',
        BrowserName.safari => 'Safari',
        BrowserName.firefox => 'Firefox',
        BrowserName.edge => 'Edge',
        BrowserName.opera => 'Opera',
        BrowserName.samsungInternet => 'Samsung Internet',
        _ => 'Browser',
      };
      final ua = web.userAgent ?? '';
      final on = RegExp('iPhone').hasMatch(ua)
          ? 'iPhone'
          : RegExp('iPad').hasMatch(ua)
              ? 'iPad'
              : RegExp('Android').hasMatch(ua)
                  ? 'Android'
                  : RegExp('Mac OS X|Macintosh').hasMatch(ua)
                      ? 'Mac'
                      : RegExp('Windows').hasMatch(ua)
                          ? 'Windows'
                          : null;
      return on == null ? browser : '$browser on $on';
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        final ios = await info.iosInfo;
        return _join(ios.modelName.isNotEmpty ? ios.modelName : ios.model, 'iOS ${ios.systemVersion}');
      case TargetPlatform.android:
        final android = await info.androidInfo;
        final maker = android.manufacturer.isEmpty ? '' : '${android.manufacturer[0].toUpperCase()}${android.manufacturer.substring(1)}';
        final model = android.model.toLowerCase().startsWith(android.manufacturer.toLowerCase()) ? android.model : '$maker ${android.model}';
        return _join(model.trim(), 'Android ${android.version.release}');
      default:
        return null;
    }
  } catch (_) {
    return null;
  }
}

String? _join(String model, String system) {
  final text = [model, system].where((s) => s.trim().isNotEmpty).join(' · ');
  return text.isEmpty ? null : text;
}

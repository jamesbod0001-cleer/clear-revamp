class AppConfig {
  /// A release build made without `--dart-define=APP_ENV=...` used to count as live ('main'). It now counts as
  /// 'unconfigured' and the app refuses to start (see [isMissingInRelease] and main.dart), so a build can only be
  /// live when someone said so.
  static const String environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: bool.fromEnvironment('dart.vm.product') ? 'unconfigured' : 'local',
  );

  /// True for a release build that was not told which environment it is.
  static const bool isMissingInRelease = bool.fromEnvironment('dart.vm.product') && !bool.hasEnvironment('APP_ENV');

  /// Helper flag to check if running in live/production environment
  static bool get isLive => environment == 'main';

  /// Host used in links people share. Testing links must lead back to the testing site.
  /// Cleer's one public address, as shown to people (never a test host).
  static const String brandDomain = 'cleerpayments.com';

  static String get publicHost => environment == 'main' ? 'cleerpayments.com' : environment == 'testing' ? 'testing.cleerpayments.com' : 'staging.cleerpayments.com';
  static String get publicBaseUrl => 'https://$publicHost';

  /// Base for links back into the running app; testing must never point at another environment.
  static String get appBaseUrl => environment == 'testing' ? publicBaseUrl : baseUrl;

  static String get baseUrl {
    switch (environment) {
      case 'main':
        return 'https://app.cleerpayments.com';
      case 'testing':
        return 'https://testing.cleerpayments.com';
      case 'develop':
      case 'local':
      default:
        return 'https://staging.cleerpayments.com';
    }
  }
}
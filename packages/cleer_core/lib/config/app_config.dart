class AppConfig {
  static const String environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: bool.fromEnvironment('dart.vm.product') ? 'main' : 'local',
  );

  /// Helper flag to check if running in live/production environment
  static bool get isLive => environment == 'main';

  /// Host used in links people share. Testing links must lead back to the testing site.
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
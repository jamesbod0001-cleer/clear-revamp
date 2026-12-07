import 'package:cleer_admin/l10n/generated/app_localizations_en.dart';
import 'package:cleer_admin/ui/pages/verification_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a shop address is shown on the site customers really use, per environment', () {
    expect(storefrontPublicHost('testing-admin.d29iuwfag2smf7.amplifyapp.com'), 'testing.cleerpayments.com');
    expect(storefrontPublicHost('localhost'), 'testing.cleerpayments.com');
    expect(storefrontPublicHost('admin.cleerpayments.com'), 'cleerpayments.com');
    expect(AppLocalizationsEn().storefrontHandle(storefrontPublicHost('admin.cleerpayments.com'), 'ada'), 'cleerpayments.com/s/ada');
  });
}

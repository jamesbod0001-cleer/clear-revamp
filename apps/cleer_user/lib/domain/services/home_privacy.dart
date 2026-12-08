import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Where this phone keeps settings that are about the phone, not the account.
final devicePrefsProvider = Provider<FlutterSecureStorage>((ref) => const FlutterSecureStorage());

/// "Hide amounts on Home", for a phone other people pick up. It is kept on the phone, because it is about who can
/// see this screen: the same account on a private phone still shows its amounts.
class HideAmounts extends AsyncNotifier<bool> {
  static const _key = 'cleer.home.hideAmounts';

  @override
  Future<bool> build() async {
    try {
      return await ref.read(devicePrefsProvider).read(key: _key) == 'true';
    } catch (_) {
      return false; // No storage on this platform: amounts are shown as before.
    }
  }

  Future<void> set(bool hidden) async {
    await ref.read(devicePrefsProvider).write(key: _key, value: '$hidden');
    // Turning it on hides them at once, even if the eye had been tapped earlier.
    ref.read(amountsShownProvider.notifier).hide();
    state = AsyncData(hidden);
  }
}

final hideAmountsProvider = AsyncNotifierProvider<HideAmounts, bool>(HideAmounts.new);

/// Whether the eye on Home has been tapped to show the amounts. Lasts until the app is closed or it is tapped again.
class AmountsShown extends Notifier<bool> {
  @override
  bool build() => false;
  void toggle() => state = !state;
  void hide() => state = false;
}

final amountsShownProvider = NotifierProvider<AmountsShown, bool>(AmountsShown.new);

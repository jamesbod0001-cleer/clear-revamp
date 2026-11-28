import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/wallet/widgets/wallet_screen.dart' show kWalletEnabled;
import 'package:cleer_api/cleer_api.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'wallet_provider.g.dart';

class WalletTx {
  const WalletTx({required this.title, required this.meta, required this.amount});
  final String title;
  final String meta;
  final double amount; // + in, − out
}

class WalletState {
  const WalletState({required this.balance, required this.keepReleased, required this.history});
  final double balance;
  final bool keepReleased;
  final List<WalletTx> history;
}

/// Cleer Wallet is OFF (kWalletEnabled = false) until a licensed partner wallet is live (HANDOFF v4.1).
/// While off: the route shows WalletComingSoonScreen, this state is empty, and money actions are refused.
@Riverpod(keepAlive: true)
class Wallet extends _$Wallet {
  @override
  Future<WalletState> build() async => const WalletState(balance: 0, keepReleased: false, history: []);

  Never _off() => throw StateError('Cleer Wallet is not available yet');
  Future<void> withdraw() async => kWalletEnabled ? throw UnimplementedError('Enable with the partner wallet integration') : _off();
  Future<void> setKeepReleased(bool v) async => kWalletEnabled ? throw UnimplementedError('Enable with the partner wallet integration') : _off();
  Future<void> payAgreement(String agreementId) async => kWalletEnabled ? throw UnimplementedError('Enable with the partner wallet integration') : _off();

  Future<bool> waitlistStatus() async =>
      (await runGrowth(ref.read(growthRepositoryProvider), 'walletWaitlistStatus'))['joined'] == true;

  Future<void> joinWaitlist() async {
    final result = await runGrowth(ref.read(growthRepositoryProvider), 'walletWaitlist');
    if (result['joined'] != true) throw StateError('Could not join the wallet waitlist');
  }
}

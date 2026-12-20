import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'home_privacy.dart';

/// Device-level preference, not inferred from the user's network or account.
class LowDataMode extends AsyncNotifier<bool> {
  static const key='cleer.lowData';
  @override
  Future<bool> build() async {
    try { return await ref.read(devicePrefsProvider).read(key:key)=='true'; }
    catch (_) { return false; }
  }
  Future<void> toggle() async {
    final next=!(state.value ?? false);
    state=AsyncData(next);
    try { await ref.read(devicePrefsProvider).write(key:key,value:'$next'); } catch (_) {}
  }
}
final lowDataModeProvider=AsyncNotifierProvider<LowDataMode,bool>(LowDataMode.new);

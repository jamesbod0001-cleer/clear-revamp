// Like a ride app: the first time someone opens a completed deal they can still rate, the rating card opens by itself.
// It opens once per deal on this phone; Skip closes it and the "Rate this deal" button stays on the deal.
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_counterparty_sheet.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Remembers which deals already showed the rating card. Falls back to memory when the phone store is unavailable.
class RatePromptStore {
  RatePromptStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();
  /// Remembers for this app session only (tests, or where the phone store is not wanted).
  RatePromptStore.memory() : _storage = null;
  final FlutterSecureStorage? _storage;
  final _shown = <String>{};
  String _key(String id) => 'rate_prompted_$id';

  /// True the first time only: marks the deal as prompted at the same time.
  Future<bool> claim(String agreementId) async {
    if (!_shown.add(agreementId)) return false;
    final storage = _storage;
    if (storage == null) return true;
    try {
      if (await storage.read(key: _key(agreementId)) != null) return false;
      await storage.write(key: _key(agreementId), value: '1');
    } catch (_) {/* memory only */}
    return true;
  }
}

final ratePromptStoreProvider = Provider<RatePromptStore>((ref) => RatePromptStore());

class RatePrompt extends ConsumerStatefulWidget {
  const RatePrompt({super.key, required this.agreement});
  final Agreement agreement;
  @override
  ConsumerState<RatePrompt> createState() => _RatePromptState();
}

class _RatePromptState extends ConsumerState<RatePrompt> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final id = widget.agreement.id;
      if (id == null || !mounted) return;
      if (!await ref.read(ratePromptStoreProvider).claim(id) || !mounted) return;
      await RateCounterpartySheet.show(context, agreement: widget.agreement);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

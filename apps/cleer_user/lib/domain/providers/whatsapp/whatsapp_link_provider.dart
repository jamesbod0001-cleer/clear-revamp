import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// Whether this account has a WhatsApp number connected. { linked, maskedNumber? }
final whatsAppStatusProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) async {
    // Connecting happens in WhatsApp, outside the app; the page shows it when the person comes back.
    rereadOnChange(ref);
    return _map(await runGrowth(ref.watch(growthRepositoryProvider), 'whatsAppStatus'));
  },
);

/// What a connect link from WhatsApp would connect. { maskedNumber, matchesVerifiedPhone, confirmNumberNeeded, alreadyLinkedToYou }
final whatsAppLinkPreviewProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, token) async => _map(await runGrowth(ref.watch(growthRepositoryProvider), 'whatsAppLinkPreview', {'token': token})),
);

/// [confirmNumber]: the WhatsApp number typed in full, needed for any number other than the account's verified phone
/// (a forwarded link must never connect on a tap). A wrong number spends the link on the server.
Future<Map<String, dynamic>> linkWhatsApp(WidgetRef ref, String token, {String? confirmNumber}) async {
  final r = _map(await runGrowth(ref.read(growthRepositoryProvider), 'linkWhatsApp', {
    'token': token,
    'confirmNumber': ?confirmNumber,
  }));
  ref.invalidate(whatsAppStatusProvider);
  return r;
}

Future<void> unlinkWhatsApp(WidgetRef ref) async {
  await runGrowth(ref.read(growthRepositoryProvider), 'unlinkWhatsApp');
  ref.invalidate(whatsAppStatusProvider);
}

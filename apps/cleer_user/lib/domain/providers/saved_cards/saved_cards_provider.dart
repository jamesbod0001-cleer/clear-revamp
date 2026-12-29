import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer_api/cleer_api.dart' show amplifyAPIProvider, sendClientWriteForResult;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A card the buyer kept for next time (amplify/functions/shared/saved-cards.ts). The app only ever has these fields:
/// the card number is never seen by Cleer, and the payment token stays on the server.
class SavedCard {
  const SavedCard({required this.id, required this.brand, required this.last4, required this.expiryMonth, required this.expiryYear});
  final String id;
  final String brand;
  final String last4;
  final int expiryMonth;
  final int expiryYear;

  factory SavedCard.fromJson(Map<String, dynamic> j) => SavedCard(
        id: j['id'] as String,
        brand: (j['brand'] as String?) ?? 'CARD',
        last4: (j['last4'] as String?) ?? '',
        expiryMonth: (j['expiryMonth'] as num?)?.toInt() ?? 0,
        expiryYear: (j['expiryYear'] as num?)?.toInt() ?? 0,
      );

  /// "Mastercard •••• 8381"
  String get label {
    final b = brand.trim();
    final name = b.isEmpty ? 'Card' : b[0].toUpperCase() + b.substring(1).toLowerCase();
    return '$name •••• $last4';
  }

  /// "09/32"
  String get expiry => '${expiryMonth.toString().padLeft(2, '0')}/${(expiryYear % 100).toString().padLeft(2, '0')}';
}

/// The buyer's saved cards and whether checkout may offer them now. [usable] is false while the account is under a
/// security hold; above [maxChargeNaira] the buyer pays with a new card.
class SavedCardsOffer {
  const SavedCardsOffer({required this.enabled, required this.usable, required this.maxChargeNaira, required this.cards});
  final bool enabled;
  final bool usable;
  final double maxChargeNaira;
  final List<SavedCard> cards;

  static const none = SavedCardsOffer(enabled: false, usable: false, maxChargeNaira: 0, cards: []);

  factory SavedCardsOffer.fromJson(Map<String, dynamic> j) => SavedCardsOffer(
        enabled: j['enabled'] == true,
        usable: j['usable'] == true,
        maxChargeNaira: (j['maxChargeNaira'] as num?)?.toDouble() ?? 0,
        cards: [for (final c in (j['cards'] as List? ?? const [])) SavedCard.fromJson(Map<String, dynamic>.from(c as Map))],
      );

  /// The cards checkout lists for a payment of [total].
  List<SavedCard> offeredFor(double total) => enabled && usable && total <= maxChargeNaira ? cards : const [];
}

/// What happened when a saved card was charged. [paid] and [checking] carry the payment's hosted id.
class SavedCardCharge {
  const SavedCardCharge({required this.status, this.id, this.reference, this.amount, this.message});
  final String status; // PAID, CHECKING, DECLINED, NEEDS_AUTH
  final String? id;
  final String? reference;
  final double? amount;
  final String? message;

  bool get paid => status == 'PAID';
  bool get checking => status == 'CHECKING';
  bool get useNewCard => status == 'DECLINED' || status == 'NEEDS_AUTH';

  factory SavedCardCharge.fromJson(Map<String, dynamic> j) => SavedCardCharge(
        status: (j['status'] as String?) ?? 'CHECKING',
        id: j['id'] as String?,
        reference: j['reference'] as String?,
        amount: (j['amount'] as num?)?.toDouble(),
        message: j['message'] as String?,
      );
}

/// The server calls behind saved cards (clientWrite listSavedCards, deleteSavedCard, payWithSavedCard).
class SavedCardsApi {
  const SavedCardsApi(this._send);
  final Future<Map<String, dynamic>> Function(String action, Map<String, dynamic> input) _send;

  Future<SavedCardsOffer> list() async => SavedCardsOffer.fromJson(await _send('listSavedCards', {}));
  Future<void> delete(String cardId) => _send('deleteSavedCard', {'cardId': cardId});
  Future<SavedCardCharge> pay({required String agreementId, required String cardId, required double expectedTotal}) async =>
      SavedCardCharge.fromJson(await _send('payWithSavedCard', {'agreementId': agreementId, 'cardId': cardId, 'expectedTotal': expectedTotal}));
}

final savedCardsApiProvider = Provider<SavedCardsApi>((ref) {
  final api = ref.watch(amplifyAPIProvider);
  return SavedCardsApi((action, input) => sendClientWriteForResult(api, action, input));
});

/// The signed-in buyer's saved cards. A guest has none.
final savedCardsProvider = FutureProvider.autoDispose<SavedCardsOffer>((ref) async {
  if (ref.watch(guestModeProvider)) return SavedCardsOffer.none;
  return ref.watch(savedCardsApiProvider).list();
});

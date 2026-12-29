import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/api/live_sync_provider.dart' show dealTouched;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runPublic, failureText;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer_api/cleer_api.dart' show deliveryRepositoryProvider, growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show ProviderOrFamily;
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

// Pay on delivery by QR (owner, 28 Dec 2026). The server rules are in amplify/functions/shared/door-pay.ts.
// "Paid" on these screens only ever comes from the server's doorPayStatus / doorPayView, which read the deal's verified
// funding (the payment webhook, after the bank confirmed the charge). Nothing the buyer shows can turn it on.

/// The deal's normal pay link: the same page Cleer's WhatsApp messages send the buyer to. The buyer's QR holds this.
String doorPayLink(String agreementId) => '${AppConfig.publicBaseUrl}/agreements/details/${Uri.encodeComponent(agreementId)}?action=pay';

/// How often the door screens ask again while waiting, besides the deal's own live updates.
const doorPayPollEvery = Duration(seconds: 6);

class DoorPayStatus {
  const DoorPayStatus({required this.offered, required this.chosen, required this.state, required this.paid, required this.amount, required this.currency, required this.item, this.riderLinkExpiresAt});
  final bool offered, chosen, paid;

  /// WAITING | PAID | CLOSED
  final String state;
  final double amount;
  final String currency, item;
  final DateTime? riderLinkExpiresAt;

  factory DoorPayStatus.fromJson(Map<String, dynamic> m) => DoorPayStatus(
        offered: m['offered'] == true,
        chosen: m['chosen'] == true,
        // Paid needs both: the server's verified flag and its state. Anything else reads as not paid.
        paid: m['paid'] == true && m['state'] == 'PAID',
        state: m['state'] as String? ?? 'CLOSED',
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        currency: m['currency'] as String? ?? 'NGN',
        item: m['item'] as String? ?? '',
        riderLinkExpiresAt: DateTime.tryParse(m['riderLinkExpiresAt'] as String? ?? '')?.toLocal(),
      );
}

/// The deal's pay-at-the-door state from the server. Read again whenever the deal itself changes (its live updates).
final doorPayStatusProvider = FutureProvider.autoDispose.family<DoorPayStatus, String>((ref, agreementId) async {
  ref.listen(agreementDetailsProvider(agreementId).select((a) => a.value?.status), (before, now) {
    if (before != now) ref.invalidateSelf();
  });
  final m = (await ref.read(deliveryRepositoryProvider).action(agreementId, 'doorPayStatus')).getOrThrow();
  return DoorPayStatus.fromJson(Map<String, dynamic>.from(m));
});

/// Server writes, kept behind providers so tests can stand in for the server and the share sheet.
final doorPayChooseProvider = Provider<Future<void> Function(String agreementId, bool on)>((ref) => (agreementId, on) async {
      (await ref.read(deliveryRepositoryProvider).action(agreementId, 'doorPayChoose', {'on': on})).getOrThrow();
      dealTouched(agreementId);
    });

/// Makes a new rider link and returns its full address.
final doorPayRiderLinkProvider = Provider<Future<String> Function(String agreementId)>((ref) => (agreementId) async {
      final m = (await ref.read(deliveryRepositoryProvider).action(agreementId, 'doorPayRiderLink')).getOrThrow();
      return '${AppConfig.publicBaseUrl}${m['path']}';
    });

final doorPayShareProvider = Provider<Future<void> Function(BuildContext context, String text)>((ref) => (context, text) async {
      await shareText(context, text);
    });

/// Asks [provider] again every [doorPayPollEvery] while [waiting].
void useDoorPoll(WidgetRef ref, ProviderOrFamily provider, {required bool waiting}) {
  useEffect(() {
    if (!waiting) return null;
    final timer = Timer.periodic(doorPayPollEvery, (_) => ref.invalidate(provider));
    return timer.cancel;
  }, [waiting]);
}

/// On the unpaid deal page. The buyer chooses to pay at the door (or not); the seller opens the door screen.
class DoorPayCard extends HookConsumerWidget {
  const DoorPayCard({super.key, required this.agreement, required this.userId});
  final Agreement agreement;
  final String? userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = agreement.id;
    final busy = useState(false);
    if (id == null || userId == null || agreement.status != AgreementStatus.awaitingFunding) return const SizedBox.shrink();
    final isBuyer = (agreement.senderId ?? agreement.sender?.id) == userId;
    final isSeller = (agreement.recipientId ?? agreement.recipient?.id) == userId;
    final status = ref.watch(doorPayStatusProvider(id)).value;
    if (status == null || status.state != 'WAITING' || (!isBuyer && !isSeller)) return const SizedBox.shrink();

    Future<void> choose(bool on) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await ref.read(doorPayChooseProvider)(id, on);
        ref.invalidate(doorPayStatusProvider(id));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    if (isBuyer) {
      if (status.chosen) {
        return KitBanner(key: const Key('door-pay-buyer-chosen'), tone: KitTone.good, icon: PhosphorIconsFill.qrCode,
            title: tr.doorPayCardBuyerTitle, text: tr.doorPayCardBuyerChosen, action: tr.doorPayCardBuyerUndo, onAction: busy.value ? null : () => choose(false));
      }
      if (!status.offered) return const SizedBox.shrink();
      return KitCard(
        key: const Key('door-pay-buyer-offer'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.doorPayCardBuyerTitle, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w700)),
          const Gap(6),
          Text(tr.doorPayCardBuyerBody, style: context.typo.bodySmall.copyWith(height: 1.45, color: AppColors.grey800)),
          const Gap(12),
          OutlinedButton(key: const Key('door-pay-choose'), onPressed: busy.value ? null : () => choose(true), child: Text(tr.doorPayCardBuyerButton)),
        ]),
      );
    }
    if (!status.chosen) return const SizedBox.shrink();
    return KitCard(
      key: const Key('door-pay-seller-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.doorPayCardSellerTitle, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w700)),
        const Gap(6),
        Text(tr.doorPayCardSellerBody, style: context.typo.bodySmall.copyWith(height: 1.45, color: AppColors.grey800)),
        const Gap(12),
        KitPrimaryButton(key: const Key('door-pay-open'), label: tr.doorPayTitle, icon: PhosphorIconsBold.qrCode, onPressed: () => DoorPayRoute(id: id).push(context)),
      ]),
    );
  }
}

/// The QR, at the size a buyer's camera reads from arm's length.
class _DoorQr extends StatelessWidget {
  const _DoorQr({required this.data});
  final String data;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final side = c.maxWidth.clamp(180.0, 320.0);
        return Center(
          child: Container(
            key: const Key('door-pay-qr'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.outline)),
            child: QrImageView(data: data, size: side - 28, padding: EdgeInsets.zero, backgroundColor: Colors.white),
          ),
        );
      });
}

class _Waiting extends StatelessWidget {
  const _Waiting();
  @override
  Widget build(BuildContext context) => Row(key: const Key('door-pay-waiting'), mainAxisAlignment: MainAxisAlignment.center, children: [
        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brandDeep)),
        const Gap(10),
        Flexible(child: Text(tr.doorPayWaiting, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600))),
      ]);
}

/// The seller's "Take payment at the door" screen.
class DoorPayScreen extends HookConsumerWidget {
  const DoorPayScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(doorPayStatusProvider(agreementId));
    final status = async.value;
    final sending = useState(false);
    useDoorPoll(ref, doorPayStatusProvider(agreementId), waiting: status == null || status.state == 'WAITING');

    if (status == null) {
      return FlowPage(title: tr.doorPayTitle, showLanguage: false, children: [
        if (async.hasError) KitBanner(tone: KitTone.bad, text: failureText(async.error!)) else const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
      ]);
    }

    Future<void> sendToRider() async {
      if (sending.value) return;
      sending.value = true;
      try {
        final url = await ref.read(doorPayRiderLinkProvider)(agreementId);
        if (!context.mounted) return;
        await ref.read(doorPayShareProvider)(context, tr.doorPayRiderShare(status.item, url));
        ref.invalidate(doorPayStatusProvider(agreementId));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) sending.value = false;
      }
    }

    final paid = status.paid;
    final waiting = !paid && status.state == 'WAITING';
    final until = status.riderLinkExpiresAt;
    return FlowPage(
      title: tr.doorPayTitle,
      showLanguage: false,
      primaryKey: Key(paid ? 'door-pay-done' : 'door-pay-send-rider'),
      primaryLabel: paid ? tr.doorPayOpenDeal : waiting && status.chosen ? tr.doorPaySendToRider : null,
      onPrimary: paid ? () => Navigator.of(context).maybePop() : sending.value ? null : sendToRider,
      children: [
        Text(tr.doorPayAmountFor(naira(status.amount), status.item), key: const Key('door-pay-amount'), textAlign: TextAlign.center,
            style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
        const Gap(14),
        if (waiting) ...[
          _DoorQr(data: doorPayLink(agreementId)),
          const Gap(10),
          Text(tr.doorPayScanHint, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
          const Gap(16),
          const _Waiting(),
        ] else if (paid) ...[
          KitBanner(key: const Key('door-pay-paid'), tone: KitTone.good, title: tr.doorRiderPaidTitle, text: tr.doorPayPaid),
          const Gap(10),
          KitNote(text: tr.doorPayPaidNext),
        ] else
          KitBanner(key: const Key('door-pay-closed'), tone: KitTone.bad, text: tr.doorPayClosed),
        if (!paid) ...[
          const Gap(16),
          KitBanner(key: const Key('door-pay-warning'), tone: KitTone.warn, text: tr.doorPayWarning),
        ],
        if (waiting && until != null) ...[
          const Gap(10),
          Text(tr.doorPayRiderLinkUntil(DateFormat('EEE d MMM, h:mm a').format(until)), key: const Key('door-pay-link-until'),
              textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
        ],
      ],
    );
  }
}

/// What the rider's page shows, from the server (public-lookup doorPayView).
final doorRiderViewProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, (String, String)>((ref, key) async {
  final r = await runPublic(ref.watch(growthRepositoryProvider), 'doorPayView', {'shortCode': key.$1, 'token': key.$2});
  return r is Map ? Map<String, dynamic>.from(r) : const {'state': 'NOT_FOUND'};
});

/// The rider's public page (/door/:shortCode/:token): the same QR, amount and live paid / not paid state. Riders don't
/// have the app, so this opens in any browser with no sign-in. It never shows who the buyer is or where they live.
class DoorRiderPage extends HookConsumerWidget {
  const DoorRiderPage({super.key, required this.shortCode, required this.token});
  final String shortCode, token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = doorRiderViewProvider((shortCode, token));
    final async = ref.watch(provider);
    final v = async.value;
    final state = v?['state'] as String?;
    useDoorPoll(ref, provider, waiting: state == null || state == 'WAITING');

    Widget body;
    if (v == null) {
      body = async.hasError
          ? KitBanner(tone: KitTone.bad, text: failureText(async.error!))
          : const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep)));
    } else {
      final payUrl = v['payUrl'] as String?;
      body = switch (state) {
        'WAITING' when payUrl != null => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.doorPayAmountFor(naira((v['amount'] as num?) ?? 0), '${v['item'] ?? ''}'), key: const Key('door-rider-amount'), textAlign: TextAlign.center,
                style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
            const Gap(14),
            _DoorQr(data: payUrl),
            const Gap(10),
            Text(tr.doorPayScanHint, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
            const Gap(16),
            const _Waiting(),
            const Gap(16),
            KitBanner(key: const Key('door-pay-warning'), tone: KitTone.warn, text: tr.doorPayWarning),
          ]),
        'PAID' => KitBanner(key: const Key('door-pay-paid'), tone: KitTone.good, title: tr.doorRiderPaidTitle, text: tr.doorPayPaid),
        'EXPIRED' => KitBanner(key: const Key('door-rider-expired'), tone: KitTone.warn, text: tr.doorRiderExpired),
        'CLOSED' => KitBanner(key: const Key('door-rider-closed'), tone: KitTone.bad, text: tr.doorRiderClosed),
        _ => KitBanner(key: const Key('door-rider-not-found'), tone: KitTone.warn, text: tr.doorRiderNotFound),
      };
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 24), children: [
              Text(tr.doorRiderTitle, textAlign: TextAlign.center, style: context.typo.headlineSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              const Gap(16),
              body,
            ]),
          ),
        ),
      ),
    );
  }
}

/// A pay link opened on a deal that is already paid (the buyer scanned the door code again, or after paying).
Future<void> showAlreadyPaid(BuildContext context) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('already-paid'),
        title: Text(tr.alreadyPaidTitle),
        content: Text(tr.alreadyPaidBody),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr.ok))],
      ),
    );

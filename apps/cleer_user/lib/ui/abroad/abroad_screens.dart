import 'package:cleer/domain/policies/abroad_tracking.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_xtra.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/abroad/seller_check_screen.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart' show openPayIntoEscrow;
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart' show foreignCardExtra;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart' show abroadCountries;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------------- Data ----------------

/// What the abroad screens need from a deal shipped abroad: the deal, the parcel and its records.
class AbroadDeal {
  const AbroadDeal({
    required this.agreementId,
    required this.shortCode,
    required this.amount,
    required this.sellerName,
    required this.isBuyer,
    required this.paid,
    required this.shipment,
    required this.events,
  });
  final String agreementId, shortCode, sellerName;
  final double amount;
  final bool isBuyer, paid;
  final Shipment? shipment;
  final List<DeliveryEvent> events;

  String? get country => shipment?.destinationCountry;
  String get countryName => abroadCountries.firstWhere((c) => c.$1 == country, orElse: () => ('', country ?? '', true)).$2;
  String get carrier => shipment?.provider ?? '';
}

/// The deal, read from the deal and its delivery. The sample deal in preview.
final abroadDealProvider = FutureProvider.autoDispose.family<AbroadDeal, String>((ref, agreementId) async {
  if (ref.watch(guestModeProvider) || agreementId == XtraSample.abroadDealId) {
    return AbroadDeal(
      agreementId: XtraSample.abroadDealId,
      shortCode: XtraSample.abroadShortCode,
      amount: XtraSample.abroadAmount,
      sellerName: XtraSample.abroadSeller,
      isBuyer: true,
      paid: true,
      shipment: XtraSample.abroadShipment(),
      events: XtraSample.abroadEvents,
    );
  }
  final agreement = await ref.watch(agreementDetailsProvider(agreementId).future);
  final delivery = await ref.watch(agreementDeliveryProvider(agreementId).future);
  final me = ref.watch(userProfileProvider).value?.id;
  final isBuyer = (agreement.senderId ?? agreement.sender?.id) == me;
  final seller = (agreement.recipientName ?? agreement.recipient?.fullName ?? '').trim();
  return AbroadDeal(
    agreementId: agreementId,
    shortCode: agreement.shortCode,
    amount: agreement.amount,
    sellerName: seller.isEmpty ? tr.seller : seller.split(' ').first,
    isBuyer: isBuyer,
    paid: const [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.processingRelease, AgreementStatus.released, AgreementStatus.disputed]
        .contains(agreement.status),
    shipment: delivery.shipment,
    events: delivery.events,
  );
});

/// "Wed 9:02 AM" in the phone's own time and in Lagos.
(String, String) dualTime(DateTime t) {
  final f = DateFormat('EEE h:mm a');
  return (f.format(t.toLocal()), f.format(lagosTime(t)));
}

// ---------------- Abroad-Buying ----------------

/// "Buying from abroad": how a deal works when the buyer isn't in Nigeria, and the two ways in. Route /abroad.
class AbroadBuyingScreen extends ConsumerWidget {
  const AbroadBuyingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final steps = [
      (tr.xtraAbroadStep1Title, tr.xtraAbroadStep1Body),
      (tr.xtraAbroadStep2Title, tr.xtraAbroadStep2Body),
      (tr.xtraAbroadStep3Title, tr.xtraAbroadStep3Body),
      (tr.xtraAbroadStep4Title, tr.xtraAbroadStep4Body),
    ];
    return FlowPage(
      title: tr.xtraAbroadTitle,
      listenText: '${tr.notInNigeriaRightNow} ${tr.xtraAbroadSub} ${steps.map((s) => '${s.$1}. ${s.$2}').join(' ')}',
      primaryKey: const Key('abroad-start'),
      primaryLabel: tr.xtraAbroadStart,
      onPrimary: () => CreateAgreementRoute(type: AgreementType.send).push(context),
      secondaryLabel: tr.xtraAbroadAddTrusted,
      onSecondary: () => CreateAgreementRoute(type: AgreementType.send, abroad: true).push(context),
      children: [
        FlowHeading(tr.notInNigeriaRightNow, sub: tr.xtraAbroadSub),
        FlowLabel(tr.xtraAbroadHowItWorks),
        KitCard(
          child: Column(children: [
            for (final (i, s) in steps.indexed) ...[
              if (i > 0) const Divider(height: 20, color: AppColors.surfaceSoft),
              _NumberedRow(n: i + 1, title: s.$1, body: s.$2),
            ],
          ]),
        ),
        const Gap(12),
        KitNote(text: tr.xtraAbroadTimes(DateFormat('h:mm a').format(lagosTime(DateTime.now()))), icon: PhosphorIconsDuotone.clock),
        const Gap(6),
        KitNote(text: tr.xtraAbroadIdNotice(naira(CleerRules.limitPhone)), icon: PhosphorIconsDuotone.identificationCard),
        const Gap(12),
        KitCard(
          key: const Key('abroad-protect-link'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AbroadProtectScreen())),
          child: Row(children: [
            const KitIconBox(PhosphorIconsDuotone.shieldCheck),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.xtraProtectTitle, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
                Text(tr.xtraAbroadProtectSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              ]),
            ),
            const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey400),
          ]),
        ),
        // Preview only: a finished sample deal, so every abroad screen can be seen without an account.
        if (guest) ...[
          const Gap(12),
          KitBanner(
            key: const Key('abroad-sample-deal'),
            tone: KitTone.info,
            text: tr.xtraAbroadSampleDeal,
            action: tr.xtraAbroadSampleOpen,
            onAction: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AbroadTrackScreen(agreementId: XtraSample.abroadDealId))),
          ),
          TextButton(
            key: const Key('abroad-sample-seller'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SellerCheckScreen(record: XtraSample.sellerCheck))),
            child: Text(tr.xtraSellerCheckOpen),
          ),
        ],
      ],
    );
  }
}

class _NumberedRow extends StatelessWidget {
  const _NumberedRow({required this.n, required this.title, required this.body});
  final int n;
  final String title, body;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
          child: Text('$n', style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.brandDeep)),
        ),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            const Gap(2),
            Text(body, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey700)),
          ]),
        ),
      ]);
}

// ---------------- Abroad-10-Protect ----------------

/// "How this stays honest": the same rules, shown to buyer and seller.
class AbroadProtectScreen extends StatelessWidget {
  const AbroadProtectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final hours = CleerRules.internationalInspection.inHours;
    final coolOff = CleerRules.releaseCoolOff.inHours;
    final groups = [
      (tr.xtraProtectSellerCant, KitTone.warn, [tr.xtraProtectSeller1(hours), tr.xtraProtectSeller2, tr.xtraProtectSeller3, tr.xtraProtectSeller4]),
      (tr.xtraProtectBuyerCant, KitTone.warn, [tr.xtraProtectBuyer1, tr.xtraProtectBuyer2, tr.xtraProtectBuyer3(hours, coolOff)]),
      (tr.xtraProtectNobody, KitTone.bad, [tr.xtraProtectNobody1]),
    ];
    return FlowPage(
      title: tr.xtraProtectPageTitle,
      listenText: [tr.xtraProtectTitle, for (final g in groups) ...[g.$1, ...g.$3], tr.xtraProtectOutcome].join('. '),
      primaryLabel: tr.xtraProtectStart,
      primaryKey: const Key('protect-start'),
      onPrimary: () => CreateAgreementRoute(type: AgreementType.send, abroad: true).push(context),
      children: [
        FlowHeading(tr.xtraProtectTitle, sub: tr.xtraProtectSub),
        for (final g in groups) ...[
          FlowLabel(g.$1),
          KitCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, line) in g.$3.indexed) ...[
                if (i > 0) const Gap(10),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  PhosphorIcon(PhosphorIconsBold.prohibit, size: 16, color: g.$2 == KitTone.bad ? AppColors.error : AppColors.amberText),
                  const Gap(10),
                  Expanded(child: Text(line, style: context.typo.bodyMedium.copyWith(height: 1.4, color: AppColors.grey1000))),
                ]),
              ],
            ]),
          ),
          const Gap(8),
        ],
        const Gap(4),
        KitBanner(tone: KitTone.good, icon: PhosphorIconsDuotone.lockKey, text: tr.xtraProtectOutcome),
      ],
    );
  }
}

// ---------------- Shared pieces ----------------

/// Buyer · Cleer holds it · Seller, with the middle one lit while the money is held.
class AbroadHoldStrip extends StatelessWidget {
  const AbroadHoldStrip({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    Widget node(IconData icon, String label, bool lit) => Expanded(
          child: Column(children: [
            KitIconBox(icon, size: 36, bg: lit ? AppColors.brandTint : AppColors.surfaceSoft, fg: lit ? AppColors.brandDeep : AppColors.grey600),
            const Gap(4),
            Text(label, style: context.typo.labelSmall.copyWith(fontWeight: lit ? FontWeight.w700 : FontWeight.w500, color: lit ? AppColors.brandDeep : AppColors.grey700)),
          ]),
        );
    return KitCard(
      child: Column(children: [
        Row(children: [
          node(PhosphorIconsDuotone.user, tr.buyer, false),
          node(PhosphorIconsDuotone.lockKey, tr.xtraCleerHoldsIt, true),
          node(PhosphorIconsDuotone.storefront, tr.seller, false),
        ]),
        const Gap(10),
        Text(text, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey800)),
      ]),
    );
  }
}

class _DealTag extends StatelessWidget {
  const _DealTag({required this.deal});
  final AbroadDeal deal;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Text('#${deal.shortCode}', style: context.typo.labelMedium.copyWith(color: AppColors.grey700)),
          const Gap(8),
          KitPill(deal.isBuyer ? tr.youReTheBuyer : tr.youReTheSeller, tone: KitTone.good),
        ]),
      );
}

/// Loads the deal and shows [builder]'s page, or a plain error with a way back.
class _AbroadLoader extends ConsumerWidget {
  const _AbroadLoader({required this.agreementId, required this.title, required this.builder});
  final String agreementId, title;
  final Widget Function(BuildContext, AbroadDeal) builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(abroadDealProvider(agreementId)).when(
        data: (d) => builder(context, d),
        loading: () => FlowPage(title: title, children: const [Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)))]),
        error: (_, _) => FlowPage(title: title, children: [KitBanner(tone: KitTone.bad, text: tr.xtraAbroadLoadFailed)]),
      );
}

void _openCarrier(BuildContext context, AbroadDeal d) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CarrierPageScreen(agreementId: d.agreementId)));

// ---------------- Abroad-5-Proof ----------------

/// The packing proof the seller recorded inside Cleer, for the buyer to look at before the parcel leaves Nigeria.
class AbroadPackingProofScreen extends StatelessWidget {
  const AbroadPackingProofScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context) => _AbroadLoader(
        agreementId: agreementId,
        title: tr.xtraProofTitle,
        builder: (context, d) {
          final proof = PackingProof.from(d.events);
          final first = proof.first;
          return FlowPage(
            title: tr.xtraProofTitle,
            primaryKey: const Key('proof-looks-right'),
            primaryLabel: proof.any && d.isBuyer ? tr.xtraProofLooksRight : null,
            onPrimary: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => AbroadTrackScreen(agreementId: d.agreementId))),
            secondaryLabel: proof.any && d.isBuyer ? tr.xtraProofNotAgreed : null,
            onSecondary: () => ReportIssueRoute(id: d.agreementId).push(context),
            children: [
              _DealTag(deal: d),
              if (!proof.any)
                KitBanner(tone: KitTone.info, text: tr.xtraProofNone(d.sellerName))
              else ...[
                FlowHeading(tr.xtraProofHeading(d.sellerName), sub: tr.xtraProofSub),
                KitCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    KitChips(children: [
                      if (proof.photo != null) KitPill(tr.xtraProofPhotos, tone: KitTone.good, icon: PhosphorIconsBold.camera),
                      if (proof.video != null) KitPill(tr.xtraProofVideo, tone: KitTone.good, icon: PhosphorIconsBold.videoCamera),
                    ]),
                    const Gap(10),
                    if (first != null) FlowRow(tr.xtraProofTaken, () {
                      final (local, lagos) = dualTime(first.occurredAt);
                      return tr.xtraBothTimes(local, lagos);
                    }()),
                    FlowRow(tr.xtraProofPlace, proof.hasPlace ? tr.xtraProofPlaceRecorded : tr.xtraProofPlaceNone),
                    if (proof.fingerprint != null) FlowRow(tr.xtraProofFingerprint, proof.fingerprint!),
                  ]),
                ),
              ],
              const Gap(12),
              AbroadHoldStrip(text: tr.xtraProofHeld(naira(d.amount), d.sellerName)),
              if (proof.any && d.isBuyer) ...[
                const Gap(12),
                KitNote(text: tr.xtraProofSayNow, icon: PhosphorIconsDuotone.chatCircleText, caution: true),
              ],
            ],
          );
        },
      );
}

// ---------------- Abroad-6-Track ----------------

/// Every step of the parcel and who recorded it, in the phone's time and Lagos time.
class AbroadTrackScreen extends StatelessWidget {
  const AbroadTrackScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context) => _AbroadLoader(
        agreementId: agreementId,
        title: tr.xtraTrackTitle,
        builder: (context, d) {
          final steps = abroadSteps(events: d.events, paid: d.paid);
          final s = d.shipment;
          final latest = steps.lastWhere((x) => x.done, orElse: () => steps.first);
          return FlowPage(
            title: tr.xtraTrackTitle,
            primaryKey: const Key('track-on-carrier'),
            primaryLabel: s?.trackingUrl != null ? tr.xtraTrackOnCarrier(d.carrier) : null,
            onPrimary: () => _openCarrier(context, d),
            children: [
              _DealTag(deal: d),
              if (s != null && s.waybillNumber != null)
                KitCard(
                  child: Row(children: [
                    const KitIconBox(PhosphorIconsDuotone.airplaneTilt),
                    const Gap(12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr.xtraTrackWaybill(d.carrier, s.waybillNumber!), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                        Text(_stepTitle(latest, d), style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
                      ]),
                    ),
                  ]),
                )
              else
                KitBanner(tone: KitTone.info, text: tr.xtraTrackNotShipped(d.sellerName)),
              const Gap(12),
              Row(children: [
                Expanded(child: FlowLabel(tr.xtraTrackEveryStep)),
                Text(tr.xtraTrackZones, style: context.typo.labelSmall.copyWith(color: AppColors.grey600)),
              ]),
              KitCard(
                child: Column(children: [
                  for (final (i, step) in steps.indexed) ...[
                    if (i > 0) const Divider(height: 18, color: AppColors.surfaceSoft),
                    _StepRow(step: step, title: _stepTitle(step, d), by: _stepBy(step)),
                  ],
                ]),
              ),
              const Gap(12),
              AbroadHoldStrip(text: tr.xtraTrackHeld(naira(d.amount))),
              const Gap(10),
              KitCard(
                key: const Key('track-customs'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AbroadCustomsScreen(agreementId: d.agreementId))),
                child: Row(children: [
                  const KitIconBox(PhosphorIconsDuotone.stamp),
                  const Gap(12),
                  Expanded(child: Text(tr.xtraTrackAtCustoms, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
                  const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey400),
                ]),
              ),
              const Gap(8),
              KitCard(
                key: const Key('track-proof'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AbroadPackingProofScreen(agreementId: d.agreementId))),
                child: Row(children: [
                  const KitIconBox(PhosphorIconsDuotone.package),
                  const Gap(12),
                  Expanded(child: Text(tr.xtraTrackSeeProof, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
                  const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey400),
                ]),
              ),
              const Gap(8),
              KitCard(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AbroadProtectScreen())),
                child: Row(children: [
                  const KitIconBox(PhosphorIconsDuotone.shieldCheck),
                  const Gap(12),
                  Expanded(child: Text(tr.xtraProtectTitle, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
                  const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey400),
                ]),
              ),
            ],
          );
        },
      );

  String _stepTitle(AbroadStep s, AbroadDeal d) => switch (s.kind) {
        AbroadStepKind.paid => tr.xtraStepPaid,
        AbroadStepKind.packed => tr.xtraStepPacked,
        AbroadStepKind.handedOver => tr.xtraStepHanded(d.carrier.isEmpty ? tr.xtraTheCarrier : d.carrier),
        AbroadStepKind.carrierScan => s.note ?? tr.xtraStepScan,
        AbroadStepKind.customs => tr.xtraStepCustoms(d.countryName),
        AbroadStepKind.delivered => tr.xtraStepDelivered,
        AbroadStepKind.check => tr.xtraStepCheck(CleerRules.internationalInspection.inHours),
      };

  String _stepBy(AbroadStep s) => switch (s.kind) {
        AbroadStepKind.handedOver => tr.xtraByHanded,
        AbroadStepKind.customs => tr.xtraByCustoms,
        _ => switch (s.by) {
            AbroadStepBy.cleer => tr.xtraByCleer,
            AbroadStepBy.seller => tr.xtraBySeller,
            AbroadStepBy.carrier => tr.xtraByCarrier,
            AbroadStepBy.buyer => tr.xtraByYou,
            null => '',
          },
      };
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.title, required this.by});
  final AbroadStep step;
  final String title, by;
  @override
  Widget build(BuildContext context) {
    final at = step.at;
    final until = step.until;
    final times = at != null ? dualTime(at) : until != null ? dualTime(until) : null;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      PhosphorIcon(step.done ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 18, color: step.done ? AppColors.success : AppColors.grey400),
      const Gap(10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: step.done ? AppColors.grey1000 : AppColors.grey700)),
          if (by.isNotEmpty) Text(by, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        ]),
      ),
      if (times != null)
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (until != null && at == null) Text(tr.xtraUntil, style: context.typo.labelSmall.copyWith(color: AppColors.grey600)),
          Text(times.$1, style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          Text(times.$2, style: context.typo.labelSmall.copyWith(color: AppColors.grey600)),
        ]),
    ]);
  }
}

// ---------------- Out-DHL ----------------

/// Before leaving for the carrier's own tracking page: what it is, and the customs-fee scam to watch for.
class CarrierPageScreen extends StatelessWidget {
  const CarrierPageScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context) => _AbroadLoader(
        agreementId: agreementId,
        title: tr.xtraCarrierTitle,
        builder: (context, d) {
          final s = d.shipment;
          final url = s?.trackingUrl;
          final latest = abroadSteps(events: d.events, paid: d.paid).lastWhere((x) => x.done, orElse: () => const AbroadStep(AbroadStepKind.paid));
          return FlowPage(
            title: tr.xtraCarrierTitle,
            primaryKey: const Key('carrier-open'),
            primaryLabel: url == null ? null : tr.xtraCarrierOpen(d.carrier),
            onPrimary: url == null ? null : () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            secondaryLabel: tr.xtraBackToCleer,
            onSecondary: () => Navigator.of(context).pop(),
            children: [
              FlowHeading(tr.xtraCarrierHeading(d.carrier), sub: tr.xtraCarrierSub),
              KitCard(
                child: Column(children: [
                  if (s?.waybillNumber != null) FlowRow(tr.xtraCarrierWaybill, '${d.carrier} · ${s!.waybillNumber}'),
                  FlowRow(tr.xtraCarrierStatus, latest.note ?? (latest.done ? tr.xtraCarrierOnTheWay(d.countryName) : tr.xtraCarrierNotYet)),
                ]),
              ),
              const Gap(12),
              KitNote(text: tr.xtraCarrierRunBy(d.carrier), icon: PhosphorIconsDuotone.info),
              const Gap(8),
              KitBanner(
                tone: KitTone.warn,
                text: tr.xtraCarrierScam,
                action: tr.scamShield,
                onAction: () => const VerifyLinkRoute().push(context),
              ),
            ],
          );
        },
      );
}

// ---------------- Abroad-7-Customs ----------------

/// What to do when the parcel waits at customs in the receiver's country.
class AbroadCustomsScreen extends StatelessWidget {
  const AbroadCustomsScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context) => _AbroadLoader(
        agreementId: agreementId,
        title: tr.xtraCustomsTitle,
        builder: (context, d) {
          final carrier = d.carrier.isEmpty ? tr.xtraTheCarrier : d.carrier;
          final steps = [
            (tr.xtraCustomsStep1Title(carrier), tr.xtraCustomsStep1Body(carrier)),
            (tr.xtraCustomsStep2Title(carrier), tr.xtraCustomsStep2Body),
            (tr.xtraCustomsStep3Title(carrier), tr.xtraCustomsStep3Body),
          ];
          return FlowPage(
            title: tr.xtraCustomsTitle,
            listenText: [tr.xtraCustomsHeading(d.countryName), tr.xtraCustomsSub(carrier), for (final s in steps) '${s.$1}. ${s.$2}', tr.xtraCustomsScam].join(' '),
            primaryKey: const Key('customs-track'),
            primaryLabel: d.shipment?.trackingUrl == null ? null : tr.xtraTrackOnCarrier(carrier),
            onPrimary: () => _openCarrier(context, d),
            secondaryLabel: tr.xtraCustomsAskedToPay,
            onSecondary: () => const VerifyLinkRoute().push(context),
            children: [
              _DealTag(deal: d),
              FlowHeading(tr.xtraCustomsHeading(d.countryName), sub: tr.xtraCustomsSub(carrier)),
              FlowLabel(tr.xtraCustomsWhatToDo),
              KitCard(
                child: Column(children: [
                  for (final (i, s) in steps.indexed) ...[
                    if (i > 0) const Divider(height: 20, color: AppColors.surfaceSoft),
                    _NumberedRow(n: i + 1, title: s.$1, body: s.$2),
                  ],
                ]),
              ),
              const Gap(12),
              KitBanner(tone: KitTone.bad, icon: PhosphorIconsDuotone.warningOctagon, text: tr.xtraCustomsScam),
              const Gap(12),
              AbroadHoldStrip(text: tr.xtraCustomsHeld(naira(d.amount))),
              const Gap(10),
              KitNote(text: tr.xtraCustomsSellerSees(d.sellerName, d.countryName), icon: PhosphorIconsDuotone.eye),
            ],
          );
        },
      );
}

/// The links a deal shipped abroad adds to its delivery page: packing proof, tracking in both time zones, customs and
/// the rules. Shown for a parcel going to another country.
class AbroadDealLinks extends StatelessWidget {
  const AbroadDealLinks({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context) {
    Widget tile(Key key, IconData icon, String title, Widget Function() page) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: KitCard(
            key: key,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page())),
            child: Row(children: [
              KitIconBox(icon, size: 36),
              const Gap(12),
              Expanded(child: Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey400),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      tile(const Key('abroad-link-track'), PhosphorIconsDuotone.airplaneTilt, tr.xtraTrackEveryStep, () => AbroadTrackScreen(agreementId: agreementId)),
      tile(const Key('abroad-link-proof'), PhosphorIconsDuotone.package, tr.xtraTrackSeeProof, () => AbroadPackingProofScreen(agreementId: agreementId)),
      tile(const Key('abroad-link-customs'), PhosphorIconsDuotone.stamp, tr.xtraTrackAtCustoms, () => AbroadCustomsScreen(agreementId: agreementId)),
      tile(const Key('abroad-link-protect'), PhosphorIconsDuotone.shieldCheck, tr.xtraProtectTitle, () => const AbroadProtectScreen()),
    ]);
  }
}

// ---------------- Abroad-8-Check ----------------

/// On the buyer's deal page once a parcel shipped abroad is delivered: how long is left to check it (local and Lagos
/// time), what to do before releasing, and that the money stays held. Releasing and reporting are the deal page's own
/// buttons. [now] is for tests.
class AbroadCheckCard extends StatelessWidget {
  const AbroadCheckCard({super.key, required this.agreement, this.deliveredAt, this.now});
  final Agreement agreement;
  final DateTime? deliveredAt;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final until = agreement.releaseEligibleAt;
    final n = now ?? DateTime.now();
    final id = agreement.id;
    if (!agreement.shippedAbroad || agreement.status != AgreementStatus.readyForRelease || until == null || !until.isAfter(n) || id == null) {
      return const SizedBox.shrink();
    }
    final left = until.difference(n);
    final minutes = left.inMinutes < 1 ? 1 : left.inMinutes;
    final f = DateFormat('EEE d MMM, h:mm a');
    final steps = [
      (tr.abroadCheck1Title, tr.abroadCheck1Body, null),
      (tr.abroadCheck2Title, tr.abroadCheck2Body, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AbroadPackingProofScreen(agreementId: id)))),
      (tr.abroadCheck3Title, tr.abroadCheck3Body, null),
    ];
    return KitCard(
      key: const Key('abroad-check'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.abroadCheckTitle, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
        if (deliveredAt != null) ...[
          const Gap(2),
          Text(tr.abroadCheckDelivered(f.format(deliveredAt!.toLocal())), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        ],
        const Gap(12),
        Row(children: [
          Expanded(child: Text(tr.abroadCheckTimeLeft, style: context.typo.bodySmall.copyWith(color: AppColors.grey700))),
          Text(minutes >= 60 ? tr.buySilentHoursMinutes(minutes ~/ 60, minutes % 60) : tr.buySilentMinutes(minutes),
              key: const Key('abroad-check-left'), style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
        ]),
        Text(tr.abroadCheckUntil(f.format(until.toLocal()), DateFormat('h:mm a').format(lagosTime(until))), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        const Gap(14),
        FlowLabel(tr.abroadCheckBefore),
        for (final (i, st) in steps.indexed)
          InkWell(
            key: Key('abroad-check-step-${i + 1}'),
            onTap: st.$3,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(child: _NumberedRow(n: i + 1, title: st.$1, body: st.$2)),
                if (st.$3 != null) const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey400),
              ]),
            ),
          ),
        const Gap(10),
        AbroadHoldStrip(text: tr.abroadCheckHeld(naira(agreement.amount), CleerRules.internationalInspection.inHours)),
      ]),
    );
  }
}

// ---------------- Abroad-4-Total ----------------

/// The full price for a deal shipped abroad, before paying: the item, the carrier price the seller added, the payment
/// fee, what a card from outside Nigeria adds, and the dates. Every figure comes from the deal's own breakdown and the
/// rules (CleerRules), the same as the pay step charges. Opened from the buyer's "check the total" card.
class AbroadTotalScreen extends ConsumerWidget {
  const AbroadTotalScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(agreementDetailsProvider(agreementId));
    final a = loaded.value;
    if (a == null) {
      return FlowPage(title: tr.abroadTotalTitle, children: [
        if (loaded.isLoading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (loaded.hasError) KitBanner(tone: KitTone.bad, text: failureText(loaded.error!), action: tr.tryAgain, onAction: () => ref.invalidate(agreementDetailsProvider(agreementId))),
      ]);
    }
    final b = a.breakdown;
    final d = a.deliveryChoiceSummary ?? const <String, dynamic>{};
    final courier = '${d['courier'] ?? tr.courier}';
    final place = (a.deliveryArea ?? '').trim().isEmpty ? tr.xtraAbroadTitle : a.deliveryArea!.trim();
    final seller = (a.recipientName ?? a.recipient?.fullName ?? '').trim().split(' ').first;
    final eta = (d['etaHours'] as num?)?.toDouble();
    final days = eta == null ? CleerRules.internationalDeliveryDays : (eta / 24).ceil();
    final extra = foreignCardExtra(b.buyerTotal);
    final total = ((b.buyerTotal + extra) * 100).round() / 100;
    final payable = a.status == AgreementStatus.awaitingFunding;
    final row = (String label, String? sub, double amount, {bool strong = false, Key? key}) => Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: context.typo.bodyMedium.copyWith(fontWeight: strong ? FontWeight.w700 : FontWeight.w600, color: AppColors.grey1000)),
                if (sub != null) Text(sub, style: context.typo.bodySmall.copyWith(height: 1.35, color: AppColors.grey700)),
              ]),
            ),
            const Gap(12),
            Text(naira(amount), style: context.typo.bodyMedium.copyWith(fontWeight: strong ? FontWeight.w700 : FontWeight.w600, color: AppColors.grey1000)),
          ]),
        );
    return FlowPage(
      title: tr.abroadTotalTitle,
      listenText: '${tr.abroadTotalTitle}. ${tr.abroadTotalYouPay} ${naira(total)}. ${tr.abroadTotalDuty}',
      primaryKey: const Key('abroad-total-pay'),
      primaryLabel: payable ? tr.abroadTotalPay(naira(total)) : null,
      onPrimary: payable ? () => openPayIntoEscrow(context, a) : null,
      secondaryLabel: tr.abroadTotalAsk,
      onSecondary: () => AgreementChatRoute(id: agreementId).push(context),
      children: [
        Text(d['enteredBySeller'] == true && seller.isNotEmpty ? tr.abroadTotalIntroSeller(seller, courier, place) : tr.abroadTotalIntro(courier, place),
            style: context.typo.bodyMedium.copyWith(height: 1.45, color: AppColors.grey800)),
        const Gap(12),
        KitCard(
          key: const Key('abroad-total-rows'),
          child: Column(children: [
            row(a.description, tr.abroadTotalItemSub, b.item),
            if (b.delivery > 0) row(tr.abroadTotalShipping(courier), eta == null ? tr.abroadTotalShippingSub(place) : tr.abroadTotalShippingDays(place, days), b.delivery),
            if (b.buyerFee > 0) row(tr.abroadTotalFee, tr.abroadTotalFeeSub, b.buyerFee),
            if (extra > 0) row(tr.abroadTotalForeignCard, tr.abroadTotalForeignCardSub, extra, key: const Key('abroad-total-foreign')),
            const Divider(height: 16, color: AppColors.surfaceSoft),
            row(tr.abroadTotalYouPay, tr.abroadTotalYouPaySub, total, strong: true, key: const Key('abroad-total-pay-row')),
            Align(alignment: Alignment.centerLeft, child: Text(tr.abroadTotalNigerianCard(naira(b.buyerTotal)), style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
          ]),
        ),
        const Gap(10),
        KitNote(icon: PhosphorIconsDuotone.info, text: tr.abroadTotalDuty),
        const Gap(14),
        FlowLabel(tr.abroadTotalDates),
        KitCard(
          child: Column(children: [
            FlowRow(tr.abroadTotalExpected, tr.abroadTotalExpectedValue(days)),
            FlowRow(tr.abroadTotalCheck, tr.abroadTotalCheckValue(CleerRules.internationalInspection.inHours)),
          ]),
        ),
      ],
    );
  }
}

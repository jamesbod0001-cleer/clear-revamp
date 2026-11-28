import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show naira;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

/// GPS for proof events. Returns {} if permission is denied — the action still works, just without location.
Future<Map<String, dynamic>> currentPosition() async {
  try {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return {};
    final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
    return {'lat': p.latitude, 'lng': p.longitude, 'accuracyM': p.accuracy};
  } catch (_) {
    return {};
  }
}

/// Camera first (proof should be taken live). Returns uploaded keys, or null if the user cancelled.
Future<List<String>?> pickAndUploadPhotos(BuildContext context, WidgetRef ref, {required String scope, int max = 4, String folder = 'deliveries'}) async {
  final picker = ImagePicker();
  final source = await showModalBottomSheet<ImageSource>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(tr.takePhoto), onTap: () => Navigator.pop(c, ImageSource.camera)),
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: Text(tr.chooseFromGallery), onTap: () => Navigator.pop(c, ImageSource.gallery)),
      ])));
  if (source == null) return null;
  final files = source == ImageSource.camera
      ? [if (await picker.pickImage(source: source, maxWidth: 1600, imageQuality: 80) case final f?) f]
      : (await picker.pickMultiImage(maxWidth: 1600, imageQuality: 80, limit: max));
  if (files.isEmpty) return null;
  final keys = <String>[];
  for (final f in files) { keys.add(await ref.uploadProof(f, folder: folder, scope: scope)); }
  return keys;
}

class ProofThumbs extends ConsumerWidget {
  const ProofThumbs({super.key, required this.keys});
  final List<String> keys;
  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
        height: 64,
        child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: keys.length, separatorBuilder: (_, __) => const Gap(6), itemBuilder: (_, i) {
          final k = keys[i];
          final isVideo = RegExp(r'\.(mp4|mov|m4v)$').hasMatch(k);
          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(width: 64, height: 64, child: isVideo
                ? ColoredBox(color: context.color.grayComponent, child: const Icon(Icons.play_circle_outline))
                : FutureBuilder<Uri?>(
                    future: k.startsWith('http') ? Future.value(Uri.parse(k)) : ref.read(storageUseCaseProvider.notifier).getUrl(k).then((r) => r.getOrNull()),
                    builder: (_, s) => s.data == null ? ColoredBox(color: context.color.grayComponent) : Image.network(s.data.toString(), fit: BoxFit.cover),
                  )),
          );
        }),
      );
}

class EnterHandoverCodeSheet extends HookWidget {
  const EnterHandoverCodeSheet({super.key, required this.onSubmit});
  final Future<void> Function(String code) onSubmit;
  @override
  Widget build(BuildContext context) {
    final c = useTextEditingController();
    final busy = useState(false);
    useListenable(c);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.buyerSHandoverCode, style: context.typo.titleLarge),
      const Gap(6),
      Text(tr.askTheBuyerForThe6, style: context.typo.bodySmall),
      const Gap(16),
      TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, maxLength: 6, inputFormatters: [FilteringTextInputFormatter.digitsOnly], textAlign: TextAlign.center, style: context.typo.headlineMedium.copyWith(letterSpacing: 8), decoration: const InputDecoration(counterText: '')),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: c.text.length == 6 && !busy.value ? () async { busy.value = true; await onSubmit(c.text); if (context.mounted) Navigator.pop(context); } : null,
        child: Text(tr.confirmDelivery),
      )),
      const Gap(12),
    ]);
  }
}

class BuyerConfirmSheet extends HookConsumerWidget {
  const BuyerConfirmSheet({super.key, required this.onConfirm});
  final Future<void> Function(List<String> photoKeys) onConfirm;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checked = useState(false);
    final keys = useState<List<String>>([]);
    final busy = useState(false);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.releaseFundsToTheSeller, style: context.typo.titleLarge),
      const Gap(6),
      Text(tr.thisCanTBeUndoneOnly, style: context.typo.bodySmall),
      const Gap(12),
      CheckboxListTile(contentPadding: EdgeInsets.zero, value: checked.value, onChanged: (v) => checked.value = v ?? false, controlAffinity: ListTileControlAffinity.leading, title: Text(tr.iVeCheckedTheItemAnd)),
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'received'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: Icon(Icons.add_a_photo_outlined), label: Text(keys.value.isEmpty ? tr.addAPhotoOptional : tr.photoSAdded('${keys.value.length}'))),
      Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: checked.value && !busy.value ? () async { busy.value = true; await onConfirm(keys.value); if (context.mounted) Navigator.pop(context); } : null, child: Text(tr.yesReleaseFunds))),
      Gap(12),
    ]);
  }
}

class ReportDeliveryIssueSheet extends HookConsumerWidget {
  ReportDeliveryIssueSheet({super.key, required this.onSubmit});
  final Future<void> Function(String note, List<String> keys) onSubmit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reason = useState<String?>(null);
    final note = useTextEditingController();
    final keys = useState<List<String>>([]);
    final busy = useState(false);
    final reasons = [tr.notDelivered, tr.wrongItem, tr.damaged, tr.missingParts, tr.packageTampered, tr.issueReasonOther];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.reportAProblem, style: context.typo.titleLarge),
      const Gap(6),
      Text(tr.fundsStayInEscrowAndAuto, style: context.typo.bodySmall),
      const Gap(12),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final r in reasons) ChoiceChip(label: Text(r), selected: reason.value == r, onSelected: (_) => reason.value = r)]),
      const Gap(12),
      TextField(controller: note, maxLines: 3, decoration: InputDecoration(hintText: tr.whatHappened)),
      const Gap(8),
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'issue'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(keys.value.isEmpty ? tr.addPhotos : tr.photoSAdded('${keys.value.length}'))),
      Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: reason.value != null && !busy.value ? () async { busy.value = true; await onSubmit('${reason.value}${note.text.isNotEmpty ? ': ${note.text}' : ''}', keys.value); if (context.mounted) Navigator.pop(context); } : null, child: Text(tr.report))),
      Gap(12),
    ]);
  }
}

class MeetupChecklistSheet extends HookConsumerWidget {
  MeetupChecklistSheet({super.key, required this.onDone});
  final Future<void> Function(List<String> items, List<String> keys) onDone;
  static final items = [tr.itemMatchesThePhotos, tr.poweredOnWorks, tr.serialImeiMatches, tr.accessoriesIncluded, tr.noDamage];
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = useState(<String>{});
    final keys = useState<List<String>>([]);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.checkBeforeYouPayOut, style: context.typo.titleLarge),
      for (final i in items) CheckboxListTile(contentPadding: EdgeInsets.zero, value: on.value.contains(i), controlAffinity: ListTileControlAffinity.leading, title: Text(i),
          onChanged: (v) { final n = {...on.value}; v == true ? n.add(i) : n.remove(i); on.value = n; }),
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'meetup'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(keys.value.isEmpty ? tr.photoOfTheItem : tr.photoSAdded('${keys.value.length}'))),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: on.value.isEmpty ? null : () async { await onDone(on.value.toList(), keys.value); if (context.mounted) Navigator.pop(context); }, child: Text(tr.saveChecklist))),
      const Gap(12),
    ]);
  }
}

class CourierBookingSheet extends HookConsumerWidget {
  const CourierBookingSheet({super.key, required this.agreementId, required this.onBook});
  final String agreementId;
  final Future<void> Function(Map<String, dynamic>) onBook;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pickup = useTextEditingController();
    final dropoff = useTextEditingController();
    final buyerPhone = useTextEditingController();
    final weight = useState(1.0);
    final length = useTextEditingController();
    final width = useTextEditingController();
    final height = useTextEditingController();
    final sizeFields = [length, width, height];
    useListenable(length);
    useListenable(width);
    useListenable(height);
    final size = sizeFields.map((field) => double.tryParse(field.text)).toList();
    final validSize = size.every((value) => value != null && value.isFinite && value >= 1 && value <= 200);
    final quotes = useState<List<CourierQuote>?>(null);
    final sel = useState<CourierQuote?>(null);
    final busy = useState(false);
    final err = useState<String?>(null);
    useListenable(pickup); useListenable(dropoff);
    void resetQuote() {
      if (quotes.value != null) {
        quotes.value = null;
        sel.value = null;
      }
    }

    useEffect(() {
      final controllers = [pickup, dropoff, buyerPhone, ...sizeFields];
      for (final controller in controllers) {
        controller.addListener(resetQuote);
      }
      return () {
        for (final controller in controllers) {
          controller.removeListener(resetQuote);
        }
      };
    }, const []);

    Map<String, dynamic> addr(TextEditingController c, [String? phone]) => {'name': c.text, 'address': c.text, if (phone != null && phone.isNotEmpty) 'phone': phone};
    Future<void> getQuotes() async {
      busy.value = true; err.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'quotes', {'pickup': addr(pickup), 'dropoff': addr(dropoff, buyerPhone.text), 'weightKg': weight.value,
        'dimensions': {'length': size[0]!, 'width': size[1]!, 'height': size[2]!},
      });
      if (!context.mounted) return;
      busy.value = false;
      r.fold((m) { quotes.value = ((m['quotes'] as List?) ?? []).map((q) => CourierQuote.fromJson(Map<String, dynamic>.from(q))).toList(); if (quotes.value!.isEmpty) err.value = tr.noCourierCoversThisRouteRight; }, (f) => err.value = failureText(f));
    }

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.bookACourier, style: context.typo.titleLarge),
      const Gap(12),
      TextField(controller: pickup, enabled: !busy.value, decoration: InputDecoration(labelText: tr.pickupAddress)),
      const Gap(8),
      TextField(controller: dropoff, enabled: !busy.value, decoration: InputDecoration(labelText: tr.buyerSDeliveryAddress)),
      const Gap(8),
      TextField(controller: buyerPhone, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.buyerSPhoneForTheCourier)),
      const Gap(8),
      Row(children: [Text(tr.weight), Expanded(child: Slider(value: weight.value, min: 0.5, max: 20, divisions: 39, label: '${weight.value} kg', onChanged: busy.value ? null : (v) { resetQuote(); weight.value = v; })), Text('${weight.value} kg')]),
      Text(tr.courierParcelDimensions),
      const Gap(4),
      Row(children: [
        for (final (index, label) in [tr.courierParcelLength, tr.courierParcelWidth, tr.courierParcelHeight].indexed)
          Expanded(child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextField(
              controller: sizeFields[index],
              enabled: !busy.value,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: label),
            ),
          )),
      ]),
      const Gap(8),
      if (quotes.value != null) for (final q in quotes.value!)
        RadioListTile<CourierQuote>(contentPadding: EdgeInsets.zero, value: q, groupValue: sel.value, onChanged: (v) => sel.value = v, title: Text('${q.provider} · ${q.serviceName}'), subtitle: q.etaHours != null ? Text(tr.aboutH('${q.etaHours!.round()}')) : null, secondary: Text(naira(q.price), style: context.typo.titleSmall)),
      if (err.value != null) Text(err.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error)),
      const Gap(12),
      SizedBox(width: double.infinity, child: sel.value == null
          ? FilledButton(onPressed: pickup.text.isNotEmpty && dropoff.text.isNotEmpty && validSize && !busy.value ? getQuotes : null, child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr.getPrices))
          : FilledButton(onPressed: busy.value ? null : () async {
              busy.value = true;
              err.value = null;
              try {
                await onBook({'quoteToken': sel.value!.quoteToken});
                if (context.mounted) Navigator.pop(context);
              } catch (error) {
                if (context.mounted) err.value = failureText(error);
              } finally {
                if (context.mounted) busy.value = false;
              }
            }, child: Text(tr.bookFor('${naira(sel.value!.price)}')))),
      const Gap(12),
    ]);
  }
}

class AssignRiderSheet extends HookConsumerWidget {
  const AssignRiderSheet({super.key, required this.onAssign, this.embedded = false, this.buyerName, this.requirePackingPhoto = false, this.hasPackingPhoto = false, this.packingTile});
  /// Returns null on success, or a message to show in the sheet (which then stays open).
  final Future<String?> Function(Map<String, dynamic>) onAssign;
  /// Inside "Mark as shipped" the form is part of the page, so it doesn't pop a sheet when done.
  final bool embedded;
  final String? buyerName;
  final bool requirePackingPhoto, hasPackingPhoto;
  final Widget? packingTile;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = useTextEditingController();
    final phone = useTextEditingController();
    final dropoff = useTextEditingController();
    final fee = useTextEditingController();
    // SMART: SMS link with live location. BASIC: USSD and SMS replies. VOICE: Cleer calls and the rider presses keys.
    final phoneType = useState('SMART');
    final riderPhoto = useState<String?>(null);
    final photoBusy = useState(false);
    // Off by default: paying the rider directly needs nothing extra, so the simplest setup works first time.
    final throughCleer = useState(false);
    final accepted = useState(false);
    final busy = useState(false);
    final error = useState<String?>(null);
    useListenable(name); useListenable(phone); useListenable(fee);
    final feeAmount = double.tryParse(fee.text.replaceAll(RegExp(r'[,\s₦]'), ''));
    final feeOk = !throughCleer.value || (feeAmount != null && feeAmount >= 100 && accepted.value);
    // Say what is missing instead of leaving a silent, greyed-out button.
    final missing = name.text.trim().isEmpty ? tr.riderNeedsName
        : phone.text.replaceAll(RegExp(r'\D'), '').length < 10 ? tr.riderNeedsPhone
        : throughCleer.value && (feeAmount == null || feeAmount < 100) ? tr.riderNeedsFee
        : !feeOk ? tr.riderNeedsAcceptance
        : requirePackingPhoto && !hasPackingPhoto ? tr.shipNeedsPackingPhoto
        : null;
    final ready = missing == null && !busy.value;
    final first = name.text.trim().isEmpty ? tr.rider : name.text.trim().split(' ').first;
    final note = switch (phoneType.value) { 'BASIC' => tr.shipRiderNoteBasic, 'VOICE' => tr.shipRiderNoteVoice, _ => tr.shipRiderNoteSmart };
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!embedded) ...[
        Text(tr.yourRider, style: context.typo.titleLarge),
        const Gap(6),
        Text(tr.worksOnAnyPhoneWeSms, style: context.typo.bodySmall),
        const Gap(12),
      ],
      KitLabel(tr.shipRiderPhoneType),
      KitChips(children: [
        for (final (k, label, icon) in [('SMART', tr.shipPhoneSmart, PhosphorIconsBold.deviceMobile), ('BASIC', tr.shipPhoneBasic, PhosphorIconsBold.phone), ('VOICE', tr.shipPhoneVoice, PhosphorIconsBold.speakerHigh)])
          KitChip(label: label, icon: icon, selected: phoneType.value == k, onTap: busy.value ? null : () => phoneType.value = k),
      ]),
      const Gap(8),
      Text(note, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(10),
      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.riderSName)),
      const Gap(8),
      TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.riderSPhone, prefixText: '+234 ')),
      const Gap(8),
      TextField(controller: dropoff, decoration: InputDecoration(labelText: tr.deliveryAddressOptional)),
      const Gap(14),
      KitBanner(
        icon: PhosphorIconsFill.chatText,
        tone: KitTone.neutral,
        title: phoneType.value == 'VOICE' ? tr.shipRiderCallPreviewTitle : tr.shipRiderSmsPreviewTitle,
        text: switch (phoneType.value) {
          'BASIC' => tr.shipRiderSmsPreviewBasic,
          'VOICE' => tr.shipRiderCallPreview(first),
          _ => tr.shipRiderSmsPreviewSmart,
        },
      ),
      const Gap(10),
      KitProofTile(
        icon: PhosphorIconsBold.userFocus,
        title: riderPhoto.value == null ? tr.shipAddRiderPhoto : tr.shipRiderPhotoAdded,
        subtitle: tr.shipRiderPhotoHelp,
        done: riderPhoto.value != null,
        busy: photoBusy.value,
        onTap: busy.value ? null : () async {
          photoBusy.value = true;
          try {
            final k = await pickAndUploadPhotos(context, ref, scope: 'rider', max: 1);
            if (k != null && k.isNotEmpty) riderPhoto.value = k.first;
          } catch (e) {
            if (context.mounted) error.value = failureText(e);
          } finally {
            if (context.mounted) photoBusy.value = false;
          }
        },
      ),
      if (packingTile != null) ...[const Gap(8), packingTile!],
      const Gap(4),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: throughCleer.value,
        onChanged: (v) { throughCleer.value = v; accepted.value = false; },
        title: Text(tr.payRiderThroughCleer, style: context.typo.titleSmall),
        subtitle: Text(throughCleer.value ? tr.payRiderThroughCleerHint : tr.payRiderDirectlyHint, style: context.typo.bodySmall),
      ),
      if (throughCleer.value) ...[
        TextField(
          controller: fee,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr.riderFee, helperText: tr.riderFeeMinimum),
          onChanged: (_) => accepted.value = false,
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: accepted.value,
          onChanged: feeAmount != null && feeAmount >= 100 ? (v) => accepted.value = v ?? false : null,
          title: Text(tr.acceptRiderFee(naira(feeAmount ?? 0)), style: context.typo.bodySmall),
        ),
      ],
      const Gap(12),
      KitPrimaryButton(
        label: phoneType.value == 'SMART' ? tr.shipSendRiderLink : tr.shipRegisterRider,
        busy: busy.value,
        onPressed: ready
            ? () async {
                busy.value = true;
                error.value = null;
                final failure = await onAssign({
                  'name': name.text.trim(),
                  'phone': phone.text.replaceAll(RegExp(r'\s'), ''),
                  'phoneType': phoneType.value,
                  if (riderPhoto.value != null) 'riderPhotoKey': riderPhoto.value,
                  if (dropoff.text.isNotEmpty) 'dropoff': {'name': dropoff.text, 'address': dropoff.text},
                  if (throughCleer.value) ...{'feeAmount': feeAmount, 'acceptFee': true},
                });
                if (!context.mounted) return;
                busy.value = false;
                if (failure == null) { if (!embedded) Navigator.pop(context); } else { error.value = failure; }
              }
            : null,
      ),
      if (error.value != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error.value!, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: context.color.error)))
      else if (missing != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(missing, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: context.color.grey800))),
      const Gap(12),
    ]);
  }
}

/// Shown when the rider couldn't be texted, or when the requester asks to share the link again.
/// Works the same on web: copy the link and send it by any messenger.
Future<void> showRiderLinkDialog(BuildContext context, String link, {required bool smsFailed}) => showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr.riderLinkTitle),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(smsFailed ? tr.riderLinkSmsFailed : tr.riderLinkShareHint),
          const Gap(12),
          SelectableText(link, style: c.typo.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.close)),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (c.mounted) { Navigator.pop(c); ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr.linkCopied))); }
            },
            child: Text(tr.copyLink),
          ),
        ],
      ),
    );

class MeetupSheet extends HookWidget {
  MeetupSheet({super.key, required this.onSet, this.sellerName, this.initial});
  /// Returns null on success, or a message to show in the sheet (which then stays open).
  final Future<String?> Function(Map<String, dynamic>) onSet;
  final String? sellerName;
  /// The current meetup when the buyer is changing the place or time.
  final Shipment? initial;
  static final kinds = [
    ('MALL', tr.shoppingMall, PhosphorIconsBold.storefront),
    ('BANK', tr.bankBranch, PhosphorIconsBold.bank),
    ('POLICE', tr.policeStation, PhosphorIconsBold.shieldCheck),
    ('FUEL', tr.fuelStation, PhosphorIconsBold.gasPump),
  ];
  @override
  Widget build(BuildContext context) {
    final kind = useState(initial?.meetupPlace?.kind ?? 'MALL');
    final name = useTextEditingController(text: initial?.meetupPlace?.name);
    final at = useState<DateTime?>(initial?.meetupAt?.toLocal());
    final wait = useState(initial?.meetupWaitMinutes ?? 30);
    final flexible = useState(initial?.meetupFlexible ?? true);
    final gps = useState<Map<String, dynamic>>({});
    final busy = useState(false);
    final note = useState<String?>(null);
    final error = useState<String?>(null);
    useListenable(name);
    final missing = name.text.trim().isEmpty ? tr.meetupNeedsPlace : at.value == null ? tr.meetupNeedsTime : null;
    final dark = at.value != null && (at.value!.hour < 7 || at.value!.hour >= 19);
    final other = (sellerName ?? '').trim().isEmpty ? tr.theSeller : sellerName!.trim();
    return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.shipWhereWillYouMeet, style: context.typo.titleLarge),
      const Gap(6),
      Text(tr.busyPublicWithCctvDaytimeIs, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(12),
      KitChips(children: [for (final k in kinds) KitChip(label: k.$2, icon: k.$3, selected: kind.value == k.$1, onTap: () => kind.value = k.$1)]),
      const Gap(12),
      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.placeName, hintText: tr.eGIkejaCityMallMain)),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () async {
            final p = await currentPosition();
            gps.value = p;
            note.value = p.isEmpty ? tr.locationUnavailable : null; // denied, blocked by the browser, or timed out
          },
          icon: PhosphorIcon(gps.value.isEmpty ? PhosphorIconsBold.crosshair : PhosphorIconsFill.checkCircle, size: 18),
          label: Text(gps.value.isEmpty ? tr.useMyCurrentLocation : tr.locationAdded),
        ),
      ),
      if (note.value != null) Text(note.value!, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
      OutlinedButton.icon(
        onPressed: () async {
          final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 30)), initialDate: DateTime.now());
          if (d == null || !context.mounted) return;
          final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 12, minute: 0));
          if (t == null) return;
          final picked = DateTime(d.year, d.month, d.day, t.hour, t.minute);
          // A meeting in the past (or right now) can't be kept: ask for a real time instead.
          if (picked.isBefore(DateTime.now().add(const Duration(minutes: 15)))) { error.value = tr.meetupTimeTooSoon; return; }
          error.value = null;
          at.value = picked;
        },
        icon: PhosphorIcon(PhosphorIconsBold.calendarBlank, size: 18),
        label: Text(at.value == null ? tr.pickDateTime : DateFormat('EEE d MMM, h:mm a').format(at.value!)),
      ),
      if (at.value != null) ...[
        const Gap(8),
        KitBanner(
          tone: dark ? KitTone.warn : KitTone.good,
          text: dark ? tr.shipMeetAfterDark : tr.shipMeetReminder(other),
        ),
      ],
      const Gap(14),
      KitLabel(tr.shipWaitUpTo),
      KitChips(children: [for (final m in [15, 30, 60]) KitChip(label: tr.shipMinutes(m), selected: wait.value == m, onTap: () => wait.value = m)]),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: flexible.value,
        onChanged: (v) => flexible.value = v ?? true,
        title: Text(tr.shipLetThemSuggestTime(other), style: context.typo.bodySmall),
      ),
      KitBanner(text: tr.shipMeetupSafety, tone: KitTone.info, icon: PhosphorIconsFill.shieldCheck),
      const Gap(12),
      KitPrimaryButton(
        label: tr.shipShareMeetup(other),
        busy: busy.value,
        onPressed: missing == null
            ? () async {
                busy.value = true;
                error.value = null;
                final failure = await onSet({
                  'place': {'name': name.text.trim(), 'kind': kind.value, ...gps.value},
                  'at': at.value!.toUtc().toIso8601String(),
                  'waitMinutes': wait.value,
                  'flexible': flexible.value,
                });
                if (!context.mounted) return;
                busy.value = false;
                if (failure == null) { Navigator.pop(context); } else { error.value = failure; }
              }
            : null,
      ),
      if (error.value != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error.value!, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: context.color.error)))
      else if (missing != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(missing, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: context.color.grey800))),
      const Gap(12),
    ]));
  }
}

class OverseasTrackingDialog extends HookWidget {
  const OverseasTrackingDialog({super.key, required this.onSave, this.domestic = false});
  final bool domestic;
  final Future<void> Function(Map<String, dynamic>) onSave;

  @override
  Widget build(BuildContext context) {
    final carrier = useState('DHL');
    final domesticCarrier = useTextEditingController();
    useListenable(domesticCarrier);
    final country = useState<({String iso, String name})?>(null);
    final number = useTextEditingController();
    useListenable(number);
    final busy = useState(false);
    final error = useState<String?>(null);
    final trackingNumber = number.text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final valid = domestic
        ? domesticCarrier.text.trim().length >= 2 && RegExp(r'^[A-Z0-9][A-Z0-9-]{3,39}$').hasMatch(trackingNumber)
        : country.value != null && RegExp(r'^[A-Z0-9]{8,30}$').hasMatch(trackingNumber);
    return PopScope(
      canPop: !busy.value,
      child: AlertDialog(
        scrollable: true,
        title: Text(domestic ? 'Add a courier waybill' : tr.addOverseasTracking),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(domestic ? 'Enter the courier and waybill from your receipt. The buyer will see them in Cleer.' : tr.overseasTrackingHelp),
            const Gap(16),
            if (domestic)
              TextField(
                controller: domesticCarrier,
                enabled: !busy.value,
                maxLength: 50,
                decoration: InputDecoration(labelText: tr.courier),
              ),
            if (!domestic) ...[
            DropdownButtonFormField<String>(
              initialValue: carrier.value,
              decoration: InputDecoration(labelText: tr.courier),
              items: const [
                DropdownMenuItem(value: 'DHL', child: Text('DHL')),
                DropdownMenuItem(value: 'UPS', child: Text('UPS')),
                DropdownMenuItem(value: 'FedEx', child: Text('FedEx')),
              ],
              onChanged: busy.value ? null : (value) => carrier.value = value!,
            ),
            OutlinedButton(
              onPressed: busy.value ? null : () async {
                final picked = await showCountryPicker(context);
                if (picked != null && context.mounted) {
                  country.value = (iso: picked.iso, name: picked.name);
                }
              },
              child: Text(country.value?.name ?? tr.overseasTrackingCountry),
            ),
            ],
            TextField(
              controller: number,
              enabled: !busy.value,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: domestic ? tr.waybillNumber : tr.overseasTrackingNumber),
            ),
            if (error.value != null) Text(error.value!),
          ],
        ),
        actions: [
          TextButton(onPressed: busy.value ? null : () => Navigator.pop(context), child: Text(tr.cancel)),
          FilledButton(
            onPressed: busy.value || !valid ? null : () async {
              busy.value = true;
              error.value = null;
              try {
                await onSave({
                  'carrier': domestic ? domesticCarrier.text.trim() : carrier.value,
                  if (!domestic) 'destinationCountry': country.value!.iso,
                  'trackingNumber': trackingNumber,
                });
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) error.value = failureText(e);
              } finally {
                if (context.mounted) busy.value = false;
              }
            },
            child: busy.value ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr.save),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:cleer_api/cleer_api.dart' show deliveryRepositoryProvider;
// The map (flutter_map) is a separate file on the web, fetched when someone drops a pin.
import 'package:cleer/ui/delivery/widgets/meetup_pin_map.dart' deferred as meetup_map;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:cleer/ui/delivery/widgets/pick_photos_stub.dart' if (dart.library.js_interop) 'package:cleer/ui/delivery/widgets/pick_photos_web.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/delivery/widgets/delivery_chip.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:cleer/ui/core/format/naira.dart';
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
/// A Nigerian mobile number in any common way of writing it (0803…, +234 803…, 234803…). Couriers, riders and the
/// rider USSD menu only reach these, and the server refuses anything else; checking here names the field at once.
bool nigerianPhoneOk(String v) {
  final d = v.replaceAll(RegExp(r'[^\d+]'), '');
  // Also 803 555 1234 typed after a "+234" prefix shown in the field.
  final local = d.startsWith('+234') ? '0${d.substring(4)}' : d.startsWith('234') ? '0${d.substring(3)}' : RegExp(r'^[789]\d{9}$').hasMatch(d) ? '0$d' : d;
  return RegExp(r'^0[789]\d{9}$').hasMatch(local);
}

/// Any mobile number a rider or a park agent can be called on (international form, or Nigerian without a code).
bool mobileNumberOk(String v) {
  final raw = v.replaceAll(RegExp(r'[\s()-]'), '');
  final e164 = raw.startsWith('+') ? raw : '+234${raw.replaceFirst(RegExp(r'^0'), '')}';
  return RegExp(r'^\+[1-9]\d{9,14}$').hasMatch(e164);
}

/// Where the phone is, for proof. Never holds up the step it is attached to: a browser whose location prompt is
/// ignored, or a phone with no fix, gives no location after a few seconds and the step goes ahead.
Future<Map<String, dynamic>> currentPosition() => _position().timeout(const Duration(seconds: 12), onTimeout: () => <String, dynamic>{});

/// A packing video, filmed now. In a browser the file is read directly (see pick_photos_web.dart), the same as photos.
Future<XFile?> pickPackingVideo() async {
  if (kIsWeb) return pickVideoInBrowser(maxBytes: 100 * 1024 * 1024);
  return ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: const Duration(minutes: 2));
}

Future<Map<String, dynamic>> _position() async {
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
  // In a browser the files are read directly (see pick_photos_web.dart); phone apps use the picker plugin.
  final files = kIsWeb
      ? (await pickPhotosInBrowser(camera: source == ImageSource.camera, max: max) ?? const <XFile>[])
      : source == ImageSource.camera
          ? [if (await picker.pickImage(source: source, maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality) case final f?) f]
          : (await picker.pickMultiImage(maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality, limit: max));
  if (files.isEmpty) return null;
  final keys = <String>[];
  for (final f in files) { keys.add(await ref.uploadProof(await heldInMemory(f), folder: folder, scope: scope)); }
  return keys;
}

/// Proof photos as a row of thumbnails. Tap one to see it full size. [onRemove] adds a small "remove" corner, for
/// photos just added and not sent yet.
class ProofThumbs extends StatelessWidget {
  const ProofThumbs({super.key, required this.keys, this.onRemove, this.opens = true});
  final List<String> keys;
  final void Function(String key)? onRemove;

  /// Whether a tap opens the photo large. Off where the picture sits inside something that is itself a button.
  final bool opens;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 64,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: keys.length,
          separatorBuilder: (_, __) => const Gap(6),
          // Keyed by the file, so a redraw of the screen keeps each photo instead of loading it again.
          itemBuilder: (_, i) => _ProofThumb(key: ValueKey('proof:${keys[i]}'), fileKey: keys[i], opens: opens, onRemove: onRemove == null ? null : () => onRemove!(keys[i])),
        ),
      );
}

class _ProofThumb extends HookConsumerWidget {
  const _ProofThumb({super.key, required this.fileKey, this.onRemove, this.opens = true});
  final bool opens;
  final String fileKey;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isVideo = RegExp(r'\.(mp4|mov|m4v)$').hasMatch(fileKey);
    // Asked for once per photo, not on every redraw of the screen.
    final url = useFuture(useMemoized(
      () => isVideo
          ? Future<Uri?>.value(null)
          : fileKey.startsWith('http')
              ? Future<Uri?>.value(Uri.parse(fileKey))
              : ref.read(storageUseCaseProvider.notifier).getUrl(fileKey).then<Uri?>((r) => r.getOrNull()).catchError((_) => null),
      [fileKey],
    ));
    final failed = !isVideo && url.connectionState == ConnectionState.done && url.data == null;
    Widget broken() => ColoredBox(color: context.color.grayComponent, child: const Center(child: PhosphorIcon(PhosphorIconsRegular.imageBroken, size: 20, color: AppColors.grey600)));
    final picture = isVideo
        ? ColoredBox(color: context.color.grayComponent, child: const Icon(Icons.play_circle_outline))
        : failed
            ? broken()
            : url.data == null
                ? ColoredBox(color: context.color.grayComponent)
                : Image.network(url.data.toString(), fit: BoxFit.cover, errorBuilder: (_, __, ___) => broken());
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(fit: StackFit.expand, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: opens && url.data != null
              ? GestureDetector(onTap: () => showProofPhoto(context, url.data!), child: picture)
              : picture,
        ),
        if (onRemove != null)
          Positioned(
            top: 2,
            right: 2,
            child: Semantics(
              button: true,
              label: tr.proofRemovePhoto,
              child: GestureDetector(
                key: ValueKey('proof-remove:$fileKey'),
                onTap: onRemove,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                  child: const Center(child: PhosphorIcon(PhosphorIconsBold.x, size: 12, color: Colors.white)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// One proof photo, large, over the screen. Tap anywhere or the cross to close.
Future<void> showProofPhoto(BuildContext context, Uri url) => showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        key: const ValueKey('proofPhotoLarge'),
        insetPadding: const EdgeInsets.all(16),
        backgroundColor: Colors.black,
        child: Stack(children: [
          InteractiveViewer(child: Center(child: Image.network(url.toString(), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Padding(padding: EdgeInsets.all(40), child: PhosphorIcon(PhosphorIconsRegular.imageBroken, size: 32, color: Colors.white70))))),
          Positioned(top: 4, right: 4, child: IconButton(onPressed: () => Navigator.pop(c), icon: const PhosphorIcon(PhosphorIconsBold.x, color: Colors.white), tooltip: tr.close)),
        ]),
      ),
    );

class EnterHandoverCodeSheet extends HookWidget {
  const EnterHandoverCodeSheet({super.key, required this.onSubmit});
  final Future<void> Function(String code) onSubmit;
  @override
  Widget build(BuildContext context) {
    final c = useTextEditingController();
    final busy = useState(false);
    useListenable(c);
    return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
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
    ]));
  }
}

class BuyerConfirmSheet extends HookConsumerWidget {
  const BuyerConfirmSheet({super.key, required this.onConfirm, this.warning});
  final Future<void> Function(List<String> photoKeys) onConfirm;
  /// Shown above the tick when releasing is risky (the courier has not recorded delivery yet): one line, in the same
  /// sheet, so releasing is the button and this one sheet.
  final String? warning;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checked = useState(false);
    final keys = useState<List<String>>([]);
    final busy = useState(false);
    return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.releaseFundsToTheSeller, style: context.typo.titleLarge),
      const Gap(6),
      if (warning != null) KitBanner(key: const ValueKey('earlyReleaseWarning'), text: warning!, tone: KitTone.warn) else Text(tr.thisCanTBeUndoneOnly, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
      const Gap(8),
      CheckboxListTile(contentPadding: EdgeInsets.zero, value: checked.value, onChanged: (v) => checked.value = v ?? false, controlAffinity: ListTileControlAffinity.leading, title: Text(tr.iVeCheckedTheItemAnd)),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'received'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined, size: 18), label: Text(keys.value.isEmpty ? tr.addAPhotoOptional : tr.proofPhotosAdded(keys.value.length))),
      ),
      const Gap(8),
      KitPrimaryButton(key: const ValueKey('releaseMoney'), label: tr.yesReleaseFunds, busy: busy.value, onPressed: checked.value && !busy.value ? () async { busy.value = true; await onConfirm(keys.value); if (context.mounted) Navigator.pop(context); } : null),
      const Gap(12),
    ]));
  }
}

/// The reasons offered in "Report a problem", for the person reporting and the stage the delivery is at. A seller whose
/// parcel has not been collected yet reports the courier, not the item; a buyer reports what arrived (or didn't).
List<String> deliveryIssueReasons({required bool isSeller, required Shipment? s}) {
  if (!isSeller) return [tr.notDelivered, tr.wrongItem, tr.notAsDescribed, tr.damaged, tr.missingParts, tr.packageTampered, tr.issueReasonOther];
  final waiting = s == null || s.status == ShipmentStatus.created || s.status == ShipmentStatus.booked;
  return waiting
      ? [tr.issueCourierDidntCome, tr.issueCourierRefused, tr.issueWrongPickupDetails, tr.issueReasonOther]
      : [tr.issueParcelStuck, tr.issueDamagedOnWay, tr.issueBuyerUnreachable, tr.issueReasonOther];
}

class ReportDeliveryIssueSheet extends HookConsumerWidget {
  const ReportDeliveryIssueSheet({super.key, required this.onSubmit, required this.reasons});
  final Future<void> Function(String note, List<String> keys) onSubmit;
  final List<String> reasons;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reason = useState<String?>(null);
    final note = useTextEditingController();
    final keys = useState<List<String>>([]);
    final busy = useState(false);
    // The send button stays in view: the choices scroll above it on a short screen or with the keyboard open.
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Flexible(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.reportAProblem, style: context.typo.titleLarge),
            const Gap(6),
            Text(tr.fundsStayInEscrowAndAuto, style: context.typo.bodySmall),
            const Gap(12),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final r in reasons) ChoiceChip(label: Text(r), selected: reason.value == r, onSelected: (_) => reason.value = r)]),
            const Gap(12),
            TextField(controller: note, maxLines: 3, decoration: InputDecoration(hintText: tr.whatHappened)),
            const Gap(8),
            // The photos already added, so the person can see what they are sending and take one out.
            if (keys.value.isNotEmpty) ...[
              ProofThumbs(key: const ValueKey('issuePhotos'), keys: keys.value, onRemove: (k) => keys.value = [for (final x in keys.value) if (x != k) x]),
              const Gap(8),
            ],
            OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'issue'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(keys.value.isEmpty ? tr.addPhotos : tr.proofPhotosAdded(keys.value.length))),
          ]),
        ),
      ),
      const Gap(12),
      if (reason.value == null) ...[
        Text(tr.issuePickReason, key: const ValueKey('issuePickReason'), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
        const Gap(6),
      ],
      KitPrimaryButton(
        key: const ValueKey('sendReport'),
        label: tr.issueSendReport,
        busy: busy.value,
        onPressed: reason.value != null && !busy.value ? () async { busy.value = true; await onSubmit('${reason.value}${note.text.isNotEmpty ? ': ${note.text}' : ''}', keys.value); if (context.mounted) Navigator.pop(context); } : null,
      ),
      const Gap(12),
    ]);
  }
}

class AssignRiderSheet extends HookConsumerWidget {
  const AssignRiderSheet({super.key, required this.onAssign, this.embedded = false, this.buyerName, this.requirePackingPhoto = false, this.hasPackingPhoto = false, this.packingTile, this.addressHeldByCleer = false, this.pickupPrefill, this.sellerName, this.canPayThroughCleer = true, this.heldDelivery = 0});
  /// Delivery money the buyer already paid on this deal that no courier was booked with. When there is some, the
  /// rider's fee comes out of it (up to this much) and the seller pays nothing.
  final double heldDelivery;
  /// Shop staff pay a rider directly: a fee through Cleer would be the owner's money, so the choice isn't offered.
  final bool canPayThroughCleer;
  /// The seller's saved pickup address, filled in for them. The rider's page shows the pickup with a map button.
  final String? pickupPrefill;
  /// The seller's first name, as the rider's text shows it.
  final String? sellerName;
  /// The deal holds the buyer's address: Cleer shows it to the rider once they collect, so the seller types nothing.
  final bool addressHeldByCleer;
  /// Returns null on success, or a message to show in the sheet (which then stays open).
  final Future<String?> Function(Map<String, dynamic>) onAssign;
  /// Inside "Send item" the form is part of the page, so it doesn't pop a sheet when done.
  final bool embedded;
  final String? buyerName;
  final bool requirePackingPhoto, hasPackingPhoto;
  final Widget? packingTile;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = useTextEditingController();
    final phone = useTextEditingController();
    final dropoff = useTextEditingController();
    final dropLandmark = useTextEditingController();
    final pickup = useTextEditingController(text: pickupPrefill ?? '');
    // The saved address arrives after the sheet opens: fill it in unless the seller has started typing.
    useEffect(() { if (pickup.text.isEmpty && (pickupPrefill ?? '').isNotEmpty) pickup.text = pickupPrefill!; return null; }, [pickupPrefill]);
    // "I'm there now" adds this phone's location as a map pin, which finds a shop better than most addresses do.
    final pickupHere = useState(false);
    final fee = useTextEditingController();
    // SMART: SMS link with live location. BASIC: USSD and SMS replies. VOICE: Cleer calls and the rider presses keys.
    final phoneType = useState('SMART');
    final riderPhoto = useState<String?>(null);
    final photoBusy = useState(false);
    // Off by default: paying the rider directly needs nothing extra, so the simplest setup works first time.
    // Unless the buyer already paid for delivery: then the rider is paid from that money, with nothing for the seller to pay.
    final fromHeld = heldDelivery > 0 && canPayThroughCleer;
    final throughCleer = useState(fromHeld);
    useEffect(() { if (fromHeld && phoneType.value == 'SMART') throughCleer.value = true; return null; }, [fromHeld]);
    // The language of the rider's texts and page.
    final lang = useState('en');
    // Riders this seller used before: one tap fills the form. The first is picked for them, as most sellers use one rider.
    final saved = useFuture(useMemoized(() => ref.read(deliveryRepositoryProvider).action('riders', 'myRiders').then((r) => ((r.getOrNull()?['riders'] as List?) ?? const []).cast<Map>().toList()).catchError((_) => <Map>[])));
    final riders = saved.data ?? const <Map>[];
    final picked = useState<String?>(null);
    void pick(Map r) {
      picked.value = '${r['phone']}';
      name.text = '${r['name'] ?? ''}';
      final digits = '${r['phone']}'.replaceAll(RegExp(r'\D'), '');
      phone.text = digits.startsWith('234') ? '0${digits.substring(3)}' : digits;
      phoneType.value = '${r['phoneType'] ?? 'SMART'}';
      lang.value = '${r['lang'] ?? 'en'}';
    }
    useEffect(() { if (riders.isNotEmpty && picked.value == null && name.text.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => pick(riders.first)); return null; }, [riders.length]);
    final typing = riders.isEmpty || picked.value == 'new';
    // A rider on a basic phone can't accept a fee through Cleer (it needs a smartphone once): they are paid directly.
    if (phoneType.value != 'SMART' && throughCleer.value) WidgetsBinding.instance.addPostFrameCallback((_) => throughCleer.value = false);
    final accepted = useState(false);
    final preview = useState(false);
    final busy = useState(false);
    final error = useState<String?>(null);
    useListenable(name); useListenable(phone); useListenable(fee); useListenable(pickup); useListenable(dropoff);
    final feeAmount = double.tryParse(fee.text.replaceAll(RegExp(r'[,\s₦]'), ''));
    final feeOk = !throughCleer.value || (feeAmount != null && feeAmount >= 100 && accepted.value);
    // Say what is missing instead of leaving a silent, greyed-out button.
    final missing = name.text.trim().isEmpty ? tr.riderNeedsName
        : phone.text.replaceAll(RegExp(r'\D'), '').length < 10 ? tr.riderNeedsPhone
        : !mobileNumberOk(phone.text) ? tr.riderPhoneInvalid
        : pickup.text.trim().length < 5 ? tr.riderNeedsPickup
        // The rider has to know where to go: when Cleer doesn't hold the buyer's address, the seller gives it.
        : !addressHeldByCleer && dropoff.text.trim().length < 5 ? tr.riderNeedsDropoff
        : throughCleer.value && (feeAmount == null || feeAmount < 100) ? tr.riderNeedsFee
        : throughCleer.value && fromHeld && feeAmount! > heldDelivery ? tr.riderFeeOverHeld(naira(heldDelivery))
        : !feeOk ? tr.riderNeedsAcceptance
        : requirePackingPhoto && !hasPackingPhoto ? tr.shipNeedsPackingPhoto
        : null;
    final ready = missing == null && !busy.value;
    final first = name.text.trim().isEmpty ? tr.riderFallbackName : name.text.trim().split(' ').first;
    final note = switch (phoneType.value) { 'BASIC' => tr.shipRiderNoteBasic, 'VOICE' => tr.shipRiderNoteVoice, _ => tr.shipRiderNoteSmart };
    final where = pickup.text.trim();
    final place = where.isEmpty ? '' : ' (${where.length > 40 ? '${where.substring(0, 40).trimRight()}…' : where})';
    final seller = (sellerName ?? '').trim().isEmpty ? tr.riderSellerFallback : sellerName!.trim();
    final digits = phone.text.replaceAll(RegExp(r'\D'), '');
    final localDigits = digits.startsWith('234') ? digits.substring(3) : digits.startsWith('0') ? digits.substring(1) : digits;
    InputDecoration filled(String hint, {Widget? prefix, Widget? suffix}) => InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: AppColors.surfaceMuted,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          prefixIcon: prefix,
          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          suffixIcon: suffix,
          suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.outline)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.outline)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.brandDeep, width: 1.5)),
        );
    final feeHelp = !canPayThroughCleer ? tr.staffRiderPayDirectly
        : fromHeld ? (phoneType.value != 'SMART' || !throughCleer.value ? tr.riderFeeHeldDirect(naira(heldDelivery)) : tr.riderFeeFromHeld(naira(heldDelivery)))
        : phoneType.value != 'SMART' ? tr.riderFeeBasicPhone : throughCleer.value ? tr.riderFeeThroughCleer : tr.riderFeeDirect;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!embedded) ...[
        Text(tr.yourRider, style: context.typo.titleLarge),
        const Gap(6),
        Text(tr.worksOnAnyPhoneWeSms, style: context.typo.bodySmall),
        const Gap(12),
      ],
      // 1. Rider: who, their number and the kind of phone (which decides how Cleer reaches them).
      _RiderCard(title: tr.riderCardRider, helper: note, children: [
        for (final r in riders)
          _RiderChoice(
            initials: _initials('${r['name'] ?? ''}'),
            title: '${r['name'] ?? ''}'.trim().isEmpty ? '${r['phone']}' : '${r['name']}',
            subtitle: '${_localPhone('${r['phone']}')} · ${switch ('${r['phoneType']}') { 'BASIC' => tr.shipPhoneBasic, 'VOICE' => tr.shipPhoneVoice, _ => tr.shipPhoneSmart }}',
            selected: picked.value == '${r['phone']}',
            onTap: busy.value ? null : () => pick(r),
          ),
        if (riders.isNotEmpty)
          _RiderChoice(icon: PhosphorIconsBold.userPlus, title: tr.riderAddNew, subtitle: tr.riderAddNewHint, selected: picked.value == 'new',
              onTap: busy.value ? null : () { picked.value = 'new'; name.clear(); phone.clear(); phoneType.value = 'SMART'; }),
        if (typing) ...[
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: filled(tr.riderSName)),
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: filled('803 555 1234',
                prefix: Padding(padding: const EdgeInsets.only(left: 12, right: 8), child: Text('🇳🇬 +234', style: context.typo.bodyMedium.copyWith(color: AppColors.grey600))),
                suffix: Padding(padding: const EdgeInsets.only(right: 12), child: Text('${localDigits.length}/10', style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w600, color: localDigits.length == 10 ? AppColors.green700 : AppColors.grey500)))),
          ),
        ],
        Row(children: [
          for (final (i, (k, label, icon)) in [('SMART', tr.shipPhoneSmart, PhosphorIconsBold.deviceMobile), ('BASIC', tr.shipPhoneBasic, PhosphorIconsBold.phone), ('VOICE', tr.shipPhoneVoice, PhosphorIconsBold.speakerHigh)].indexed) ...[
            if (i > 0) const Gap(6),
            Expanded(child: _RiderPhoneTile(icon: icon, label: label, selected: phoneType.value == k, onTap: busy.value ? null : () => phoneType.value = k)),
          ],
        ]),
        // The rider's language and the exact message they get: there for the seller who wants to see it, closed otherwise.
        _RiderMore(
          label: tr.riderMessagePreview,
          open: preview.value,
          onTap: () => preview.value = !preview.value,
          children: [
            KitChips(children: [
              for (final (k, label) in const [('en', 'English'), ('pcm', 'Pidgin'), ('yo', 'Yorùbá'), ('ha', 'Hausa'), ('ig', 'Igbo')])
                DlvChip(label: label, selected: lang.value == k, onTap: busy.value ? null : () => lang.value = k),
            ]),
            Container(
              key: const ValueKey('riderSmsPreview'),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(switch (phoneType.value) { 'BASIC' => tr.riderChannelBasic, 'VOICE' => tr.riderChannelVoice, _ => tr.riderChannelSmart },
                    style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.grey700)),
                const Gap(4),
                Text(switch (phoneType.value) { 'BASIC' => tr.riderSmsBasic(seller, place), 'VOICE' => tr.shipRiderCallPreview(first), _ => tr.riderSmsSmart(seller, place) },
                    style: context.typo.bodySmall.copyWith(color: AppColors.grey1000, height: 1.45)),
              ]),
            ),
          ],
        ),
      ]),
      const Gap(12),
      // 2. Pickup: where the rider collects it. Cleer gives them the buyer's address once they have the parcel.
      _RiderCard(title: tr.riderCardPickup, helper: addressHeldByCleer ? tr.riderGetsAddressShort : null, children: [
        TextField(key: const ValueKey('rider-pickup'), controller: pickup, textCapitalization: TextCapitalization.sentences, maxLines: 2, minLines: 1,
            decoration: filled(tr.riderPickupAddress, prefix: const Padding(padding: EdgeInsets.only(left: 12, right: 8), child: PhosphorIcon(PhosphorIconsFill.mapPin, size: 18, color: AppColors.brandDeep)))),
        _RiderToggleRow(
          icon: pickupHere.value ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.navigationArrow,
          text: tr.riderPickupHereShort,
          on: pickupHere.value,
          onTap: busy.value ? null : () => pickupHere.value = !pickupHere.value,
        ),
        if (!addressHeldByCleer) ...[
          TextField(key: const ValueKey('rider-dropoff'), controller: dropoff, textCapitalization: TextCapitalization.sentences, maxLines: 2, minLines: 1, decoration: filled(tr.riderDropAddress)),
          TextField(key: const ValueKey('rider-drop-landmark'), controller: dropLandmark, textCapitalization: TextCapitalization.sentences, decoration: filled(tr.riderDropLandmark)),
        ],
      ]),
      const Gap(12),
      // 3. Fee: paid by hand (the default), or held by Cleer until the item is delivered.
      _RiderCard(
        title: tr.riderCardFee,
        helper: feeHelp,
        trailing: !canPayThroughCleer ? null : Row(mainAxisSize: MainAxisSize.min, children: [
          Text(tr.riderFeeSwitch, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
          const Gap(6),
          Switch.adaptive(key: const ValueKey('rider-fee-through-cleer'), value: throughCleer.value, activeTrackColor: AppColors.brandDeep,
              onChanged: phoneType.value != 'SMART' || busy.value ? null : (v) { throughCleer.value = v; accepted.value = false; }),
        ]),
        children: [
          if (throughCleer.value) ...[
            Row(children: [
              for (final (i, amt) in [for (final a in const [1000, 1500, 2500, 3500]) if (!fromHeld || a <= heldDelivery) a].indexed) ...[
                if (i > 0) const Gap(6),
                Expanded(child: _RiderPhoneTile(label: naira(amt.toDouble()), selected: feeAmount == amt, compact: true, onTap: busy.value ? null : () { fee.text = '$amt'; accepted.value = false; })),
              ],
            ]),
            TextField(
              key: const ValueKey('rider-fee'),
              controller: fee,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: filled(tr.riderFee, prefix: Padding(padding: const EdgeInsets.only(left: 12, right: 6), child: Text('₦', style: context.typo.titleSmall.copyWith(color: AppColors.secondary)))),
              onChanged: (_) => accepted.value = false,
            ),
            CheckboxListTile(
              key: const ValueKey('rider-fee-accept'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: accepted.value,
              onChanged: feeAmount != null && feeAmount >= 100 ? (v) => accepted.value = v ?? false : null,
              title: Text(fromHeld ? tr.acceptRiderFeeFromHeld(naira(feeAmount ?? 0)) : tr.acceptRiderFee(naira(feeAmount ?? 0)), style: context.typo.bodySmall),
            ),
          ],
        ],
      ),
      const Gap(12),
      // Proof: the packing photo the deal needs, and an optional photo of the rider at pickup.
      if (packingTile != null) ...[packingTile!, const Gap(8)],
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
      const Gap(16),
      KitPrimaryButton(
        label: phoneType.value == 'SMART' ? tr.shipSendRiderLink : tr.shipRegisterRider,
        icon: phoneType.value == 'SMART' ? PhosphorIconsBold.paperPlaneTilt : PhosphorIconsBold.userCheck,
        busy: busy.value,
        onPressed: ready
            ? () async {
                busy.value = true;
                error.value = null;
                final here = pickupHere.value ? await currentPosition() : const <String, dynamic>{};
                final failure = await onAssign({
                  'name': name.text.trim(),
                  'phone': phone.text.replaceAll(RegExp(r'\s'), ''),
                  'phoneType': phoneType.value,
                  'lang': lang.value,
                  if (riderPhoto.value != null) 'riderPhotoKey': riderPhoto.value,
                  'pickup': {'name': where, 'address': where, if (here['lat'] != null && here['lng'] != null) ...{'lat': here['lat'], 'lng': here['lng']}},
                  if (!addressHeldByCleer && dropoff.text.trim().isNotEmpty) 'dropoff': {'name': dropoff.text.trim(), 'address': dropoff.text.trim(), if (dropLandmark.text.trim().isNotEmpty) 'landmark': dropLandmark.text.trim()},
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

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return parts.take(2).map((w) => w.characters.first.toUpperCase()).join();
}

/// +2348035551234 as 0803 555 1234.
String _localPhone(String e164) {
  final d = e164.replaceAll(RegExp(r'\D'), '');
  final l = d.startsWith('234') ? '0${d.substring(3)}' : d;
  return l.length == 11 ? '${l.substring(0, 4)} ${l.substring(4, 7)} ${l.substring(7)}' : e164;
}

/// One card of the rider form: a title, its fields, and at most one helper line under them.
class _RiderCard extends StatelessWidget {
  const _RiderCard({required this.title, this.helper, this.trailing, required this.children});
  final String title;
  final String? helper;
  final Widget? trailing;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(title, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
            if (trailing != null) trailing!,
          ]),
          for (final c in children) ...[const Gap(10), c],
          if (helper != null) ...[const Gap(8), Text(helper!, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4))],
        ]),
      );
}

/// A quiet "show more" row inside a card, with what it opens under it.
class _RiderMore extends StatelessWidget {
  const _RiderMore({required this.label, required this.open, required this.onTap, required this.children});
  final String label;
  final bool open;
  final VoidCallback onTap;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            key: const ValueKey('riderMessagePreview'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(child: Text(label, style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.brandDeep))),
                PhosphorIcon(open ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown, size: 14, color: AppColors.brandDeep),
              ]),
            ),
          ),
        ),
        if (open) for (final c in children) ...[const Gap(8), c],
      ]);
}

/// A saved rider (initials) or "Add a new rider" (icon), with a radio mark.
class _RiderChoice extends StatelessWidget {
  const _RiderChoice({this.initials, this.icon, required this.title, required this.subtitle, required this.selected, required this.onTap});
  final String? initials;
  final IconData? icon;
  final String title, subtitle;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? AppColors.brandTint : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? AppColors.brandDeep : AppColors.border, width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(children: [
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(color: icon != null ? AppColors.brandTint : AppColors.successLight, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: icon != null
                      ? PhosphorIcon(icon!, size: 17, color: AppColors.secondary)
                      : Text(initials ?? '', style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.success)),
                ),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 11, color: AppColors.grey600)),
                  ]),
                ),
                PhosphorIcon(selected ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 20, color: AppColors.secondary),
              ]),
            ),
          ),
        ),
      );
}

/// A square choice tile: the rider's phone type, or a fee amount.
class _RiderPhoneTile extends StatelessWidget {
  const _RiderPhoneTile({this.icon, required this.label, required this.selected, required this.onTap, this.compact = false});
  final IconData? icon;
  final String label;
  final bool selected, compact;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? AppColors.brandTint : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? AppColors.brandDeep : AppColors.outline, width: selected ? 1.5 : 1)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: compact ? 11 : 10),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[PhosphorIcon(icon!, size: 20, color: AppColors.secondary), const Gap(5)],
                Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.secondary)),
              ]),
            ),
          ),
        ),
      );
}

/// A soft row that turns on or off, like "I'm at the pickup place now".
class _RiderToggleRow extends StatelessWidget {
  const _RiderToggleRow({required this.icon, required this.text, required this.on, required this.onTap});
  final IconData icon;
  final String text;
  final bool on;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        toggled: on,
        child: Material(
          color: on ? AppColors.successLight : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(children: [
                PhosphorIcon(icon, size: 18, color: on ? AppColors.green700 : AppColors.brandDeep),
                const Gap(8),
                Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: on ? AppColors.success : AppColors.brandDeep))),
              ]),
            ),
          ),
        ),
      );
}

/// The pickup address for a rider already sent, with an optional map pin from where the seller is now.
/// Returns the place to send, or null if the seller closed it.
Future<Map<String, dynamic>?> askRiderPickup(BuildContext context, String? current) {
  final ctl = TextEditingController(text: current ?? '');
  var here = false;
  return showDialog<Map<String, dynamic>>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
    title: Text(tr.riderPickupAddress),
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: ctl, autofocus: true, maxLines: 2, minLines: 1, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(helperText: tr.riderPickupHelp, helperMaxLines: 3)),
      const Gap(10),
      _RiderToggleRow(icon: here ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.navigationArrow, text: tr.riderPickupHere, on: here, onTap: () => set(() => here = !here)),
    ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.close)),
      FilledButton(onPressed: () async {
        final where = ctl.text.trim();
        if (where.length < 5) return;
        final pos = here ? await currentPosition() : const <String, dynamic>{};
        if (c.mounted) Navigator.pop(c, {'name': where, 'address': where, if (pos['lat'] != null && pos['lng'] != null) ...{'lat': pos['lat'], 'lng': pos['lng']}});
      }, child: Text(tr.save)),
    ],
  )));
}

/// Shown when the rider couldn't be texted, or when the requester asks to share the link again.
/// Works the same on web: copy the link and send it by any messenger.
/// A WhatsApp chat with the rider, opened from the sender's own WhatsApp with the delivery link already typed.
/// Null when there is no usable phone number.
Uri? riderWhatsAppUri(String? riderPhone, String link, {String? ref}) {
  final digits = (riderPhone ?? '').replaceAll(RegExp(r'[^0-9+]'), '');
  final number = digits.startsWith('+') ? digits.substring(1) : digits.startsWith('0') ? '234${digits.substring(1)}' : digits;
  if (!RegExp(r'^[1-9][0-9]{9,14}$').hasMatch(number)) return null;
  return Uri.https('wa.me', '/$number', {'text': tr.riderWhatsAppMessage(ref ?? '', link).replaceAll('  ', ' ')});
}

/// The rider's link, with a one-tap way to send it on WhatsApp. [whatsappSent] is true when Cleer already sent it there.
Future<void> showRiderLinkDialog(BuildContext context, String link, {required bool smsFailed, String? riderPhone, String? riderRef, bool sentBySms = false, bool whatsappSent = false}) {
  final whatsapp = riderWhatsAppUri(riderPhone, link, ref: riderRef);
  return showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr.riderLinkTitle),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(smsFailed ? tr.riderLinkSmsFailed : whatsappSent ? tr.riderWhatsAppSent : sentBySms ? tr.riderLinkSentAlso : tr.riderLinkShareHint),
          const Gap(12),
          SelectableText(link, style: c.typo.bodySmall),
          if (whatsapp != null) ...[
            const Gap(14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('rider-whatsapp'),
                icon: const Icon(Icons.chat_outlined, size: 18),
                onPressed: () => launchUrl(whatsapp, mode: LaunchMode.externalApplication),
                label: Text(tr.riderSendWhatsApp),
              ),
            ),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.close)),
          OutlinedButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (c.mounted) { Navigator.pop(c); ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr.linkCopied))); }
            },
            child: Text(tr.copyLink),
          ),
        ],
      ),
    );
}

class MeetupSheet extends HookConsumerWidget {
  MeetupSheet({super.key, required this.onSet, this.sellerName, this.initial, this.search});
  /// Returns null on success, or a message to show in the sheet (which then stays open).
  final Future<String?> Function(Map<String, dynamic>) onSet;
  final String? sellerName;
  /// The current meetup when the buyer is changing the place or time.
  final Shipment? initial;
  /// Place search; by default Cleer's server (Stadia Maps, Nigeria only). Tests pass their own.
  final Future<List<Map<String, dynamic>>> Function(String q)? search;
  static final kinds = [
    ('MALL', tr.shoppingMall, PhosphorIconsBold.storefront),
    ('BANK', tr.bankBranch, PhosphorIconsBold.bank),
    ('POLICE', tr.policeStation, PhosphorIconsBold.shieldCheck),
    ('FUEL', tr.fuelStation, PhosphorIconsBold.gasPump),
  ];
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = useState(initial?.meetupPlace?.kind ?? 'MALL');
    final name = useTextEditingController(text: initial?.meetupPlace?.name);
    // Where the meeting point is on the map: from a search result, a dropped pin, or "I'm there now".
    final start = initial?.meetupPlace;
    final point = useState<Map<String, dynamic>>(start?.lat != null && start?.lng != null ? {'lat': start!.lat, 'lng': start.lng, if (start.address != null) 'address': start.address} : {});
    final results = useState<List<Map<String, dynamic>>>(const []);
    final searched = useState<String?>(null); // the words the results are for; null while nothing was searched
    final chosenName = useRef<String?>(start?.name);
    final at = useState<DateTime?>(initial?.meetupAt?.toLocal());
    final wait = useState(initial?.meetupWaitMinutes ?? 30);
    final flexible = useState(initial?.meetupFlexible ?? true);
    final gps = useState<Map<String, dynamic>>({});
    final busy = useState(false);
    final note = useState<String?>(null);
    final error = useState<String?>(null);
    useListenable(name);
    // Search as the buyer types, once they pause. Choosing a result fills the name, so that text is not searched again.
    useEffect(() {
      final q = name.text.trim();
      if (q.length < 3 || q == chosenName.value) { results.value = const []; searched.value = null; return null; }
      var live = true;
      final timer = Timer(const Duration(milliseconds: 450), () async {
        List<Map<String, dynamic>> found;
        try {
          found = await (search ?? (String text) async {
            final r = await ref.read(deliveryRepositoryProvider).action('places', 'searchPlaces', {'q': text, if (point.value['lat'] != null) 'near': {'lat': point.value['lat'], 'lng': point.value['lng']}});
            return ((r.getOrNull()?['places'] as List?) ?? const []).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
          })(q);
        } catch (_) { found = const []; }
        if (!live || !context.mounted) return;
        results.value = found;
        searched.value = q;
      });
      return () { live = false; timer.cancel(); };
    }, [name.text]);
    final missing = name.text.trim().isEmpty ? tr.meetupNeedsPlace : at.value == null ? tr.meetupNeedsTime : null;
    final dark = at.value != null && (at.value!.hour < 7 || at.value!.hour >= 19);
    final other = (sellerName ?? '').trim().isEmpty ? tr.theSeller : sellerName!.trim();
    return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.shipWhereWillYouMeet, style: context.typo.titleLarge),
      const Gap(6),
      Text(tr.busyPublicWithCctvDaytimeIs, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(12),
      KitChips(children: [for (final k in kinds) DlvChip(label: k.$2, icon: k.$3, selected: kind.value == k.$1, onTap: () => kind.value = k.$1)]),
      const Gap(12),
      TextField(key: const ValueKey('meetupPlaceField'), controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.placeName, hintText: tr.meetupSearchHint, prefixIcon: const Icon(Icons.search))),
      for (final r in results.value)
        ListTile(
          key: ValueKey('meetupPlaceResult:${r['name']}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: PhosphorIcon(PhosphorIconsBold.mapPin, size: 18),
          title: Text('${r['name']}'),
          subtitle: r['address'] == null ? null : Text('${r['address']}', maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () {
            chosenName.value = '${r['name']}';
            name.text = '${r['name']}';
            point.value = {'lat': r['lat'], 'lng': r['lng'], if (r['address'] != null) 'address': r['address']};
            results.value = const [];
            note.value = null;
          },
        ),
      if (searched.value != null && searched.value == name.text.trim() && results.value.isEmpty && point.value.isEmpty)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr.meetupNoPlacesFound, style: context.typo.bodySmall.copyWith(color: context.color.grey800))),
      if (point.value.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            PhosphorIcon(PhosphorIconsFill.mapPin, size: 16, color: context.color.primary),
            const Gap(6),
            Expanded(child: Text(point.value['address'] != null ? '${point.value['address']}' : tr.meetupPinned, key: const ValueKey('meetupPinnedLine'), style: context.typo.bodySmall)),
            TextButton(onPressed: () { point.value = {}; gps.value = {}; }, child: Text(tr.remove)),
          ]),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('meetupDropPin'),
          onPressed: () async {
            final at = point.value['lat'] != null ? LatLng((point.value['lat'] as num).toDouble(), (point.value['lng'] as num).toDouble()) : null;
            try {
              await meetup_map.loadLibrary();
            } catch (_) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.pageDidNotLoad)));
              return;
            }
            if (!context.mounted) return;
            final picked = await meetup_map.showMeetupPinMap(context, start: at);
            if (picked == null) return;
            point.value = {'lat': picked.latitude, 'lng': picked.longitude};
            note.value = null;
          },
          icon: PhosphorIcon(PhosphorIconsBold.mapPin, size: 18),
          label: Text(tr.meetupDropPin),
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () async {
            // Your position only becomes the meeting point if you are standing there now: set from home, it would
            // refuse both people's check-in at the real place.
            final there = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
              title: Text(tr.atMeetupPlaceQ), content: Text(tr.atMeetupPlaceBody),
              actions: [TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr.no)), TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(tr.yesImThere))],
            ));
            if (there != true) { note.value = tr.typePlaceInstead; return; }
            final p = await currentPosition();
            gps.value = p;
            if (p.isNotEmpty) point.value = {'lat': p['lat'], 'lng': p['lng']};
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
      KitChips(children: [for (final m in [15, 30, 60]) DlvChip(label: tr.shipMinutes(m), selected: wait.value == m, onTap: () => wait.value = m)]),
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
                  'place': {'name': name.text.trim(), 'kind': kind.value, ...point.value},
                  'at': at.value!.toUtc().toIso8601String(),
                  'waitMinutes': wait.value,
                  'flexible': flexible.value,
                  if (point.value['lat'] != null) 'pinnedVenue': true,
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
  const OverseasTrackingDialog({super.key, required this.onSave});
  final Future<void> Function(Map<String, dynamic>) onSave;

  @override
  Widget build(BuildContext context) {
    final carrier = useState('DHL');
    final country = useState<({String iso, String name})?>(null);
    final number = useTextEditingController();
    useListenable(number);
    final busy = useState(false);
    final error = useState<String?>(null);
    final trackingNumber = number.text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final valid = country.value != null && RegExp(r'^[A-Z0-9]{8,30}$').hasMatch(trackingNumber);
    return PopScope(
      canPop: !busy.value,
      child: AlertDialog(
        scrollable: true,
        title: Text(tr.addOverseasTracking),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr.overseasTrackingHelp),
            const Gap(16),
            DropdownButtonFormField<String>(
              initialValue: carrier.value,
              decoration: InputDecoration(labelText: tr.courier),
              items: [
                DropdownMenuItem(value: 'DHL', child: Text(tr.dhl)),
                DropdownMenuItem(value: 'UPS', child: Text(tr.ups)),
                DropdownMenuItem(value: 'FedEx', child: Text(tr.fedex)),
              ],
              onChanged: busy.value ? null : (value) => carrier.value = value!,
            ),
            OutlinedButton(
              onPressed: busy.value ? null : () async {
                final picked = await showCountryPicker(context, selectedIso: country.value?.iso, title: tr.pickCountryTitle);
                if (picked != null && context.mounted) {
                  country.value = (iso: picked.iso, name: picked.name);
                }
              },
              child: Text(country.value?.name ?? tr.overseasTrackingCountry),
            ),
            TextField(
              controller: number,
              enabled: !busy.value,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: tr.overseasTrackingNumber),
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
                  'carrier': carrier.value,
                  'destinationCountry': country.value!.iso,
                  'trackingNumber': trackingNumber,
                });
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) error.value = failureText(e);
              } finally {
                if (context.mounted) busy.value = false;
              }
            },
            child: busy.value ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(tr.save),
          ),
        ],
      ),
    );
  }
}

/// In a browser the photo picker must not be asked to shrink the picture. On iPhone browsers its shrunken copy is
/// handed back as a temporary link that is already gone when the app reads it ("Could not load Blob from its URL"),
/// so no photo could be attached. Phone apps still shrink before upload.
double? get webSafeMaxWidth => kIsWeb ? null : 1600;
int? get webSafeQuality => kIsWeb ? null : 80;

/// In a browser, reads a picked photo into memory straight away, while the browser's temporary link to it still works.
Future<XFile> heldInMemory(XFile file) async {
  if (!kIsWeb) return file;
  final bytes = await file.readAsBytes();
  return XFile.fromData(bytes, name: file.name, mimeType: file.mimeType ?? 'image/jpeg', length: bytes.length);
}

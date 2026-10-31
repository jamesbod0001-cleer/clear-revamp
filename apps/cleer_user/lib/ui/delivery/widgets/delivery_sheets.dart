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
import 'package:phosphor_flutter/phosphor_flutter.dart';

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
Future<List<String>?> pickAndUploadPhotos(BuildContext context, WidgetRef ref, {required String scope, int max = 4}) async {
  final picker = ImagePicker();
  final source = await showModalBottomSheet<ImageSource>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take photo'), onTap: () => Navigator.pop(c, ImageSource.camera)),
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
      ])));
  if (source == null) return null;
  final files = source == ImageSource.camera
      ? [if (await picker.pickImage(source: source, maxWidth: 1600, imageQuality: 80) case final f?) f]
      : (await picker.pickMultiImage(maxWidth: 1600, imageQuality: 80, limit: max));
  if (files.isEmpty) return null;
  final keys = <String>[];
  for (final f in files) { keys.add(await ref.uploadProof(f, folder: 'deliveries', scope: scope)); }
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
      Text('Buyer’s handover code', style: context.typo.titleLarge),
      const Gap(6),
      Text('Ask the buyer for the 6-digit code from their Cleer app or SMS — only after they’ve checked the item.', style: context.typo.bodySmall),
      const Gap(16),
      TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, maxLength: 6, inputFormatters: [FilteringTextInputFormatter.digitsOnly], textAlign: TextAlign.center, style: context.typo.headlineMedium.copyWith(letterSpacing: 8), decoration: const InputDecoration(counterText: '')),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: c.text.length == 6 && !busy.value ? () async { busy.value = true; await onSubmit(c.text); if (context.mounted) Navigator.pop(context); } : null,
        child: const Text('Confirm delivery'),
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
      Text('Release funds to the seller?', style: context.typo.titleLarge),
      const Gap(6),
      Text('This can’t be undone. Only confirm after you’ve opened and checked the item.', style: context.typo.bodySmall),
      const Gap(12),
      CheckboxListTile(contentPadding: EdgeInsets.zero, value: checked.value, onChanged: (v) => checked.value = v ?? false, controlAffinity: ListTileControlAffinity.leading, title: const Text('I’ve checked the item and it’s as described')),
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'received'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(keys.value.isEmpty ? 'Add a photo (optional)' : '${keys.value.length} photo(s) added')),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: checked.value && !busy.value ? () async { busy.value = true; await onConfirm(keys.value); if (context.mounted) Navigator.pop(context); } : null, child: const Text('Yes, release funds'))),
      const Gap(12),
    ]);
  }
}

class ReportDeliveryIssueSheet extends HookConsumerWidget {
  const ReportDeliveryIssueSheet({super.key, required this.onSubmit});
  final Future<void> Function(String note, List<String> keys) onSubmit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reason = useState<String?>(null);
    final note = useTextEditingController();
    final keys = useState<List<String>>([]);
    final busy = useState(false);
    const reasons = ['Not delivered', 'Wrong item', 'Damaged', 'Missing parts', 'Package tampered', 'Other'];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Report a problem', style: context.typo.titleLarge),
      const Gap(6),
      Text('Funds stay in escrow and auto-release is paused until Cleer reviews the proof.', style: context.typo.bodySmall),
      const Gap(12),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final r in reasons) ChoiceChip(label: Text(r), selected: reason.value == r, onSelected: (_) => reason.value = r)]),
      const Gap(12),
      TextField(controller: note, maxLines: 3, decoration: const InputDecoration(hintText: 'What happened?')),
      const Gap(8),
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'issue'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(keys.value.isEmpty ? 'Add photos' : '${keys.value.length} photo(s) added')),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: reason.value != null && !busy.value ? () async { busy.value = true; await onSubmit('${reason.value}${note.text.isNotEmpty ? ': ${note.text}' : ''}', keys.value); if (context.mounted) Navigator.pop(context); } : null, child: const Text('Report'))),
      const Gap(12),
    ]);
  }
}

class MeetupChecklistSheet extends HookConsumerWidget {
  const MeetupChecklistSheet({super.key, required this.onDone});
  final Future<void> Function(List<String> items, List<String> keys) onDone;
  static const items = ['Item matches the photos', 'Powered on / works', 'Serial / IMEI matches', 'Accessories included', 'No damage'];
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = useState(<String>{});
    final keys = useState<List<String>>([]);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Check before you pay out', style: context.typo.titleLarge),
      for (final i in items) CheckboxListTile(contentPadding: EdgeInsets.zero, value: on.value.contains(i), controlAffinity: ListTileControlAffinity.leading, title: Text(i),
          onChanged: (v) { final n = {...on.value}; v == true ? n.add(i) : n.remove(i); on.value = n; }),
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'meetup'); if (k != null) keys.value = [...keys.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(keys.value.isEmpty ? 'Photo of the item' : '${keys.value.length} photo(s) added')),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: on.value.isEmpty ? null : () async { await onDone(on.value.toList(), keys.value); if (context.mounted) Navigator.pop(context); }, child: const Text('Save checklist'))),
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
    final quotes = useState<List<CourierQuote>?>(null);
    final sel = useState<CourierQuote?>(null);
    final busy = useState(false);
    final err = useState<String?>(null);
    useListenable(pickup); useListenable(dropoff);

    Map<String, dynamic> addr(TextEditingController c, [String? phone]) => {'name': c.text, 'address': c.text, if (phone != null && phone.isNotEmpty) 'phone': phone};
    Future<void> getQuotes() async {
      busy.value = true; err.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'quotes', {'pickup': addr(pickup), 'dropoff': addr(dropoff, buyerPhone.text), 'weightKg': weight.value});
      busy.value = false;
      r.fold((m) { quotes.value = ((m['quotes'] as List?) ?? []).map((q) => CourierQuote.fromJson(Map<String, dynamic>.from(q))).toList(); if (quotes.value!.isEmpty) err.value = 'No courier covers this route right now. Try a rider or bus.'; }, (f) => err.value = failureText(f));
    }

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Book a courier', style: context.typo.titleLarge),
      const Gap(12),
      TextField(controller: pickup, decoration: const InputDecoration(labelText: 'Pickup address')),
      const Gap(8),
      TextField(controller: dropoff, decoration: const InputDecoration(labelText: 'Buyer’s delivery address')),
      const Gap(8),
      TextField(controller: buyerPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Buyer’s phone for the courier (optional)')),
      const Gap(8),
      Row(children: [const Text('Weight'), Expanded(child: Slider(value: weight.value, min: 0.5, max: 20, divisions: 39, label: '${weight.value} kg', onChanged: (v) => weight.value = v)), Text('${weight.value} kg')]),
      if (quotes.value != null) for (final q in quotes.value!)
        RadioListTile<CourierQuote>(contentPadding: EdgeInsets.zero, value: q, groupValue: sel.value, onChanged: (v) => sel.value = v, title: Text('${q.provider} · ${q.serviceName}'), subtitle: q.etaHours != null ? Text('About ${q.etaHours!.round()}h') : null, secondary: Text(naira(q.price), style: context.typo.titleSmall)),
      if (err.value != null) Text(err.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error)),
      const Gap(12),
      SizedBox(width: double.infinity, child: sel.value == null
          ? FilledButton(onPressed: pickup.text.isNotEmpty && dropoff.text.isNotEmpty && !busy.value ? getQuotes : null, child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Get prices'))
          : FilledButton(onPressed: busy.value ? null : () async { busy.value = true; await onBook({'provider': sel.value!.provider, 'quoteId': sel.value!.quoteId, 'price': sel.value!.price, 'pickup': addr(pickup), 'dropoff': addr(dropoff, buyerPhone.text)}); if (context.mounted) Navigator.pop(context); }, child: Text('Book for ${naira(sel.value!.price)}'))),
      const Gap(12),
    ]);
  }
}

class AssignRiderSheet extends HookWidget {
  const AssignRiderSheet({super.key, required this.onAssign});
  final Future<void> Function(Map<String, dynamic>) onAssign;
  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController();
    final phone = useTextEditingController();
    final dropoff = useTextEditingController();
    final busy = useState(false);
    useListenable(name); useListenable(phone);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Your rider', style: context.typo.titleLarge),
      const Gap(6),
      Text('Works on any phone. We SMS the rider a short ref; they update us by USSD, SMS or a missed-call menu. The buyer gives them a code at handover.', style: context.typo.bodySmall),
      const Gap(12),
      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Rider’s name')),
      const Gap(8),
      TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Rider’s phone', prefixText: '+234 ')),
      const Gap(8),
      TextField(controller: dropoff, decoration: const InputDecoration(labelText: 'Delivery address (optional)')),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: name.text.trim().isNotEmpty && phone.text.replaceAll(RegExp(r'\D'), '').length >= 10 && !busy.value
            ? () async { busy.value = true; await onAssign({'name': name.text.trim(), 'phone': phone.text.replaceAll(RegExp(r'\s'), ''), if (dropoff.text.isNotEmpty) 'dropoff': {'name': dropoff.text, 'address': dropoff.text}}); if (context.mounted) Navigator.pop(context); }
            : null,
        child: const Text('Send rider instructions'),
      )),
      const Gap(12),
    ]);
  }
}

class MeetupSheet extends HookWidget {
  const MeetupSheet({super.key, required this.onSet});
  final Future<void> Function(Map<String, dynamic>) onSet;
  static const kinds = [('MALL', 'Shopping mall'), ('BANK', 'Bank branch'), ('POLICE', 'Police station'), ('FUEL', 'Fuel station')];
  @override
  Widget build(BuildContext context) {
    final kind = useState('MALL');
    final name = useTextEditingController();
    final at = useState<DateTime?>(null);
    final gps = useState<Map<String, dynamic>>({});
    final busy = useState(false);
    useListenable(name);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Meet somewhere safe', style: context.typo.titleLarge),
      const Gap(6),
      Text('Busy, public, with CCTV. Daytime is best. Never go to a private home.', style: context.typo.bodySmall),
      const Gap(12),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final k in kinds) ChoiceChip(label: Text(k.$2), selected: kind.value == k.$1, onSelected: (_) => kind.value = k.$1)]),
      const Gap(12),
      TextField(controller: name, decoration: const InputDecoration(labelText: 'Place name', hintText: 'e.g. Ikeja City Mall, main entrance')),
      TextButton.icon(onPressed: () async => gps.value = await currentPosition(), icon: const Icon(Icons.my_location), label: Text(gps.value.isEmpty ? 'Use my current location' : 'Location added')),
      OutlinedButton.icon(
        onPressed: () async {
          final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 30)), initialDate: DateTime.now());
          if (d == null || !context.mounted) return;
          final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 12, minute: 0));
          if (t != null) at.value = DateTime(d.year, d.month, d.day, t.hour, t.minute);
        },
        icon: const Icon(Icons.schedule),
        label: Text(at.value == null ? 'Pick date & time' : DateFormat('EEE d MMM, h:mm a').format(at.value!)),
      ),
      if (at.value != null && (at.value!.hour < 8 || at.value!.hour >= 18)) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Tip: meet in daylight (8am–6pm).', style: context.typo.bodySmall.copyWith(color: context.color.secondary))),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: name.text.trim().isNotEmpty && at.value != null && !busy.value
            ? () async { busy.value = true; await onSet({'place': {'name': name.text.trim(), 'kind': kind.value, ...gps.value}, 'at': at.value!.toUtc().toIso8601String()}); if (context.mounted) Navigator.pop(context); }
            : null,
        child: const Text('Send to buyer'),
      )),
      const Gap(12),
    ]);
  }
}

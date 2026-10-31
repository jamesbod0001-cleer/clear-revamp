import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Route: BusShipmentRoute (/agreements/details/:id/delivery/bus). Seller only.
/// Required: bus company, destination park, waybill number + photo, ≥1 sealed-package photo.
/// Packing video: optional best practice — strongest proof against late "not what I ordered" claims.
class BusShipmentScreen extends HookConsumerWidget {
  const BusShipmentScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final company = useTextEditingController();
    final origin = useTextEditingController();
    final dest = useTextEditingController();
    final waybill = useTextEditingController();
    final waybillKey = useState<String?>(null);
    final packKeys = useState<List<String>>([]);
    final videoKey = useState<String?>(null);
    final uploading = useState<String?>(null);
    final busy = useState(false);
    final err = useState<String?>(null);
    for (final c in [company, dest, waybill]) { useListenable(c); }

    Future<void> withUpload(String what, Future<void> Function() f) async {
      uploading.value = what;
      try { await f(); } catch (e) { err.value = failureText(e); } finally { uploading.value = null; }
    }

    final ready = company.text.isNotEmpty && dest.text.isNotEmpty && waybill.text.isNotEmpty && waybillKey.value != null && packKeys.value.isNotEmpty;

    Future<void> submit() async {
      busy.value = true; err.value = null;
      try {
        await ref.read(agreementDeliveryProvider(agreementId).notifier).run('registerBus', {
          'busCompany': company.text.trim(), 'originPark': origin.text.trim(), 'destinationPark': dest.text.trim(), 'waybillNumber': waybill.text.trim(),
          'waybillPhotoKey': waybillKey.value, 'packingPhotoKeys': packKeys.value, if (videoKey.value != null) 'packingVideoKey': videoKey.value, ...await currentPosition(),
        });
        if (context.mounted) Navigator.of(context).pop();
      } catch (e) {
        err.value = failureText(e);
      } finally {
        busy.value = false;
      }
    }

    Widget proofTile({required IconData icon, required String title, required String sub, required bool done, required VoidCallback onTap, String? tag}) => Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: done ? context.color.primary : context.color.outline)),
          child: ListTile(
            leading: PhosphorIcon(done ? PhosphorIcons.checkCircle(PhosphorIconsStyle.fill) : icon, color: done ? context.color.primary : context.color.secondary),
            title: Row(children: [Flexible(child: Text(title)), if (tag != null) ...[const Gap(6), Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: context.color.grayComponent, borderRadius: BorderRadius.circular(6)), child: Text(tag, style: context.typo.labelSmall))]]),
            subtitle: Text(sub),
            trailing: uploading.value == title ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right),
            onTap: uploading.value != null ? null : onTap,
          ),
        );

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(title: const Text('Send by bus'), backgroundColor: const Color(0xFFF6F7F9)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        TextField(controller: company, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Bus company', hintText: 'e.g. GUO, ABC, Peace Mass')),
        const Gap(8),
        TextField(controller: origin, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'From park (optional)')),
        const Gap(8),
        TextField(controller: dest, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Destination park')),
        const Gap(8),
        TextField(controller: waybill, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Waybill number')),
        const Gap(16),
        Text('Proof', style: context.typo.titleMedium),
        const Gap(8),
        proofTile(icon: PhosphorIcons.package(PhosphorIconsStyle.duotone), title: 'Sealed package photos', sub: packKeys.value.isEmpty ? 'Required · show the item, then the sealed box' : '${packKeys.value.length} added', done: packKeys.value.isNotEmpty,
            onTap: () => withUpload('Sealed package photos', () async { final k = await pickAndUploadPhotos(context, ref, scope: 'packing'); if (k != null) packKeys.value = [...packKeys.value, ...k]; })),
        proofTile(icon: PhosphorIcons.receipt(PhosphorIconsStyle.duotone), title: 'Waybill photo', sub: 'Required · the ticket the park gave you', done: waybillKey.value != null,
            onTap: () => withUpload('Waybill photo', () async { final k = await pickAndUploadPhotos(context, ref, scope: 'waybill', max: 1); if (k != null && k.isNotEmpty) waybillKey.value = k.first; })),
        proofTile(icon: PhosphorIcons.videoCamera(PhosphorIconsStyle.duotone), title: 'Packing video', tag: 'RECOMMENDED', sub: 'One take: show the item working, pack and seal it. Protects you if the buyer claims late.', done: videoKey.value != null,
            onTap: () => withUpload('Packing video', () async {
              final v = await ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: const Duration(minutes: 2));
              if (v != null) videoKey.value = await ref.uploadProof(v, folder: 'deliveries', scope: 'packing-video');
            })),
        if (err.value != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err.value!, style: context.typo.bodySmall.copyWith(color: Theme.of(context).colorScheme.error))),
        const Gap(16),
        FilledButton(onPressed: ready && !busy.value ? submit : null, child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Mark as sent')),
        const Gap(8),
        Text('The buyer confirms at the park after checking the package. If they don’t respond, Cleer reviews your photos and waybill before releasing.', style: context.typo.bodySmall.copyWith(color: context.color.grey800), textAlign: TextAlign.center),
      ]),
    );
  }
}

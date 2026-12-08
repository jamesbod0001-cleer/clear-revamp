import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/utils/photo_mark.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show heldInMemory, webSafeMaxWidth, webSafeQuality;
import 'package:cleer/ui/delivery/widgets/pick_photos_stub.dart' if (dart.library.js_interop) 'package:cleer/ui/delivery/widgets/pick_photos_web.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// Up to three product photos, uploaded to the seller's shop folder (buyers can open it signed out), each with its mark.
Future<List<({String key, String mark})>?> pickProductPhotos(BuildContext context, WidgetRef ref, {int max = 3}) async {
  final files = kIsWeb
      ? (await pickPhotosInBrowser(camera: false, max: max) ?? const <XFile>[])
      : await ImagePicker().pickMultiImage(maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality, limit: max);
  if (files.isEmpty) return null;
  final out = <({String key, String mark})>[];
  for (final f in files.take(max)) {
    final held = await heldInMemory(f);
    final mark = photoMark(await held.readAsBytes());
    if (mark == null) continue;
    final key = ref.read(guestModeProvider) ? '' : await ref.uploadProof(held, folder: 'storefronts', scope: 'listing');
    out.add((key: key, mark: mark));
  }
  return out;
}

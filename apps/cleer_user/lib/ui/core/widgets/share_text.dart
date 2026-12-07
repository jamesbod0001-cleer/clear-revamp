import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shares words (a link, a message) through the phone's or browser's share sheet.
///
/// A browser without a share sheet would otherwise open an email draft, so on the web the words are copied
/// instead and the person is told. Returns false when the words were copied rather than shared.
Future<bool> shareText(BuildContext context, String text, {Rect? origin, String? subject}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final result = await SharePlus.instance.share(ShareParams(
      text: text,
      subject: subject,
      sharePositionOrigin: origin,
      // No email draft: copying is the plain fallback that works everywhere.
      mailToFallbackEnabled: !kIsWeb,
    ));
    // The browser share sheet reports "unavailable" even when it worked, so only a dismissal is told apart.
    return result.status != ShareResultStatus.dismissed;
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr.shareCopiedInstead)));
    return false;
  }
}

/// For a button that says WhatsApp. On a phone the share sheet opens (it reaches WhatsApp chats and status); in a
/// browser WhatsApp opens with the words filled in. Where nothing can open it, the words are copied.
Future<void> shareOnWhatsApp(BuildContext context, String text) async {
  if (!kIsWeb) {
    await shareText(context, text);
    return;
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    if (await launchUrl(Uri.https('wa.me', '/', {'text': text}), mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // Nothing here can open the link.
  }
  await Clipboard.setData(ClipboardData(text: text));
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr.shareCopiedInstead)));
}

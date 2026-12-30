import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// In a browser the app prints a PDF itself rather than through the printing package.
const bool printsInBrowser = true;

const _frameId = 'cleer-print-frame';

/// Prints a PDF from a browser, with no inline script.
///
/// The printing package's web printing adds an inline `<script>` that defines the function calling print(). The
/// app's Content Security Policy (scripts/web-csp.mjs) rightly refuses inline script, so the package fell back to
/// opening or downloading the file. Here the PDF goes into a hidden frame from a blob: address (frame-src allows
/// blob:) and print() is called on that frame straight from Dart: the browser's own print window opens.
///
/// Phone and tablet browsers can't print a frame, so there the PDF opens in a new tab in the browser's own viewer,
/// which has Print and Share. If printing the frame fails, the PDF opens the same way, so the person still has it.
///
/// [userAgent] and [printFrame] are for tests.
Future<void> printInBrowser(Uint8List bytes, {String? userAgent, void Function(web.Window frame)? printFrame}) async {
  final doc = web.window.document;
  final ua = userAgent ?? web.window.navigator.userAgent;
  final url = web.URL.createObjectURL(web.Blob(<web.BlobPart>[bytes.toJS].toJS, web.BlobPropertyBag(type: 'application/pdf')));
  if (ua.contains('Mobile')) return _openInTab(url);

  // One frame at a time. The last one stays until the next print: removing it while the print window is open
  // would cancel printing in some browsers.
  final old = doc.getElementById(_frameId);
  final oldUrl = old?.getAttribute('src');
  if (oldUrl != null && oldUrl.startsWith('blob:')) web.URL.revokeObjectURL(oldUrl);
  old?.remove();

  final frame = web.HTMLIFrameElement()
    ..id = _frameId
    ..title = 'Print';
  // Firefox prints only a frame that is on the page, so there it is see-through rather than hidden.
  frame.style.cssText = ua.contains('Firefox')
      ? 'width: 1px; height: 100px; position: fixed; left: 0; top: 0; opacity: 0; border: 0; margin: 0; padding: 0'
      : 'visibility: hidden; width: 0; height: 0; position: absolute; border: 0';
  final loaded = frame.onLoad.first;
  frame.src = url;
  doc.body!.append(frame);
  try {
    await loaded.timeout(const Duration(seconds: 30));
    // Safari draws the PDF a moment after the frame says it has loaded.
    if (ua.contains('Safari') && !ua.contains('Chrome')) await Future<void>.delayed(const Duration(milliseconds: 500));
    final window = frame.contentWindow!;
    (printFrame ?? _print)(window);
  } catch (_) {
    _openInTab(url);
  }
}

void _print(web.Window frame) {
  frame.focus();
  frame.print();
}

void _openInTab(String url) {
  final link = web.HTMLAnchorElement()
    ..href = url
    ..target = '_blank'
    ..rel = 'noopener';
  web.window.document.body?.append(link);
  link.click();
  link.remove();
}

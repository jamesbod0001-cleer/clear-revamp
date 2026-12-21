import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Saves [text] as a file named [name] through the browser's own download. True when the download was started.
bool saveTextFile(String name, String text, String mime) {
  try {
    final blob = web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: mime));
    final url = web.URL.createObjectURL(blob);
    final a = web.HTMLAnchorElement()..href = url..download = name;
    web.document.body?.append(a);
    a.click();
    a.remove();
    web.URL.revokeObjectURL(url);
    return true;
  } catch (_) {
    return false;
  }
}

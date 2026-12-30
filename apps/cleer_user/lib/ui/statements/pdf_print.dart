import 'dart:typed_data';

import 'package:printing/printing.dart';

import 'pdf_print_stub.dart' if (dart.library.js_interop) 'pdf_print_web.dart' as browser;

/// Opens the print window for a PDF. Phones use the system print dialog (printing package). Browsers use the app's
/// own frame printing, because the package's web printing needs an inline script the app's security rules refuse
/// (see pdf_print_web.dart).
Future<void> printPdf(Uint8List bytes, {required String name}) async {
  if (browser.printsInBrowser) return browser.printInBrowser(bytes);
  await Printing.layoutPdf(name: name, onLayout: (_) async => bytes);
}

import 'dart:typed_data';

/// Phone apps show a PDF in the in-app viewer; the browser tab is never used there.
const bool pdfOpensInBrowserTab = false;

class PdfTab {
  static PdfTab open(String waitText) => PdfTab();
  bool get opened => false;
  void show(Uint8List bytes) {}
  void close() {}
}

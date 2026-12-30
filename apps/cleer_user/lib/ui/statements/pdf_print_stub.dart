import 'dart:typed_data';

/// Phone apps print through the printing package (the system print dialog); the browser path is never used there.
const bool printsInBrowser = false;

Future<void> printInBrowser(Uint8List bytes) async => throw UnsupportedError('Only in a browser');

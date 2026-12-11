import 'dart:typed_data';

import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

// The PDF code is big and rarely used, so it is fetched the first time someone opens or downloads a PDF.
import 'cleer_pdf.dart' deferred as pdf;
import 'pdf_tab_stub.dart' if (dart.library.js_interop) 'pdf_tab_web.dart';
import 'pdf_view_screen.dart' deferred as viewer;

/// Opens a PDF to read. In the phone apps it opens in the in-app viewer. In a browser it opens in a new tab, in the
/// browser's own PDF viewer; if the browser blocks the tab, the file is downloaded instead and the person is told.
/// A failure is always said out loud: the button never does nothing.
Future<void> viewPdf(BuildContext context, {required String title, required String filename, required Future<Uint8List> Function() buildPdf, PdfTab Function(String waitText)? openTab, bool? inBrowser}) async {
  void say(String text) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  if (!(inBrowser ?? pdfOpensInBrowserTab)) {
    try {
      await viewer.loadLibrary();
      if (context.mounted) await viewer.PdfViewScreen.open(context, title: title, filename: filename, build: buildPdf);
    } catch (_) {
      say(tr.couldnTBuildThePdfCheck);
    }
    return;
  }
  // The tab must open inside the tap, before any waiting, or the browser treats it as a pop-up.
  final tab = (openTab ?? PdfTab.open)(tr.pdfOpening);
  final Uint8List bytes;
  try {
    bytes = await buildPdf();
  } catch (_) {
    tab.close();
    say(tr.couldnTBuildThePdfCheck);
    return;
  }
  if (tab.opened) {
    try {
      tab.show(bytes);
      return;
    } catch (_) {
      tab.close();
    }
  }
  // The browser would not open a tab: save the file instead, so the person still gets their PDF.
  try {
    await pdf.loadLibrary();
    await pdf.CleerPdf.download(bytes, filename);
    say(tr.pdfDownloadedInstead);
  } catch (_) {
    say(tr.couldnTSaveThePdfTry);
  }
}

/// "View PDF" + "Download" pair used under receipts and statements.
class PdfActions extends StatelessWidget {
  const PdfActions({super.key, required this.title, required this.filename, required this.buildPdf});
  final String title, filename;
  final Future<Uint8List> Function() buildPdf;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: SizedBox(height: 48, child: OutlinedButton.icon(
          key: const Key('viewPdf'),
          onPressed: () => viewPdf(context, title: title, filename: filename, buildPdf: buildPdf),
          icon: PhosphorIcon(PhosphorIconsBold.filePdf, size: 18),
          label: Text(tr.viewPdf),
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.secondary, side: const BorderSide(color: AppColors.secondary), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        ))),
        const SizedBox(width: 8),
        Expanded(child: SizedBox(height: 48, child: FilledButton.icon(
          onPressed: () async {
            try {
              await pdf.loadLibrary();
              await pdf.CleerPdf.download(await buildPdf(), filename);
            }
            catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.couldnTSaveThePdfTry))); }
          },
          icon: PhosphorIcon(PhosphorIconsBold.downloadSimple, size: 18),
          label: Text(tr.download),
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.green1000, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        ))),
      ]);
}

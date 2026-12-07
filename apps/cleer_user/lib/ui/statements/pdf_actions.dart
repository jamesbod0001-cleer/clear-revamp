import 'dart:typed_data';

import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';

// The PDF code is big and rarely used, so it is fetched the first time someone opens or downloads a PDF.
import 'cleer_pdf.dart' deferred as pdf;
import 'pdf_view_screen.dart' deferred as viewer;

/// "View PDF" + "Download" pair used under receipts and statements.
class PdfActions extends StatelessWidget {
  const PdfActions({super.key, required this.title, required this.filename, required this.buildPdf});
  final String title, filename;
  final Future<Uint8List> Function() buildPdf;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: SizedBox(height: 48, child: OutlinedButton.icon(
          onPressed: () async {
            await viewer.loadLibrary();
            if (context.mounted) await viewer.PdfViewScreen.open(context, title: title, filename: filename, build: buildPdf);
          },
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

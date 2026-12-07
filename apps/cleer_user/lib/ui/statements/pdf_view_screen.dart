import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:printing/printing.dart';

import 'cleer_pdf.dart';

/// v6 · in-app PDF viewer (pinch-zoom, pages) with Download/Share and Print.
class PdfViewScreen extends StatefulWidget {
  const PdfViewScreen({super.key, required this.title, required this.filename, required this.buildPdf});
  final String title, filename;
  final Future<Uint8List> Function() buildPdf;

  static Future<void> open(BuildContext context, {required String title, required String filename, required Future<Uint8List> Function() build}) =>
      Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PdfViewScreen(title: title, filename: filename, buildPdf: build)));

  @override
  State<PdfViewScreen> createState() => _PdfViewScreenState();
}

class _PdfViewScreenState extends State<PdfViewScreen> {
  Future<Uint8List>? _cached;
  Future<Uint8List> bytes() => _cached ??= widget.buildPdf();

  @override
  Widget build(BuildContext context) {
    final title = widget.title, filename = widget.filename;
    return Scaffold(
      backgroundColor: AppColors.cFFE4E7EC,
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: tr.download,
            icon: PhosphorIcon(PhosphorIconsBold.downloadSimple),
            onPressed: () async {
              try { await CleerPdf.download(await bytes(), filename); }
              catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.couldnTSaveThePdfTry))); }
            },
          ),
          IconButton(
            tooltip: tr.print,
            icon: PhosphorIcon(PhosphorIconsBold.printer),
            onPressed: () async {
              try { await Printing.layoutPdf(name: filename, onLayout: (_) => bytes()); }
              catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.couldnTSaveThePdfTry))); }
            },
          ),
        ],
      ),
      body: PdfPreview(
        build: (PdfPageFormat _) => bytes(),
        pdfFileName: filename,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        allowPrinting: false, // actions live in the app bar
        allowSharing: false,
        maxPageWidth: 720,
        loadingWidget: const Center(child: CircularProgressIndicator(color: AppColors.secondary)),
        onError: (context, error) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr.couldnTBuildThePdfCheck, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: () => setState(() { _cached = null; }), child: Text(tr.tryAgain)),
        ]))),
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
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
      backgroundColor: const Color(0xFFE4E7EC),
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: 'Download',
            icon: PhosphorIcon(PhosphorIcons.downloadSimple(PhosphorIconsStyle.bold)),
            onPressed: () async {
              try { await CleerPdf.download(await bytes(), filename); }
              catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn’t save the PDF. Try again.'))); }
            },
          ),
          IconButton(
            tooltip: 'Print',
            icon: PhosphorIcon(PhosphorIcons.printer(PhosphorIconsStyle.bold)),
            onPressed: () async => Printing.layoutPdf(name: filename, onLayout: (_) => bytes()),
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
        loadingWidget: const Center(child: CircularProgressIndicator()),
        onError: (context, error) => const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Couldn’t build the PDF. Check your connection and try again.', textAlign: TextAlign.center))),
      ),
    );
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
          onPressed: () => PdfViewScreen.open(context, title: title, filename: filename, build: buildPdf),
          icon: PhosphorIcon(PhosphorIcons.filePdf(PhosphorIconsStyle.bold), size: 18),
          label: const Text('View PDF'),
          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF030551), side: const BorderSide(color: Color(0xFF030551)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        ))),
        const SizedBox(width: 8),
        Expanded(child: SizedBox(height: 48, child: FilledButton.icon(
          onPressed: () async {
            try { await CleerPdf.download(await buildPdf(), filename); }
            catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn’t save the PDF. Try again.'))); }
          },
          icon: PhosphorIcon(PhosphorIcons.downloadSimple(PhosphorIconsStyle.bold), size: 18),
          label: const Text('Download'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF60E491), foregroundColor: const Color(0xFF04190C), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        ))),
      ]);
}
